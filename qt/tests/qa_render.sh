#!/usr/bin/env bash
# Headless QA gate for the Qt shell: unit tests plus offscreen renders of
# both themes; fails loudly on any QML TypeError, QColor assignment failure
# or QThread teardown warning. Run:  qt/tests/qa_render.sh
#
# Env overrides: FENGRID_QA_DATA (data dir with a prepared library.db),
# FENGRID_QA_DELAY (screenshot delay ms).
set -u
cd "$(dirname "$0")/.."   # qt/
PY=".venv/bin/python"
DATA="${FENGRID_QA_DATA:-/tmp/fengrid-qa}"
DELAY="${FENGRID_QA_DELAY:-5000}"
fail=0

echo "== pytest =="
# Watchdog (#172): pytest-timeout (ini default: 120 s/test, thread method)
# dumps all thread stacks naming a hung test. The outer `timeout` is the
# belt-and-braces guard for a stall the watchdog itself cannot fire in
# (e.g. the hang happens before pytest even starts). 1800 s = 15x the
# gate's normal full-suite runtime; a hit means the run was EATEN, not slow.
t0=$(date +%s)
timeout -k 30 1800 "$PY" -m pytest -q || {
    rc=$?
    if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then
        echo "pytest KILLED by gate watchdog after $(( $(date +%s) - t0 ))s" \
            "(exit $rc) — check the last '-- Timeout --' dump above for the hung test;" \
            "if none printed, rerun with: .venv/bin/python -m pytest -v --tb=short"
    fi
    fail=1
}
echo "pytest: $(( $(date +%s) - t0 ))s"

for theme in dark light; do
    log="/tmp/fengrid-qa-$theme.log"
    png="/tmp/fengrid-qa-$theme.png"
    echo "== render($theme) =="
    QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software XDG_DATA_HOME="$DATA" \
        "$PY" -m fengrid --screenshot "$png" --theme "$theme" \
        --shot-delay "$DELAY" >"$log" 2>&1
    if [ ! -s "$png" ]; then
        echo "render($theme): no PNG produced"
        tail -n 5 "$log"
        fail=1
        continue
    fi
    n=$(grep -cE "TypeError|Unable to assign|QThread" "$log" || true)
    if [ "$n" -ne 0 ]; then
        echo "render($theme): $n QML/thread errors:"
        grep -E "TypeError|Unable to assign|QThread" "$log" \
            | sort | uniq -c | sort -rn | head -5
        fail=1
    else
        echo "render($theme): clean -> $png"
    fi
done
exit $fail
