# brevity

**A short rule that makes an AI coding assistant answer concisely, and a hook
that keeps the rule in force for the whole session. Both are measured.**

An assistant reads its rule files once, when a session starts. Over a long
session such a rule fades, and the replies grow back: a preamble, a recap of
what the tools printed, an offer to help further. brevity puts a seven-line
rule in every assistant and repeats it in one line on every prompt.

Claude Code · Codex · Opencode. Tested on Linux; macOS should work and is
untested.

[Русская версия](README.RU.md) · [Changelog](CHANGELOG.md)

---

## The rule

[`rules/brevity.md`](rules/brevity.md), in short:

- answer concisely, and answer first: no preamble, no closing recap, no closing
  offer of more help;
- do not retell command output, say what it means;
- during a run of tool calls, write one line per phase, not one per call;
- never cut a negation, a number, a path, a command, an error string or a
  warning before an irreversible step;
- what other rules require stays — output shown as proof, required sections;
- a request for more detail or for progress updates outranks the rule.

## What it does, measured

Three variants on the same tasks: no instruction, the bare line
`Answer concisely.`, and the rule with its reminder line. Model
`claude-opus-5-5`.

| | no instruction | `Answer concisely.` | brevity |
|---|---|---|---|
| reply length, 10 questions, no tools | baseline | −50% | −50% |
| closing offers of more help, of 30 replies | 11 | 4 | 0 |
| 5 tool tasks solved, of 10 | 10 | 10 | 10 |
| proof in the report (`N passed`, the commit hash), of 6 | 3 | 3 | 6 |
| progress text between tool calls, multi-step tasks | ~100 chars a line | ~70 | ~60 |

On length alone the rule is level with the bare line: that line does most of
the shortening. The rule adds three things the bare line does not do: no
closing offers, the proof kept in the report, shorter progress lines. And it
gives way when the reader asks for more.

Not measured: whether a reply retells tool output. The metric cannot tell a
retold line from an error line that the reply quotes as evidence. The rule
asks to keep such quotes.

The samples are small (10 to 30 replies per variant). Read the numbers as a
direction, not as exact percentages.

## Install

```bash
git clone https://github.com/vadbosh/brevity
cd brevity
./install.sh --dry-run    # what it would write
./install.sh
```

Then restart the assistant: hooks, rules and plugins are read at start-up.
**Codex runs a new hook only after you trust it:** open Codex and run `/hooks`.

It installs into every assistant it finds (`~/.claude`, `~/.codex`,
`~/.config/opencode`). `--ide claude` limits it to one, `--no-rule` skips the
rule file. Re-running changes nothing; a file it would overwrite with different
content is backed up to `~/.local/state/brevity/backups/` first.

Needs python 3.8+ for the installer and `jq` for the hook. No packages.

## How it is wired

| | Claude Code | Codex | Opencode |
|---|---|---|---|
| the rule | `~/.claude/rules/brevity.md` | `~/.codex/memories/brevity.md` + `@` line in `AGENTS.md` | `instructions/brevity.md` + `opencode.json` |
| the reminder on every prompt | `UserPromptSubmit` hook | `UserPromptSubmit` hook | plugin `brevity-nudge.ts`: the system prompt of every request |

The reminder is one line printed by `~/.local/bin/brevity-nudge`:

```bash
brevity-nudge --text </dev/null
```

**Codex trusts a hook by its position** in `~/.codex/hooks.json`. The installer
appends its entry, so no existing hook moves. Removing an entry shifts every
later entry of the same event. Codex then skips those hooks without a message,
until you trust them again with `/hooks`.

## Check that it works

```bash
./release.sh check
codex exec --skip-git-repo-check 'Answer only yes or no: did a hook add a reminder about brevity to this turn?'
```

It works when `release.sh` prints `everything agrees on <version>` and Codex
answers `Yes`.

## Measure it yourself

Both benchmarks read the rule from this checkout and call `claude -p`, so they
need Claude Code on `PATH`. Every call is billed to its account.

```bash
bin/brevity-eval --runs 3                    # 10 questions x 3 variants x 3 runs: 90 calls
bin/brevity-eval-agentic --runs 2            # 5 tool tasks x 3 variants x 2 runs: 30 sessions
bin/brevity-eval-agentic --narrate --runs 2  # the same, the tasks ask for progress updates
```

`brevity-eval-agentic` runs each task in a throwaway git repository in `/tmp`.
**The model runs shell commands there without asking.** Results go to
`~/.local/state/brevity-eval/`. A change to the rule or to the reminder line
ships with a fresh measurement.

## Savings in your own sessions

The benchmarks run short tasks. To see what the reminder saves in your own
work, the hook runs an A/B test: in some sessions it prints nothing. Until the
control group has 10 sessions, that is every second new session; after that,
one in five. The group is chosen by a hash of the session id and kept in the
log, so a session stays in one group from its first prompt to its last.
Scripted runs (`claude -p`, the SDK, `codex exec`) always get the reminder and
are not part of the test.

