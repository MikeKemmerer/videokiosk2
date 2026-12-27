#!/bin/bash
set -e

SERVICE_NAME="videokiosk2.service"
SOURCE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIOSK_USER="${KIOSK_USER:-}"
KIOSK_HOME="${KIOSK_HOME:-}"
INSTALL_DIR="${INSTALL_DIR:-/opt/videokiosk2}"
CONFIG_DIR="${CONFIG_DIR:-/etc/videokiosk2}"
CONFIG_PATH="$CONFIG_DIR/local.conf"
STATE_DIR="${STATE_DIR:-/var/lib/videokiosk2}"
X_DISPLAY="${X_DISPLAY:-:0}"
XAUTHORITY_PATH="${XAUTHORITY_PATH:-}"
XAUTHORITY_EXPLICIT=0
XDG_RUNTIME_DIR_PATH="${XDG_RUNTIME_DIR_PATH:-}"
HOOK_DIR="${HOOK_DIR:-}"
APPARMOR_PROFILE_NAME="videokiosk2"
APPARMOR_SERVICE_DIRECTIVE=""
OS_RELEASE_FILE="${OS_RELEASE_FILE:-/etc/os-release}"
APPARMOR_ONLY=0

WRAPPER_PATH="$INSTALL_DIR/vlc-wrapper.sh"
SERVICE_PATH="/etc/systemd/system/$SERVICE_NAME"

SCHEDULER_SERVICE_NAME="videokiosk2-scheduler.service"
SCHEDULER_SERVICE_PATH="/etc/systemd/system/$SCHEDULER_SERVICE_NAME"
SCHEDULER_SCRIPT_PATH="$INSTALL_DIR/videokiosk2-restart-scheduler.sh"

GPIO_SERVICE_NAME="videokiosk2-gpio-restart.service"
GPIO_SERVICE_PATH="/etc/systemd/system/$GPIO_SERVICE_NAME"
GPIO_SCRIPT_PATH="$INSTALL_DIR/videokiosk2-gpio-restart.sh"
GPIO_SUDOERS_PATH="/etc/sudoers.d/videokiosk2-gpio-restart"
DEFAULT_GPIO_PIN=17
INSTALL_GPIO=0
GPIO_PIN=$DEFAULT_GPIO_PIN

FIRETV_HID_SERVICE_NAME="videokiosk2-firetv-hid.service"
FIRETV_HID_SERVICE_PATH="/etc/systemd/system/$FIRETV_HID_SERVICE_NAME"
FIRETV_HID_SCRIPT_PATH="$INSTALL_DIR/firetv-hid.py"
FIRETV_BLUEZ_OVERRIDE_PATH="/etc/systemd/system/bluetooth.service.d/videokiosk2-firetv-hid.conf"
FIRETV_LEGACY_BLUEZ_OVERRIDE_PATH="/etc/systemd/system/bluetooth.service.d/firetv-hid.conf"
FIRETV_BLUEZ_CONFIG_PATH="/etc/bluetooth/main.conf"

DEFAULT_URL="http://your-stream-server:8086/2.ts"
DEFAULT_BROWSER_URL="http://your-calendar-server:8000"
DEFAULT_SCHEDULE_URL="http://your-calendar-server:8000/api/service-restart-schedule"
DEFAULT_RESTART_DELAY_MINUTES=5
FEED_URL="${FEED_URL:-}"
BROWSER_URL="${BROWSER_URL:-}"
SCHEDULE_URL="${SCHEDULE_URL:-}"
RESTART_DELAY_MINUTES="${RESTART_DELAY_MINUTES:-}"
FAILOVER_BROWSER="${FAILOVER_BROWSER:-}"
BROWSER_SCALE="${BROWSER_SCALE:-}"
BROWSER_SCALE_OPTION=""
AUDIO_OUTPUT="${AUDIO_OUTPUT:-}"
AUDIO_OUTPUT_OPTION=""
ALSA_AUDIO_DEVICE="${ALSA_AUDIO_DEVICE:-}"
ALSA_AUDIO_DEVICE_OPTION=""
STANDBY_AFTER_MINUTES="${STANDBY_AFTER_MINUTES:-60}"
FIRETV_BLUETOOTH_ENABLED="${FIRETV_BLUETOOTH_ENABLED:-false}"
FIRETV_BLUETOOTH_OPTION=""
FIRETV_DISPLAY_OUTPUT="${FIRETV_DISPLAY_OUTPUT:-}"
FIRETV_DISPLAY_MODE="${FIRETV_DISPLAY_MODE:-}"
FIRETV_DISPLAY_RATE="${FIRETV_DISPLAY_RATE:-}"
FIRETV_DISPLAY_OUTPUT_OPTION=""
FIRETV_DISPLAY_MODE_OPTION=""
FIRETV_DISPLAY_RATE_OPTION=""
FIRETV_BLUETOOTH_TARGET="${FIRETV_BLUETOOTH_TARGET:-}"
FIRETV_NETWORK_MAC="${FIRETV_NETWORK_MAC:-}"
FIRETV_NETWORK_BROADCAST="${FIRETV_NETWORK_BROADCAST:-255.255.255.255}"
FIRETV_BLUETOOTH_TARGET_OPTION=""
FIRETV_NETWORK_MAC_OPTION=""
FIRETV_NETWORK_BROADCAST_OPTION=""
NON_INTERACTIVE=0
ASSUME_YES=0
GPIO_SELECTION_EXPLICIT=0

usage() {
    cat <<EOF
Usage: sudo bash videokiosk2-installer.sh [options]

Options:
  --kiosk-user USER   Run the kiosk as an existing desktop user.
  --install-dir PATH  Store managed runtime scripts (default: /opt/videokiosk2).
  --config-dir PATH   Store generated configuration (default: /etc/videokiosk2).
  --x-display DISPLAY X11 display to use (default: :0).
    --xauthority PATH   Xauthority file for the kiosk user (auto-detected by default).
    --feed-url URL       Video feed URL.
    --browser-url URL    Failover browser URL.
    --browser-scale SCALE  Falkon UI scale: 1, 1.25, 1.5, 1.75, 2, 2.5, 3, or 4 (default: 1).
    --schedule-url URL   Restart schedule API URL.
    --restart-delay-minutes MINUTES  Retry after this many minutes if VLC is absent (default: 5; 0 disables).
    --audio-output MODE   Select auto or alsa audio output (default: auto).
    --alsa-audio-device DEVICE  ALSA device used with --audio-output alsa.
                               Find HDMI devices with: aplay -L | grep '^hdmi:'
    --standby-after-minutes MINUTES  Failover-browser duration before standby (default: 60; 0 disables).
    --enable-firetv-bluetooth  Install Bluetooth HID standby/wake control.
    --disable-firetv-bluetooth Remove installer-managed Bluetooth HID control.
    --firetv-display-output OUTPUT  X11 output paired with Fire TV power.
    --firetv-display-mode MODE      X11 mode restored by the power-on hook.
    --firetv-display-rate RATE      X11 refresh rate restored by power-on.
    --firetv-bluetooth-target MAC   Paired Fire TV Bluetooth address.
    --firetv-network-mac MAC        Fire TV network interface address for WOL.
    --firetv-network-broadcast IP   Broadcast address for WOL.
    --enable-gpio-restart  Install the GPIO restart button monitor.
    --disable-gpio-restart Do not install the GPIO restart button monitor.
    --gpio-pin PIN       GPIO pin for the restart button (also enables it).
    --non-interactive    Require values through command-line options.
    --yes                Overwrite installer-managed files without prompting.
    --configure-apparmor-only  Reload the Ubuntu AppArmor profile and service drop-ins.
  -h, --help          Show this help.
EOF
}

parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --kiosk-user)
                KIOSK_USER="${2:-}"
                [[ -n "$KIOSK_USER" ]] || { echo "--kiosk-user requires a user." >&2; exit 1; }
                shift 2
                ;;
            --install-dir)
                INSTALL_DIR="${2:-}"
                [[ -n "$INSTALL_DIR" ]] || { echo "--install-dir requires a path." >&2; exit 1; }
                shift 2
                ;;
            --config-dir)
                CONFIG_DIR="${2:-}"
                [[ -n "$CONFIG_DIR" ]] || { echo "--config-dir requires a path." >&2; exit 1; }
                shift 2
                ;;
            --x-display)
                X_DISPLAY="${2:-}"
                [[ -n "$X_DISPLAY" ]] || { echo "--x-display requires a display." >&2; exit 1; }
                shift 2
                ;;
            --xauthority)
                XAUTHORITY_PATH="${2:-}"
                [[ -n "$XAUTHORITY_PATH" ]] || { echo "--xauthority requires a path." >&2; exit 1; }
                XAUTHORITY_EXPLICIT=1
                shift 2
                ;;
            --feed-url)
                FEED_URL="${2:-}"
                [[ -n "$FEED_URL" ]] || { echo "--feed-url requires a URL." >&2; exit 1; }
                shift 2
                ;;
            --browser-url)
                BROWSER_URL="${2:-}"
                [[ -n "$BROWSER_URL" ]] || { echo "--browser-url requires a URL." >&2; exit 1; }
                shift 2
                ;;
            --browser-scale)
                BROWSER_SCALE_OPTION="${2:-}"
                [[ -n "$BROWSER_SCALE_OPTION" ]] || { echo "--browser-scale requires a scale." >&2; exit 1; }
                shift 2
                ;;
            --schedule-url)
                SCHEDULE_URL="${2:-}"
                [[ -n "$SCHEDULE_URL" ]] || { echo "--schedule-url requires a URL." >&2; exit 1; }
                shift 2
                ;;
            --restart-delay-minutes)
                RESTART_DELAY_MINUTES="${2:-}"
                [[ -n "$RESTART_DELAY_MINUTES" ]] || { echo "--restart-delay-minutes requires minutes." >&2; exit 1; }
                shift 2
                ;;
            --audio-output)
                AUDIO_OUTPUT_OPTION="${2:-}"
                [[ -n "$AUDIO_OUTPUT_OPTION" ]] || { echo "--audio-output requires auto or alsa." >&2; exit 1; }
                shift 2
                ;;
            --alsa-audio-device)
                ALSA_AUDIO_DEVICE_OPTION="${2:-}"
                [[ -n "$ALSA_AUDIO_DEVICE_OPTION" ]] || { echo "--alsa-audio-device requires a device." >&2; exit 1; }
                shift 2
                ;;
            --standby-after-minutes)
                STANDBY_AFTER_MINUTES="${2:-}"
                [[ -n "$STANDBY_AFTER_MINUTES" ]] || { echo "--standby-after-minutes requires minutes." >&2; exit 1; }
                shift 2
                ;;
            --enable-firetv-bluetooth)
                FIRETV_BLUETOOTH_OPTION="true"
                shift
                ;;
            --disable-firetv-bluetooth)
                FIRETV_BLUETOOTH_OPTION="false"
                shift
                ;;
            --firetv-display-output)
                FIRETV_DISPLAY_OUTPUT_OPTION="${2:-}"
                [[ -n "$FIRETV_DISPLAY_OUTPUT_OPTION" ]] || { echo "--firetv-display-output requires an output." >&2; exit 1; }
                shift 2
                ;;
            --firetv-display-mode)
                FIRETV_DISPLAY_MODE_OPTION="${2:-}"
                [[ -n "$FIRETV_DISPLAY_MODE_OPTION" ]] || { echo "--firetv-display-mode requires a mode." >&2; exit 1; }
                shift 2
                ;;
            --firetv-display-rate)
                FIRETV_DISPLAY_RATE_OPTION="${2:-}"
                [[ -n "$FIRETV_DISPLAY_RATE_OPTION" ]] || { echo "--firetv-display-rate requires a rate." >&2; exit 1; }
                shift 2
                ;;
            --firetv-bluetooth-target)
                FIRETV_BLUETOOTH_TARGET_OPTION="${2:-}"
                [[ -n "$FIRETV_BLUETOOTH_TARGET_OPTION" ]] || { echo "--firetv-bluetooth-target requires a MAC address." >&2; exit 1; }
                shift 2
                ;;
            --firetv-network-mac)
                FIRETV_NETWORK_MAC_OPTION="${2:-}"
                [[ -n "$FIRETV_NETWORK_MAC_OPTION" ]] || { echo "--firetv-network-mac requires a MAC address." >&2; exit 1; }
                shift 2
                ;;
            --firetv-network-broadcast)
                FIRETV_NETWORK_BROADCAST_OPTION="${2:-}"
                [[ -n "$FIRETV_NETWORK_BROADCAST_OPTION" ]] || { echo "--firetv-network-broadcast requires an address." >&2; exit 1; }
                shift 2
                ;;
            --enable-gpio-restart)
                INSTALL_GPIO=1
                GPIO_SELECTION_EXPLICIT=1
                shift
                ;;
            --disable-gpio-restart)
                INSTALL_GPIO=0
                GPIO_SELECTION_EXPLICIT=1
                shift
                ;;
            --gpio-pin)
                GPIO_PIN="${2:-}"
                [[ -n "$GPIO_PIN" ]] || { echo "--gpio-pin requires a pin number." >&2; exit 1; }
                INSTALL_GPIO=1
                GPIO_SELECTION_EXPLICIT=1
                shift 2
                ;;
            --non-interactive)
                NON_INTERACTIVE=1
                shift
                ;;
            --yes)
                ASSUME_YES=1
                shift
                ;;
            --configure-apparmor-only)
                APPARMOR_ONLY=1
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                echo "Unknown option: $1" >&2
                usage >&2
                exit 1
                ;;
        esac
    done

    WRAPPER_PATH="$INSTALL_DIR/vlc-wrapper.sh"
    SCHEDULER_SCRIPT_PATH="$INSTALL_DIR/videokiosk2-restart-scheduler.sh"
    GPIO_SCRIPT_PATH="$INSTALL_DIR/videokiosk2-gpio-restart.sh"
    FIRETV_HID_SCRIPT_PATH="$INSTALL_DIR/firetv-hid.py"
    CONFIG_PATH="$CONFIG_DIR/local.conf"
}

