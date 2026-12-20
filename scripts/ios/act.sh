#!/bin/bash -p
# The iOS tester's only command, installed root-owned at /opt/mat/act by scripts/mat_lock.sh.
# Every argument is checked; it runs only root-owned copies under /opt/mat, with settings read
# from root-owned /opt/mat/conf (not from the caller's env or folder), in a fresh env.
# Error lines never repeat the arguments.
set -u
PATH=/usr/bin:/bin:/usr/sbin:/sbin
no() { echo "refused: $1. Use: see NN | tap X Y | long-press X Y | swipe X1 Y1 X2 Y2 | scroll down|up | back | dismiss-sheet | enter | home | open | relaunch | type TEXT"; exit 2; }
num() { case "$1" in ""|*[!0-9]*) return 1 ;; esac; [ "${#1}" -le 4 ]; }
while IFS= read -r line; do
  k=${line%%=*}
  case "$k" in WORK|PY|HOME0|PERSONA|APP_ID|UDID|MATTMP|COLOR_FILTER|TOOLPATH) printf -v "C_$k" '%s' "${line#*=}" ;; esac
done < /opt/mat/conf
for k in WORK PY HOME0 PERSONA APP_ID UDID MATTMP TOOLPATH; do v="C_$k"; [ -n "${!v:-}" ] || no "setup incomplete"; done
cd "$C_WORK" || no "setup incomplete"
cl() { env -i PATH="$C_TOOLPATH:/usr/bin:/bin:/usr/sbin:/sbin" HOME="$C_HOME0" PYTHONNOUSERSITE=1 PYTHONSAFEPATH=1 \
  UDID="$C_UDID" APP_ID="$C_APP_ID" COLOR_FILTER="${C_COLOR_FILTER:-}" RUNNER_TEMP="$C_MATTMP" TMPDIR="$C_MATTMP" "$@"; }
py() { cl "$C_PY" -I -X utf8 /opt/mat/pyrun.py "$@"; }
g() { cl /bin/bash /opt/mat/scripts/ios/gesture.sh "$@"; }
cmd=${1:-}; [ $# -gt 0 ] && shift
case "$cmd" in
  see)
    [ $# -eq 1 ] || no "see takes one number"
    case "$1" in [0-9][0-9]|[0-9][0-9][0-9]) ;; *) no "see takes a number of 2 or 3 digits" ;; esac
    py /opt/mat/scripts/ios/screen.py "$C_WORK/results/$C_PERSONA" "$1" ;;
  tap|long-press)
    [ $# -eq 2 ] && num "$1" && num "$2" || no "$cmd takes two numbers"
    g "$cmd" "$1" "$2" ;;
  swipe)
    [ $# -eq 4 ] || no "swipe takes four numbers"
    for a in "$@"; do num "$a" || no "swipe takes numbers"; done
    g swipe "$1" "$2" "$3" "$4" ;;
  scroll)
    [ $# -eq 1 ] && { [ "$1" = down ] || [ "$1" = up ]; } || no "scroll takes down or up"
    g scroll "$1" ;;
  back|dismiss-sheet|enter|home|open|relaunch)
    [ $# -eq 0 ] || no "$cmd takes nothing"
    g "$cmd" ;;
  type)
    [ $# -eq 1 ] || no "type takes one quoted text"
    [ "${#1}" -le 600 ] || no "the text is too long"
    # A tester has no reason to type a key: refuse what looks like one
    if printf '%s' "$1" | grep -qE 'sk-ant|github_pat_|gh[pousr]_|-----BEGIN|[A-Za-z0-9_-]{40}'; then no "this text looks like a key"; fi
    py /opt/mat/scripts/ios/type.py "$1" ;;
  *) no "unknown command" ;;
esac