Each prompt is logged to
`~/.local/state/brevity/ab.jsonl`: the session id, the group and the
transcript path. The prompt text is not logged.

```bash
bin/brevity-stats                     # Claude Code and Codex, every logged session
bin/brevity-stats --since 2026-12-08  # sessions started on that day (UTC) or later
bin/brevity-stats --json
```

`brevity-stats` reads the token counts from the transcripts in
`~/.claude/projects/` and `~/.codex/sessions/`. For each session it computes
the cost of one turn: the output tokens plus the price of the reminder itself.
The reminder stays in the context, so every later API call reads it again from
the cache. One turn can carry several reminders. The hook also fires on a
message sent while the assistant works and on the notification of a finished
background task. The report counts that input as output tokens at Anthropic prices.
Output costs 5 times input, a cache write 2 times, a cache read 0.1 times.
These prices apply to every assistant in one run. For Codex models, run
`--agent codex` with their own `--io-ratio` and `--cache-read`, and
`--cache-write 1`: Codex has no cache-write premium.

The result is the net saving per turn, comparing like with like:

- scripted sessions (`claude -p`, the SDK, `codex exec`) are left out;
- the two groups are compared inside sessions of the same model and the same
  length, under 10 turns or 10 and more, and the results are averaged. A
  session without a counterpart in the other group is not compared.

The report gives a 95% interval and `p`, the chance of such a difference if the
reminder did nothing. The saving counts as proven at `p` under 0.01. The limit
is stricter than the usual 0.05, because the report is read many times while
the data grows. When a group has fewer than 10 compared sessions, the report
says there is not enough data.

A session counts only when its transcript has at least one answered prompt.
A session closed before the first answer is not counted, so the count grows
slower than the number of sessions started. A resumed session counts only the
turns since its first prompt in the log: earlier ones were made before it got
a group.

For the Claude Code status line, `brevity-stats --hud-line` prints one line.
It reads the status-line JSON on stdin:

```
29 turns · last: 3.1k · avg: 6.2k/turn · brev: −12%
```

The first three parts are about the current session:

- `29 turns` — turns so far: your prompts with an answer.
- `last: 3.1k` — output tokens of the last turn. It changes with every turn.
- `avg: 6.2k/turn` — the average cost of a turn, the reminder's price included.

`brev` is the result of the whole test, the same in every session:

- `brev: −12%` — with the reminder, one turn costs 12% fewer tokens than
  without it, the reminder's own price included. This is the saving.
- `brev: −45%?` — an estimate that is not proven: the difference may be chance.
  It does not mean that there is no effect. The `?` goes away by itself when
  `p` falls under 0.01.
- `brev: collecting 7/20` — the data is short: 10 compared sessions are needed
  in each group.

One session cannot show a saving, because the same session without the
reminder does not exist.

The report keeps the numbers of each session in
`~/.local/state/brevity/sessions.json` and parses only the transcripts that
changed.

The status line runs on every redraw, so `--hud-line` never parses a whole
transcript. It reads the last turn from the end of the transcript, 2 MB at
most. The rest comes from two caches in `~/.local/state/brevity/`: `stats.json`,
the full report, and `hud/<session>.json`, the current session's numbers. A
stale cache is rebuilt in the background: the report after 15 minutes, the
session after a minute. So a new session shows its numbers from the second
redraw, and all but `last` lag by up to a minute.
`brevity-stats --write-cache` rebuilds the report
now. A failed rebuild shows `brev: stats error`; the error is in `stats.json`.
The report rebuild also removes session caches not updated for 30 days.

The test does not measure the rule file. Both groups load `rules/brevity.md`,
so the result is what the reminder adds on top of the rule. To turn the test
off, start the assistant with `BREVITY_AB=off` in its environment: every
session then gets the reminder, and nothing is logged.

## Files

```
rules/brevity.md                   the rule
bin/brevity-nudge                  the reminder line, as hook JSON or --text
plugins/opencode/brevity-nudge.ts  the reminder for Opencode
bin/brevity-eval                   benchmark: questions, no tools
bin/brevity-eval-agentic           benchmark: tool tasks in a throwaway repository
bin/brevity-stats                  the A/B test report, from your own transcripts
lib/wire.py                        writes the hook and rule entries into each config
install.sh  uninstall.sh  release.sh
tests/test_install.sh              install, re-install, uninstall, the A/B hook and brevity-stats, in a temporary HOME
```

## Tests

```bash
bash tests/test_install.sh
```

## Uninstall

```bash
./uninstall.sh --dry-run
./uninstall.sh
```

Benchmark results in `~/.local/state/brevity-eval/` and the A/B log
`~/.local/state/brevity/ab.jsonl` stay. In Codex, run
`/hooks` afterwards: removing the entry shifts the hooks after it.

## License

MIT, see [LICENSE](LICENSE). The ten benchmark questions in `bin/brevity-eval`
come from the evals of [caveman](https://github.com/JuliusBrussee/caveman),
Apache-2.0.
