# Changelog

## 0.1.0 — 2026-12-07

First release. brevity was a part of the author's configuration repository
and is now a repository with its own installer.

- **The rule.** `rules/brevity.md` has seven points: answer concisely and
  first, no closing offer, do not retell tool output, one line per phase of a
  tool run, never cut a number or a path, keep what other rules require. A
  request from the reader for more detail outranks the rule.
- **The reminder.** `bin/brevity-nudge` repeats the rule in one line on every
  prompt. Claude Code and Codex run it as a `UserPromptSubmit` hook, Opencode
  through the plugin `brevity-nudge.ts`.
- **Two benchmarks.** `bin/brevity-eval` asks 10 questions with no tools.
  `bin/brevity-eval-agentic` runs 5 tool tasks in a throwaway git repository.
  With `--narrate`, the tasks ask for progress updates.
- **The installer appends its Codex hook.** No existing hook in
  `~/.codex/hooks.json` moves, so none of them loses its trust.
