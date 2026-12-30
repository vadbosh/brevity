#!/usr/bin/env bash
# tests/test_install.sh — install.sh, lib/wire.py and uninstall.sh.
#
#   bash tests/test_install.sh       every case, then a summary
#   bash tests/test_install.sh -q    failures and the summary only
#
# HOME is a temporary directory for every case: nothing here touches the real
# configuration. An installer bug is invisible on the run that introduces it
# and obvious on the second, so the install runs twice and the configs are
# compared.
# check() evals its condition later, so single quotes are on purpose.
# shellcheck disable=SC2016,SC2034,SC2119,SC2120
set -uo pipefail

SRC="$(cd "$(dirname "$0")/.." && pwd)"
QUIET=0
[ "${1:-}" = "-q" ] && QUIET=1
TMP="$(mktemp -d)"
trap 'rm -r "$TMP"' EXIT
export PYTHONDONTWRITEBYTECODE=1
unset CLAUDE_CODE_ENTRYPOINT  # the hook reads it; the suite may run inside claude -p

pass=0
fail=0
ok() { pass=$((pass + 1)); [ "$QUIET" -eq 1 ] || printf '  ok    %s\n' "$1"; }
no() { fail=$((fail + 1)); printf '  FAIL  %s — %s\n' "$1" "$2"; }
check() { if eval "$2"; then ok "$1"; else no "$1" "$2"; fi; }

H="$TMP/home"
fresh() {
    [ -d "$H" ] && rm -r "$H"
    mkdir -p "$H/.claude" "$H/.codex" "$H/.config/opencode/plugins" "$H/.local/bin"
    # A foreign hook on the same event must survive install and uninstall.
    printf '%s\n' '{"hooks":{"UserPromptSubmit":[{"matcher":"","hooks":[{"type":"command","command":"/x/other-hook"}]}]}}' > "$H/.claude/settings.json"
    cp "$H/.claude/settings.json" "$H/.codex/hooks.json"
    printf '%s\n' '{"instructions":["~/.config/opencode/instructions/other.md"]}' > "$H/.config/opencode/opencode.json"
    printf '@/elsewhere/other.md\n' > "$H/.codex/AGENTS.md"
}
inst()   { HOME="$H" XDG_STATE_HOME='' bash "$SRC/install.sh" "$@" > "$TMP/out" 2>&1; }
uninst() { HOME="$H" XDG_STATE_HOME='' bash "$SRC/uninstall.sh" "$@" > "$TMP/out" 2>&1; }
ours()   { jq '[.hooks.UserPromptSubmit[]?.hooks[]? | select(.command | endswith("/brevity-nudge"))] | length' "$1"; }
others() { jq '[.hooks.UserPromptSubmit[]?.hooks[]? | select(.command == "/x/other-hook")] | length' "$1"; }

echo "── install ──"
fresh
inst; rc=$?
check "install exits 0" '[ "$rc" -eq 0 ]'
check "verify step passed" 'grep -q "ok — brevity-nudge prints the hook JSON" "$TMP/out"'
for f in .local/bin/brevity-nudge .local/bin/brevity-stats .claude/rules/brevity.md .codex/memories/brevity.md \
         .config/opencode/instructions/brevity.md .config/opencode/plugins/brevity-nudge.ts; do
    check "installed $f" '[ -f "$H/$f" ]'
done
check "claude: one brevity-nudge hook"  '[ "$(ours "$H/.claude/settings.json")" -eq 1 ]'
check "codex: one brevity-nudge hook"   '[ "$(ours "$H/.codex/hooks.json")" -eq 1 ]'
check "claude: foreign hook kept"       '[ "$(others "$H/.claude/settings.json")" -eq 1 ]'
check "codex: our hook appended after the foreign one" \
      '[ "$(jq -r ".hooks.UserPromptSubmit[1].hooks[0].command" "$H/.codex/hooks.json")" = "$H/.local/bin/brevity-nudge" ]'
check "codex: AGENTS.md names the rule" 'grep -qx "@$H/.codex/memories/brevity.md" "$H/.codex/AGENTS.md"'
check "codex: AGENTS.md keeps its line" 'grep -qx "@/elsewhere/other.md" "$H/.codex/AGENTS.md"'
check "opencode: rule listed once" \
      '[ "$(jq "[.instructions[] | select(. == \"~/.config/opencode/instructions/brevity.md\")] | length" "$H/.config/opencode/opencode.json")" -eq 1 ]'

