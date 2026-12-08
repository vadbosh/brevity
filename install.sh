#!/usr/bin/env bash
# Install brevity — Linux / macOS.
#
#   ./install.sh                 install into every assistant found
#   ./install.sh --dry-run       print what would happen, change nothing
#   ./install.sh --ide NAME      only claude, codex or opencode
#   ./install.sh --no-rule       the hook and plugin only, no rule file
#
# What goes where:
#   ~/.local/bin/brevity-nudge         the one-line reminder, run on every prompt
#   ~/.local/bin/brevity-stats         the A/B report; --write-cache feeds a status line
#   ~/.claude/rules/  ~/.codex/memories/  ~/.config/opencode/instructions/
#                                      brevity.md, the rule
#   ~/.config/opencode/plugins/        brevity-nudge.ts
#   settings.json, hooks.json, opencode.json, AGENTS.md
#                                      wired by lib/wire.py
#
# The benchmarks (bin/brevity-eval, bin/brevity-eval-agentic) are not
# installed: they read the rule from this checkout and run from here.
#
# Idempotent: a second run changes nothing. A file it would overwrite with
# different content is backed up to ~/.local/state/brevity/backups/ first —
# outside every directory an assistant reads, so a backup never loads as a
# second rule. A symlink in a target path is replaced by a copy. Nothing
# outside $HOME is written.
set -euo pipefail

tilde() { case "$1" in "$HOME"*) printf '~%s' "${1#"$HOME"}" ;; *) printf '%s' "$1" ;; esac; }

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/brevity"
DRY_RUN=0
WITH_RULE=1
ONLY_IDE=""

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) DRY_RUN=1 ;;
        --no-rule) WITH_RULE=0 ;;
        --ide)     ONLY_IDE="${2:-}"; shift ;;
        -h|--help) sed -n '2,24p' "${BASH_SOURCE[0]}" | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *)         echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

say() { printf '%s\n' "$*"; }
bad() { printf '%s\n' "$*" >&2; }

command -v python3 >/dev/null 2>&1 || { bad "brevity needs python3 (3.8 or newer) for its installer"; exit 1; }
python3 -c 'import sys; sys.exit(sys.version_info < (3, 8))' || { bad "brevity needs python 3.8 or newer"; exit 1; }
command -v jq >/dev/null 2>&1 || { bad "brevity needs jq: brevity-nudge builds its JSON with it"; exit 1; }

STAMP="$(date +%Y%m%d-%H%M%S)"

# install_file SRC DST [MODE] — copy if missing or different; back up what it replaces.
install_file() {
    local src="$1" dst="$2" mode="${3:-644}"
    if [ -f "$dst" ] && [ ! -L "$dst" ] && cmp -s "$src" "$dst"; then
        say "    = $(tilde "$dst")"; return
    fi
    if [ "$DRY_RUN" -eq 1 ]; then say "    would write $(tilde "$dst")"; return; fi
    mkdir -p "$(dirname "$dst")"
    if [ -e "$dst" ] || [ -L "$dst" ]; then
        if [ -f "$dst" ] && [ ! -L "$dst" ]; then
            mkdir -p "$STATE/backups" && chmod 700 "$STATE" "$STATE/backups"
            cp -p "$dst" "$STATE/backups/$(basename "$dst").bak.$STAMP"
        fi
        rm -f "$dst"
        say "    ~ $(tilde "$dst")"
    else
        say "    + $(tilde "$dst")"
    fi
    cp "$src" "$dst"
    chmod "$mode" "$dst"
}

wire() { # wire IDE — exit code: 0 ok, 3 not set up, 1 failed
    local args=("$1" --bin "$BIN_DIR")
    [ "$WITH_RULE" -eq 1 ] || args+=(--no-rule)
    [ "$DRY_RUN" -eq 1 ] && args+=(--dry-run)
    set +e
    PYTHONDONTWRITEBYTECODE=1 python3 "$SRC/lib/wire.py" "${args[@]}"
    local rc=$?
    set -e
    return $rc
}

detect_ides() {
    if [ -n "$ONLY_IDE" ]; then printf '%s\n' "$ONLY_IDE"; return; fi
    [ -d "$HOME/.claude" ]          && printf 'claude\n'
    [ -d "$HOME/.codex" ]           && printf 'codex\n'
    [ -d "$HOME/.config/opencode" ] && printf 'opencode\n'
    return 0
}

say "── commands ──"
install_file "$SRC/bin/brevity-nudge" "$BIN_DIR/brevity-nudge" 755
install_file "$SRC/bin/brevity-stats" "$BIN_DIR/brevity-stats" 755

unwired=""
found=0
while IFS= read -r ide; do
    [ -n "$ide" ] || continue
    found=1
    say "── $ide ──"
    case "$ide" in
        claude)
            [ "$WITH_RULE" -eq 1 ] && install_file "$SRC/rules/brevity.md" "$HOME/.claude/rules/brevity.md" ;;
        codex)
            [ "$WITH_RULE" -eq 1 ] && install_file "$SRC/rules/brevity.md" "$HOME/.codex/memories/brevity.md" ;;
        opencode)
            [ "$WITH_RULE" -eq 1 ] && install_file "$SRC/rules/brevity.md" "$HOME/.config/opencode/instructions/brevity.md"
            install_file "$SRC/plugins/opencode/brevity-nudge.ts" "$HOME/.config/opencode/plugins/brevity-nudge.ts" ;;
        *) bad "    unknown assistant: $ide"; exit 2 ;;
    esac
    rc=0; wire "$ide" || rc=$?
    case "$rc" in
        0) ;;
        3) say "    (no configuration file yet — start $ide once, then re-run)" ;;
        *) bad "    $ide was NOT wired — see the message above"; unwired="$unwired $ide" ;;
    esac
done < <(detect_ides)

[ "$found" -eq 1 ] || { bad "No assistant found (~/.claude, ~/.codex, ~/.config/opencode). Use --ide to force one."; exit 1; }

say "── verify ──"
if [ "$DRY_RUN" -eq 1 ]; then say "  dry run — nothing was installed"; exit 0; fi
if "$BIN_DIR/brevity-nudge" </dev/null | jq -e '.hookSpecificOutput.additionalContext | startswith("Brevity")' >/dev/null; then
    say "  ok — brevity-nudge prints the hook JSON"
else
    bad "  FAIL — brevity-nudge did not print the hook JSON"; exit 1
fi
if [ -n "$unwired" ]; then bad "Not wired:$unwired"; exit 1; fi
say ""
say "Restart your assistant: hooks, rules and plugins are read at start-up."
say "Codex runs a new hook only once it is trusted: open it and run /hooks."
