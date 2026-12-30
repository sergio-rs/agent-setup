// The guard of show-env, for OpenCode: guardrails/install puts it in its plugins folder. OpenCode has no hooks that run
// a command, so this runs `show-env --guard` before each command and file read, and passes its refusal on. As in the
// other assistants, a guard that is missing or fails stops nothing.
import { spawn } from "node:child_process"
import { homedir } from "node:os"
import { join } from "node:path"

const guard = (input) =>
  new Promise((done) => {
    const child = spawn(join(homedir(), ".local/bin/show-env"), ["--guard"], { stdio: ["pipe", "ignore", "pipe"], timeout: 10_000 })
    let said = ""
    child.stderr.on("data", (text) => (said += text))
    child.stdin.on("error", () => {})
    child.on("error", () => done(""))
    child.on("close", (status) => done(status === 2 ? said : ""))
    child.stdin.end(JSON.stringify({ tool_input: input }))
  })

export default {
  id: "secrets-guard",
  async setup(ctx) {
    await ctx.tool.hook("execute.before", async (event) => {
      if (!["shell", "bash", "read"].includes(event.tool)) return
      const refusal = await guard(event.input)
      if (refusal) throw new Error(refusal)
    })
  },
}
