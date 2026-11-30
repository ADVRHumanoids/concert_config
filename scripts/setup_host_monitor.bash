#!/bin/bash
# setup_host_monitor.bash [embedded|control|vision]
# Installs xbot2_diagnostics for this user, then installs, enables and starts the host monitor
# service of this PC. The PC is detected from its robot LAN address when not given.
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# robot PC this script runs on
PC="${1:-}"
if [[ -z "$PC" ]]; then
    for ip in $(hostname -I); do
        case "$ip" in
            10.24.10.100) PC=embedded ;;
            10.24.10.101) PC=vision ;;
            10.24.10.102) PC=control ;;
        esac
    done
fi
case "$PC" in
    embedded|control|vision) ;;
    *) echo "Usage: $0 [embedded|control|vision] (PC not detected from its address)" >&2; exit 1 ;;
esac
SERVICE="xbot2_host_monitor_${PC}"
echo "Setting up the host monitor of the $PC PC"

# clone and install xbot2_diagnosics
cd ~
[ -d xbot2_diagnostics ] || git clone https://github.com/advrhumanoids/xbot2_diagnostics.git
cd xbot2_diagnostics
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install --upgrade pip setuptools wheel
python3 -m pip install -e python

# the vision PC unit was named after the Jetson: its ExecStart script no longer exists
if [[ "$PC" == vision && -f /etc/systemd/system/xbot2_host_monitor_jetson.service ]]; then
    sudo systemctl disable --now xbot2_host_monitor_jetson || true
    sudo rm /etc/systemd/system/xbot2_host_monitor_jetson.service
fi

# install, enable and (re)start the service: a rerun applies an updated unit
sudo cp "$SCRIPT_DIR/../services/${SERVICE}.service" /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable "$SERVICE"
sudo systemctl restart "$SERVICE"
systemctl --no-pager status "$SERVICE" | head -n 5
