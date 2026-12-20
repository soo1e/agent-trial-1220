#!/usr/bin/env bash
# Simulator booted: checks blocked hosts, applies the persona's settings,
# installs and launches the app, then hands the simulator to Claude Code.
set -uo pipefail
: "${UDID:?}"
mkdir -p "results/$PERSONA"
for h in $BLOCK_HOSTS; do
  if curl -s -m 6 -o /dev/null "https://$h/"; then echo "$h reachable: aborting"; exit 1; fi
done
xcrun simctl ui "$UDID" appearance "${THEME:-light}"
xcrun simctl ui "$UDID" content_size "${TEXT_SIZE:-large}"
# Accessibility settings, before the app starts so it reads them at launch
A11Y=""
if [ "${INCREASE_CONTRAST:-false}" = true ]; then
  xcrun simctl ui "$UDID" increase_contrast enabled && A11Y="$A11Y, increase contrast on" \
    || echo "increase_contrast not supported by this Xcode: persona runs without it"
fi
if [ "${REDUCE_MOTION:-false}" = true ]; then
  # simctl ui has no reduce motion setting: the simulator reads this key
  xcrun simctl spawn "$UDID" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true \
    && A11Y="$A11Y, reduce motion on" || echo "Could not set reduce motion: persona runs without it"
fi
if [ -n "${COLOR_FILTER:-}" ]; then
  export COLOR_FILTER
  A11Y="$A11Y, color filter $COLOR_FILTER (your screenshots show the colors as a person with $COLOR_FILTER sees them: report what can only be told apart by color, not the changed colors themselves)"
fi
xcrun simctl location "$UDID" set "$GEO" 2>/dev/null || true
APP=$(find app -maxdepth 2 -name '*.app' -type d | head -1)
xcrun simctl install "$UDID" "$APP" || { echo "install failed"; exit 1; }
# The bundle id inside the app wins: it often differs from the Android package
# (a new Flutter app is com.example.myApp on iOS, com.example.my_app on Android)
BID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist" 2>/dev/null)
if [ -n "$BID" ] && [ "$BID" != "$APP_ID" ]; then echo "Bundle id read from the app (differs from app_id)"; APP_ID=$BID; fi
export APP_ID
case "$APP_ID" in ""|*[!A-Za-z0-9._-]*) echo "::error::invalid bundle id from the app or app_id: refusing to launch it"; exit 1 ;; esac
xcrun simctl launch "$UDID" "$APP_ID"; sleep 8
# First capture stores the screen width in points for gesture.sh, in MAT_TMP: the folder the tester's
# command (/opt/mat/act) gives the tools as RUNNER_TEMP. Claude's own temp files go to CLAUDE_TMP.
# Both are outside results/, where the tester can write.
MAT_TMP=$(mktemp -d); CLAUDE_TMP=$(mktemp -d)
RUNNER_TEMP="$MAT_TMP" python3 scripts/ios/screen.py "$MAT_TMP/warmup" 00 >/dev/null 2>&1 || true
# Optional screen recording, kept in results/ (encrypted like the rest)
REC=""
if [ "${RECORD_VIDEO:-false}" = true ]; then
  mkdir -p "results/$PERSONA/video"
  set -m   # own process group: a background job of a script would ignore the SIGINT that ends the file
  xcrun simctl io "$UDID" recordVideo --codec=h264 --force "results/$PERSONA/video/rec_01.mp4" > "$RUNNER_TEMP/rec.log" 2>&1 &
  REC=$!; set +m; sleep 2
fi
# The agent (another model API if llm_base_url is set)
source scripts/llm_env.sh || exit 1
if [ "$AGENT_CLI" = opencode ]; then   # OpenCode runs the Android testers only, for now (#14)
  echo "::error title=ios testers::model ${MODEL} runs the Android testers only for now: use a Claude or Codex model for ios"
  exit 1
fi
# This copy runs Claude Code only: the other agents would not get the limits below.
if [ "$AGENT_CLI" != claude ] || [ -n "${LLM_BASE_URL:-}" ]; then
  echo "::error title=ios testers::this copy runs Claude Code only (no codex, opencode or llm_base_url)"; exit 1
fi
# The tester's only phone command is /opt/mat/act: root-owned, an absolute path, settings in
# root-owned /opt/mat/conf. A file it writes under results/, or a `cd`, cannot change what runs.
AXE=$(command -v axe)
bash scripts/mat_lock.sh ios "PERSONA=$PERSONA" "APP_ID=$APP_ID" "UDID=$UDID" "MATTMP=$MAT_TMP" \
  "COLOR_FILTER=${COLOR_FILTER:-}" "TOOLPATH=${AXE%/*}:$(dirname "$(command -v python3)")" || exit 1
ALLOWED="Bash(/opt/mat/act:*),Bash(sleep:*),Read(AGENT_BRIEF.md),Read(briefs/**),Read(personas.json),Read(bug_report.md),Read(results/**),Write(./results/**),Edit(./results/**)"
# Commands that show other processes' env (on macOS the scrub below has no process isolation)
DENIED="Bash(ps:*),Bash(pgrep:*),Bash(lsof:*),Bash(sysctl:*),Bash(launchctl:*),Bash(env:*),Bash(printenv:*)"
PROMPT="Read $BRIEF and personas.json, then do the mission until the final report. PERSONA=$PERSONA PLATFORM=ios APP_ID=$APP_ID. Device: $DEVICE, text size ${TEXT_SIZE:-large}, theme ${THEME:-light}${A11Y}, language $LOCALE. The simulator is already booted and the tools find it on their own (UDID is set): use the commands of the brief directly. Report anything that does not fit this screen (cut text, off-screen buttons, under the notch or home bar, broken layout)."
# Claude starts with a short env (no other key); SUBPROCESS_ENV_SCRUB keeps its token out of the
# commands it runs.
env -i PATH="$PATH" HOME="$HOME" LANG=en_US.UTF-8 CI=true TMPDIR="$CLAUDE_TMP" \
  CLAUDE_CODE_OAUTH_TOKEN="${CLAUDE_CODE_OAUTH_TOKEN:-}" CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1 \
  CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 FORCE_PROMPT_CACHING_5M="${FORCE_PROMPT_CACHING_5M:-1}" \
  claude -p "$PROMPT" \
    --model "${MODEL:-sonnet}" --max-turns 400 --output-format json \
    --tools "$AGENT_TOOLS" --system-prompt "$AGENT_SYSTEM_PROMPT" --allowedTools "$ALLOWED" --disallowedTools "$DENIED" \
    > results/agent-output.json 2> results/agent-errors.txt
CODE=$?
# From here no key: what runs next is the root-owned copy, in a fresh env
unset CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_API_KEY LLM_API_KEY OPENAI_API_KEY
env -i PATH="$PATH" HOME="$HOME" GITHUB_ACTIONS="${GITHUB_ACTIONS:-}" GITHUB_STEP_SUMMARY="${GITHUB_STEP_SUMMARY:-}" AGENT_CLI=claude \
  "$(sed -n 's/^PY=//p' /opt/mat/conf)" -I -X utf8 /opt/mat/pyrun.py /opt/mat/scripts/agent_status.py \
  results/agent-output.json results/agent-errors.txt "$PERSONA" || true
if [ -n "$REC" ]; then
  kill -INT "$REC" 2>/dev/null
  for _ in $(seq 1 30); do kill -0 "$REC" 2>/dev/null || break; sleep 1; done
  cat "$RUNNER_TEMP/rec.log"; ls -l "results/$PERSONA/video"
fi
echo "Agent finished (exit $CODE), $(ls "results/$PERSONA" | wc -l) files"
