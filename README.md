# PicoCalc Setup (`pico-config`)

Small-screen ncurses system setup for Calculinux on PicoCalc (320x320).

```
sudo pico-config
# aliases kept for older notes and habit: calculinux-config, ccfg
```

## Menus

| Section | Actions |
|---------|---------|
| Hardware / Overlays | Toggle `/etc/device-tree-overlays.conf` (reboot to apply) |
| Hardware / LEDs | Lyra LED, keyboard backlight, LCD brightness via `/etc/default/leds` |
| Hardware / USB | Edit `/etc/default/usb-gadget-network` and restart the service |
| Hardware / SD card | Set the external SPI SD slot (`mmc1`) clock via `/etc/default/sdcard` |
| Console | Font (`default`/`miniwi`/`unifont`) and backend (`cruft`/`kernel`) |
| System | Hostname, passwords, timezone, known services |
| WiFi | Launches `uwific` |
| Feeds | Switches opkg **and** cup to Release / Continuous / Testing in one step |
| Updates | `cup install`, `cup reconcile`, `cup status` |

Designed for ~40x20 (unifont) and ~53x26 (default cruft font).

## Build

```bash
make
sudo make install
make check    # overlay + LED self-tests
make lint     # -Werror syntax-only
make tidy     # clang-tidy
make cppcheck
make shellcheck
```

Requires `ncurses` (`pkg-config ncurses`). CI runs compile (gcc/clang), tests, and lint on every push/PR.

## LEDs

`/etc/default/leds` is applied by `calculinux-leds apply` and by
`calculinux-leds.service` at boot. DT defaults (`heartbeat` / `backlight`)
still apply for early boot before systemd.
