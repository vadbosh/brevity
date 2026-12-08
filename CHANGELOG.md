# Changelog

## 0.4.2 — 2026-12-08

- **The status line starts with the number of turns** in the current session,
  as the reader asked: `29 turns · brev: collecting 1/20 · this ses: 6.2k/turn`.

## 0.4.1 — 2026-12-08

- **A shorter status line**, as the reader asked:
  `brev: −12% tokens · this ses: 6.2k/turn, without rem: 5.6k`.

## 0.4.0 — 2026-12-08

- **`brevity-stats --hud-line`**: one line for the Claude Code status line,
  `brevity: −12% tokens · this session: 6.2k/turn, without reminder: 5.6k`.
  It reads the status-line JSON on stdin and only the caches: the full report
  in `stats.json` is rebuilt in the background when older than 6 hours, and
  the current session's cost per turn at most once a minute. The reader asked
  for the current session; one session cannot show a saving, so it gets its
  cost per turn next to a typical one without the reminder.
- `--write-cache` takes a lock, so several status lines start one rebuild.
- README: the status-line list had a sentence glued to its last item.

- **README: which sessions count.** A session is counted only when its
  transcript has at least one answered prompt, so the A/B counter grows
  slower than the number of sessions started.

## 0.3.1 — 2026-12-08

- **The status-line label says what it means.** `brev A/B 3/14` and
  `brev −12% [−20..−4]` were not readable without an explanation. The label
  is now `brevity: collecting 7/20`, then `brevity: −12% tokens`, or
  `brevity: no effect` when the 95% interval includes 0.

## 0.3.0 — 2026-12-08

- **A label for a status line.** `brevity-stats --write-cache` writes the
  report as JSON to `~/.local/state/brevity/stats.json`, with a `hud` field:
  `brev A/B 3/14` while either group has fewer than 10 sessions, then
  `brev −12% [−20..−4]`, the change in the cost of a turn with the reminder.
- **`brevity-stats` is installed** to `~/.local/bin`, so a status line can
  refresh the cache without knowing where this repository is checked out.
  `release.sh check` and `uninstall.sh` cover the new copy.

## 0.2.0 — 2026-12-08

- **An A/B test in your own sessions.** `brevity-nudge` now prints nothing in
  20% of sessions, chosen by a hash of `session_id`, and logs each prompt to
  `~/.local/state/brevity/ab.jsonl` (session, group, transcript path; no
  prompt text). `bin/brevity-stats` reads the Claude Code and Codex
  transcripts and reports the net saving per turn with a 95% interval: output
  tokens minus the price of the reminder, which stays in the context and is
  read from the cache on every later call. `BREVITY_AB=off` turns the test
  off. `--text` never takes part, so the benchmarks and Opencode are
  unchanged.
- **The reminder text did not change**: the benchmark arms still hash to
  `6b6b690ce2ec`, so the 0.1.0 measurements still apply.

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
- **Measured** on `claude-opus-5-5`, arms `6b6b690ce2ec`.
  `brevity-eval --runs 3` (n=30): output tokens −50% against no instruction
  (median, stdev 10%), +4% against `Answer concisely.` (stdev 16%); closing
  offers 0 of 30, against 11 and 4. `brevity-eval-agentic --narrate --runs 2`
  (n=10): solved 10 of 10 in every arm; output tokens −8% against no
  instruction, +14% against `Answer concisely.`; text per tool call −38% and
  +7% (n=6); proof in the report 6 of 6, against 3 and 3. The silent
  `brevity-eval-agentic` run was made on an earlier rule text
  (`0013c7ae72b2`) and is not counted.
- **The installer appends its Codex hook.** No existing hook in
  `~/.codex/hooks.json` moves, so none of them loses its trust.
