// installed-by: brevity
import { execFileSync } from "node:child_process"
import { existsSync } from "node:fs"
import { homedir } from "node:os"
import { delimiter, join } from "node:path"
import type { Plugin } from "@opencode-ai/plugin"

// brevity-nudge OpenCode plugin — puts the one-line reminder of
// rules/brevity.md into the system prompt of every request.
//
// The text lives in the `brevity-nudge` CLI, shared with the Claude Code and
// Codex UserPromptSubmit hooks; it is read once, at load.
//
// Dual-shape: OpenCode 2.x calls setup() and edits e.system ([{type, text}])
// in the session `context` hook; 1.x calls server() and edits output.system
// (string[]) in experimental.chat.system.transform. Both are idempotent: if
// the array is ever reused across requests, the line is not stacked again.
//
// PATH is the trap: a plugin shell never reads ~/.bash_profile, so
// ~/.local/bin need not be on PATH. findBin falls back to it.

function findBin(name: string): string | null {
  const dirs = [...(process.env.PATH ?? "").split(delimiter), join(homedir(), ".local/bin")]
  for (const d of dirs) if (d && existsSync(join(d, name))) return join(d, name)
  return null
}

function readLine(): string | null {
  const bin = findBin("brevity-nudge")
  if (!bin) {
    console.warn("[brevity-nudge] binary not found in PATH nor ~/.local/bin — plugin disabled")
    return null
  }
  try {
    const line = execFileSync(bin, ["--text"], { input: "", encoding: "utf8", timeout: 5000 }).trim()
    return line || null
  } catch {
    console.warn("[brevity-nudge] binary failed — plugin disabled")
    return null
  }
}

export const BrevityNudgePlugin: Plugin = async () => {
  const line = readLine()
  if (!line) return {}
  return {
    "experimental.chat.system.transform": async (_input: any, output: any) => {
      if (!output || !Array.isArray(output.system)) return
      if (!output.system.includes(line)) output.system.push(line)
    },
  }
}

export default {
  id: "brevity-nudge",
  async setup(ctx: any) {
    const line = readLine()
    if (!line) return
    await ctx.session.hook("context", async (e: any) => {
      if (!e || !Array.isArray(e.system)) return
      if (!e.system.some((p: any) => p?.text === line)) e.system.push({ type: "text", text: line })
    })
  },
  server: BrevityNudgePlugin,
}
