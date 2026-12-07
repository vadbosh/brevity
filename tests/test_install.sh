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
for f in .local/bin/brevity-nudge .claude/rules/brevity.md .codex/memories/brevity.md \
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
for f in .local/bin/brevity-nudge .claude/rules/brevity.md .config/opencode/plugins/brevity-nudge.ts; do
    check "removed $f" '[ ! -e "$H/$f" ]'
done

echo "── brevity-nudge ──"
check "JSON parses, event is UserPromptSubmit" \
      '[ "$("$SRC/bin/brevity-nudge" </dev/null | jq -r .hookSpecificOutput.hookEventName)" = UserPromptSubmit ]'
check "--text prints the bare line" '"$SRC/bin/brevity-nudge" --text </dev/null | grep -q "^Brevity (rules/brevity.md):"'

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
