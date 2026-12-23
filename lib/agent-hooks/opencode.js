import { spawnSync } from "node:child_process"

const HOOK = "@HOOK@"
const SAYS = {
  "session.execution.started": "working",
  "session.execution.succeeded": "done",
  "session.execution.failed": "stopfailure",
  "session.execution.interrupted": "interrupt",
  "permission.asked": "approval",
  "permission.replied": "working",
  "form.created": "question",
  "form.replied": "working",
  "form.cancelled": "working",
}

const { KITTY_PID, KITTY_WINDOW_ID, ...env } = process.env
const tell = (event, said) =>
  spawnSync(HOOK, ["--agent", "opencode", "--event", event], {
    input: JSON.stringify(said),
    stdio: ["pipe", "ignore", "ignore"],
    timeout: 4000,
    env,
  })

export default {
  id: "kuwai",
  async setup(ctx) {
    const controller = new AbortController()
    void (async () => {
      for await (const event of ctx.event.subscribe({ types: Object.keys(SAYS), signal: controller.signal })) {
        const data = event.data ?? event.properties ?? {}
        const sessionID = data.sessionID ?? data.form?.sessionID
        if (!sessionID || !SAYS[event.type]) continue
        tell(SAYS[event.type], { session_id: sessionID, cwd: event.location?.directory ?? process.cwd(), error: data.error })
      }
    })().catch(() => {})
    return () => controller.abort()
  },
}