resolve_kiosk_user() {
    local default_user kiosk_uid

    if [[ -z "$KIOSK_USER" ]]; then
        if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
            default_user="$SUDO_USER"
        else
            echo "Unable to determine a non-root kiosk user. Use --kiosk-user USER." >&2
            exit 1
        fi

        if [[ -t 0 ]]; then
            read -r -p "Kiosk desktop user [default: $default_user]: " KIOSK_USER
            KIOSK_USER="${KIOSK_USER:-$default_user}"
        else
            KIOSK_USER="$default_user"
        fi
    fi

    id "$KIOSK_USER" >/dev/null 2>&1 || {
        echo "Kiosk user does not exist: $KIOSK_USER" >&2
        exit 1
    }
    [[ "$KIOSK_USER" != "root" ]] || {
        echo "Kiosk user must be a non-root desktop user." >&2
        exit 1
    }

    if [[ -z "$KIOSK_HOME" ]]; then
        KIOSK_HOME=$(getent passwd "$KIOSK_USER" | cut -d: -f6)
    fi
    [[ -n "$KIOSK_HOME" && -d "$KIOSK_HOME" ]] || {
        echo "Kiosk home directory does not exist: $KIOSK_HOME" >&2
        exit 1
    }

    kiosk_uid=$(id -u "$KIOSK_USER")
    XDG_RUNTIME_DIR_PATH="${XDG_RUNTIME_DIR_PATH:-/run/user/$kiosk_uid}"
    discover_xauthority
    HOOK_DIR="${HOOK_DIR:-$KIOSK_HOME}"
    echo "Kiosk user: $KIOSK_USER ($KIOSK_HOME)"
    echo "X11 display: $X_DISPLAY (authority: $XAUTHORITY_PATH)"
    echo "Managed scripts: $INSTALL_DIR"
    echo "Generated configuration: $CONFIG_PATH"
}

can_access_x_display() {
    local candidate="$1"

    [[ -r "$candidate" ]] || return 1
    command -v xset >/dev/null 2>&1 || return 1
    runuser -u "$KIOSK_USER" -- env \
        DISPLAY="$X_DISPLAY" \
        XAUTHORITY="$candidate" \
        XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR_PATH" \
        xset q >/dev/null 2>&1
}

discover_xauthority() {
    local candidate kiosk_uid
    local -a candidates=()

    kiosk_uid=$(id -u "$KIOSK_USER")
    if [[ $XAUTHORITY_EXPLICIT -eq 1 ]]; then
        if ! can_access_x_display "$XAUTHORITY_PATH"; then
            echo "Warning: --xauthority could not access $X_DISPLAY: $XAUTHORITY_PATH" >&2
        fi
        return
    fi
    candidates+=("$KIOSK_HOME/.Xauthority")

    while IFS= read -r candidate; do
        [[ -n "$candidate" ]] && candidates+=("$candidate")
    done < <(
        ps -eo args= | sed -n 's/.*[[:space:]]-auth[[:space:]]\([^[:space:]]*\).*/\1/p'
    )

    while IFS= read -r -d '' candidate; do
        candidates+=("$candidate")
    done < <(
        find "$KIOSK_HOME" "/run/user/$kiosk_uid" -maxdepth 3 -type f \
            \( -name '.Xauthority' -o -name 'Xauthority' -o -name '.mutter-Xwaylandauth.*' \) \
            -print0 2>/dev/null
    )

    for candidate in "${candidates[@]}"; do
        if can_access_x_display "$candidate"; then
            XAUTHORITY_PATH="$candidate"
            return
        fi
    done

    XAUTHORITY_PATH="${XAUTHORITY_PATH:-$KIOSK_HOME/.Xauthority}"
    if pgrep -x Xorg >/dev/null 2>&1; then
        echo "Warning: could not verify X11 authorization for $X_DISPLAY." >&2
        echo "The service will retry discovery when it starts." >&2
    else
        echo "No active X11 session for $X_DISPLAY yet; authority discovery will run after graphical login."
    fi
}

prepare_directories() {
    install -d -o root -g root -m 755 "$INSTALL_DIR" "$CONFIG_DIR" "$STATE_DIR"
}

load_existing_config() {
    local conf_path="$CONFIG_PATH"
    local legacy_config="$KIOSK_HOME/local.conf"
    local requested_browser_url="$BROWSER_URL"
    local requested_schedule_url="$SCHEDULE_URL"
    local requested_restart_delay="$RESTART_DELAY_MINUTES"
    local config_stream_url config_browser_url config_schedule_url config_restart_delay
    local calendar_base

    if [[ ! -f "$conf_path" && -f "$legacy_config" ]]; then
        conf_path="$legacy_config"
        echo "Found legacy config at $legacy_config -- it will be migrated to $CONFIG_PATH."
    fi

    if [[ -f "$conf_path" ]]; then
        echo "Found existing config at $conf_path -- loading as defaults."
        BROWSER_URL=""
        SCHEDULE_URL=""
        RESTART_DELAY_MINUTES=""
        source "$conf_path"
        # Strip trailing \r in case the file has Windows line endings
        STREAM_URL="${STREAM_URL%$'\r'}"
        BROWSER_URL="${BROWSER_URL%$'\r'}"
        SCHEDULE_URL="${SCHEDULE_URL%$'\r'}"
        RESTART_DELAY_MINUTES="${RESTART_DELAY_MINUTES%$'\r'}"
        FAILOVER_BROWSER="${FAILOVER_BROWSER%$'\r'}"
        BROWSER_SCALE="${BROWSER_SCALE%$'\r'}"
        AUDIO_OUTPUT="${AUDIO_OUTPUT%$'\r'}"
        ALSA_AUDIO_DEVICE="${ALSA_AUDIO_DEVICE%$'\r'}"
        STANDBY_AFTER_MINUTES="${STANDBY_AFTER_MINUTES%$'\r'}"
        FIRETV_BLUETOOTH_ENABLED="${FIRETV_BLUETOOTH_ENABLED%$'\r'}"
        FIRETV_DISPLAY_OUTPUT="${FIRETV_DISPLAY_OUTPUT%$'\r'}"
        FIRETV_DISPLAY_MODE="${FIRETV_DISPLAY_MODE%$'\r'}"
        FIRETV_DISPLAY_RATE="${FIRETV_DISPLAY_RATE%$'\r'}"
        FIRETV_BLUETOOTH_TARGET="${FIRETV_BLUETOOTH_TARGET%$'\r'}"
        FIRETV_NETWORK_MAC="${FIRETV_NETWORK_MAC%$'\r'}"
        FIRETV_NETWORK_BROADCAST="${FIRETV_NETWORK_BROADCAST%$'\r'}"
        config_stream_url="${STREAM_URL:-}"
        config_browser_url="${BROWSER_URL:-}"
        config_schedule_url="${SCHEDULE_URL:-}"
        config_restart_delay="${RESTART_DELAY_MINUTES:-}"
        [[ -n "$config_stream_url" ]] && DEFAULT_URL="$config_stream_url"
        [[ -n "$config_browser_url" ]] && DEFAULT_BROWSER_URL="$config_browser_url"
        if [[ -n "$config_schedule_url" ]]; then
            DEFAULT_SCHEDULE_URL="$config_schedule_url"
        elif [[ -n "$config_browser_url" ]]; then
            calendar_base=$(printf '%s' "$config_browser_url" | sed 's/[?#].*$//')
            DEFAULT_SCHEDULE_URL="${calendar_base%/}/api/service-restart-schedule"
        fi
        if [[ "$config_restart_delay" =~ ^[0-9]+$ ]]; then
            DEFAULT_RESTART_DELAY_MINUTES="$config_restart_delay"
        fi
        BROWSER_URL="$requested_browser_url"
        SCHEDULE_URL="$requested_schedule_url"
        RESTART_DELAY_MINUTES="$requested_restart_delay"
    fi

    if [[ -n "$FIRETV_BLUETOOTH_OPTION" ]]; then
        FIRETV_BLUETOOTH_ENABLED="$FIRETV_BLUETOOTH_OPTION"
    fi
    [[ -n "$FIRETV_DISPLAY_OUTPUT_OPTION" ]] && FIRETV_DISPLAY_OUTPUT="$FIRETV_DISPLAY_OUTPUT_OPTION"
    [[ -n "$FIRETV_DISPLAY_MODE_OPTION" ]] && FIRETV_DISPLAY_MODE="$FIRETV_DISPLAY_MODE_OPTION"
    [[ -n "$FIRETV_DISPLAY_RATE_OPTION" ]] && FIRETV_DISPLAY_RATE="$FIRETV_DISPLAY_RATE_OPTION"
    [[ -n "$FIRETV_BLUETOOTH_TARGET_OPTION" ]] && FIRETV_BLUETOOTH_TARGET="$FIRETV_BLUETOOTH_TARGET_OPTION"
    [[ -n "$FIRETV_NETWORK_MAC_OPTION" ]] && FIRETV_NETWORK_MAC="$FIRETV_NETWORK_MAC_OPTION"
    [[ -n "$FIRETV_NETWORK_BROADCAST_OPTION" ]] && FIRETV_NETWORK_BROADCAST="$FIRETV_NETWORK_BROADCAST_OPTION"
    case "$FIRETV_BLUETOOTH_ENABLED" in
        true|false) ;;
        *)
            echo "Invalid FIRETV_BLUETOOTH_ENABLED '$FIRETV_BLUETOOTH_ENABLED'; use true or false." >&2
            exit 1
            ;;
    esac
    if [[ "$FIRETV_BLUETOOTH_ENABLED" == "true" ]]; then
        if [[ ! "$FIRETV_DISPLAY_OUTPUT" =~ ^[A-Za-z0-9._-]+$ || ! "$FIRETV_DISPLAY_MODE" =~ ^[0-9]+x[0-9]+([A-Za-z0-9._-]+)?$ || ! "$FIRETV_DISPLAY_RATE" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
            echo "Fire TV Bluetooth control requires valid display output, mode, and rate options." >&2
            exit 1
        fi
        if [[ ! "$FIRETV_BLUETOOTH_TARGET" =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ || ! "$FIRETV_NETWORK_MAC" =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ || ! "$FIRETV_NETWORK_BROADCAST" =~ ^([0-9]{1,3}[.]){3}[0-9]{1,3}$ ]]; then
            echo "Fire TV Bluetooth control requires valid Bluetooth, network MAC, and broadcast addresses." >&2
            exit 1
        fi
        FIRETV_BLUETOOTH_TARGET="${FIRETV_BLUETOOTH_TARGET^^}"
        FIRETV_NETWORK_MAC="${FIRETV_NETWORK_MAC^^}"
    fi
}

require_root() {
    if [[ $EUID -ne 0 ]]; then
        echo "This installer must be run as root (use sudo)." >&2
        exit 1
    fi
}

write_version_manifest() {
    local manifest="$CONFIG_DIR/installed-version.json"
    local release_file="$SOURCE_ROOT/RELEASE.json"
    local version tag commit installed_at

    version=$(tr -d '\r\n' < "$SOURCE_ROOT/VERSION" 2>/dev/null || echo "unknown")
    tag="v$version"
    commit=$(git -C "$SOURCE_ROOT" rev-parse HEAD 2>/dev/null || echo "unknown")
    if [[ -r "$release_file" ]]; then
        version=$(jq -r '.version // empty' "$release_file" 2>/dev/null || echo "$version")
        tag=$(jq -r '.tag // empty' "$release_file" 2>/dev/null || echo "$tag")
        commit=$(jq -r '.commit // empty' "$release_file" 2>/dev/null || echo "$commit")
    fi
    [[ -n "$version" ]] || version="unknown"
    [[ -n "$tag" ]] || tag="v$version"
    [[ -n "$commit" ]] || commit="unknown"
    installed_at=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

    jq -n \
        --arg version "$version" \
        --arg tag "$tag" \
        --arg commit "$commit" \
        --arg installed_at "$installed_at" \
        '{version: $version, tag: $tag, commit: $commit, installed_at: $installed_at}' \
        > "${manifest}.tmp"
    mv "${manifest}.tmp" "$manifest"
    chown root:root "$manifest"
    chmod 644 "$manifest"
    echo "Installed version: $tag ($commit)"
}

is_ubuntu() {
    [[ -r "$OS_RELEASE_FILE" ]] || return 1
    # shellcheck disable=SC1091
    source "$OS_RELEASE_FILE"
    [[ "${ID:-}" == "ubuntu" ]]
}

is_raspberry_pi_os() {
    local os_name pretty_name id_like

    [[ -r "$OS_RELEASE_FILE" ]] || return 1
    # shellcheck disable=SC1091
    source "$OS_RELEASE_FILE"

    [[ "${ID:-}" == "raspbian" ]] && return 0

    id_like="${ID_LIKE:-}"
    [[ "$id_like" == *raspbian* ]] && return 0

    os_name="${NAME:-}"
    pretty_name="${PRETTY_NAME:-}"
    [[ "$os_name" == *"Raspberry Pi OS"* || "$pretty_name" == *"Raspberry Pi OS"* ]]
}

resolve_failover_browser() {
    if [[ -n "$FAILOVER_BROWSER" ]]; then
        case "$FAILOVER_BROWSER" in
            midori|falkon) return ;;
            *)
                echo "FAILOVER_BROWSER must be 'midori' or 'falkon'." >&2
                exit 1
                ;;
        esac
    fi

    if is_raspberry_pi_os; then
        FAILOVER_BROWSER="midori"
    else
        FAILOVER_BROWSER="falkon"
    fi
}

