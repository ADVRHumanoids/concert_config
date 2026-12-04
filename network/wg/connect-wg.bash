#!/usr/bin/env bash
# connect-wg.bash — register this machine as a dynamic WireGuard peer on the concert control PC
# Usage:
#   ./connect-wg.bash          # connect
#   ./connect-wg.bash down     # disconnect
#   WG_MODE=lan|wan ./connect-wg.bash   # skip the network detection
#
# Modes, detected from the route to the control PC:
#   wan  through the router (port forwarding): the tunnel carries the VPN subnet and the robot LAN
#   lan  on the robot LAN (e.g. its wifi): the control PC is the endpoint, the tunnel carries
#        the VPN subnet only (the robot LAN is reached directly)

set -euo pipefail

ROUTER_HOST="concert-robot"  # TBD: concert router hostname, as reachable from the client
CONTROL_IP="10.24.10.102"    # control PC on the robot LAN
ROBOT_LAN="10.24.10.0/24"
SERVER_USER="concert"
SERVER_WG_IFACE="wg0"
SERVER_WG_ADDR="10.0.0.1"
SERVER_WG_PORT="51820"
VPN_SUBNET="10.0.0"
KEY_DIR="$HOME/.wireguard"
CONF_FILE="/tmp/wg-concert.conf"
LOCAL_WG_IFACE="wg-concert"  # wg-quick names the interface after CONF_FILE
# sshpass cannot answer the host key prompt: an unknown key is saved on first connection
# (as answering "yes" would), a changed one is still refused
SSH_OPTS=(-o StrictHostKeyChecking=accept-new)

# ── Guards ────────────────────────────────────────────────────────────────────
for cmd in wg wg-quick ssh sshpass; do
    command -v "$cmd" &>/dev/null || { echo "Required command not found: $cmd" >&2; exit 1; }
done

# ── Remote password (used for SSH login and sudo -S) ─────────────────────────
read -rsp "Password for $SERVER_USER on the control PC: " REMOTE_PASS
echo
SUDO_PASS="$REMOTE_PASS"

# prints lan when the control PC is on-link (no gateway): on the robot LAN, or through a tunnel
# up in wan mode; wan otherwise (only the router is reachable)
route_mode() {
    local route
    route=$(ip -o route get "$CONTROL_IP" 2>/dev/null || true)
    if [[ -n "$route" && "$route" != *" via "* ]]; then echo lan; else echo wan; fi
}

# ── Disconnect ────────────────────────────────────────────────────────────────
if [[ -f "$CONF_FILE" ]]; then
    # the peer is removed through the control PC address reachable now: on the robot LAN
    # the router hostname resolves to the router itself, not to its port forwarding
    if [[ "$(route_mode)" == lan ]]; then OLD_HOST="$CONTROL_IP"; else OLD_HOST="$ROUTER_HOST"; fi
    # the key the peer was registered with, even if ~/.wireguard changed since
    LOCAL_PUBKEY=$(sed -n 's/^PrivateKey *= *//p' "$CONF_FILE" | wg pubkey)
    echo "Removing peer from server..."
    echo "$SUDO_PASS" | sshpass -p "$REMOTE_PASS" ssh "${SSH_OPTS[@]}" "${SERVER_USER}@${OLD_HOST}" "sudo -S -p '' wg set $SERVER_WG_IFACE peer $LOCAL_PUBKEY remove" || true
    # absent after a failed connect: wg-quick down would fail and stop the script
    if ip link show "$LOCAL_WG_IFACE" &>/dev/null; then
        sudo wg-quick down "$CONF_FILE"
    fi
    rm -f "$CONF_FILE"
    echo "Disconnected."
elif ip link show "$LOCAL_WG_IFACE" &>/dev/null; then
    # leftover of a tunnel whose config is gone (e.g. a failed connect)
    echo "Removing stale interface $LOCAL_WG_IFACE ..."
    sudo ip link del "$LOCAL_WG_IFACE"
fi

if [[ "${1:-}" == "down" ]]; then
    exit 0;
fi

