#!/usr/bin/env python3
"""Wire brevity into one assistant's configuration, or unwire it.

  wire.py <claude|codex|opencode> --bin DIR [--no-rule] [--remove] [--dry-run]

What each assistant gets — files are copied by install.sh, this writes only
the configuration that makes them load:

  claude    ~/.claude/settings.json   hooks.UserPromptSubmit brevity-nudge
  codex     ~/.codex/hooks.json       the same hook
            ~/.codex/AGENTS.md        an @-line naming the rule file — Codex
                                      reads a memory only when this file names it
  opencode  ~/.config/opencode/opencode.json
                                      the rule file listed in "instructions";
                                      the plugin needs no entry, Opencode loads
                                      every top-level file in plugins/

An entry counts as ours when its command's program is brevity-nudge, whatever
directory it is in: an entry made by hand is kept and never doubled, and
--remove takes out only ours. Every other key, entry and line is left as it
was. A configuration file is backed up before it is written, outside every
directory an assistant reads (~/.local/state/brevity/backups/).

Codex trusts a hook by its position in hooks.json and the hash of its entry
(`[hooks.state]` in ~/.codex/config.toml). A new entry is appended, so no
existing hook moves; removing ours shifts every later entry of the same event
and Codex then skips them until they are trusted again with /hooks.

Exit codes: 0 done or already current, 3 no configuration file (the assistant
is not set up — not an error), 1 the file could not be read or written.
"""
import argparse
import json
import os
import shutil
import sys
import time

HOME = os.path.expanduser("~")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local", "state"), "brevity")
BACKUPS = os.path.join(STATE, "backups")

CONFIG = {
    "claude": os.path.join(HOME, ".claude", "settings.json"),
    "codex": os.path.join(HOME, ".codex", "hooks.json"),
    "opencode": os.path.join(HOME, ".config", "opencode", "opencode.json"),
}
EVENT = "UserPromptSubmit"
NAME = "brevity-nudge"
RULE = "brevity.md"
OPENCODE_ENTRY = f"~/.config/opencode/instructions/{RULE}"
CODEX_AGENTS = os.path.join(HOME, ".codex", "AGENTS.md")
CODEX_RULE = os.path.join(HOME, ".codex", "memories", RULE)


def is_ours(hook):
    """Our hook, as `/path/brevity-nudge` or `python /path/brevity-nudge`.
    Backslashes count as separators."""
    words = (hook.get("command") or "").split() + list(hook.get("args") or [])
    return any(os.path.basename(w.strip('"\'').replace("\\", "/")) == NAME for w in words)


def wire_hooks(ide, data, bindir, remove):
    hooks = data.setdefault("hooks", {})
    entries = hooks.get(EVENT, [])
    ours = [e for e in entries if any(is_ours(h) for h in e.get("hooks", []))]
    if remove:
        if not ours:
            if not hooks:
                data.pop("hooks", None)
            return []
        kept = []
        for e in entries:
            rest = [h for h in e.get("hooks", []) if not is_ours(h)]
            if rest:
                kept.append(dict(e, hooks=rest))
            elif e not in ours:
                kept.append(e)
        if kept:
            hooks[EVENT] = kept
        else:
            hooks.pop(EVENT, None)
        if not hooks:
            data.pop("hooks", None)
        return [f"{EVENT} hook removed ({NAME})"]
    if ours:
        return []
    hook = {"type": "command", "command": os.path.join(bindir, NAME), "timeout": 10}
    if ide == "codex":
        hook["statusMessage"] = "brevity-nudge..."
    hooks.setdefault(EVENT, []).append({"matcher": "", "hooks": [hook]})
    return [f"{EVENT} hook added ({NAME})"]


def wire_opencode(data, with_rule, remove):
    arr = data.get("instructions", [])
    if not remove and not with_rule:
        return []           # --no-rule skips the rule; it does not take one away
    if remove:
        if OPENCODE_ENTRY in arr:
            arr.remove(OPENCODE_ENTRY)
            if not arr:
                data.pop("instructions", None)
            return ["rule unlisted from instructions"]
        return []
    if OPENCODE_ENTRY in arr:
        return []
    data.setdefault("instructions", []).append(OPENCODE_ENTRY)
    return ["rule listed in instructions"]


def wire_codex_agents(with_rule, remove, dry_run):
    """Matched by file name: an @-line naming the rule elsewhere counts."""
    try:
        body = open(CODEX_AGENTS, encoding="utf-8").read()
    except FileNotFoundError:
        body = ""
    lines = body.splitlines()
    ours = [ln for ln in lines if ln.startswith("@") and ln.rstrip().rsplit("/", 1)[-1] == RULE]
    if not remove and not with_rule:
        return []
    if remove:
        if not ours:
            return []
        if not dry_run:
            backup(CODEX_AGENTS)
            keep = [ln for ln in lines if ln not in ours]
            atomic_write(CODEX_AGENTS, "\n".join(keep) + ("\n" if keep else ""))
        return ["rule reference removed from AGENTS.md"]
    if ours:
        return []
    if not dry_run:
        os.makedirs(os.path.dirname(CODEX_AGENTS), exist_ok=True)
        if body:
            backup(CODEX_AGENTS)
        sep = "\n" if body and not body.endswith("\n") else ""
        atomic_write(CODEX_AGENTS, body + sep + f"@{CODEX_RULE}\n")
    return ["rule referenced from AGENTS.md"]


def backup(path):
    if not os.path.isfile(path):
        return
    os.makedirs(BACKUPS, mode=0o700, exist_ok=True)
    rel = path.replace(HOME, "").replace("\\", "/")
    tag = rel.strip("/").replace("/.", "/").lstrip(".").replace("/", "-")
    shutil.copy2(path, os.path.join(BACKUPS, f"{tag}.bak.{int(time.time())}"))


def atomic_write(path, text):
    tmp = f"{path}.brevity-tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(text)
    if os.path.exists(path):
        shutil.copymode(path, tmp)
    os.replace(tmp, path)


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("ide", choices=sorted(CONFIG))
    ap.add_argument("--bin", default=os.path.join(HOME, ".local", "bin"))
    ap.add_argument("--no-rule", action="store_true")
    ap.add_argument("--remove", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)
    with_rule = not a.no_rule

    path = CONFIG[a.ide]
    if not os.path.exists(path):
        print(f"    config not found: {path}", file=sys.stderr)
        return 3
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except ValueError as exc:
        print(f"    {path} is not plain JSON ({exc}) — left untouched", file=sys.stderr)
        return 1
    if not isinstance(data, dict):
        print(f"    {path} is not a JSON object — left untouched", file=sys.stderr)
        return 1

    if a.ide == "opencode":
        changed = wire_opencode(data, with_rule, a.remove)
    else:
        changed = wire_hooks(a.ide, data, a.bin, a.remove)
    other = wire_codex_agents(with_rule, a.remove, a.dry_run) if a.ide == "codex" else []

    if changed and not a.dry_run:
        backup(path)
        atomic_write(path, json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    prefix = "    would " if a.dry_run else "    "
    for line in changed + other:
        print(prefix + line)
    if not changed and not other:
        print("    = already current")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