echo "── second install changes nothing ──"
for f in .claude/settings.json .codex/hooks.json .config/opencode/opencode.json .codex/AGENTS.md; do cp "$H/$f" "$TMP/$(basename "$f").1"; done
inst
for f in .claude/settings.json .codex/hooks.json .config/opencode/opencode.json .codex/AGENTS.md; do
    check "unchanged: $f" 'cmp -s "$H/$f" "$TMP/$(basename "$f").1"'
done
check "second run reports already current" 'grep -q "= already current" "$TMP/out"'

echo "── a symlink is replaced by a copy ──"
rm "$H/.local/bin/brevity-nudge"; ln -s /nonexistent/brevity-nudge "$H/.local/bin/brevity-nudge"
inst
check "brevity-nudge is a regular file" '[ -f "$H/.local/bin/brevity-nudge" ] && [ ! -L "$H/.local/bin/brevity-nudge" ]'

echo "── dry run writes nothing ──"
fresh
inst --dry-run
check "dry run: no binary" '[ ! -e "$H/.local/bin/brevity-nudge" ]'
check "dry run: settings.json untouched" '[ "$(ours "$H/.claude/settings.json")" -eq 0 ]'

echo "── uninstall ──"
fresh; inst; uninst; rc=$?
check "uninstall exits 0" '[ "$rc" -eq 0 ]'
check "claude: our hook gone"        '[ "$(ours "$H/.claude/settings.json")" -eq 0 ]'
check "codex: our hook gone"         '[ "$(ours "$H/.codex/hooks.json")" -eq 0 ]'
check "claude: foreign hook kept"    '[ "$(others "$H/.claude/settings.json")" -eq 1 ]'
check "codex: AGENTS.md line gone"   '! grep -q "brevity.md" "$H/.codex/AGENTS.md"'
check "opencode: rule unlisted, other kept" \
      '[ "$(jq -c .instructions "$H/.config/opencode/opencode.json")" = "[\"~/.config/opencode/instructions/other.md\"]" ]'
for f in .local/bin/brevity-nudge .local/bin/brevity-stats .claude/rules/brevity.md .config/opencode/plugins/brevity-nudge.ts; do
    check "removed $f" '[ ! -e "$H/$f" ]'
done

echo "── brevity-nudge ──"
check "JSON parses, event is UserPromptSubmit" \
      '[ "$("$SRC/bin/brevity-nudge" </dev/null | jq -r .hookSpecificOutput.hookEventName)" = UserPromptSubmit ]'
check "--text prints the bare line" '"$SRC/bin/brevity-nudge" --text </dev/null | grep -q "^Brevity (rules/brevity.md):"'

echo "── brevity-nudge: A/B test ──"
S="$TMP/state"
nudge() { XDG_STATE_HOME="$S" "$SRC/bin/brevity-nudge" "$@"; }
ctrl=0; ramp_at=0
for i in $(seq 1 200); do
    [ -z "$(printf '{"session_id":"s-%d","transcript_path":"/t/%d.jsonl"}' "$i" "$i" | nudge)" ] && ctrl=$((ctrl + 1))
    [ "$ramp_at" -eq 0 ] && [ "$ctrl" -ge 10 ] && ramp_at=$i