# ── Mode: on the robot LAN or through the router ─────────────────────────────
# detected after the teardown, as a tunnel up in wan mode also routes the control PC on-link
MODE="${WG_MODE:-$(route_mode)}"
case "$MODE" in
    lan) ENDPOINT="$CONTROL_IP";  ALLOWED_IPS="${VPN_SUBNET}.0/24" ;;
    wan) ENDPOINT="$ROUTER_HOST"; ALLOWED_IPS="${VPN_SUBNET}.0/24, ${ROBOT_LAN}" ;;
    *)   echo "WG_MODE must be lan or wan, not '$MODE'" >&2; exit 1 ;;
esac
SERVER_SSH="${SERVER_USER}@${ENDPOINT}"
echo "Mode: $MODE (endpoint $ENDPOINT)"

# ── Keypair ───────────────────────────────────────────────────────────────────
mkdir -p "$KEY_DIR"
chmod 700 "$KEY_DIR"
if [[ ! -f "$KEY_DIR/concert.key" ]]; then
    echo "Generating WireGuard keypair in $KEY_DIR ..."
    wg genkey | tee "$KEY_DIR/concert.key" | wg pubkey > "$KEY_DIR/concert.pub"
    chmod 600 "$KEY_DIR/concert.key"
    echo "  Public key: $(cat "$KEY_DIR/concert.pub")"
fi
LOCAL_PRIVKEY=$(cat "$KEY_DIR/concert.key")
LOCAL_PUBKEY=$(cat "$KEY_DIR/concert.pub")

# ── Fetch server public key ───────────────────────────────────────────────────
# server.pub is world-readable (chmod 644) — no sudo needed.
echo "Connecting to $SERVER_SSH ..."
SERVER_PUBKEY=$(sshpass -p "$REMOTE_PASS" ssh "${SSH_OPTS[@]}" "$SERVER_SSH" "cat /etc/wireguard/server.pub" | tr -d '\r') \
    || { echo "SSH to $SERVER_SSH failed: wrong password, host unreachable or changed host key" >&2; exit 1; }

# ── Pick next free VPN address (start from .10 to leave room for static peers) ─
USED_IPS=$(echo "$SUDO_PASS" | sshpass -p "$REMOTE_PASS" ssh "${SSH_OPTS[@]}" "$SERVER_SSH" \
    "sudo -S -p '' wg show $SERVER_WG_IFACE allowed-ips 2>/dev/null \
     | awk '{print \$2}' | cut -d/ -f1" | tr -d '\r' || true)

VPN_IP=""
for i in $(seq 10 254); do
    candidate="${VPN_SUBNET}.${i}"
    if ! grep -qx "$candidate" <<< "$USED_IPS"; then
        VPN_IP="$candidate"
        break
    fi
done

[[ -n "$VPN_IP" ]] || { echo "No free VPN addresses available in ${VPN_SUBNET}.10-254" >&2; exit 1; }
echo "Assigned VPN address: $VPN_IP"

# ── Register dynamic peer on the server ──────────────────────────────────────
echo "$SUDO_PASS" | sshpass -p "$REMOTE_PASS" ssh "${SSH_OPTS[@]}" "$SERVER_SSH" "sudo -S -p '' wg set $SERVER_WG_IFACE peer $LOCAL_PUBKEY allowed-ips ${VPN_IP}/32"
unset SUDO_PASS REMOTE_PASS
echo "Peer registered (non-persistent, cleared on server reboot)."

# ── Write local tunnel config ─────────────────────────────────────────────────
cat > "$CONF_FILE" <<EOF
[Interface]
Address    = ${VPN_IP}/24
PrivateKey = ${LOCAL_PRIVKEY}

[Peer]
PublicKey           = ${SERVER_PUBKEY}
Endpoint            = ${ENDPOINT}:${SERVER_WG_PORT}
AllowedIPs          = ${ALLOWED_IPS}
PersistentKeepalive = 25
EOF
chmod 600 "$CONF_FILE"

# ── Bring up the tunnel ───────────────────────────────────────────────────────
sudo wg-quick up "$CONF_FILE"

echo ""
echo "Connected as $VPN_IP ($MODE mode)"
echo "  control   10.24.10.102  (${VPN_SUBNET}.1)"
echo "  embedded  10.24.10.100"
echo "  vision    10.24.10.101"
echo ""
echo "To disconnect:  $0 down"
