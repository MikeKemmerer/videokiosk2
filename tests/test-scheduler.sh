#!/usr/bin/env bash
# Run the generated scheduler offline with a virtual clock and stubbed services.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$ROOT/.scheduler-test.$$"
mkdir "$TMP"
trap 'rm -rf "$TMP"' EXIT
FAILED=0
mkdir -p "$TMP/bin" "$TMP/hooks"

pass() { printf 'ok   %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; FAILED=1; }

awk '
    /^write_scheduler_script\(\)/ { scheduler=1; next }
    scheduler && /^#!\/bin\/bash$/ { printing=1 }
    printing && /^EOF$/ { exit }
    printing
' "$ROOT/videokiosk2-installer.sh" >"$TMP/template.sh"
[[ -s "$TMP/template.sh" ]] || { echo "could not extract scheduler"; exit 1; }

cat >"$TMP/bin/mock" <<'EOF'
#!/bin/bash
set -eu
now=$(cat "$CASE_DIR/clock")
case "${0##*/}" in
    date)
        if [[ "$*" == "+%s" ]]; then echo "$now"; else echo "1970-01-01T00:00:00Z"; fi
        ;;
    sleep)
        next=$((now + $1))
        echo "$next" >"$CASE_DIR/clock"
        (( next <= STOP_AT )) || exit 99
        ;;
    curl)
        trigger="first"
        scheduled="1970-01-01T00:01:05+00:00"
        if [[ "$SCENARIO" == superseded ]] && (( now >= 120 )); then
            trigger="second"
            scheduled="1970-01-01T00:03:00+00:00"
        fi
        printf '{"next_restart":{"trigger_id":"%s","restart_at":"%s"}}\n' "$trigger" "$scheduled"
        ;;
    systemctl)
        case "$1" in
            restart)
                echo "$now" >>"$CASE_DIR/restarts"
                if [[ "$SCENARIO" == restart-fails ]]; then exit 1; fi
                ;;
            show)
                if [[ "$SCENARIO" == stopped ]]; then echo 0; else echo 123; fi
                ;;
            *) exit 2 ;;
        esac
        ;;
    pgrep)
        # A VLC process outside this wrapper must not count as playback.
        [[ "$*" == "-P 123 -x vlc" ]] || exit 2
        [[ "$SCENARIO" == healthy || "$SCENARIO" == disabled ]]
        ;;
    logger) : ;;
    *) exit 2 ;;
esac
EOF
chmod +x "$TMP/bin/mock"
for command in date sleep curl systemctl pgrep logger; do
    ln -s mock "$TMP/bin/$command"
done

cat >"$TMP/hooks/tvOn.sh" <<'EOF'
#!/bin/bash
date +%s >>"$CASE_DIR/wakes"
if [[ "$SCENARIO" == slow-wake ]]; then sleep 20; fi
EOF
chmod +x "$TMP/hooks/tvOn.sh"

run_case() {
    local name="$1" minutes="$2" stop_at="$3" status=0
    export CASE_DIR="$TMP/$name" SCENARIO="$name" STOP_AT="$stop_at"
    mkdir -p "$CASE_DIR"
    echo 0 >"$CASE_DIR/clock"
    sed \
        -e "s|__SCHEDULE_URL__|http://schedule.invalid|g" \
        -e "s|__RESTART_DELAY_MINUTES__|$minutes|g" \
        -e "s|__HOOK_DIR__|$TMP/hooks|g" \
        -e "s|/var/lib/videokiosk2|$CASE_DIR/state|g" \
        "$TMP/template.sh" >"$CASE_DIR/scheduler.sh"
    PATH="$TMP/bin:$PATH" bash "$CASE_DIR/scheduler.sh" >"$CASE_DIR/log" 2>&1 || status=$?
    if [[ "$status" != 99 ]]; then
        fail "$name: scheduler exited unexpectedly ($status)"
        cat "$CASE_DIR/log"
    fi
}

expect_times() {
    local file="$1" expected="$2" description="$3" actual
    actual=$(paste -sd, "$CASE_DIR/$file" 2>/dev/null || true)
    if [[ "$actual" == "$expected" ]]; then
        pass "$description"
    else
        fail "$description: expected '$expected', got '$actual'"
        cat "$CASE_DIR/log"
    fi
}

run_case healthy 5 450
expect_times restarts "65" "starts at the scheduled second without waiting five minutes"
expect_times wakes "65" "wakes the TV at the first start"
if [[ "$(cat "$CASE_DIR/state/restart-trigger.id")" == first ]]; then
    pass "records the trigger"
else
    fail "trigger not recorded"
fi

run_case absent 5 450
expect_times restarts "65,365" "retries once after five minutes when this wrapper has no VLC"
expect_times wakes "65,365" "wakes the TV again on retry"

run_case stopped 5 450
expect_times restarts "65,365" "retries when the kiosk service has no main process"

run_case disabled 0 450
expect_times restarts "65" "zero disables retry without delaying the initial start"

run_case slow-wake 5 450
expect_times restarts "65,365" "wake-hook duration does not extend the five-minute interval"

run_case superseded 5 550
expect_times restarts "65,180,480" "a new trigger cancels the old retry and gets its own retry"

run_case restart-fails 5 450
expect_times restarts "65,365" "failed restart commands still get only one delayed retry"

exit "$FAILED"
