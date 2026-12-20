#!/usr/bin/env bash
# Run by scripts/<platform>/run_agent.sh BEFORE the agent starts, from the workspace.
# Copies the tester's only command (/opt/mat/act), the code it runs (/opt/mat/scripts, the
# Pillow it imports) and its settings (/opt/mat/conf) to root-owned, read-only places: the
# agent's allowed command is an absolute path, so a file the agent writes under results/, or a
# `cd`, cannot change what runs. The agent has no sudo, chmod or shell among its allowed commands.
# Usage: bash scripts/mat_lock.sh android|ios KEY=VALUE...
set -euo pipefail
P=${1:-}; shift || true
case "$P" in android|ios) ;; *) echo "::error::mat_lock: platform android or ios"; exit 1 ;; esac
if [ -e /opt/mat ]; then echo "::error::mat_lock: /opt/mat already exists"; exit 1; fi
PY=$(command -v python3)
PILDIR=$("$PY" -c 'import os, PIL; print(os.path.dirname(PIL.__file__))')
CONF=$(mktemp)
{ printf 'WORK=%s\nPY=%s\nHOME0=%s\n' "$PWD" "$PY" "$HOME"; for kv in "$@"; do printf '%s\n' "$kv"; done; } > "$CONF"
while IFS= read -r line; do
  k=${line%%=*}; v=${line#*=}
  case "$k" in WORK|PY|HOME0|PERSONA|APP_ID|ADB|UDID|MATTMP|COLOR_FILTER|TOOLPATH|ACTION_LOG) ;;
    *) echo "::error::mat_lock: unexpected setting"; exit 1 ;; esac
  case "$v" in *[!A-Za-z0-9._/:@+-]*) echo "::error::mat_lock: unexpected character in $k"; exit 1 ;; esac
done < "$CONF"
sudo install -d -o root -g 0 -m 0755 /opt/mat /opt/mat/pylib
sudo cp -R scripts /opt/mat/scripts
sudo cp -R "$PILDIR" /opt/mat/pylib/PIL
if [ -d "$PILDIR/../pillow.libs" ]; then sudo cp -R "$PILDIR/../pillow.libs" /opt/mat/pylib/pillow.libs; fi
sudo install -o root -g 0 -m 0755 "scripts/$P/act.sh" /opt/mat/act
sudo install -o root -g 0 -m 0644 scripts/mat_pyrun.py /opt/mat/pyrun.py
sudo install -o root -g 0 -m 0644 "$CONF" /opt/mat/conf
sudo chown -R root:0 /opt/mat
sudo chmod -R u+rwX,go+rX,go-w /opt/mat
BAD=$(find /opt/mat \( ! -user root -o -perm -0020 -o -perm -0002 \) -print | head -1)
if [ -n "$BAD" ] || [ -w /opt/mat ] || [ -w /opt/mat/act ] || [ -w /opt/mat/conf ] || [ -w /opt/mat/scripts ]; then
  echo "::error::mat_lock: /opt/mat is not root-owned and read-only"; exit 1
fi
echo "mat_lock: /opt/mat ready ($P)"
