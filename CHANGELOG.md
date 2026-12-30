# Changelog

## 0.5.1 — 2026-12-30

- **Scripted runs are not part of the test.** `claude -p`, the SDK and
  `codex exec` always get the reminder and are not logged. The report no longer
  compared them, but they still took places in the control group, so the fast
  filling at 50% stopped too early.
- **The control group is counted by compared sessions**, from `stats.json`. A
  new session goes to control at 50% again until 10 of them can be compared.
- **The report is 8 times faster.** It keeps each session's numbers in
  `~/.local/state/brevity/sessions.json` and parses only the transcripts that
  changed: 1.9 s instead of 16 s on this machine.
- The reminder text did not change.

## 0.5.0 — 2026-12-30

- **The report compares like with like.** The old percentage compared the
  medians of all sessions. Of 56 sessions with the reminder, 28 were scripted
  one-turn runs, mostly on Haiku, against 5 of 14 without it. So
  part of the 45% was the mix of jobs. Now scripted sessions are left out
  (`entrypoint: sdk-*`, `codex exec`), and the groups are compared inside the
  same model and length (under 10 turns, 10 and more), on ratios of cost.
- **"Proven" is a permutation test, p < 0.01**, not an interval without 0. The
  `?` in the status line follows it. `brev: collecting N/20` counts compared
  sessions only, so it can go back from a percentage to a count.
- The JSON has `compared`, `groups`, `p` and `proven`. `ci95` and
  `net_saving_per_turn` are gone: the saving is a ratio now.

## 0.4.8 — 2026-12-30

- **The status line leads with the current session.** It is now
  `29 turns · last: 3.1k · avg: 6.2k/turn · brev: −45%?`. Most of the old line
  was the result of the whole test, the same in every window and nearly still
  for a week. `last`, the output tokens of the last turn, changes with every
  turn; it is read live from the last 2 MB of the transcript. `brev` moves to
  the end, `?` replaces `, not proven yet`, and `without rem` is gone.

## 0.4.7 — 2026-12-23

- **The status line says "not proven yet", not "no effect".** When the 95%
  interval included 0, `brev: no effect` hid the estimate and claimed more
  than the data shows. The label is now `brev: −52% tokens, not proven yet`.
- **The reminder's price counts every reminder.** It was counted once per
  turn, but the hook also fires on a message sent while the assistant works
  and on a background task's notification: one session had 47 turns and 80
  reminders. `brevity-stats` now takes one reminder per line of `ab.jsonl`. On
  this machine the price rose from 52 to 73 tokens a turn, and the estimated
  saving fell from 52% to 51%.

## 0.4.6 — 2026-12-13

- **The control group fills faster.** At 20% the control group had 3 sessions
  after 5 days and about 12 more days to go; the status line sat at
  `collecting 13/20`. A new session now goes to control at 50% while the log
  holds fewer than 10 control sessions, at 20% after. A session already in the
  log keeps its logged arm, so crossing the threshold moves nobody. The
  reminder text did not change.

## 0.4.5 — 2026-12-08

- **A resumed session counts from its first logged prompt.** Its earlier turns
  were made before it got a group, and a control session resumed from before
  the test carried turns that had the reminder: one had 184 turns since
  20:08 UTC by that count. `brevity-stats` now skips transcript turns older
  than the session's first line in `ab.jsonl` (60 s slack).
- **The report rebuilds every 15 minutes**, not every 6 hours: the status-line
  counter did not move for hours after a new session started. The rebuild
  runs in the background, so a redraw does not wait for it.

## 0.4.4 — 2026-12-08

- **Session caches no longer pile up.** `~/.local/state/brevity/hud/` kept
  one file per session forever; the report rebuild now removes those not
  updated for 30 days. A session still in use rewrites its file every minute,
  so it is never removed.

## 0.4.3 — 2026-12-08

Fixes from a review of 0.2.0–0.4.2.

- **The status line never computes on a redraw.** `--hud-line` parsed the
  current transcript in the foreground once a minute: 2.24 s on a 110 MB
  session, growing with it. The session's numbers are now rebuilt in the
  background like `stats.json`; a new session shows them from the second
  redraw.
- **One rebuild at a time, and a failure backs off.** A `.refreshing` stamp
  marks a rebuild in flight, the lock is taken before any work, and a failed
  rebuild writes its error to the cache. Before, every redraw could start a
  new process, and a rebuild that raised was restarted on every redraw.
  The label shows `brev: stats error`.
- **`brevity-nudge` no longer needs `HOME`.** Without `HOME` and
  `XDG_STATE_HOME`, `--text` failed with `HOME: unbound variable`; now the
  A/B test is skipped there.
- **Prompts over 128 KiB are logged.** The hook passed the payload to jq in
  argv; it now goes on stdin. Only a string `session_id` is logged.
- **A background task's notification is not a turn.** Claude Code writes it as
  a user line; it inflated `N turns` and lowered the cost per turn.
- **Odd input does not crash the report or the status line**: a transcript
  line that is not an object, an unreadable transcript (counted as
  `unreadable`), a `session_id` with `*` or `/`, status-line JSON that is not
  an object.
- **`no effect` is decided on the interval in tokens**, not on percentages
  rounded to whole numbers; an effect under 1% shows one decimal.
- A session missing from the log is cached too, so `ab.jsonl` is not re-read on
  every redraw.
- Docs: Codex prices need `--agent codex` and `--cache-write 1`; `--since` is a
  UTC date; the reminder's overhead is approximate, not an upper bound.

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
