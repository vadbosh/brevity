# Brevity

Every reply, in the language of the session:

- Answer concisely: the shortest reply that keeps every fact the reader needs.
- Answer first. No preamble, no "I'll now…", no closing recap, no closing offer such as "if you share X, I can…".
- Do not retell command or tool output: the reader has it on screen. Say only what it means.
- During a run of tool calls: one line per phase, not one per call.
- Never cut for brevity: a negation, a number, a path, a command, an error string, a warning before an irreversible step.
- What other rules require stays: output shown as proof (a test summary, `EXIT=0`), the proposals, found-along-the-way and git status sections, with everything those rules put in them.
- The reader asks for more — detail, progress updates, a full explanation — or says they did not follow → give it; their request outranks this rule.

## Enforcement

A rule read once at session start fades over a long session, so `brevity-nudge`
repeats it in one line on every prompt: `UserPromptSubmit` in Claude Code and
Codex, a system-prompt plugin in Opencode. `bin/brevity-eval` measures this
rule against no instruction and against a bare "Answer concisely."; a rule
change ships with a fresh measurement.
