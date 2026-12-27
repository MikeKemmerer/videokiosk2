# Repository instructions

## Commands

Use Bash on Linux for development checks; deployment targets Raspberry Pi OS
and Debian/Ubuntu with systemd and an X11 desktop.

```bash
# Syntax checks
bash -n videokiosk2-installer.sh
bash -n vlc-wrapper.sh
bash -n ntfy-notify.sh
bash -n tests/test-standby-timer.sh
bash -n tests/test-scheduler.sh

# CONTRIBUTING.md requires ShellCheck on modified shell scripts
shellcheck videokiosk2-installer.sh vlc-wrapper.sh ntfy-notify.sh tests/test-standby-timer.sh tests/test-scheduler.sh

# Run the offline standby timer test (about 25 seconds)
bash tests/test-standby-timer.sh

# Run the offline scheduler test independently (virtual clock; no real waits)
bash tests/test-scheduler.sh
```

Each test script runs its scenarios together without an individual-scenario
selector. The standby test extracts functions from the installer's wrapper
template, stubs logging and the standby hook, and sets
`STANDBY_TICK_SECONDS=1` and `STANDBY_UNIT_SECONDS=1`.
The scheduler test extracts the generated scheduler and stubs its clock, API,
systemd, process lookup, and wake hook; neither test changes host services.

Installation is a host-changing operation, not a build or test:
`sudo bash videokiosk2-installer.sh`. It installs APT packages, writes system
configuration, and restarts services. Reserve it for a provisioned test kiosk;
hardware-dependent playback, X11, GPIO, and Bluetooth checks require that host.

## Architecture

- `videokiosk2-installer.sh` is the deployment entry point. Its `write_*`
  functions generate the wrapper, restart scheduler, GPIO monitor, hooks, and
  systemd units from heredocs. It copies `ntfy-notify.sh` and `firetv-hid.py`
  from the checkout rather than embedding them.
- The installer-generated wrapper is the deployed playback implementation;
  the top-level `vlc-wrapper.sh` is a separately runnable copy, not its input.
  They already differ: adjustable standby state and wrapper ERROR notifications
  are in the installer template. Put deployed behavior changes in
  `write_wrapper()`; check whether shared playback changes also need to reach
  the standalone script.
- `videokiosk2.service` runs the wrapper as the desktop kiosk user. It starts
  VLC fullscreen, monitors root-window hashes, CPU usage, and stream probes,
  then falls back to a fullscreen browser on failure. The browser remains
  visible until it exits or the service restarts; systemd uses `Restart=always`.
  Raspberry Pi OS selects Midori, other installs Falkon.
- The root-run scheduler polls the schedule API every 30 seconds. It reads
  `next_restart.trigger_id`, `restart_at`, and optional `source_event_summary`,
  persists completed trigger IDs in `/var/lib/videokiosk2/restart-trigger.id`,
  restarts the playback service, then invokes `tvOn.sh`. Known trigger times
  shorten the polling sleep. The legacy `RESTART_DELAY_MINUTES` setting now
  controls one conditional retry (default 5), not an initial delay. At the
  retry deadline it checks for VLC under the wrapper's systemd MainPID; an
  active service alone can mean browser fallback. During the wait it re-polls
  and abandons the old retry if a new trigger supersedes it.
- Optional GPIO monitoring restarts playback. Optional Fire TV control uses a
  root Python BlueZ/D-Bus HID daemon, with commands sent through
  `/run/firetv-hid.sock` (root:video, mode 0660). Generated power hooks combine
  HID sleep/wake, X11 HDMI control, and Wake-on-LAN. Wake must restore HDMI
  even if Bluetooth fails. Enabling this integration disables BlueZ's `input`
  and `hostname` plugins.
- Alerts flow through the copied ntfy helper, both from systemd `OnFailure=`
  units and generated-wrapper ERROR logs. Automatic alerts are gated by the
  calendar service window, fail open on schedule-fetch/parse failures, and
  deduplicate for 15 minutes. `-A` bypasses the window gate; notification
  failure must not fail the caller.

## Configuration and runtime contracts

- Managed scripts live in `/opt/videokiosk2`, generated configuration in
  `/etc/videokiosk2/local.conf`, and persistent state in `/var/lib/videokiosk2`.
  Optional `tvOn.sh` and `tvStandby.sh` hooks default to the kiosk user's home.
  The installer migrates legacy home-directory configuration as defaults.
- Configuration changes span argument parsing, existing-config loading and
  validation, `write_local_conf()`, and the consuming generated template.
  Keep `local.conf.example` and README options consistent. Browser/calendar
  URLs and schedule API URLs are separate; strip calendar query/fragment
  parameters when deriving a schedule default.
- Heredoc quoting is significant: quoted delimiters preserve runtime shell
  variables, and `__TOKEN__` placeholders are substituted afterward. Follow
  the existing temporary-file, diff, confirmation, `.bak`, ownership, and
  permissions pattern for generated files. `replace_template_token()` performs
  literal replacement for values such as schedule URLs.
- The generated wrapper publishes standby JSON atomically under
  `/run/videokiosk2`, created by systemd `RuntimeDirectory`. Church Monitoring
  consumes `standby.json` and writes net adjustment minutes to `standby-adjust`.
  Preserve the JSON fields and states (`counting`, `fired`, `idle`, `disabled`).
  Adjustments are re-read every 10 seconds, clamped to
  `-STANDBY_AFTER_MINUTES` through 720, and cleared on timer cancellation.
  Missing/unwritable state storage must not stop the standby hook.
- Xauthority is discovered and verified at wrapper startup; preserve recovery
  after graphical-session restarts. Falkon uses X11, a private extension-free
  session, Qt-only scaling, and explicit fullscreen confirmation.
- Follow CONTRIBUTING.md's Bash conventions: `#!/bin/bash`, quoted expansions,
  and long-form options where supported. Bash arrays, `[[ ]]`, process
  substitution, and `mapfile` are used here; do not convert scripts to `sh`.
  Keep VLC as the media player.
- `local.conf` is ignored machine-specific configuration; use
  `local.conf.example` for checked-in examples. Never commit an ntfy topic or
  `ntfy-topic` file: knowledge of the topic grants read/send access.

## Releases

Update `VERSION` in the same PR as a user-visible change, using SemVer.
`.github/workflows/release.yml` publishes `v*` tags or manually dispatched
candidates; `VERSION` must match the tag's base version, including for
prereleases. Release archives add `RELEASE.json` with the exact tag and commit;
the installer records provenance in
`/etc/videokiosk2/installed-version.json`.
