# Concert systemd services

## Setup

Each service runs the host monitor script of its PC as the `User=` in the unit, from the
`ExecStart=` path: the user MUST exist and this repo MUST be cloned at that path.

On each PC (embedded, control, vision), as that user:
```
$ scripts/setup_host_monitor.bash
```
It installs `xbot2_diagnostics` under `~/xbot2_diagnostics`, then installs, enables and starts the
service of the PC (`xbot2_host_monitor_<pc>`), asking for the sudo password. The PC is detected
from its robot LAN address (`10.24.10.100` embedded, `.101` vision, `.102` control); pass it as
argument otherwise, e.g. `scripts/setup_host_monitor.bash vision`. Running it again applies an
updated unit.

On vision, the script also removes the unit installed under its former name,
`xbot2_host_monitor_jetson`.

Check a service with `systemctl status <name>` and its output with `journalctl -u <name> -f`.