done
# 50 % until 10 control sessions (about 20 sessions), then 20 %.
check "10 control sessions within 35 sessions at 50 % (took $ramp_at)" '[ "$ramp_at" -ge 10 ] && [ "$ramp_at" -le 35 ]'
loglines=$(wc -l < "$S/brevity/ab.jsonl")
after=$(( (ctrl - 10) * 100 / (200 - ramp_at) ))
check "about 20 % control after that ($after %)" '[ "$after" -ge 10 ] && [ "$after" -le 30 ]'
# A session made control by the 50 % rule (20 <= hash % 100 < 50) stays control.
hpct() { printf '%s' "$1" | sha256sum | cut -c1-8 | { read -r h; echo $((16#$h % 100)); }; }
rid=""
for i in $(seq 1 "$ramp_at"); do p=$(hpct "s-$i"); [ "$p" -ge 20 ] && [ "$p" -lt 50 ] && { rid="s-$i"; break; }; done
check "a session in the 50 % band keeps control after the threshold ($rid)" \
      '[ -n "$rid" ] && [ -z "$(printf "{\"session_id\":\"%s\"}" "$rid" | nudge)" ]'
check "a new session in that band is treat after the threshold" \
      'for i in $(seq 1000 1100); do p=$(hpct "n-$i"); [ "$p" -ge 20 ] && [ "$p" -lt 50 ] && break; done; [ -n "$(printf "{\"session_id\":\"n-%s\"}" "$i" | nudge)" ]'
check "one log line per prompt" '[ "$loglines" -eq 200 ]'
check "log line has session, arm, transcript" \
      '[ "$(head -1 "$S/brevity/ab.jsonl" | jq -r "[.session_id, .arm, .transcript_path] | join(\" \")")" = "s-1 control /t/1.jsonl" ]'
cid="$(jq -r 'select(.arm == "control") | .session_id' "$S/brevity/ab.jsonl" | head -1)"
check "a control session stays control" '[ -z "$(printf "{\"session_id\":\"%s\"}" "$cid" | nudge)" ]'
check "BREVITY_AB=off: control session gets the line" \
      'printf "{\"session_id\":\"%s\"}" "$cid" | BREVITY_AB=off nudge | jq -e .hookSpecificOutput.additionalContext >/dev/null'
check "BREVITY_AB=off: nothing logged" '[ "$(wc -l < "$S/brevity/ab.jsonl")" -eq $((loglines + 3)) ]'
check "payload that is not JSON: the line, no failure" 'echo "not json" | nudge | jq -e .hookSpecificOutput >/dev/null'
check "--text is never control" '[ -n "$(printf "{\"session_id\":\"%s\"}" "$cid" | nudge --text)" ]'

echo "── brevity-nudge: scripted sessions, the control count ──"
S3="$TMP/state3"; B3="$S3/brevity"; mkdir -p "$B3"
n3() { XDG_STATE_HOME="$S3" "$SRC/bin/brevity-nudge"; }
band() { local i=$1 p; while p=$(hpct "$2-$i"); [ "$p" -lt "$3" ] || [ "$p" -ge "$4" ]; do i=$((i + 1)); done; echo "$2-$i"; }
cs="$(band 1 c 0 20)"  # an id that is control at any percentage
pl() { printf '{"session_id":"%s","transcript_path":"%s"}' "$1" "${2:-}"; }
check "claude -p: the line, no log entry" \
      '[ -n "$(pl "$cs" | CLAUDE_CODE_ENTRYPOINT=sdk-cli n3)" ] && [ ! -e "$B3/ab.jsonl" ]'
echo '{"type":"session_meta","payload":{"id":"x","source":"exec"}}' > "$TMP/cx-exec.jsonl"
echo '{"type":"session_meta","payload":{"id":"x","source":"cli"}}' > "$TMP/cx-cli.jsonl"
check "codex exec: the line, no log entry" '[ -n "$(pl "$cs" "$TMP/cx-exec.jsonl" | n3)" ] && [ ! -e "$B3/ab.jsonl" ]'
check "a Codex a person runs is in the test, whatever it inherits" \
      '[ -z "$(pl "$cs" "$TMP/cx-cli.jsonl" | CLAUDE_CODE_ENTRYPOINT=sdk-cli n3)" ] && [ "$(wc -l < "$B3/ab.jsonl")" -eq 1 ]'
check "a logged session stays in the test when a script resumes it" \
      '[ -z "$(pl "$cs" | CLAUDE_CODE_ENTRYPOINT=sdk-cli n3)" ] && [ "$(wc -l < "$B3/ab.jsonl")" -eq 2 ]'
for i in $(seq 1 12); do printf '{"ts":"2026-12-08T00:00:00Z","session_id":"old-%d","arm":"control"}\n' "$i"; done >> "$B3/ab.jsonl"
b1="$(band 1 b 20 50)"; b2="$(band "$((${b1#b-} + 1))" b 20 50)"; b3="$(band "$((${b2#b-} + 1))" b 20 50)"
check "12 control sessions in the log, no report: 20 %" '[ -n "$(pl "$b1" | n3)" ]'
echo '{"agents":{"claude":{"compared":{"control":9}}}}' > "$B3/stats.json"
check "only 9 of them compared: back to 50 %" '[ -z "$(pl "$b2" | n3)" ]'
echo '{"agents":{"claude":{"compared":{"control":10}}}}' > "$B3/stats.json"
check "10 compared: 20 %" '[ -n "$(pl "$b3" | n3)" ]'

echo "── brevity-stats ──"
# Known numbers. Claude treat session T1: turn 1 = message a (100, written
# twice, as Claude Code does), turn 2 = b (50) + c (30); a tool result and a
# sidechain message do not count. Claude control session C1: one turn of 300.
# Codex control session X1, found by its file name: one turn, two calls, 100.
mkdir -p "$TMP/tr" "$H/.codex/sessions/2026/12/08"
a() { printf '{"type":"assistant","message":{"id":"%s","model":"m","usage":{"output_tokens":%d}}%s}\n' "$1" "$2" "${3:-}"; }
u='{"type":"user","message":{"content":"question"}}'
# at MM:SS is a timestamp field, up MM:SS a prompt with one, treat ID FILE MM:SS...
# the log lines of a treat session, one per reminder.
at() { printf ',"timestamp":"2026-12-08T00:%s.500Z"' "$1"; }
up() { printf '{"type":"user","message":{"content":"question"}%s}\n' "$(at "$1")"; }
treat() { local id=$1 f=$2 t; shift 2; for t; do printf '{"ts":"2026-12-08T00:%sZ","session_id":"%s","arm":"treat","transcript_path":"%s"}\n' "$t" "$id" "$f"; done; }
{ up 00:00; a a 100 "$(at 00:05)"; a a 100 "$(at 00:05)"; echo '{"type":"user","message":{"content":[{"type":"tool_result"}]}}'
  up 01:00; a b 50 "$(at 01:05)"; a c 30 "$(at 01:10)"; a z 999 ',"isSidechain":true'; } > "$TMP/tr/T1.jsonl"
{ echo "$u"; a d 300; } > "$TMP/tr/C1.jsonl"
X="$H/.codex/sessions/2026/12/08/rollout-2026-12-08T00-00-00-X1.jsonl"
{ echo '{"type":"session_meta","payload":{"id":"X1"}}'
  echo '{"type":"token_usage_record","payload":{"thread_id":"X1","turn_id":"t1","usage":{"output_tokens":40}}}'
  echo '{"type":"token_usage_record","payload":{"thread_id":"X1","turn_id":"t1","usage":{"output_tokens":60}}}'
  echo '{"type":"token_usage_record","payload":{"thread_id":"SUB","turn_id":"t9","usage":{"output_tokens":7}}}'; } > "$X"
{ treat T1 "$TMP/tr/T1.jsonl" 00:00 01:00
  printf '{"ts":"2026-12-08T00:00:00Z","session_id":"C1","arm":"control","transcript_path":"%s"}\n' "$TMP/tr/C1.jsonl"
  echo '{"ts":"2026-12-08T00:00:00Z","session_id":"X1","arm":"control","transcript_path":null}'
  echo '{"ts":"2026-12-07T00:00:00Z","session_id":"M1","arm":"treat"}'
  echo '{"ts":"2026-12-07T00:00:01Z","session_id":"M1","arm":"control"}'
  echo 'garbage'; } > "$TMP/ab.jsonl"
stats() { HOME="$H" "$SRC/bin/brevity-stats" --log "$TMP/ab.jsonl" --line-tokens 10 "$@"; }
stats --json > "$TMP/stats.json"; rc=$?
check "stats exits 0" '[ "$rc" -eq 0 ]'
sj() { jq -r "$1" "$TMP/stats.json"; }
# Overhead of T1: 10 * (2 + 0.1 * 2) / 5 + 10 * (2 + 0.1 * 1) / 5 = 8.6 over 2 turns.
check "claude treat: output/turn 90"    '[ "$(sj .agents.claude.treat.output_per_turn_median)" = 90 ]'
check "claude treat: overhead/turn 4.3" '[ "$(sj .agents.claude.treat.overhead_per_turn_median)" = 4.3 ]'
check "claude treat: 2 turns"           '[ "$(sj .agents.claude.treat.turns)" = 2 ]'
check "claude control: cost/turn 300"   '[ "$(sj .agents.claude.control.cost_per_turn_median)" = 300 ]'
# T1 costs 94.3 a turn, C1 300: 1 - 94.3 / 300 = 68.6 %.
check "claude net saving 68.6 %"        '[ "$(sj .agents.claude.net_saving_pct)" = 68.6 ]'
check "codex found by file name, subagent dropped" '[ "$(sj .agents.codex.control.output_per_turn_median)" = 100 ]'
# Q1: T1 with a message sent mid-turn at 01:07, so one more reminder read by one
# call (10 * 2 / 5 = 4), and one at 02:00 no call ever read: 12.6 over 2 turns.
treat Q1 "$TMP/tr/T1.jsonl" 00:00 01:00 01:07 02:00 > "$TMP/abq.jsonl"
check "a reminder per log line, not per turn; none billed without a call" \
      '[ "$(HOME="$H" "$SRC/bin/brevity-stats" --log "$TMP/abq.jsonl" --line-tokens 10 --json | jq -c "[.agents.claude.treat | .turns, .overhead_per_turn_median]")" = "[2,6.3]" ]'
check "session with both arms skipped"  '[ "$(sj .skipped.both_arms)" = 1 ]'
check "few sessions: not enough"        '[ "$(sj .agents.claude.enough)" = false ]'
stats --since 2026-12-09 --json > "$TMP/stats.json"
check "--since filters sessions out"    '[ "$(sj ".agents | length")" = 0 ]'
check "text report names the arms"     'stats | grep -q "net saving: 68.6 %"'
stats --json > "$TMP/stats.json"
check "the label counts sessions while data is short" '[ "$(sj .hud)" = "brev: collecting 2/20" ]'
stats --write-cache "$TMP/cache/stats.json" > "$TMP/out"
check "--write-cache writes the JSON, prints only the path" \
      '[ "$(jq -r .hud "$TMP/cache/stats.json")" = "brev: collecting 2/20" ] && [ "$(cat "$TMP/out")" = "wrote $TMP/cache/stats.json" ]'
# Ten sessions a group: T1 and C1 copied, the same numbers in each.
for i in $(seq 1 10); do
    cp "$TMP/tr/T1.jsonl" "$TMP/tr/T1-$i.jsonl"; cp "$TMP/tr/C1.jsonl" "$TMP/tr/C1-$i.jsonl"
    treat "T1-$i" "$TMP/tr/T1-$i.jsonl" 00:00 01:00
    printf '{"ts":"2026-12-08T00:00:00Z","session_id":"C1-%d","arm":"control","transcript_path":"%s"}\n' "$i" "$TMP/tr/C1-$i.jsonl"
done > "$TMP/ab.jsonl"
stats --json > "$TMP/stats.json"
# 94.3 against 300 a turn: the reminder's arm costs 69 % less.
check "enough data: the label shows the change and its interval" '[ "$(sj .hud)" = "brev: −69%" ]'
# Control half 300, half 90 a turn: 164 on the log scale against 94.3, chance p > 0.01.
for i in $(seq 1 5); do
    printf '{"ts":"2026-12-08T00:00:00Z","session_id":"C1-%d","arm":"control","transcript_path":"%s"}\n' "$i" "$TMP/tr/T1-$i.jsonl"
done > "$TMP/ab2.jsonl"
grep -v '"C1-[1-5]"' "$TMP/ab.jsonl" >> "$TMP/ab2.jsonl"
HOME="$H" "$SRC/bin/brevity-stats" --log "$TMP/ab2.jsonl" --line-tokens 10 --json > "$TMP/stats.json"
check "p over 0.01: the estimate, marked not proven" '[ "$(sj .hud)" = "brev: −43%?" ] && [ "$(sj .agents.claude.proven)" = false ]'

echo "── brevity-stats: like with like ──"
# Scripted runs are left out; a session is compared only with the same model
# and length. S1: claude -p. L1: 10 turns, no control of that length. O1: another
# model. X2: codex exec.
ep() { printf '{"type":"user","entrypoint":"%s","message":{"content":"question"}}\n' "$1"; }
{ ep sdk-cli; a s1 1; } > "$TMP/tr/S1.jsonl"
{ ep cli; a i1 300; } > "$TMP/tr/I1.jsonl"
for i in $(seq 1 10); do echo "$u"; a "l$i" 5; done > "$TMP/tr/L1.jsonl"
{ echo "$u"; a o1 5 | sed 's/"model":"m"/"model":"other"/'; } > "$TMP/tr/O1.jsonl"
{ echo '{"type":"session_meta","payload":{"id":"X2","source":"exec"}}'
  echo '{"type":"token_usage_record","payload":{"thread_id":"X2","turn_id":"t1","usage":{"output_tokens":9}}}'; } > "$TMP/tr/X2.jsonl"
{ treat T1 "$TMP/tr/T1.jsonl" 00:00 01:00; treat L1 "$TMP/tr/L1.jsonl" 00:00; treat O1 "$TMP/tr/O1.jsonl" 00:00
  treat S1 "$TMP/tr/S1.jsonl" 00:00; treat X2 "$TMP/tr/X2.jsonl" 00:00
  treat I1 "$TMP/tr/I1.jsonl" 00:00 | sed 's/"treat"/"control"/'; } > "$TMP/ab5.jsonl"
HOME="$H" "$SRC/bin/brevity-stats" --log "$TMP/ab5.jsonl" --line-tokens 10 --json > "$TMP/stats.json"
check "claude -p and codex exec are skipped as scripted" '[ "$(sj .skipped.scripted)" = 2 ] && [ "$(sj ".agents | keys | join(\",\")")" = claude ]'
check "only the same model and length are compared" \
      '[ "$(sj ".agents.claude | [.treat.sessions, .compared.control, .compared.treat] | join(\" \")")" = "3 1 1" ]'
check "one group, and its saving is the result" \
      '[ "$(sj ".agents.claude | [(.groups | length), (.groups[0].saving_pct == .net_saving_pct)] | join(\" \")")" = "1 true" ]'

echo "── brevity-stats: the session cache ──"
mkdir -p "$TMP/sc"; cp "$TMP/ab5.jsonl" "$TMP/sc/ab.jsonl"
sc() { HOME="$H" "$SRC/bin/brevity-stats" --log "$TMP/sc/ab.jsonl" --line-tokens "${1:-10}" --json | jq -S 'del(.generated_at)'; }
sc > "$TMP/sc/1"
check "every session with a transcript is cached" '[ "$(jq length "$TMP/sc/sessions.json")" = 6 ]'
# A cached number that is wrong on purpose shows that the cache is read.
jq '.T1.row.turns = 7' "$TMP/sc/sessions.json" > "$TMP/sc/x" && cp "$TMP/sc/x" "$TMP/sc/sessions.json"
check "an unchanged transcript is not parsed again" '[ "$(sc | jq .agents.claude.treat.turns)" = "$(( $(jq .agents.claude.treat.turns "$TMP/sc/1") + 5 ))" ]'
check "other prices recompute it" '[ "$(sc 20 | jq .agents.claude.treat.turns)" = "$(jq .agents.claude.treat.turns "$TMP/sc/1")" ]'
sc >/dev/null; { echo "$u"; a new 5; } >> "$TMP/tr/O1.jsonl"
check "a transcript that grew is parsed again" '[ "$(sc | jq .agents.claude.treat.turns)" = "$(( $(jq .agents.claude.treat.turns "$TMP/sc/1") + 1 ))" ]'
echo 'broken' > "$TMP/sc/sessions.json"
check "a broken cache is rebuilt" '[ "$(sc | jq .agents.claude.treat.sessions)" = 3 ] && [ "$(jq length "$TMP/sc/sessions.json")" = 6 ]'

echo "── brevity-stats --hud-line ──"
hs="$TMP/hs"; mkdir -p "$hs"
hudraw() { HOME="$H" "$SRC/bin/brevity-stats" --log "$hs/ab.jsonl" --line-tokens 10 --hud-line; }
hud() { printf '{"session_id":"%s","transcript_path":"%s"}' "$1" "${2:-}" | hudraw; }
# Wait until a background rebuild has written FILE (up to 3 s).
settle() { for _ in $(seq 1 30); do [ -s "$1" ] && [ ! -e "${1%.json}.refreshing" ] && return 0; sleep 0.1; done; return 1; }
check "no A/B log: prints nothing" '[ -z "$(hud T1)" ]'
treat T1 "$TMP/tr/T1.jsonl" 00:00 01:00 > "$hs/ab.jsonl"
printf '{"agents":{"claude":{"enough":false,"compared":{"control":0,"treat":1}}}}\n' > "$hs/stats.json"
check "first redraw: the count only, this session computes in the background" '[ "$(hud T1)" = "brev: collecting 1/20" ]'
settle "$hs/hud/T1.json"
# T1: 90 output + 4.3 reminder a turn.
check "next redraw: turns and this session" \
      '[ "$(hud T1)" = "2 turns · last: 80 · avg: 94/turn · brev: collecting 1/20" ]'
hud NOPE >/dev/null; settle "$hs/hud/NOPE.json"
check "a session not in the log: the count only, and the miss is cached" \
      '[ "$(hud NOPE)" = "brev: collecting 1/20" ] && [ "$(jq -r .cost "$hs/hud/NOPE.json")" = null ]'
printf '{"agents":{"claude":{"enough":true,"net_saving_pct":-70.2,"proven":true}}}\n' > "$hs/stats.json"
check "enough data: this session, then the result" \
      '[ "$(hud T1)" = "2 turns · last: 80 · avg: 94/turn · brev: +70%" ]'
printf '{"agents":{"claude":{"enough":true,"net_saving_pct":2.7,"proven":true}}}\n' > "$hs/stats.json"
check "proven: a whole percent, no question mark" '[ "$(printf "{}" | hudraw)" = "brev: −3%" ]'
printf '{"agents":{"claude":{"enough":true,"net_saving_pct":0.4,"proven":true}}}\n' > "$hs/stats.json"
check "under 1 %: one decimal, never 0%" '[ "$(printf "{}" | hudraw)" = "brev: −0.4%" ]'
a e 5000 >> "$TMP/tr/T1.jsonl"
# The appended message e (5000) joins turn 2: 80 + 5000, read live.
check "the last turn is read live from the transcript" \
      '[ "$(hud T1 "$TMP/tr/T1.jsonl" | cut -d" " -f1-5)" = "2 turns · last: 5.1k" ]'
# A last turn longer than the 2 MiB tail: the cached number, not a wrong one.
{ cat "$TMP/tr/T1.jsonl"; head -c 2200000 /dev/zero | tr '\0' x; echo; a f 7; } > "$TMP/tr/T1-long.jsonl"
check "a last turn that does not fit in the tail: the cached number" \
      '[ "$(hud T1 "$TMP/tr/T1-long.jsonl" | cut -d" " -f1-5)" = "2 turns · last: 80" ]'
check "a transcript that is gone: the cached number" \
      '[ "$(hud T1 /nonexistent.jsonl | cut -d" " -f1-5)" = "2 turns · last: 80" ]'
check "this session is cached for a minute" '[ "$(hud T1 | sed "s/ · last.*//")" = "2 turns" ] && [ "$(jq -r .turns "$hs/hud/T1.json")" = 2 ]'
check "a fresh cache is not refreshed" '[ ! -e "$hs/stats.refreshing" ] && [ "$(jq -r .agents.claude.net_saving_pct "$hs/stats.json")" = 0.4 ]'
touch -d '7 hours ago' "$hs/stats.json"
hud T1 >/dev/null; settle "$hs/stats.json"
# T1 alone: no control session to compare it with, so 0 of 20.
check "a stale cache is rebuilt in the background" '[ "$(jq -r .hud "$hs/stats.json")" = "brev: collecting 0/20" ]'
touch -d '7 hours ago' "$hs/stats.json"; touch "$hs/stats.refreshing"
hud T1 >/dev/null; sleep 0.5
check "a rebuild in flight is not started twice" '[ "$(jq -r .hud "$hs/stats.json")" = "brev: collecting 0/20" ] && [ "$(( $(date +%s) - $(stat -c %Y "$hs/stats.json") ))" -ge 3600 ]'
rm "$hs/stats.refreshing"
printf '{"error":"PermissionError: x"}\n' > "$hs/stats.json"
check "a failed rebuild shows, and waits out its TTL" '[ "$(printf "{}" | hudraw)" = "brev: stats error" ] && [ ! -e "$hs/stats.refreshing" ]'
for input in '[1]' '{"session_id":123}' '"x"' 'not json' '{"session_id":"a/../../b"}' '{"session_id":"**"}'; do
    out="$(printf '%s' "$input" | hudraw 2>&1)"; rc=$?
    check "odd stdin $input: no crash, the count only" '[ "$rc" -eq 0 ] && [ "$out" = "brev: stats error" ]'
done
printf '{"generated_at":"x"}\n' > "$hs/stats.json"
check "stats.json without agents: no crash" '[ "$(printf "{}" | hudraw)" = "brev: collecting 0/20" ]'

echo "── review fixes ──"
check "--text with no HOME: rc 0, the line" 'env -u HOME -u XDG_STATE_HOME "$SRC/bin/brevity-nudge" --text </dev/null | grep -q "^Brevity"'
check "hook with no HOME: rc 0, the JSON, no log" \
      'printf "{\"session_id\":\"s-1\"}" | env -u HOME -u XDG_STATE_HOME "$SRC/bin/brevity-nudge" | jq -e .hookSpecificOutput >/dev/null'
S2="$TMP/state2"
big="$(head -c 200000 /dev/zero | tr '\0' x)"
printf '{"session_id":"big1","prompt":"%s"}' "$big" | XDG_STATE_HOME="$S2" "$SRC/bin/brevity-nudge" >/dev/null
check "a 200 KB prompt is still logged" 'grep -q "\"big1\"" "$S2/brevity/ab.jsonl"'
printf '{"session_id":7}' | XDG_STATE_HOME="$S2" "$SRC/bin/brevity-nudge" >/dev/null
check "a non-string session id is not logged" '[ "$(wc -l < "$S2/brevity/ab.jsonl")" -eq 1 ]'
{ echo "$u"; a n1 100; printf '%s\n' '{"type":"user","message":{"content":"<task-notification>\n<task-id>x</task-id>"}}'; a n2 50; } > "$TMP/tr/N1.jsonl"
printf '[1]\n' > "$TMP/tr/B1.jsonl"; echo "$u" >> "$TMP/tr/B1.jsonl"; a b1 10 >> "$TMP/tr/B1.jsonl"
{ printf '{"ts":"2026-12-08T00:00:00Z","session_id":"N1","arm":"control","transcript_path":"%s"}\n' "$TMP/tr/N1.jsonl"
  printf '{"ts":"2026-12-08T00:00:00Z","session_id":"B1","arm":"control","transcript_path":"%s"}\n' "$TMP/tr/B1.jsonl"
  echo '{"ts":"2026-12-08T00:00:00Z","session_id":"**","arm":"control"}'; } > "$TMP/ab3.jsonl"
HOME="$H" "$SRC/bin/brevity-stats" --log "$TMP/ab3.jsonl" --line-tokens 10 --json > "$TMP/stats.json"; rc=$?
check "odd transcripts and a ** id: the report still runs" '[ "$rc" -eq 0 ]'
check "a task notification is not a turn" '[ "$(sj .agents.claude.control.turns)" = 2 ]'
check "a ** session id finds no transcript" '[ "$(sj .skipped.no_transcript)" = 1 ]'
mkdir -p "$hs/hud"; : > "$hs/hud/OLD.json"; touch -d '31 days ago' "$hs/hud/OLD.json"; : > "$hs/hud/NEW.json"
HOME="$H" "$SRC/bin/brevity-stats" --log "$hs/ab.jsonl" --line-tokens 10 --write-cache "$hs/stats.json" >/dev/null
check "a report rebuild drops session caches older than 30 days" '[ ! -e "$hs/hud/OLD.json" ] && [ -e "$hs/hud/NEW.json" ]'
# A resumed session: one turn before it entered the log, one after.
{ echo '{"type":"user","timestamp":"2026-12-08T10:00:00.000Z","message":{"content":"old"}}'
  echo '{"type":"assistant","timestamp":"2026-12-08T10:00:05.000Z","message":{"id":"o1","usage":{"output_tokens":900}}}'
  echo '{"type":"user","timestamp":"2026-12-08T12:00:00.500Z","message":{"content":"new"}}'
  echo '{"type":"assistant","timestamp":"2026-12-08T12:00:05.000Z","message":{"id":"n1","usage":{"output_tokens":100}}}'; } > "$TMP/tr/R1.jsonl"
printf '{"ts":"2026-12-08T12:00:01Z","session_id":"R1","arm":"control","transcript_path":"%s"}\n' "$TMP/tr/R1.jsonl" > "$TMP/ab4.jsonl"
HOME="$H" "$SRC/bin/brevity-stats" --log "$TMP/ab4.jsonl" --line-tokens 10 --json > "$TMP/stats.json"
check "a resumed session counts from its first logged prompt" \
      '[ "$(sj .agents.claude.control.turns)" = 1 ] && [ "$(sj .agents.claude.control.output_per_turn_median)" = 100 ]'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
