#!/bin/bash -p
# The Android tester's only command, installed root-owned at /opt/mat/act by scripts/mat_lock.sh.
# Every argument is checked; it runs only root-owned copies under /opt/mat, with settings read
# from root-owned /opt/mat/conf (not from the caller's env or folder), in a fresh env. No `adb
# push/pull/forward/reverse`, no `adb shell <anything>`. Error lines never repeat the arguments.
set -u
PATH=/usr/bin:/bin:/usr/sbin:/sbin
no() { echo "refused: $1. Use: see NN | tap X Y | swipe X1 Y1 X2 Y2 [MS] | back | enter | relaunch | type TEXT"; exit 2; }
num() { case "$1" in ""|*[!0-9]*) return 1 ;; esac; [ "${#1}" -le 4 ]; }
while IFS= read -r line; do
  k=${line%%=*}
  case "$k" in WORK|PY|HOME0|PERSONA|APP_ID|ADB|MATTMP|COLOR_FILTER|TOOLPATH|ACTION_LOG) printf -v "C_$k" '%s' "${line#*=}" ;; esac
done < /opt/mat/conf
for k in WORK PY HOME0 PERSONA APP_ID ADB MATTMP TOOLPATH; do v="C_$k"; [ -n "${!v:-}" ] || no "setup incomplete"; done
cd "$C_WORK" || no "setup incomplete"
SHIM=/opt/mat/scripts/android/shim
cl() { env -i PATH="$SHIM:$C_TOOLPATH:/usr/bin:/bin:/usr/sbin:/sbin" HOME="$C_HOME0" PYTHONNOUSERSITE=1 PYTHONSAFEPATH=1 \
  PERSONA="$C_PERSONA" APP_ID="$C_APP_ID" ECR_REAL_ADB="$C_ADB" ECR_ACTION_LOG="${C_ACTION_LOG:-}" \
  COLOR_FILTER="${C_COLOR_FILTER:-}" RUNNER_TEMP="$C_MATTMP" TMPDIR="$C_MATTMP" "$@"; }
py() { cl "$C_PY" -I -X utf8 /opt/mat/pyrun.py "$@"; }
adb() { cl /bin/bash "$SHIM/adb" "$@"; }
cmd=${1:-}; [ $# -gt 0 ] && shift
case "$cmd" in
  see)
    [ $# -eq 1 ] || no "see takes one number"
    case "$1" in [0-9][0-9]|[0-9][0-9][0-9]) ;; *) no "see takes a number of 2 or 3 digits" ;; esac
    py /opt/mat/scripts/android/screen.py "$C_WORK/results/$C_PERSONA" "$1" ;;
  tap)
    [ $# -eq 2 ] && num "$1" && num "$2" || no "tap takes two numbers"
    adb shell input tap "$1" "$2" ;;
  swipe)
    { [ $# -eq 4 ] || [ $# -eq 5 ]; } || no "swipe takes four or five numbers"
    for a in "$@"; do num "$a" || no "swipe takes numbers"; done
    ms=${5:-400}; [ "$ms" -ge 1 ] && [ "$ms" -le 5000 ] || no "swipe time is 1 to 5000 ms"
    adb shell input swipe "$1" "$2" "$3" "$4" "$ms" ;;
  back)
    [ $# -eq 0 ] || no "back takes nothing"
    adb shell input keyevent KEYCODE_BACK ;;
  enter)
    [ $# -eq 0 ] || no "enter takes nothing"
    adb shell input keyevent KEYCODE_ENTER ;;
  relaunch)
    [ $# -eq 0 ] || no "relaunch takes nothing"
    adb shell am force-stop "$C_APP_ID"
    adb shell monkey -p "$C_APP_ID" -c android.intent.category.LAUNCHER 1 ;;
  type)
    [ $# -eq 1 ] || no "type takes one quoted text"
    [ "${#1}" -le 200 ] || no "type takes at most 200 characters"
    # A tester has no reason to type a key: refuse what looks like one
    if printf '%s' "$1" | grep -qE 'sk-ant|github_pat_|gh[pousr]_|-----BEGIN|[A-Za-z0-9_-]{40}'; then no "this text looks like a key"; fi
    py /opt/mat/scripts/android/type.py "$1" ;;
  *) no "unknown command" ;;
esac