resolve_browser_scale() {
    if [[ -n "$BROWSER_SCALE_OPTION" ]]; then
        BROWSER_SCALE="$BROWSER_SCALE_OPTION"
    fi
    BROWSER_SCALE="${BROWSER_SCALE:-1}"

    case "$BROWSER_SCALE" in
        1|1.25|1.5|1.75|2|2.5|3|4) ;;
        *)
            echo "BROWSER_SCALE must be 1, 1.25, 1.5, 1.75, 2, 2.5, 3, or 4." >&2
            exit 1
            ;;
    esac

    if [[ "$FAILOVER_BROWSER" == "midori" && "$BROWSER_SCALE" != "1" ]]; then
        echo "BROWSER_SCALE is supported only by the Falkon failover browser." >&2
        exit 1
    fi
}

show_alsa_device_hint() {
    local hdmi_devices

    echo "To list available ALSA devices later, run: aplay -L"
    if ! command -v aplay >/dev/null 2>&1; then
        echo "Install alsa-utils to list device identifiers on this host."
        return
    fi

    hdmi_devices=$(aplay -L 2>/dev/null | sed -n '/^hdmi:/p')
    if [[ -n "$hdmi_devices" ]]; then
        echo "Available HDMI ALSA devices:"
        while IFS= read -r device; do
            echo "  $device"
        done <<< "$hdmi_devices"
    else
        echo "No HDMI ALSA devices were reported by aplay -L."
    fi
}

resolve_audio_output() {
    if [[ -n "$AUDIO_OUTPUT_OPTION" ]]; then
        AUDIO_OUTPUT="$AUDIO_OUTPUT_OPTION"
    fi
    if [[ -n "$ALSA_AUDIO_DEVICE_OPTION" ]]; then
        ALSA_AUDIO_DEVICE="$ALSA_AUDIO_DEVICE_OPTION"
    fi
    AUDIO_OUTPUT="${AUDIO_OUTPUT:-auto}"

    case "$AUDIO_OUTPUT" in
        auto) ;;
        alsa)
            if [[ -z "$ALSA_AUDIO_DEVICE" ]]; then
                if [[ $NON_INTERACTIVE -eq 1 ]]; then
                    echo "--non-interactive --audio-output alsa requires --alsa-audio-device." >&2
                    exit 1
                fi
                show_alsa_device_hint
                read -r -p "ALSA audio device [default: hdmi:CARD=PCH,DEV=0]: " ALSA_AUDIO_DEVICE
                ALSA_AUDIO_DEVICE="${ALSA_AUDIO_DEVICE:-hdmi:CARD=PCH,DEV=0}"
            fi
            ;;
        *)
            echo "AUDIO_OUTPUT must be 'auto' or 'alsa'." >&2
            exit 1
            ;;
    esac
}

is_apparmor_safe_path() {
    [[ "$1" =~ ^/[A-Za-z0-9._/-]+$ ]]
}

configure_apparmor() {
    local path

    if ! is_ubuntu; then
        return
    fi

    for path in "$INSTALL_DIR" "$CONFIG_DIR" "$STATE_DIR" "$KIOSK_HOME" "$HOOK_DIR"; do
        if ! is_apparmor_safe_path "$path"; then
            echo "Warning: skipping AppArmor for unsupported path: $path" >&2
            return
        fi
    done

    echo "Configuring Ubuntu AppArmor profile..."
    apt install -y apparmor apparmor-utils
    systemctl enable --now apparmor.service >/dev/null 2>&1 || true
    if ! aa-status --enabled >/dev/null 2>&1; then
        echo "Warning: AppArmor is not enabled; videokiosk2 will run without a profile." >&2
        return
    fi

    cat > "/etc/apparmor.d/$APPARMOR_PROFILE_NAME" <<EOF
# Generated by videokiosk2-installer.sh. Start in complain mode so an
# installation never fails because a host-specific X11, VLC, or browser
# dependency was omitted. Review logs before changing to enforce.
#include <tunables/global>

profile $APPARMOR_PROFILE_NAME flags=(complain) {
  #include <abstractions/base>
  #include <abstractions/nameservice>
  #include <abstractions/X>
  #include <abstractions/audio>

  /bin/** rix,
  /usr/bin/** rix,
  /usr/sbin/** rix,
    /usr/lib/cargo/bin/coreutils/** rix,
    /usr/bin/falkon ux,
  /snap/bin/** rix,
  /lib/** mr,
  /usr/lib/** mr,
  /etc/** r,
  /dev/** rw,
  /proc/** r,
  /run/** rw,
  /tmp/** rw,
  /var/tmp/** rw,
  $INSTALL_DIR/ r,
  $INSTALL_DIR/** rix,
  $CONFIG_DIR/ r,
  $CONFIG_DIR/** r,
  $STATE_DIR/ rw,
  $STATE_DIR/** rwk,
  $KIOSK_HOME/ r,
  $KIOSK_HOME/** r,
  $HOOK_DIR/ r,
  $HOOK_DIR/** rix,
  network,
}
EOF
    apparmor_parser -r "/etc/apparmor.d/$APPARMOR_PROFILE_NAME"
    APPARMOR_SERVICE_DIRECTIVE="AppArmorProfile=$APPARMOR_PROFILE_NAME"
}

repair_apparmor() {
    local load_state wrapper_config drop_in_dir service

    load_state=$(systemctl show "$SERVICE_NAME" -p LoadState --value 2>/dev/null || true)
    if [[ "$load_state" == "not-found" ]]; then
        echo "Skipping AppArmor: $SERVICE_NAME is not installed."
        return
    fi

    KIOSK_USER=$(systemctl show "$SERVICE_NAME" -p User --value 2>/dev/null || true)
    [[ -n "$KIOSK_USER" ]] || {
        echo "Skipping AppArmor: cannot determine kiosk service user." >&2
        return
    }
    KIOSK_HOME=$(getent passwd "$KIOSK_USER" | cut -d: -f6)
    [[ -n "$KIOSK_HOME" ]] || {
        echo "Skipping AppArmor: cannot determine kiosk home directory." >&2
        return
    }

    WRAPPER_PATH=$(systemctl show "$SERVICE_NAME" -p ExecStart --value 2>/dev/null | \
        sed -n 's/.*path=\([^ ;]*vlc-wrapper\.sh\).*/\1/p' | head -1)
    [[ -n "$WRAPPER_PATH" ]] || WRAPPER_PATH="$INSTALL_DIR/vlc-wrapper.sh"
    INSTALL_DIR=$(dirname "$WRAPPER_PATH")
    wrapper_config=$(sed -n 's/^CONFIG_PATH="\(.*\)"$/\1/p' "$WRAPPER_PATH" 2>/dev/null | head -1)
    [[ -n "$wrapper_config" ]] && CONFIG_DIR=$(dirname "$wrapper_config")
    CONFIG_PATH="$CONFIG_DIR/local.conf"
    HOOK_DIR="$KIOSK_HOME"

    configure_apparmor
    [[ -n "$APPARMOR_SERVICE_DIRECTIVE" ]] || return

    for service in "$SERVICE_NAME" "$SCHEDULER_SERVICE_NAME" "$GPIO_SERVICE_NAME"; do
        [[ "$(systemctl show "$service" -p LoadState --value 2>/dev/null || true)" == "not-found" ]] && continue
        drop_in_dir="/etc/systemd/system/${service}.d"
        install -d -m 755 "$drop_in_dir"
        cat > "$drop_in_dir/apparmor.conf" <<EOF
[Service]
$APPARMOR_SERVICE_DIRECTIVE
EOF
    done
    systemctl daemon-reload
    for service in "$SERVICE_NAME" "$SCHEDULER_SERVICE_NAME" "$GPIO_SERVICE_NAME"; do
        systemctl try-restart "$service" 2>/dev/null || true
    done
    echo "Repaired AppArmor for videokiosk2 services."
}

command_for_prerequisite() {
    local prerequisite="$1"

    case "$prerequisite" in
        midori)
            if command -v midori >/dev/null 2>&1; then
                command -v midori
            elif [[ -x /snap/bin/midori ]]; then
                printf '%s\n' /snap/bin/midori
            else
                return 1
            fi
            ;;
        falkon) command -v falkon ;;
        x11-apps) command -v xwd ;;
        x11-xserver-utils) command -v xset ;;
        x11-utils) command -v xprop ;;
        xdotool) command -v xdotool ;;
        cec-utils) command -v cec-client ;;
        gpiod) command -v gpiomon ;;
        bluez)
            command -v bluetoothctl >/dev/null 2>&1 && command -v btmgmt
            ;;
        python3-dbus)
            python3 -c 'import dbus' >/dev/null 2>&1 && printf '%s\n' python3-dbus
            ;;
        python3-gi)
            python3 -c 'from gi.repository import GLib' >/dev/null 2>&1 && printf '%s\n' python3-gi
            ;;
        *) command -v "$prerequisite" ;;
    esac
}

report_unavailable_prerequisites() {
    local -a unavailable=("$@")
    local prerequisite

    echo
    echo "The following prerequisites are still unavailable:"
    for prerequisite in "${unavailable[@]}"; do
        case "$prerequisite" in
            midori)
                echo "  - Midori browser (normally provided by midori)"
                ;;
            falkon)
                echo "  - Falkon browser (normally provided by falkon)"
                ;;
            x11-apps)
                echo "  - xwd screen capture command (normally provided by x11-apps)"
                ;;
            x11-xserver-utils)
                echo "  - xset X11 utility (normally provided by x11-xserver-utils)"
                ;;
            x11-utils)
                echo "  - xprop X11 utility (normally provided by x11-utils)"
                ;;
            xdotool)
                echo "  - xdotool X11 automation utility (normally provided by xdotool)"
                ;;
            cec-utils)
                echo "  - cec-client command (normally provided by cec-utils)"
                ;;
            gpiod)
                echo "  - gpiomon command (normally provided by gpiod)"
                ;;
            bluez)
                echo "  - BlueZ bluetoothctl and btmgmt commands (normally provided by bluez)"
                ;;
            python3-dbus|python3-gi)
                echo "  - $prerequisite Python integration"
                ;;
            *)
                echo "  - $prerequisite command"
                ;;
        esac
    done
    echo "Install the missing prerequisite manually, then run this installer again."
}

