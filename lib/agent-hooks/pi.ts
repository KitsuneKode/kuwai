import { spawnSync } from "node:child_process"

const HOOK = "@HOOK@"

export default function (pi: any) {
  let how = ""
  const tell = (event: string, ctx: any, more = {}) =>
    spawnSync(HOOK, ["--agent", "pi", "--event", event], {
      input: JSON.stringify({ session_id: ctx.sessionManager.getSessionId(), cwd: ctx.cwd, ...more }),
      stdio: ["pipe", "ignore", "ignore"],
      timeout: 4000,
    })
  pi.on("before_agent_start", async (event: any, ctx: any) => {
    how = ""
    tell("working", ctx, { prompt: event.prompt })
  })
  pi.on("agent_end", async (event: any) => {
    how = [...(event.messages ?? [])].reverse().find((m: any) => m.role === "assistant")?.stopReason ?? ""
  })
  pi.on("agent_settled", async (_event: any, ctx: any) => tell("stop", ctx, { status: how }))
  pi.on("session_shutdown", async (_event: any, ctx: any) => tell("sessionend", ctx))
}
