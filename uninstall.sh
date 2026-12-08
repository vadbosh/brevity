#!/usr/bin/env bash
# Uninstall brevity — the reverse of install.sh.
#
#   ./uninstall.sh              unwire and remove from every assistant found
#   ./uninstall.sh --dry-run    print what would happen, change nothing
#
# Benchmark results (~/.local/state/brevity-eval/) and the A/B log
# (~/.local/state/brevity/ab.jsonl) are kept. Delete them by hand if you mean to.
#
# Codex: removing the hook entry shifts every later UserPromptSubmit entry in
# ~/.codex/hooks.json, and Codex skips a shifted hook until it is trusted again
# — open Codex and run /hooks after this.
set -euo pipefail

tilde() { case "$1" in "$HOME"*) printf '~%s' "${1#"$HOME"}" ;; *) printf '%s' "$1" ;; esac; }

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
DRY_RUN=0
[ "${1:-}" = "--dry-run" ] && DRY_RUN=1

say() { printf '%s\n' "$*"; }
remove_file() {
    [ -e "$1" ] || [ -L "$1" ] || return 0
    if [ "$DRY_RUN" -eq 1 ]; then say "    would remove $(tilde "$1")"; return; fi
    rm -f "$1"; say "    - $(tilde "$1")"
}

for ide in claude codex opencode; do
    case "$ide" in
        claude)   [ -d "$HOME/.claude" ] || continue ;;
        codex)    [ -d "$HOME/.codex" ] || continue ;;
        opencode) [ -d "$HOME/.config/opencode" ] || continue ;;
    esac
    say "── $ide ──"
    args=("$ide" --remove); [ "$DRY_RUN" -eq 1 ] && args+=(--dry-run)
    PYTHONDONTWRITEBYTECODE=1 python3 "$SRC/lib/wire.py" "${args[@]}" || true
    case "$ide" in
        claude)   remove_file "$HOME/.claude/rules/brevity.md" ;;
        codex)    remove_file "$HOME/.codex/memories/brevity.md" ;;
        opencode) remove_file "$HOME/.config/opencode/instructions/brevity.md"
                  remove_file "$HOME/.config/opencode/plugins/brevity-nudge.ts" ;;
    esac
done

say "── commands ──"
remove_file "$BIN_DIR/brevity-nudge"
remove_file "$BIN_DIR/brevity-stats"
say "Benchmark results stay: ${XDG_STATE_HOME:-$HOME/.local/state}/brevity-eval/"
say "The A/B log stays: ${XDG_STATE_HOME:-$HOME/.local/state}/brevity/ab.jsonl"