install_packages() {
    local required=(vlc "$FAILOVER_BROWSER" x11-apps x11-xserver-utils curl jq python3 cec-utils)
    if [[ "$FAILOVER_BROWSER" == "falkon" ]]; then
        required+=(x11-utils xdotool)
    fi
    if (( INSTALL_GPIO == 1 )); then
        required+=(gpiod)
    fi
    if [[ "$FIRETV_BLUETOOTH_ENABLED" == "true" ]]; then
        required+=(bluez python3-dbus python3-gi)
    fi
    local missing=()
    local unavailable=()
    local pkg command_path

    for pkg in "${required[@]}"; do
        if command_path=$(command_for_prerequisite "$pkg" 2>/dev/null); then
            echo "Found $pkg prerequisite: $command_path"
        else
            missing+=("$pkg")
        fi
    done

    if [[ ${#missing[@]} -eq 0 ]]; then
        echo "All prerequisites already installed; skipping apt update/install."
        return
    fi

    echo "Missing prerequisites detected: ${missing[*]}"
    echo "Updating package lists before checking available APT packages..."
    if ! apt update -y; then
        echo "WARNING: apt update failed; attempting installation with the existing package cache." >&2
    fi

    for pkg in "${missing[@]}"; do
        if ! apt-cache show "$pkg" >/dev/null 2>&1; then
            echo "APT does not provide package '$pkg' on this host."
            unavailable+=("$pkg")
            continue
        fi

        echo "Installing APT package: $pkg"
        if ! apt install -y "$pkg"; then
            echo "APT could not install package '$pkg'." >&2
            unavailable+=("$pkg")
        fi
    done

    for pkg in "${required[@]}"; do
        if ! command_for_prerequisite "$pkg" >/dev/null 2>&1; then
            unavailable+=("$pkg")
        fi
    done

    if [[ ${#unavailable[@]} -gt 0 ]]; then
        mapfile -t unavailable < <(printf '%s\n' "${unavailable[@]}" | sort -u)
        report_unavailable_prerequisites "${unavailable[@]}"
        return 1
    fi

    echo "All prerequisites are available."
}

prompt_url() {
    if [[ -z "$FEED_URL" ]]; then
        [[ $NON_INTERACTIVE -eq 0 ]] || { echo "--non-interactive requires --feed-url." >&2; exit 1; }
        echo
        read -r -p "Enter the video feed URL [default: $DEFAULT_URL]: " FEED_URL
        FEED_URL="${FEED_URL:-$DEFAULT_URL}"
    fi

    if [[ ! "$FEED_URL" =~ ^https?://[^[:space:]]+$ ]]; then
        echo "Invalid URL format: $FEED_URL" >&2
        exit 1
    fi

    echo "Using video feed URL: $FEED_URL"
}

prompt_schedule_url() {
    if [[ -z "$SCHEDULE_URL" ]]; then
        [[ $NON_INTERACTIVE -eq 0 ]] || { echo "--non-interactive requires --schedule-url." >&2; exit 1; }
        echo
        read -r -p "Enter restart schedule API URL [default: $DEFAULT_SCHEDULE_URL]: " SCHEDULE_URL
        SCHEDULE_URL="${SCHEDULE_URL:-$DEFAULT_SCHEDULE_URL}"
    fi

    if [[ ! "$SCHEDULE_URL" =~ ^https?://[^[:space:]]+$ ]]; then
        echo "Invalid URL format: $SCHEDULE_URL" >&2
        exit 1
    fi

    echo "Using restart schedule API URL: $SCHEDULE_URL"
}

prompt_browser_url() {
    if [[ -z "$BROWSER_URL" ]]; then
        [[ $NON_INTERACTIVE -eq 0 ]] || { echo "--non-interactive requires --browser-url." >&2; exit 1; }
        echo
        read -r -p "Enter failover browser URL [default: $DEFAULT_BROWSER_URL]: " BROWSER_URL
        BROWSER_URL="${BROWSER_URL:-$DEFAULT_BROWSER_URL}"
    fi

    if [[ ! "$BROWSER_URL" =~ ^https?://[^[:space:]]+$ ]]; then
        echo "Invalid URL format: $BROWSER_URL" >&2
        exit 1
    fi

    echo "Using failover browser URL: $BROWSER_URL"
}

prompt_gpio_button() {
    local gpio_ans gpio_pin_input

    if [[ $GPIO_SELECTION_EXPLICIT -eq 0 ]]; then
        [[ $NON_INTERACTIVE -eq 0 ]] || { echo "--non-interactive requires a GPIO selection." >&2; exit 1; }
        echo
        read -r -p "Install GPIO button restart monitor? (y/N): " gpio_ans
        if [[ "$gpio_ans" == "y" || "$gpio_ans" == "Y" ]]; then
            INSTALL_GPIO=1
        else
            INSTALL_GPIO=0
        fi
    fi

    if (( INSTALL_GPIO == 1 )); then
        if [[ $GPIO_SELECTION_EXPLICIT -eq 0 ]]; then
            read -r -p "GPIO pin number [default: $DEFAULT_GPIO_PIN]: " gpio_pin_input
            GPIO_PIN="${gpio_pin_input:-$DEFAULT_GPIO_PIN}"
        fi
        if [[ ! "$GPIO_PIN" =~ ^[0-9]+$ ]] || (( GPIO_PIN < 2 || GPIO_PIN > 27 )); then
            echo "Invalid GPIO pin: $GPIO_PIN (must be 2-27)" >&2
            exit 1
        fi
        echo "GPIO restart button will use pin $GPIO_PIN"
        return
    fi

    echo "Skipping GPIO button monitor."
}

prompt_restart_delay_minutes() {
    if [[ -z "$RESTART_DELAY_MINUTES" ]]; then
        [[ $NON_INTERACTIVE -eq 0 ]] || { echo "--non-interactive requires --restart-delay-minutes." >&2; exit 1; }
        echo
        read -r -p "Enter stream retry interval in minutes [default: ${DEFAULT_RESTART_DELAY_MINUTES}] (0 disables retry): " RESTART_DELAY_MINUTES
        RESTART_DELAY_MINUTES="${RESTART_DELAY_MINUTES:-$DEFAULT_RESTART_DELAY_MINUTES}"
    fi

    if [[ ! "$RESTART_DELAY_MINUTES" =~ ^[0-9]+$ ]]; then
        echo "Stream retry interval must be a non-negative whole number of minutes." >&2
        exit 1
    fi

    if (( RESTART_DELAY_MINUTES == 0 )); then
        echo "Scheduled playback starts immediately; delayed retry disabled."
    else
        echo "Scheduled playback starts immediately; retrying after ${RESTART_DELAY_MINUTES} minute(s) if VLC is absent."
    fi
}

replace_template_token() {
    local path="$1"
    local token="$2"
    local value="$3"

    TEMPLATE_PATH="$path" TEMPLATE_TOKEN="$token" TEMPLATE_VALUE="$value" python3 - <<'PY'
import os
from pathlib import Path

path = Path(os.environ["TEMPLATE_PATH"])
token = os.environ["TEMPLATE_TOKEN"]
value = os.environ["TEMPLATE_VALUE"]
content = path.read_text()
if token not in content:
    raise SystemExit(f"template token not found: {token}")
path.write_text(content.replace(token, value))
PY
}

stop_service_if_running() {
    if systemctl is-active --quiet "$SERVICE_NAME"; then
        echo "Stopping existing $SERVICE_NAME..."
        systemctl stop "$SERVICE_NAME"
    fi

    if systemctl is-active --quiet "$SCHEDULER_SERVICE_NAME"; then
        echo "Stopping existing $SCHEDULER_SERVICE_NAME..."
        systemctl stop "$SCHEDULER_SERVICE_NAME"
    fi

    if systemctl is-active --quiet "$GPIO_SERVICE_NAME"; then
        echo "Stopping existing $GPIO_SERVICE_NAME..."
        systemctl stop "$GPIO_SERVICE_NAME"
    fi

    if systemctl is-active --quiet "$FIRETV_HID_SERVICE_NAME"; then
        echo "Stopping existing $FIRETV_HID_SERVICE_NAME..."
        systemctl stop "$FIRETV_HID_SERVICE_NAME"
    fi
}

confirm_overwrite() {
    local path="$1"
    local answer

    [[ $ASSUME_YES -eq 1 ]] && return 0
    if [[ $NON_INTERACTIVE -eq 1 ]]; then
        echo "Refusing to overwrite $path without --yes." >&2
        return 1
    fi
    read -r -p "Overwrite $path? (y/N): " answer
    [[ "$answer" == "y" || "$answer" == "Y" ]]
}

write_ntfy_notify() {
    local dest="$INSTALL_DIR/ntfy-notify.sh"
    if [[ ! -f "$SOURCE_ROOT/ntfy-notify.sh" ]]; then
        echo "WARN: $SOURCE_ROOT/ntfy-notify.sh not found; skipping ntfy helper install" >&2
        return
    fi
    cp "$SOURCE_ROOT/ntfy-notify.sh" "$dest"
    chown root:root "$dest"
    chmod 755 "$dest"
    echo "Installed ntfy helper at $dest"
    echo "  (set the alert topic with: echo YOUR_TOPIC | sudo tee $CONFIG_DIR/ntfy-topic)"
}

write_ntfy_failure_unit() {
    local path="/etc/systemd/system/videokiosk2-ntfy-failure@.service"
    local tmpfile
    tmpfile=$(mktemp)

    cat > "$tmpfile" <<EOF
[Unit]
Description=Send an ntfy alert that %i failed

[Service]
Type=oneshot
ExecStart=$INSTALL_DIR/ntfy-notify.sh -t "videokiosk2 (%H)" -p high -k "unit-failed:%i" "Service %i failed"
EOF

    if [[ -f "$path" ]] && diff -u "$path" "$tmpfile" >/dev/null 2>&1; then
        echo "$path is already up to date."
        rm -f "$tmpfile"
        return
    fi
    mv "$tmpfile" "$path"
    chmod 644 "$path"
    echo "Installed ntfy failure-alert unit at $path"
    systemctl daemon-reload
}

write_wrapper() {
    local tmpfile
    tmpfile=$(mktemp)

    cat > "$tmpfile" <<'EOF'
#!/bin/bash

STREAM_URL="http://your-stream-server:8086/2.ts"
BROWSER_URL="http://your-calendar-server:8000"
FAILOVER_BROWSER="__FAILOVER_BROWSER__"
BROWSER_SCALE="__BROWSER_SCALE__"
AUDIO_OUTPUT="__AUDIO_OUTPUT__"
ALSA_AUDIO_DEVICE="__ALSA_AUDIO_DEVICE__"

# Source local overrides if present (created by installer or manually)
CONFIG_PATH="__CONFIG_PATH__"
if [[ -f "$CONFIG_PATH" ]]; then
    # shellcheck source=/etc/videokiosk2/local.conf
    source "$CONFIG_PATH"
fi

STANDBY_AFTER_MINUTES="${STANDBY_AFTER_MINUTES:-60}"
# State written for Church Monitoring; the *_SECONDS values exist so tests can run fast.
STANDBY_STATE_DIR="${STANDBY_STATE_DIR:-/run/videokiosk2}"
STANDBY_TICK_SECONDS="${STANDBY_TICK_SECONDS:-10}"
STANDBY_UNIT_SECONDS="${STANDBY_UNIT_SECONDS:-60}"
STANDBY_MAX_ADJUST_MINUTES=720

THRESHOLD=5
STARTUP_GRACE=20
CHECK_INTERVAL=5
PROCESS_STOP_TIMEOUT=5
VLC_LOG="/tmp/videokiosk2-vlc.log"
FAILOVER_LOG="/tmp/videokiosk2-failover.log"

CPU_IDLE_THRESHOLD=2
PREV_CPU=20
STREAM_PROBE_INTERVAL=30
STREAM_PROBE_FAILURE_THRESHOLD=2

FREEZE_COUNT=0
CPU_LOW_COUNT=0
CPU_ZERO_COUNT=0
STREAM_PROBE_FAILURE_COUNT=0

LAST_FRAME_HASH=""
LAST_STREAM_PROBE=0
STANDBY_TIMER_PID=""

NTFY_BIN="__NTFY_BIN__"

log() {
    local level="$1"
    shift
    local msg="$*"
    local ts
    ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
    local line="$ts videokiosk2.vlc-wrapper $level $msg"
    echo "$line"
    logger -t vlc-wrapper "$line"
    if [[ "$level" == "ERROR" && -x "$NTFY_BIN" ]]; then
        "$NTFY_BIN" -t "videokiosk2 ($(hostname))" -p high -k "vlc-wrapper:$msg" "$msg" &
    fi
}

resolve_x11_session() {
    local candidate runtime_dir
    local -a candidates=()

    runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export XDG_RUNTIME_DIR="$runtime_dir"
    if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S "$runtime_dir/bus" ]]; then
        export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus"
    fi
    [[ -n "${XAUTHORITY:-}" ]] && candidates+=("$XAUTHORITY")
    candidates+=("$HOME/.Xauthority")

    while IFS= read -r -d '' candidate; do
        candidates+=("$candidate")
    done < <(
        find "$runtime_dir" "$HOME" -maxdepth 3 -type f \
            \( -name '.Xauthority' -o -name 'Xauthority' -o -name '.mutter-Xwaylandauth.*' \) \
            -print0 2>/dev/null
    )

    for candidate in "${candidates[@]}"; do
        if [[ -r "$candidate" ]] && DISPLAY="$DISPLAY" XAUTHORITY="$candidate" xset q >/dev/null 2>&1; then
            export XAUTHORITY="$candidate"
            log "INFO" "Using Xauthority file: $XAUTHORITY"
            return
        fi
    done

    log "ERROR" "Cannot authorize X11 display $DISPLAY; no usable Xauthority file was found"
    return 1
}

disable_screen_blanking() {
    xset s off || log "WARN" "Unable to disable the X11 screen saver"
    xset -dpms || log "WARN" "Unable to disable DPMS"
    xset s noblank || log "WARN" "Unable to disable X11 screen blanking"
}

detect_failover_browser() {
    local os_name pretty_name id_like

    if [[ -n "${FAILOVER_BROWSER:-}" ]]; then
        case "$FAILOVER_BROWSER" in
            midori|falkon) return ;;
            *)
                log "WARN" "Unknown FAILOVER_BROWSER '$FAILOVER_BROWSER'; falling back to OS detection"
                FAILOVER_BROWSER=""
                ;;
        esac
    fi

    if [[ -r /etc/os-release ]]; then
        # shellcheck disable=SC1091
        source /etc/os-release
        [[ "${ID:-}" == "raspbian" ]] && FAILOVER_BROWSER="midori"
        id_like="${ID_LIKE:-}"
        os_name="${NAME:-}"
        pretty_name="${PRETTY_NAME:-}"
        if [[ -z "${FAILOVER_BROWSER:-}" ]] && [[ "$id_like" == *raspbian* || "$os_name" == *"Raspberry Pi OS"* || "$pretty_name" == *"Raspberry Pi OS"* ]]; then
            FAILOVER_BROWSER="midori"
        fi
    fi

    FAILOVER_BROWSER="${FAILOVER_BROWSER:-falkon}"
    BROWSER_SCALE="${BROWSER_SCALE:-1}"
}

midori_command() {
    if command -v midori >/dev/null 2>&1; then
        command -v midori
    elif [[ -x /snap/bin/midori ]]; then
        printf '%s\n' /snap/bin/midori
    else
        return 1
    fi
}

falkon_command() {
    command -v falkon
}

validate_falkon_scale() {
    case "$BROWSER_SCALE" in
        1|1.25|1.5|1.75|2|2.5|3|4) ;;
        *)
            log "WARN" "Invalid BROWSER_SCALE '$BROWSER_SCALE'; using 1"
            BROWSER_SCALE=1
            ;;
    esac
}

ensure_falkon_fullscreen() {
    local attempt window_id window_state

    if ! command -v xprop >/dev/null 2>&1; then
        log "WARN" "Cannot verify Falkon fullscreen because xprop is unavailable"
        return
    fi

    for attempt in {1..10}; do
        window_id=$(xdotool search --onlyvisible --class falkon 2>/dev/null | tail -n 1)
        if [[ -n "$window_id" ]]; then
            xdotool windowactivate "$window_id" 2>/dev/null || xdotool windowraise "$window_id" 2>/dev/null || true
            window_state=$(xprop -id "$window_id" _NET_WM_STATE 2>/dev/null || true)
            if [[ "$window_state" != *"_NET_WM_STATE_FULLSCREEN"* ]]; then
                xdotool key --window "$window_id" F11
            fi
            xdotool windowraise "$window_id" 2>/dev/null || true
            return
        fi
        sleep 1
    done

    log "WARN" "Could not find a Falkon window to enter fullscreen"
}

configure_falkon_kiosk() {
    local settings_file settings_dir temporary_file

    settings_dir="${XDG_CONFIG_HOME:-$HOME/.config}/falkon/profiles/default"
    settings_file="$settings_dir/settings.ini"
    install -d -m 700 "$settings_dir"
    [[ -f "$settings_file" ]] || : >"$settings_file"
    temporary_file=$(mktemp "$settings_dir/settings.ini.XXXXXX")

    awk '
        BEGIN { in_section = 0; section_found = 0; setting_written = 0 }
        /^\[Browser-View-Settings\]$/ {
            in_section = 1
            section_found = 1
            print
            next
        }
        /^\[/ {
            if (in_section && !setting_written) {
                print "showNavigationToolbar=false"
                setting_written = 1
            }
            in_section = 0
        }
        in_section && /^showNavigationToolbar=/ { next }
        { print }
        END {
            if (in_section && !setting_written) {
                print "showNavigationToolbar=false"
            } else if (!section_found) {
                print "[Browser-View-Settings]"
                print "showNavigationToolbar=false"
            }
        }
    ' "$settings_file" 2>/dev/null >"$temporary_file"
    mv "$temporary_file" "$settings_file"
}

stop_process() {
    local pid="$1"
    local name="$2"
    local deadline state

    [[ -n "$pid" ]] || return
    if ! kill -0 "$pid" 2>/dev/null; then
        wait "$pid" 2>/dev/null || true
        return
    fi

    log "INFO" "Stopping $name"
    kill -TERM "$pid" 2>/dev/null || true
    deadline=$((SECONDS + PROCESS_STOP_TIMEOUT))
    while kill -0 "$pid" 2>/dev/null; do
        state=$(ps -o stat= -p "$pid" 2>/dev/null)
        [[ "$state" == Z* ]] && break
        if (( SECONDS >= deadline )); then
            log "WARN" "$name did not exit within ${PROCESS_STOP_TIMEOUT}s; sending SIGKILL"
            kill -KILL "$pid" 2>/dev/null || true
            break
        fi
        sleep 0.2
    done
    wait "$pid" 2>/dev/null || true
}

falkon_profile_ready() {
    local profile_database="$1"

    [[ -s "$profile_database" ]] || return 1
    PROFILE_DATABASE="$profile_database" python3 - <<'PY'
import os
import sqlite3

required_tables = {
    "autofill",
    "autofill_encrypted",
    "autofill_exceptions",
    "history",
    "icons",
    "search_engines",
    "site_settings",
}

try:
    connection = sqlite3.connect(os.environ["PROFILE_DATABASE"], timeout=1)
    tables = {
        row[0]
        for row in connection.execute(
            "SELECT name FROM sqlite_master WHERE type = ?", ("table",)
        )
    }
    integrity = connection.execute("PRAGMA integrity_check").fetchone()
except sqlite3.Error:
    raise SystemExit(1)
finally:
    if "connection" in locals():
        connection.close()

if not required_tables.issubset(tables) or integrity != ("ok",):
    raise SystemExit(1)
PY
}

preserve_incomplete_falkon_database() {
    local profile_database="$1"
    local timestamp suffix path

    timestamp=$(date -u +%Y%m%dT%H%M%SZ)
    for suffix in "" "-journal" "-wal" "-shm"; do
        path="${profile_database}${suffix}"
        [[ -e "$path" ]] || continue
        mv "$path" "${profile_database}.incomplete-${timestamp}${suffix}"
    done
    log "WARN" "Preserved incomplete Falkon profile database with timestamp $timestamp"
}

initialize_falkon_profile() {
    local falkon_path="$1"
    local profile_database profile_dir bootstrap_pid attempt stable_checks

    profile_dir="${XDG_CONFIG_HOME:-$HOME/.config}/falkon/profiles/default"
    profile_database="$profile_dir/browsedata.db"
    falkon_profile_ready "$profile_database" && return

    if [[ -e "$profile_database" || -e "${profile_database}-journal" || -e "${profile_database}-wal" || -e "${profile_database}-shm" ]]; then
        preserve_incomplete_falkon_database "$profile_database"
    fi

    log "INFO" "Initializing Falkon profile database"
    env -u WAYLAND_DISPLAY QT_QPA_PLATFORM=offscreen "$falkon_path" \
        --no-extensions \
        about:blank >>"$FAILOVER_LOG" 2>&1 &
    bootstrap_pid=$!
    stable_checks=0

    for attempt in {1..40}; do
        if falkon_profile_ready "$profile_database"; then
            stable_checks=$((stable_checks + 1))
            (( stable_checks >= 2 )) && break
        else
            stable_checks=0
        fi
        kill -0 "$bootstrap_pid" 2>/dev/null || break
        sleep 0.25
    done

    stop_process "$bootstrap_pid" "Falkon profile bootstrap"
    if ! falkon_profile_ready "$profile_database"; then
        log "ERROR" "Falkon profile database did not initialize cleanly; see $FAILOVER_LOG"
        return 1
    fi
    log "INFO" "Falkon profile database initialized"
}

launch_midori() {
    local midori_path midori_status
    if ! pgrep -x midori >/dev/null; then
        if ! midori_path=$(midori_command); then
            log "ERROR" "Failover browser is unavailable: install midori and restart videokiosk2"
            return 1
        fi
        log "INFO" "Launching Midori failover browser with X11 backend"
        : >"$FAILOVER_LOG"
        env -u WAYLAND_DISPLAY GDK_BACKEND=x11 "$midori_path" \
            -e SingleWindow -e Fullscreen "$BROWSER_URL" >>"$FAILOVER_LOG" 2>&1
        midori_status=$?
        if (( midori_status != 0 )); then
            if [[ "$midori_path" == /snap/bin/* ]] && command -v snap >/dev/null 2>&1; then
                snap logs midori -n=50 >>"$FAILOVER_LOG" 2>&1 || true
            fi
            log "ERROR" "Midori exited with status $midori_status; see $FAILOVER_LOG"
            return 1
        fi
    else
        log "INFO" "Midori already running"
    fi
}

launch_failover_browser() {
    detect_failover_browser

    if [[ "$FAILOVER_BROWSER" == "midori" ]]; then
        schedule_standby_actions
        launch_midori
        cancel_standby_actions
        return
    fi

    local falkon_path falkon_pid falkon_status
    if ! pgrep -x falkon >/dev/null; then
        if ! falkon_path=$(falkon_command); then
            log "ERROR" "Failover browser is unavailable: install falkon and restart videokiosk2"
            return 1
        fi
        validate_falkon_scale
        : >"$FAILOVER_LOG"
        initialize_falkon_profile "$falkon_path" || return 1
        configure_falkon_kiosk
        log "INFO" "Launching Falkon failover browser with X11 backend at scale $BROWSER_SCALE"
        schedule_standby_actions
        env -u WAYLAND_DISPLAY QT_QPA_PLATFORM=xcb QT_SCALE_FACTOR="$BROWSER_SCALE" "$falkon_path" \
            --private-browsing \
            --no-extensions \
            --fullscreen "$BROWSER_URL" >>"$FAILOVER_LOG" 2>&1 &
        falkon_pid=$!
        ensure_falkon_fullscreen
        wait "$falkon_pid"
        falkon_status=$?
        if (( falkon_status != 0 )); then
            log "ERROR" "Falkon exited with status $falkon_status; see $FAILOVER_LOG"
            cancel_standby_actions
            return 1
        fi
    else
        log "INFO" "Falkon failover browser already running"
    fi
    cancel_standby_actions
}

standby_default_minutes() {
    local value
    value=$(cat "${STANDBY_DEFAULT_FILE:-/etc/videokiosk2/standby-after-minutes}" 2>/dev/null || true)
    if [[ "$value" =~ ^[1-9][0-9]{0,2}$ && "$value" -ge 5 && "$value" -le 720 ]]; then
        echo "$value"
    elif [[ "$STANDBY_AFTER_MINUTES" =~ ^(0|[1-9][0-9]{0,2})$ && "$STANDBY_AFTER_MINUTES" -le 720 ]]; then
        echo "$STANDBY_AFTER_MINUTES"
    else
        echo 60
    fi
}

standby_lock() {
    [[ -d "$STANDBY_STATE_DIR" && -w "$STANDBY_STATE_DIR" ]] || return 0
    [[ -e "$STANDBY_STATE_DIR/standby.lock" ]] || (umask 022; : >"$STANDBY_STATE_DIR/standby.lock")
    exec 9<"$STANDBY_STATE_DIR/standby.lock"
    flock -x 9
}

standby_unlock() {
    [[ -r "$STANDBY_STATE_DIR/standby.lock" ]] && flock -u 9
    return 0
}

standby_adjust_minutes() {
    local adjust
    adjust=$(cat "$STANDBY_STATE_DIR/standby-adjust" 2>/dev/null || true)
    [[ "$adjust" =~ ^-?[0-9]+$ ]] || adjust=0
    (( adjust < -${STANDBY_BASE_MINUTES:-$STANDBY_AFTER_MINUTES} )) && adjust=$(( -${STANDBY_BASE_MINUTES:-$STANDBY_AFTER_MINUTES} ))
    (( adjust > STANDBY_MAX_ADJUST_MINUTES )) && adjust=$STANDBY_MAX_ADJUST_MINUTES
    echo "$adjust"
}

# write_standby_state STATE [STARTED BASE ADJUST DEADLINE FIRED_AT]
write_standby_state() {
    [[ -d "$STANDBY_STATE_DIR" && -w "$STANDBY_STATE_DIR" ]] || return 0
    local file="$STANDBY_STATE_DIR/standby.json" tmp
    tmp="$file.$$"
    if printf '{"state":"%s","failover_started":%s,"base_minutes":%s,"adjust_minutes":%s,"deadline":%s,"fired_at":%s,"updated":%s,"unit_seconds":%s,"settings_version":1,"default_minutes":%s}\n' \
        "$1" "${2:-null}" "${3:-null}" "${4:-0}" "${5:-null}" "${6:-null}" "$(date +%s)" "$STANDBY_UNIT_SECONDS" "$(standby_default_minutes)" \
        >"$tmp" 2>/dev/null; then
        mv -f "$tmp" "$file" 2>/dev/null || rm -f "$tmp" 2>/dev/null
    else
        rm -f "$tmp" 2>/dev/null
    fi
    return 0
}

schedule_standby_actions() {
    local STANDBY_BASE_MINUTES
    standby_lock
    STANDBY_BASE_MINUTES=$(standby_default_minutes)
    rm -f "$STANDBY_STATE_DIR/standby-adjust" 2>/dev/null || true
    if (( STANDBY_BASE_MINUTES == 0 )); then
        write_standby_state disabled
        standby_unlock
        return
    fi
    standby_unlock

    local started
    started=$(date +%s)
    (
        local adjust deadline now
        while true; do
            standby_lock
            adjust=$(standby_adjust_minutes)
            deadline=$(( started + (STANDBY_BASE_MINUTES + adjust) * STANDBY_UNIT_SECONDS ))
            now=$(date +%s)
            (( now >= deadline )) && break
            write_standby_state counting "$started" "$STANDBY_BASE_MINUTES" "$adjust" "$deadline"
            standby_unlock
            sleep "$STANDBY_TICK_SECONDS"
        done
        log "INFO" "Failover browser active for $((STANDBY_BASE_MINUTES + adjust)) minutes; running standby hook"
        write_standby_state fired "$started" "$STANDBY_BASE_MINUTES" "$adjust" "$deadline" "$now"
        standby_unlock
        if [[ -x "__HOOK_DIR__/tvStandby.sh" ]]; then
            __HOOK_DIR__/tvStandby.sh || log "WARN" "tvStandby.sh exited with code $?"
        fi
    ) &
    STANDBY_TIMER_PID=$!
}

cancel_standby_actions() {
    if [[ -n "$STANDBY_TIMER_PID" ]]; then
        standby_lock
        kill "$STANDBY_TIMER_PID" 2>/dev/null || true
        STANDBY_TIMER_PID=""
        rm -f "$STANDBY_STATE_DIR/standby-adjust" 2>/dev/null || true
        write_standby_state idle
        standby_unlock
    fi
}

start_vlc() {
    local -a audio_arguments=()

    if [[ "$AUDIO_OUTPUT" == "alsa" ]]; then
        if [[ -z "$ALSA_AUDIO_DEVICE" ]]; then
            log "WARN" "ALSA audio output selected without a device; using VLC default"
        else
            audio_arguments=(--aout=alsa --alsa-audio-device="$ALSA_AUDIO_DEVICE")
            log "INFO" "Using VLC ALSA audio device: $ALSA_AUDIO_DEVICE"
        fi
    fi
    log "INFO" "Starting VLC with URL: $STREAM_URL"

    env QT_QPA_PLATFORM=xcb vlc -f "$STREAM_URL" "${audio_arguments[@]}" \
        --no-video-title-show \
        --no-interact \
        --no-qt-error-dialogs \
        --no-qt-privacy-ask \
        --no-qt-system-tray \
        --qt-notification=0 \
        --quiet \
        >>"$VLC_LOG" 2>&1 &

    VLC_PID=$!

    log "INFO" "VLC started with PID $VLC_PID (log: $VLC_LOG)"
}

vlc_running() {
    kill -0 "$VLC_PID" 2>/dev/null
}

get_cpu_usage() {
    local pid=$1
    local cpu
    cpu=$(top -b -n 1 -p "$pid" | awk -v pid="$pid" '$1 == pid {print int($9)}')
    [[ -z "$cpu" ]] && echo 0 || echo "$cpu"
}

stream_data_available() {
    STREAM_PROBE_URL="$STREAM_URL" python3 - <<'PY'
import os
import urllib.request

try:
    with urllib.request.urlopen(os.environ["STREAM_PROBE_URL"], timeout=4) as response:
        data = response.read(188)
except Exception:
    raise SystemExit(1)

if len(data) != 188:
    raise SystemExit(1)
PY
}

resolve_x11_session || exit 1
disable_screen_blanking
standby_lock
write_standby_state idle
standby_unlock
start_vlc
sleep 5

if ! vlc_running; then
    log "ERROR" "VLC failed to start; see $VLC_LOG"
    launch_failover_browser
    exit 0
fi

log "INFO" "VLC appears to be running. Entering monitoring loop."

START_TIME=$(date +%s)

while vlc_running; do
    NOW=$(date +%s)
    ELAPSED=$((NOW - START_TIME))

    if (( ELAPSED <= STARTUP_GRACE )); then
        sleep "$CHECK_INTERVAL"
        continue
    fi

    FRAME_HASH=$(xwd -silent -root 2>/dev/null | md5sum | awk '{print $1}')

    if [[ "$FRAME_HASH" == "$LAST_FRAME_HASH" ]]; then
        if (( FREEZE_COUNT < THRESHOLD )); then
            ((FREEZE_COUNT++))
            (( FREEZE_COUNT == THRESHOLD )) && log "WARN" "Frozen frame threshold reached"
        fi
    else
        (( FREEZE_COUNT > 0 )) && log "INFO" "Freeze counter reset"
        FREEZE_COUNT=0
    fi

    LAST_FRAME_HASH="$FRAME_HASH"

    CURR_CPU=$(get_cpu_usage "$VLC_PID")
    AVG_CPU=$(( (CURR_CPU + PREV_CPU) / 2 ))
    PREV_CPU=$CURR_CPU

    if (( AVG_CPU < CPU_IDLE_THRESHOLD )); then
        if (( CPU_LOW_COUNT < THRESHOLD )); then
            ((CPU_LOW_COUNT++))
            (( CPU_LOW_COUNT == THRESHOLD )) && log "WARN" "Low CPU threshold reached"
        fi
    else
        (( CPU_LOW_COUNT > 0 )) && log "INFO" "Low CPU counter reset"
        CPU_LOW_COUNT=0
    fi

    if (( CURR_CPU == 0 )); then
        if (( CPU_ZERO_COUNT < THRESHOLD )); then
            ((CPU_ZERO_COUNT++))
            (( CPU_ZERO_COUNT == THRESHOLD )) && log "WARN" "Zero CPU threshold reached"
        fi
    else
        (( CPU_ZERO_COUNT > 0 )) && log "INFO" "Zero CPU counter reset"
        CPU_ZERO_COUNT=0
    fi

    if (( NOW - LAST_STREAM_PROBE >= STREAM_PROBE_INTERVAL )); then
        LAST_STREAM_PROBE=$NOW
        if stream_data_available; then
            (( STREAM_PROBE_FAILURE_COUNT > 0 )) && log "INFO" "Stream data probe recovered"
            STREAM_PROBE_FAILURE_COUNT=0
        elif (( STREAM_PROBE_FAILURE_COUNT < STREAM_PROBE_FAILURE_THRESHOLD )); then
            ((STREAM_PROBE_FAILURE_COUNT++))
            log "WARN" "Stream data probe failed: $STREAM_PROBE_FAILURE_COUNT of $STREAM_PROBE_FAILURE_THRESHOLD"
        fi
    fi

    if (( FREEZE_COUNT >= THRESHOLD && CPU_LOW_COUNT >= THRESHOLD )); then
        log "ERROR" "Freeze + low CPU detected. Triggering failover."
        stop_process "$VLC_PID" "VLC before failover"
        launch_failover_browser
        exit 0
    fi

    if (( CPU_ZERO_COUNT >= THRESHOLD )); then
        log "ERROR" "CPU stuck at zero. VLC likely not decoding. Triggering failover."
        stop_process "$VLC_PID" "VLC before failover"
        launch_failover_browser
        exit 0
    fi

    if (( STREAM_PROBE_FAILURE_COUNT >= STREAM_PROBE_FAILURE_THRESHOLD )); then
        log "ERROR" "Stream data unavailable. Triggering failover."
        stop_process "$VLC_PID" "VLC before failover"
        launch_failover_browser
        exit 0
    fi

    sleep "$CHECK_INTERVAL"
done

log "WARN" "VLC exited unexpectedly. Launching failover browser."
launch_failover_browser
exit 0
EOF

    sed -i "s|__CONFIG_PATH__|$CONFIG_PATH|g" "$tmpfile"
    sed -i "s|__FAILOVER_BROWSER__|$FAILOVER_BROWSER|g" "$tmpfile"
    sed -i "s|__BROWSER_SCALE__|$BROWSER_SCALE|g" "$tmpfile"
    sed -i "s|__AUDIO_OUTPUT__|$AUDIO_OUTPUT|g" "$tmpfile"
    sed -i "s|__ALSA_AUDIO_DEVICE__|$ALSA_AUDIO_DEVICE|g" "$tmpfile"
    sed -i "s|__HOOK_DIR__|$HOOK_DIR|g" "$tmpfile"
    sed -i "s|__NTFY_BIN__|$INSTALL_DIR/ntfy-notify.sh|g" "$tmpfile"

    if [[ -f "$WRAPPER_PATH" ]]; then
        if diff -u "$WRAPPER_PATH" "$tmpfile" >/dev/null 2>&1; then
            echo "$WRAPPER_PATH is already up to date."
            rm -f "$tmpfile"
            return
        fi
        echo
        echo "Existing $WRAPPER_PATH found. Showing diff:"
        diff -u "$WRAPPER_PATH" "$tmpfile" || true
        if ! confirm_overwrite "$WRAPPER_PATH"; then
            echo "Keeping existing wrapper."
            rm -f "$tmpfile"
            return
        fi
        cp "$WRAPPER_PATH" "$WRAPPER_PATH.bak"
    fi

    mv "$tmpfile" "$WRAPPER_PATH"
    chown root:root "$WRAPPER_PATH"
    chmod 755 "$WRAPPER_PATH"
    echo "Installed wrapper at $WRAPPER_PATH"
}

write_local_conf() {
    local conf_path="$CONFIG_PATH"
    local tmpfile
    tmpfile=$(mktemp)

    cat > "$tmpfile" <<LOCALEOF
# videokiosk2 local configuration — generated by installer
STREAM_URL="$FEED_URL"
BROWSER_URL="$BROWSER_URL"
SCHEDULE_URL="$SCHEDULE_URL"
RESTART_DELAY_MINUTES="$RESTART_DELAY_MINUTES"
FAILOVER_BROWSER="$FAILOVER_BROWSER"
BROWSER_SCALE="$BROWSER_SCALE"
AUDIO_OUTPUT="$AUDIO_OUTPUT"
ALSA_AUDIO_DEVICE="$ALSA_AUDIO_DEVICE"
STANDBY_AFTER_MINUTES="$STANDBY_AFTER_MINUTES"
FIRETV_BLUETOOTH_ENABLED="$FIRETV_BLUETOOTH_ENABLED"
FIRETV_DISPLAY_OUTPUT="$FIRETV_DISPLAY_OUTPUT"
FIRETV_DISPLAY_MODE="$FIRETV_DISPLAY_MODE"
FIRETV_DISPLAY_RATE="$FIRETV_DISPLAY_RATE"
FIRETV_BLUETOOTH_TARGET="$FIRETV_BLUETOOTH_TARGET"
FIRETV_NETWORK_MAC="$FIRETV_NETWORK_MAC"
FIRETV_NETWORK_BROADCAST="$FIRETV_NETWORK_BROADCAST"
LOCALEOF

    if [[ -f "$conf_path" ]]; then
        if diff -u "$conf_path" "$tmpfile" >/dev/null 2>&1; then
            echo "$conf_path is already up to date."
            rm -f "$tmpfile"
            return
        fi
        echo
        echo "Existing $conf_path found. Showing diff:"
        diff -u "$conf_path" "$tmpfile" || true
        if ! confirm_overwrite "$conf_path"; then
            echo "Keeping existing local.conf."
            rm -f "$tmpfile"
            return
        fi
        cp "$conf_path" "$conf_path.bak"
    fi

    mv "$tmpfile" "$conf_path"
    chown root:root "$conf_path"
    chmod 644 "$conf_path"
    echo "Installed local config at $conf_path"
}

write_scheduler_script() {
    local tmpfile
    tmpfile=$(mktemp)

    cat > "$tmpfile" <<'EOF'
#!/bin/bash
set -euo pipefail

SCHEDULE_URL="__SCHEDULE_URL__"
SERVICE_NAME="videokiosk2.service"
STATE_FILE="/var/lib/videokiosk2/restart-trigger.id"
RESTART_DELAY_MINUTES=__RESTART_DELAY_MINUTES__
POLL_INTERVAL=30
HEARTBEAT_INTERVAL=600

mkdir -p /var/lib/videokiosk2

log() {
    local level="$1"
    shift
    local msg="$*"
    local ts
    ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
    local line="$ts videokiosk2.scheduler $level $msg"
    echo "$line"
    logger -t videokiosk2-scheduler "$line"
}

restart_playback() {
    local trigger_id="$1"
    if systemctl restart "$SERVICE_NAME"; then
        echo "$trigger_id" > "$STATE_FILE"
        last_trigger_id="$trigger_id"
        log "INFO" "Restart completed for trigger $trigger_id"
        if [[ -x "__HOOK_DIR__/tvOn.sh" ]]; then
            log "INFO" "Running tvOn.sh"
            __HOOK_DIR__/tvOn.sh || log "WARN" "tvOn.sh exited with code $?"
        fi
        return 0
    fi
    log "ERROR" "Restart command failed for trigger $trigger_id"
    return 1
}

vlc_is_running() {
    local wrapper_pid
    wrapper_pid=$(systemctl show "$SERVICE_NAME" --property=MainPID --value) || return 1
    [[ "$wrapper_pid" =~ ^[0-9]+$ ]] && (( wrapper_pid > 0 )) || return 1
    pgrep -P "$wrapper_pid" -x vlc >/dev/null
}

last_trigger_id=""
if [[ -f "$STATE_FILE" ]]; then
    last_trigger_id=$(cat "$STATE_FILE" 2>/dev/null || true)
fi

last_announced_trigger=""
startup_announcement_done=0
last_heartbeat_epoch=0
last_parse_error_epoch=0
log "INFO" "Scheduler started; polling ${SCHEDULE_URL} every ${POLL_INTERVAL}s"

while true; do
    payload=""
    if payload=$(curl -fsS --connect-timeout 20 --max-time 20 "$SCHEDULE_URL" 2>/dev/null); then
        :
    else
        curl_exit_code=$?
        if [[ "$curl_exit_code" -eq 28 ]]; then
            log "WARN" "Timed out fetching restart schedule; retrying in ${POLL_INTERVAL}s"
        elif [[ "$curl_exit_code" -eq 22 ]]; then
            log "WARN" "Restart schedule API returned non-2xx HTTP status; retrying in ${POLL_INTERVAL}s"
        else
            log "WARN" "Unable to fetch restart schedule (curl exit ${curl_exit_code}); retrying in ${POLL_INTERVAL}s"
        fi
        sleep "$POLL_INTERVAL"
        continue
    fi

    parsed=$(SCHEDULE_PAYLOAD="$payload" python3 - <<'PY'
import json
import os
from datetime import datetime, timezone

raw = os.environ.get("SCHEDULE_PAYLOAD", "").strip()
if not raw:
    print("")
    print("")
    print("")
    raise SystemExit(0)

try:
    data = json.loads(raw)
except json.JSONDecodeError:
    print("")
    print("")
    print("")
    raise SystemExit(0)

restart = data.get("next_restart") or {}
trigger_id = restart.get("trigger_id", "")
restart_at = restart.get("restart_at", "")
if not trigger_id or not restart_at:
    print("")
    print("")
    print("")
    raise SystemExit(0)

try:
    dt = datetime.fromisoformat(restart_at)
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    epoch = int(dt.timestamp())
except ValueError:
    print("")
    print("")
    print("")
    raise SystemExit(0)

print(trigger_id)
print(epoch)
print(restart.get('source_event_summary', ''))
PY
)

        mapfile -t parsed_lines <<< "$parsed"
        trigger_id="${parsed_lines[0]:-}"
        restart_epoch="${parsed_lines[1]:-}"
        source_summary="${parsed_lines[2]:-}"

        if [[ -z "$trigger_id" || -z "$restart_epoch" || ! "$restart_epoch" =~ ^[0-9]+$ ]]; then
        now_epoch=$(date +%s)
        if (( startup_announcement_done == 0 )); then
            log "INFO" "No upcoming restart currently scheduled"
            startup_announcement_done=1
            last_announced_trigger="__none__"
        elif (( now_epoch - last_parse_error_epoch >= 300 )); then
            log "WARN" "Schedule payload did not contain a valid restart trigger"
            last_parse_error_epoch=$now_epoch
        fi
        sleep "$POLL_INTERVAL"
        continue
    fi

    now_epoch=$(date +%s)
    if (( startup_announcement_done == 0 )); then
        log "INFO" "Next scheduled restart trigger=${trigger_id} restart_epoch=${restart_epoch} source=${source_summary:-unknown}"
        startup_announcement_done=1
        last_announced_trigger="$trigger_id"
    elif [[ "$trigger_id" != "$last_announced_trigger" ]]; then
        log "INFO" "Restart schedule changed trigger=${trigger_id} restart_epoch=${restart_epoch} source=${source_summary:-unknown}"
        last_announced_trigger="$trigger_id"
    elif (( now_epoch - last_heartbeat_epoch >= HEARTBEAT_INTERVAL )); then
        log "INFO" "Scheduler heartbeat next_trigger=${trigger_id} restart_epoch=${restart_epoch}"
        last_heartbeat_epoch=$now_epoch
    fi

    if (( now_epoch < restart_epoch )); then
        until_restart=$((restart_epoch - now_epoch))
        sleep "$(( until_restart < POLL_INTERVAL ? until_restart : POLL_INTERVAL ))"
        now_epoch=$(date +%s)
        (( now_epoch >= restart_epoch )) || continue
    fi

    if (( now_epoch >= restart_epoch )); then
        if [[ "$trigger_id" == "$last_trigger_id" ]]; then
            sleep "$POLL_INTERVAL"
            continue
        fi

        log "INFO" "Triggering restart for Services event: ${source_summary:-unknown}"
        retry_deadline=$((now_epoch + RESTART_DELAY_MINUTES * 60))
        last_trigger_id="$trigger_id"
        restart_playback "$trigger_id" || true
        if (( RESTART_DELAY_MINUTES > 0 )); then
            log "INFO" "Checking VLC for trigger $trigger_id after ${RESTART_DELAY_MINUTES} minute(s)"
            retry_superseded=0
            while true; do
                retry_remaining=$((retry_deadline - $(date +%s)))
                (( retry_remaining > 0 )) || break
                sleep_chunk=$(( retry_remaining < POLL_INTERVAL ? retry_remaining : POLL_INTERVAL ))
                sleep "$sleep_chunk"

                check_payload=""
                if check_payload=$(curl -fsS --connect-timeout 10 --max-time 10 "$SCHEDULE_URL" 2>/dev/null); then
                    check_id=$(SCHEDULE_PAYLOAD="$check_payload" python3 -c '
import json, os, sys
raw = os.environ.get("SCHEDULE_PAYLOAD", "").strip()
if not raw:
    sys.exit(0)
try:
    data = json.loads(raw)
except json.JSONDecodeError:
    sys.exit(0)
restart = data.get("next_restart") or {}
tid = restart.get("trigger_id", "")
if tid:
    print(tid)
' 2>/dev/null) || true
                    if [[ -n "$check_id" && "$check_id" != "$trigger_id" ]]; then
                        log "INFO" "Retry superseded: new trigger=${check_id} (was ${trigger_id}); cancelling pending retry"
                        retry_superseded=1
                        break
                    fi
                fi
            done
            if (( retry_superseded == 1 )); then
                continue
            fi
            if vlc_is_running; then
                log "INFO" "VLC is running for trigger $trigger_id; no retry needed"
            else
                log "WARN" "VLC is absent for trigger $trigger_id; retrying playback once"
                restart_playback "$trigger_id" || true
            fi
        fi
    fi

    sleep "$POLL_INTERVAL"
done
EOF

    replace_template_token "$tmpfile" "__SCHEDULE_URL__" "$SCHEDULE_URL"
    sed -i "s|__RESTART_DELAY_MINUTES__|$RESTART_DELAY_MINUTES|g" "$tmpfile"
    sed -i "s|__HOOK_DIR__|$HOOK_DIR|g" "$tmpfile"

    if [[ -f "$SCHEDULER_SCRIPT_PATH" ]]; then
        if diff -u "$SCHEDULER_SCRIPT_PATH" "$tmpfile" >/dev/null 2>&1; then
            echo "$SCHEDULER_SCRIPT_PATH is already up to date."
            rm -f "$tmpfile"
            return
        fi
        echo
        echo "Existing $SCHEDULER_SCRIPT_PATH found. Showing diff:"
        diff -u "$SCHEDULER_SCRIPT_PATH" "$tmpfile" || true
        if ! confirm_overwrite "$SCHEDULER_SCRIPT_PATH"; then
            echo "Keeping existing scheduler script."
            rm -f "$tmpfile"
            return
        fi
        cp "$SCHEDULER_SCRIPT_PATH" "$SCHEDULER_SCRIPT_PATH.bak"
    fi

    mv "$tmpfile" "$SCHEDULER_SCRIPT_PATH"
    chown root:root "$SCHEDULER_SCRIPT_PATH"
    chmod 755 "$SCHEDULER_SCRIPT_PATH"
    echo "Installed scheduler script at $SCHEDULER_SCRIPT_PATH"
}

write_service() {
    local tmpfile service_exec_stop service_xauthority_line

    service_exec_stop="/usr/bin/pkill -TERM -f vlc-wrapper.sh"
    service_xauthority_line="Environment=XAUTHORITY=$XAUTHORITY_PATH"
    if ! is_raspberry_pi_os; then
        service_exec_stop="-/usr/bin/pkill -TERM -f vlc-wrapper.sh"
        service_xauthority_line=""
    fi
    tmpfile=$(mktemp)

    cat > "$tmpfile" <<EOF
[Unit]
Description=VLC Kiosk Wrapper (videokiosk2)
After=display-manager.service
OnFailure=videokiosk2-ntfy-failure@%n.service

[Service]
Type=simple
ExecStart=$WRAPPER_PATH
Restart=always
RestartSec=3
SupplementaryGroups=video
${APPARMOR_SERVICE_DIRECTIVE}

RuntimeDirectory=videokiosk2
RuntimeDirectoryMode=0755
KillMode=mixed
KillSignal=SIGTERM
SendSIGKILL=yes
TimeoutStopSec=5

ExecStop=$service_exec_stop
ExecStopPost=-/usr/bin/pkill -TERM vlc
ExecStopPost=-/usr/bin/pkill -TERM $FAILOVER_BROWSER

User=$KIOSK_USER
Environment=DISPLAY=$X_DISPLAY
$service_xauthority_line
Environment=XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR_PATH

[Install]
WantedBy=multi-user.target
EOF

    if [[ -f "$SERVICE_PATH" ]]; then
        if diff -u "$SERVICE_PATH" "$tmpfile" >/dev/null 2>&1; then
            echo "$SERVICE_PATH is already up to date."
            rm -f "$tmpfile"
            return
        fi
        echo
        echo "Existing $SERVICE_PATH found. Showing diff:"
        diff -u "$SERVICE_PATH" "$tmpfile" || true
        if ! confirm_overwrite "$SERVICE_PATH"; then
            echo "Keeping existing service file."
            rm -f "$tmpfile"
            return
        fi
        cp "$SERVICE_PATH" "$SERVICE_PATH.bak"
    fi

    mv "$tmpfile" "$SERVICE_PATH"
    chmod 644 "$SERVICE_PATH"
    echo "Installed service at $SERVICE_PATH"

    systemctl daemon-reload
}

write_scheduler_service() {
    local tmpfile
    tmpfile=$(mktemp)

    cat > "$tmpfile" <<EOF
[Unit]
Description=videokiosk2 Service Restart Scheduler
After=network-online.target
Wants=network-online.target
OnFailure=videokiosk2-ntfy-failure@%n.service

[Service]
Type=simple
ExecStart=$SCHEDULER_SCRIPT_PATH
Restart=always
RestartSec=10
SupplementaryGroups=video
${APPARMOR_SERVICE_DIRECTIVE}

[Install]
WantedBy=multi-user.target
EOF

    if [[ -f "$SCHEDULER_SERVICE_PATH" ]]; then
        if diff -u "$SCHEDULER_SERVICE_PATH" "$tmpfile" >/dev/null 2>&1; then
            echo "$SCHEDULER_SERVICE_PATH is already up to date."
            rm -f "$tmpfile"
            return
        fi
        echo
        echo "Existing $SCHEDULER_SERVICE_PATH found. Showing diff:"
        diff -u "$SCHEDULER_SERVICE_PATH" "$tmpfile" || true
        if ! confirm_overwrite "$SCHEDULER_SERVICE_PATH"; then
            echo "Keeping existing scheduler service file."
            rm -f "$tmpfile"
            return
        fi
        cp "$SCHEDULER_SERVICE_PATH" "$SCHEDULER_SERVICE_PATH.bak"
    fi

    mv "$tmpfile" "$SCHEDULER_SERVICE_PATH"
    chmod 644 "$SCHEDULER_SERVICE_PATH"
    echo "Installed scheduler service at $SCHEDULER_SERVICE_PATH"

    systemctl daemon-reload
}

write_firetv_hook() {
    local path="$1"
    local command="$2"
    local tmpfile
    local kiosk_group

    tmpfile=$(mktemp)
    if [[ "$command" == "wake" ]]; then
        cat > "$tmpfile" <<EOF
#!/bin/bash
# Managed by videokiosk2 Fire TV Bluetooth integration.
set -u
display_status=0
bluetooth_status=0
env DISPLAY="$X_DISPLAY" XAUTHORITY="$XAUTHORITY_PATH" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR_PATH" \
    xrandr --output "$FIRETV_DISPLAY_OUTPUT" --mode "$FIRETV_DISPLAY_MODE" --rate "$FIRETV_DISPLAY_RATE" || display_status=1
python3 - "$FIRETV_NETWORK_MAC" "$FIRETV_NETWORK_BROADCAST" <<'PY' || bluetooth_status=1
import socket
import sys

mac = bytes.fromhex(sys.argv[1].replace(":", ""))
packet = b"\xff" * 6 + mac * 16
for destination in (sys.argv[2], "255.255.255.255"):
    channel = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    channel.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    for port in (7, 9):
        channel.sendto(packet, (destination, port))
    channel.close()
PY
for attempt in {1..20}; do
    if "$FIRETV_HID_SCRIPT_PATH" send wake; then
        bluetooth_status=0
        break
    fi
    bluetooth_status=1
    sleep 1
done
(( display_status == 0 )) || exit 1
(( bluetooth_status == 0 )) || exit 2
EOF
    else
        cat > "$tmpfile" <<EOF
#!/bin/bash
# Managed by videokiosk2 Fire TV Bluetooth integration.
set -u
display_status=0
bluetooth_status=0
"$FIRETV_HID_SCRIPT_PATH" send sleep || bluetooth_status=1
env DISPLAY="$X_DISPLAY" XAUTHORITY="$XAUTHORITY_PATH" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR_PATH" \
    xrandr --output "$FIRETV_DISPLAY_OUTPUT" --off || display_status=1
(( display_status == 0 )) || exit 1
(( bluetooth_status == 0 )) || exit 2
EOF
    fi

    if [[ -f "$path" ]] && ! diff -u "$path" "$tmpfile" >/dev/null 2>&1; then
        echo
        echo "Existing $path found. Showing diff:"
        diff -u "$path" "$tmpfile" || true
        if ! confirm_overwrite "$path"; then
            echo "Keeping existing display hook."
            rm -f "$tmpfile"
            return
        fi
        cp "$path" "$path.bak"
    fi

    kiosk_group=$(id -gn "$KIOSK_USER")
    mv "$tmpfile" "$path"
    chown "$KIOSK_USER:$kiosk_group" "$path"
    chmod 755 "$path"
    echo "Installed Fire TV Bluetooth hook at $path"
}

set_firetv_bluez_class() {
    local action="$1"

    FIRETV_BLUEZ_ACTION="$action" FIRETV_BLUEZ_CONFIG_PATH="$FIRETV_BLUEZ_CONFIG_PATH" python3 - <<'PY'
import os
import re
import stat
import tempfile
from pathlib import Path

action = os.environ["FIRETV_BLUEZ_ACTION"]
path = Path(os.environ["FIRETV_BLUEZ_CONFIG_PATH"])
start_marker = "# BEGIN videokiosk2 Fire TV HID"
end_marker = "# END videokiosk2 Fire TV HID"

if not path.exists():
    raise SystemExit(f"BlueZ config not found: {path}")

with path.open("r", encoding="utf-8", newline="") as source:
    text = source.read()
newline = "\r\n" if "\r\n" in text else "\n"
lines = text.splitlines(keepends=True)
filtered = []
inside_managed_block = False
for line in lines:
    stripped = line.rstrip("\r\n")
    if stripped == start_marker:
        inside_managed_block = True
        continue
    if inside_managed_block:
        if stripped == end_marker:
            inside_managed_block = False
        continue
    filtered.append(line)
if inside_managed_block:
    raise SystemExit(f"Unclosed videokiosk2 block in {path}")

if action == "enable":
    general_start = next(
        (index for index, line in enumerate(filtered) if line.strip().lower() == "[general]"),
        None,
    )
    if general_start is None:
        raise SystemExit(f"BlueZ config has no [General] section: {path}")
    insert_at = len(filtered)
    for index in range(general_start + 1, len(filtered)):
        if re.fullmatch(r"\s*\[[^]]+\]\s*", filtered[index]):
            insert_at = index
            break
    block = [
        f"{start_marker}{newline}",
        f"Class = 0x000540{newline}",
        f"{end_marker}{newline}",
    ]
    filtered[insert_at:insert_at] = block
elif action != "disable":
    raise SystemExit(f"Unknown BlueZ config action: {action}")

metadata = path.stat()
with tempfile.NamedTemporaryFile(
    mode="w", encoding="utf-8", newline="", dir=path.parent, delete=False
) as output:
    output.writelines(filtered)
    temporary_path = output.name
os.chmod(temporary_path, stat.S_IMODE(metadata.st_mode))
os.chown(temporary_path, metadata.st_uid, metadata.st_gid)
os.replace(temporary_path, path)
PY
}

configure_firetv_hid() {
    local candidate
    local bluetoothd_path
    local tmpfile

    [[ -f "$SOURCE_ROOT/firetv-hid.py" ]] || {
        echo "Missing Fire TV HID source: $SOURCE_ROOT/firetv-hid.py" >&2
        exit 1
    }
    bluetoothd_path=$(command -v bluetoothd 2>/dev/null || true)
    if [[ -z "$bluetoothd_path" ]]; then
        for candidate in /usr/libexec/bluetooth/bluetoothd /usr/lib/bluetooth/bluetoothd /usr/sbin/bluetoothd; do
            if [[ -x "$candidate" ]]; then
                bluetoothd_path="$candidate"
                break
            fi
        done
    fi
    [[ -n "$bluetoothd_path" ]] || {
        echo "Unable to locate bluetoothd after installing BlueZ" >&2
        exit 1
    }
    install -m 755 "$SOURCE_ROOT/firetv-hid.py" "$FIRETV_HID_SCRIPT_PATH"
    usermod -a -G video "$KIOSK_USER"
    set_firetv_bluez_class enable

    install -d -m 755 "$(dirname "$FIRETV_BLUEZ_OVERRIDE_PATH")"
    rm -f "$FIRETV_LEGACY_BLUEZ_OVERRIDE_PATH"
    cat > "$FIRETV_BLUEZ_OVERRIDE_PATH" <<EOF
[Service]
ExecStart=
ExecStart=$bluetoothd_path --noplugin=input,hostname
EOF
    chmod 644 "$FIRETV_BLUEZ_OVERRIDE_PATH"

    tmpfile=$(mktemp)
    cat > "$tmpfile" <<EOF
[Unit]
Description=videokiosk2 Fire TV Bluetooth HID controller
Requires=bluetooth.service
After=bluetooth.service

[Service]
Type=simple
ExecStart=$FIRETV_HID_SCRIPT_PATH serve --target $FIRETV_BLUETOOTH_TARGET
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
    mv "$tmpfile" "$FIRETV_HID_SERVICE_PATH"
    chmod 644 "$FIRETV_HID_SERVICE_PATH"

    write_firetv_hook "$HOOK_DIR/tvOn.sh" wake
    write_firetv_hook "$HOOK_DIR/tvStandby.sh" sleep
    systemctl daemon-reload
}

remove_firetv_hid() {
    local hook
    local restart_bluetooth=0

    systemctl disable --now "$FIRETV_HID_SERVICE_NAME" >/dev/null 2>&1 || true
    rm -f "$FIRETV_HID_SERVICE_PATH" "$FIRETV_HID_SCRIPT_PATH"
    rm -f "$FIRETV_LEGACY_BLUEZ_OVERRIDE_PATH"
    set_firetv_bluez_class disable
    if [[ -f "$FIRETV_BLUEZ_OVERRIDE_PATH" ]]; then
        rm -f "$FIRETV_BLUEZ_OVERRIDE_PATH"
        restart_bluetooth=1
    fi
    for hook in "$HOOK_DIR/tvOn.sh" "$HOOK_DIR/tvStandby.sh"; do
        if [[ -f "$hook" ]] && grep -q '^# Managed by videokiosk2 Fire TV Bluetooth integration\.$' "$hook"; then
            rm -f "$hook"
        fi
    done
    systemctl daemon-reload
    if (( restart_bluetooth == 1 )) && systemctl is-active --quiet bluetooth.service; then
        systemctl restart bluetooth.service
    fi
}

write_gpio_script() {
    local tmpfile
    tmpfile=$(mktemp)

    cat > "$tmpfile" <<'GPIOEOF'
#!/bin/bash
set -euo pipefail

GPIO_CHIP=gpiochip0
GPIO_PIN=__GPIO_PIN__
DEBOUNCE_SECONDS=30
SERVICE_NAME="videokiosk2.service"

log() {
    local level="$1"
    shift
    local ts
    ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
    echo "$ts videokiosk2.gpio-restart $level $*"
    logger -t videokiosk2-gpio "$level $*"
}

log "INFO" "Monitoring GPIO pin ${GPIO_PIN} on ${GPIO_CHIP} for button press (debounce=${DEBOUNCE_SECONDS}s)"

last_restart_epoch=0

while read -r _line; do
    now_epoch=$(date +%s)
    elapsed=$(( now_epoch - last_restart_epoch ))

    if (( elapsed < DEBOUNCE_SECONDS )); then
        log "INFO" "Button press ignored (${elapsed}s since last restart, debounce=${DEBOUNCE_SECONDS}s)"
        continue
    fi

    log "INFO" "Button press detected on GPIO ${GPIO_PIN} — restarting ${SERVICE_NAME}"
    if sudo systemctl restart "$SERVICE_NAME"; then
        last_restart_epoch=$(date +%s)
        log "INFO" "Restart completed successfully"
        log "INFO" "Sending CEC power-on and active-source commands"
        timeout 5 bash -c 'echo "on 0" | cec-client -s -d 1' 2>/dev/null || log "WARN" "CEC power-on timed out or failed"
        sleep 2
        timeout 5 bash -c 'echo "as" | cec-client -s -d 1' 2>/dev/null || log "WARN" "CEC active-source timed out or failed"
    else
        log "ERROR" "Restart command failed"
    fi
done < <(gpiomon --chip "$GPIO_CHIP" --falling-edge --bias=pull-up "$GPIO_PIN")
GPIOEOF

    sed -i "s|__GPIO_PIN__|$GPIO_PIN|g" "$tmpfile"

    if [[ -f "$GPIO_SCRIPT_PATH" ]]; then
        if diff -u "$GPIO_SCRIPT_PATH" "$tmpfile" >/dev/null 2>&1; then
            echo "$GPIO_SCRIPT_PATH is already up to date."
            rm -f "$tmpfile"
            return
        fi
        echo
        echo "Existing $GPIO_SCRIPT_PATH found. Showing diff:"
        diff -u "$GPIO_SCRIPT_PATH" "$tmpfile" || true
        if ! confirm_overwrite "$GPIO_SCRIPT_PATH"; then
            echo "Keeping existing GPIO restart script."
            rm -f "$tmpfile"
            return
        fi
        cp "$GPIO_SCRIPT_PATH" "$GPIO_SCRIPT_PATH.bak"
    fi

    mv "$tmpfile" "$GPIO_SCRIPT_PATH"
    chown root:root "$GPIO_SCRIPT_PATH"
    chmod 755 "$GPIO_SCRIPT_PATH"
    echo "Installed GPIO restart script at $GPIO_SCRIPT_PATH"
}

write_gpio_service() {
    local tmpfile
    tmpfile=$(mktemp)

    cat > "$tmpfile" <<EOF
[Unit]
Description=videokiosk2 GPIO Button Restart Monitor
After=multi-user.target
OnFailure=videokiosk2-ntfy-failure@%n.service

[Service]
Type=simple
ExecStart=$GPIO_SCRIPT_PATH
Restart=always
RestartSec=5
User=$KIOSK_USER
${APPARMOR_SERVICE_DIRECTIVE}

[Install]
WantedBy=multi-user.target
EOF

    if [[ -f "$GPIO_SERVICE_PATH" ]]; then
        if diff -u "$GPIO_SERVICE_PATH" "$tmpfile" >/dev/null 2>&1; then
            echo "$GPIO_SERVICE_PATH is already up to date."
            rm -f "$tmpfile"
            return
        fi
        echo
        echo "Existing $GPIO_SERVICE_PATH found. Showing diff:"
        diff -u "$GPIO_SERVICE_PATH" "$tmpfile" || true
        if ! confirm_overwrite "$GPIO_SERVICE_PATH"; then
            echo "Keeping existing GPIO service file."
            rm -f "$tmpfile"
            return
        fi
        cp "$GPIO_SERVICE_PATH" "$GPIO_SERVICE_PATH.bak"
    fi

    mv "$tmpfile" "$GPIO_SERVICE_PATH"
    chmod 644 "$GPIO_SERVICE_PATH"
    echo "Installed GPIO service at $GPIO_SERVICE_PATH"

    systemctl daemon-reload
}

write_gpio_polkit_rule() {
    local tmpfile
    tmpfile=$(mktemp)

    cat > "$tmpfile" <<SUDOERSEOF
$KIOSK_USER ALL=(root) NOPASSWD: /usr/bin/systemctl restart videokiosk2.service
SUDOERSEOF

    if [[ -f "$GPIO_SUDOERS_PATH" ]]; then
        if diff -u "$GPIO_SUDOERS_PATH" "$tmpfile" >/dev/null 2>&1; then
            echo "$GPIO_SUDOERS_PATH is already up to date."
            rm -f "$tmpfile"
            return
        fi
        echo
        echo "Existing $GPIO_SUDOERS_PATH found. Showing diff:"
        diff -u "$GPIO_SUDOERS_PATH" "$tmpfile" || true
        if ! confirm_overwrite "$GPIO_SUDOERS_PATH"; then
            echo "Keeping existing sudoers rule."
            rm -f "$tmpfile"
            return
        fi
    fi

    if ! visudo -cf "$tmpfile" >/dev/null 2>&1; then
        echo "ERROR: sudoers syntax check failed. Skipping." >&2
        rm -f "$tmpfile"
        return
    fi

    mv "$tmpfile" "$GPIO_SUDOERS_PATH"
    chmod 440 "$GPIO_SUDOERS_PATH"
    echo "Installed sudoers rule at $GPIO_SUDOERS_PATH"
}

enable_and_start_service() {
    systemctl enable "$SERVICE_NAME"
    systemctl enable "$SCHEDULER_SERVICE_NAME"

    if pgrep Xorg >/dev/null 2>&1; then
        systemctl start "$SERVICE_NAME"
    fi

    systemctl start "$SCHEDULER_SERVICE_NAME"

    if (( INSTALL_GPIO == 1 )); then
        systemctl enable "$GPIO_SERVICE_NAME"
        systemctl start "$GPIO_SERVICE_NAME"
    fi

    if [[ "$FIRETV_BLUETOOTH_ENABLED" == "true" ]]; then
        systemctl enable bluetooth.service
        systemctl restart bluetooth.service
        systemctl enable --now "$FIRETV_HID_SERVICE_NAME"
        echo "Fire TV Bluetooth control is ready for pairing as '$(hostname) Remote'."
    fi
}

main() {
    parse_arguments "$@"
    require_root
    if (( APPARMOR_ONLY == 1 )); then
        repair_apparmor
        return
    fi
    resolve_kiosk_user
    load_existing_config
    resolve_failover_browser
    resolve_browser_scale
    prepare_directories
    resolve_audio_output
    prompt_url
    prompt_browser_url
    prompt_schedule_url
    prompt_restart_delay_minutes
    prompt_gpio_button
    install_packages
    configure_apparmor
    stop_service_if_running
    write_ntfy_notify
    write_ntfy_failure_unit
    write_wrapper
    write_local_conf
    write_version_manifest
    write_scheduler_script
    write_service
    write_scheduler_service
    if [[ "$FIRETV_BLUETOOTH_ENABLED" == "true" ]]; then
        configure_firetv_hid
    else
        remove_firetv_hid
    fi
    if (( INSTALL_GPIO == 1 )); then
        write_gpio_script
        write_gpio_service
        write_gpio_polkit_rule
    fi
    enable_and_start_service
    echo "Installer completed."
}

main "$@"
