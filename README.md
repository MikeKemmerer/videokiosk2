# videokiosk2

A kiosk-mode video display system for Raspberry Pi. Plays an HLS/MPEG-TS video stream via VLC in fullscreen, with automatic freeze detection and browser-based failover.

## Features

- VLC fullscreen playback with freeze and CPU-stall detection
- Automatic failover to Midori on Raspberry Pi OS and Falkon on other installs
- Scheduled service restarts via an external API
- Immediate scheduled playback with one conditional retry and schedule-supersede logic
- Optional Fire TV standby/wake control through Bluetooth HID
- Systemd service integration

## Installation

Run the installer as root on a Raspberry Pi with a connected display:

```bash
sudo bash videokiosk2-installer.sh
```

On Ubuntu, the installer selects the non-root user that owns the X11 desktop.
You can set it explicitly when needed:

```bash
sudo bash videokiosk2-installer.sh --kiosk-user videokiosk
```

Managed scripts are installed in `/opt/videokiosk2` and generated settings in
`/etc/videokiosk2/local.conf`, rather than in the kiosk user's home directory.
Each installation also records its release tag, source commit, and installation
time in `/etc/videokiosk2/installed-version.json`.
The user's home directory remains the location for optional `tvOn.sh` and
`tvStandby.sh` hooks. Existing `/home/<user>/local.conf` files are read as
defaults during the first upgrade and then migrated to `/etc/videokiosk2`.

### Fire TV Bluetooth Control

On a kiosk with a supported Bluetooth adapter, enable synchronized Fire TV and
X11 HDMI control with:

```bash
sudo bash videokiosk2-installer.sh --enable-firetv-bluetooth \
	--firetv-display-output HDMI1 \
	--firetv-display-mode 1920x1080 \
	--firetv-display-rate 60
```

The installer adds the BlueZ and Python D-Bus dependencies, starts
`videokiosk2-firetv-hid.service`, and advertises `<hostname> Remote`. On the
Fire TV, open **Settings > Controllers & Bluetooth Devices > Other Bluetooth
Devices > Add Bluetooth Devices** and select that name once. Pairing is retained
by BlueZ across service and host restarts. Configure the paired Bluetooth MAC,
network MAC, and LAN broadcast address with `--firetv-bluetooth-target`,
`--firetv-network-mac`, and `--firetv-network-broadcast`. The On hook sends a
Wake-on-LAN packet, then the daemon reconnects both bonded HID channels before
sending System Wake. This recovers control automatically after standby or a
BlueZ/host restart.

The integration maps `tvStandby.sh` to the HID System Sleep report and
HDMI-off action, and maps `tvOn.sh` to HDMI-mode restoration plus System Wake.
The On hook restores HDMI even when Bluetooth is disconnected, preventing the
output from being stranded off. Existing failover and scheduler behavior
therefore uses both controls automatically. The BlueZ `input` plugin is disabled on an
enabled kiosk because the custom HID profile must own the HID service UUID;
the `hostname` plugin is also disabled so it cannot replace the configured HID
device class. Locally attached Bluetooth keyboards and mice should not be used
on that host. Disable the integration with `--disable-firetv-bluetooth`.

The installer will prompt for:
- **Video feed URL** — the HLS/MPEG-TS stream endpoint
- **Failover browser URL** — the page to show when the stream is unavailable
- **Schedule API URL** — endpoint providing restart trigger timing
- **Stream retry interval** — minutes after the immediate start to retry if VLC
  is absent (5 by default; 0 disables the retry)

The generated wrapper discovers a usable Xauthority file each time it starts,
so it does not rely on a stale path after a graphical-session restart. On a
newly provisioned Debian kiosk, no active X11 authority exists until LightDM
starts the first graphical session after reboot. Override discovery only when
needed with `--xauthority /path/to/Xauthority`.

### Prerequisites

The installer checks for the executable each feature needs before asking APT to
install a package. Raspberry Pi OS keeps the existing Midori failover path.
Other installs use Debian/Ubuntu's native `falkon` package, which runs from
the kiosk's system service without Snap desktop authorization. The installer
also uses `xdotool` to confirm Falkon is fullscreen after it opens. If a
prerequisite remains unavailable, the installer lists it at the end so it can
be installed manually before retrying.

On Ubuntu, the generated kiosk, scheduler, and optional GPIO services use a
`videokiosk2` AppArmor profile. It starts in complain mode so a display is not
blocked by a host-specific VLC, browser, or X11 dependency. Review
`journalctl -k | grep apparmor` and switch to enforcement after reviewing the
profile: `sudo aa-enforce /etc/apparmor.d/videokiosk2`.

## How It Works

1. `vlc-wrapper.sh` starts VLC in fullscreen and monitors for frozen frames (via screen-capture hashing) and low/zero CPU usage.
2. If the stream appears frozen or VLC stops decoding, VLC is killed and the
	failover browser opens in fullscreen. Raspberry Pi OS uses Midori; other
	installs use Falkon. Falkon uses a private, extension-free session for each
	failover, so it does not restore or accumulate previous tabs.
3. A companion scheduler script polls a REST API for scheduled restarts and
	restarts the systemd service at the scheduled timestamp without an initial
	delay. Between polls it shortens its wait to meet a known trigger time.
	It runs the optional `tvOn.sh` hook immediately after the restart. Five
	minutes later, it retries once if the kiosk wrapper has no VLC child process
	(for example, because it has fallen back to the browser). Healthy playback
	is left alone. A superseding schedule trigger cancels the pending retry.
	While the failover browser is visible, it runs `tvStandby.sh` after
	`STANDBY_AFTER_MINUTES` (60 by default).

