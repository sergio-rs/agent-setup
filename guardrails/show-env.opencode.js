// The guard of show-env, for OpenCode: guardrails/install puts it in its plugins folder. OpenCode has no hooks that run
// a command, so this runs `show-env --guard` before each command and file read, and passes its refusal on.
import { spawnSync } from "node:child_process"
import { homedir } from "node:os"
import { join } from "node:path"

export default {
  id: "secrets-guard",
  async setup(ctx) {
    await ctx.tool.hook("execute.before", (event) => {
      if (!["shell", "bash", "read"].includes(event.tool)) return
      const input = JSON.stringify({ tool_input: event.input })
      const guard = spawnSync(join(homedir(), ".local/bin/show-env"), ["--guard"], { input, encoding: "utf8", timeout: 10_000 })
      if (guard.status === 2) throw new Error(guard.stderr)
    })
  },
}