The retry checks the VLC process, not whether the TV panel is powered on or
actually displaying the service. Bluetooth HID connectivity is not a panel
power-state signal.

### Standby countdown state

The wrapper keeps the standby countdown in `/run/videokiosk2/standby.json`
(created by the service's `RuntimeDirectory`, so it resets whenever the service
restarts): `state` is `counting`, `fired`, `idle`, or `disabled`, with the
failover start, base minutes, net adjustment, and deadline as epoch seconds. The
wrapper re-reads `/run/videokiosk2/standby-adjust` (net minutes to add or
subtract, clamped to the negative base captured at countdown start .. 720) every 10 seconds, so a
root helper such as Church Monitoring's can extend or shorten the current
countdown. The adjustment is cleared when the failover browser exits.

Starting with 1.2.0, both wrappers publish `settings_version: 1` and
`default_minutes`, including an initial idle state before playback. Church
Monitoring can persist a root-managed, mode-0644 whole-number override in
`/etc/videokiosk2/standby-after-minutes` (5–720). It is parsed as data, never
sourced, and defaults to the startup `STANDBY_AFTER_MINUTES` when absent or
invalid. Each new countdown captures its base independently; saving a default
does not change active playback or a running deadline. An explicit current
application adjusts the captured base to the selected **total time from
failover start**, requiring at least five minutes left. The wrapper and helper
serialize state/adjustment changes with `/run/videokiosk2/standby.lock`.

The override persists across restarts and installer updates; back it up alongside
`/etc/videokiosk2/local.conf`, and add it to older Monitoring app backup manifests.
Existing `STANDBY_AFTER_MINUTES=0` remains supported for legacy configuration,
but Monitoring offers no disable option: saving a positive override enables
future countdowns. Older deployed wrappers must be updated before Monitoring
can save settings; deployment and service restarts require separate approval.

Offline regression checks: `bash tests/test-standby-timer.sh` exercises the
generated wrapper; `STANDBY_STANDALONE=1 bash tests/test-standby-timer.sh` exercises
the standalone copy. Both use the sibling church-monitoring helper; override
its checkout with `MONITORING_SRC` if needed. They do not start host services.

## Configuration

Configuration can be supplied interactively or with `--feed-url`,
`--browser-url`, `--schedule-url`, `--restart-delay-minutes`, and GPIO flags.
Starting with 1.1.1, the legacy-named `--restart-delay-minutes` option and
`RESTART_DELAY_MINUTES` setting control the single conditional retry interval,
not a delay before the first start. Existing values are retained on upgrade:
5 now means start immediately and check again after five minutes; 0 disables
the retry.
The installer writes the final values into generated scripts. `local.conf` can
also set `FAILOVER_BROWSER` when you need to override the OS-based default.
For a 1080p Falkon kiosk displaying a 720p-oriented page, set
`BROWSER_SCALE="1.5"` in `local.conf` (or pass `--browser-scale 1.5` to the
installer). For a 4K display, use `BROWSER_SCALE="3"` to retain a 1280x720
logical page canvas. The scale is applied through Qt only when Falkon launches;
Midori continues at its native scale.
Use `--audio-output alsa --alsa-audio-device DEVICE` to make VLC use a specific
ALSA device, such as `hdmi:CARD=PCH,DEV=0`; `--audio-output auto` retains VLC's
normal output selection. Before choosing a device, list the host's identifiers:

```bash
aplay -L | grep '^hdmi:'
```

Use one full identifier from that output. The interactive ALSA prompt displays
the same HDMI entries when `alsa-utils` is installed; try `DEV=0`, then the
other listed devices if the connected display has no sound.
The calendar failover URL and restart schedule API URL are stored separately.
Calendar query parameters are never included in the schedule API default.
Run it again to change settings.

## Alerts

The installer sets up an optional [ntfy](https://ntfy.sh) push alert on
crashes: `videokiosk2.service`, `videokiosk2-scheduler.service`, and
`videokiosk2-gpio-restart.service` all notify via systemd `OnFailure=`, and
`vlc-wrapper.sh` also notifies on its own ERROR-level conditions (stream
freeze/CPU-stuck detection, failover browser failures). Enable it by writing
your topic to `/etc/videokiosk2/ntfy-topic`:

```bash
echo YOUR_TOPIC | sudo tee /etc/videokiosk2/ntfy-topic
```

Never commit this file or its value; anyone who knows an ntfy.sh topic can
read and send to it. Repeated identical alerts are suppressed for 15 minutes.

## Releases

`VERSION` records the current release version. Update it in the same PR as a
user-visible change: increment major for incompatible changes, minor for new
backward-compatible features, and patch for fixes.

After merging a stable release to `master`, push a SemVer tag such as `v1.0.0`.
The **Publish Release** workflow creates the GitHub release and attaches a
versioned source tarball. Its tarball includes `RELEASE.json` with the exact
tag and commit, which the installer records in the installed-version manifest.
For branch testing, run that workflow from the branch
with a tag such as `v1.1.0-rc.1`; it creates a GitHub prerelease rather than a
latest stable release. Set `VERSION` to the intended final version (`1.1.0` in
this example) before publishing the candidate.

## License

MIT — see [LICENSE](LICENSE).
