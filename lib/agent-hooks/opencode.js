import { spawn } from "node:child_process"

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

let last = Promise.resolve()
const tell = (event, said) => new Promise(resolve => {
  const env = { ...process.env }
  delete env.KITTY_PID
  delete env.KITTY_WINDOW_ID
  const child = spawn(HOOK, ["--agent", "opencode", "--event", event], { stdio: ["pipe", "ignore", "ignore"], env })
  child.on("error", resolve)
  child.on("close", resolve)
  child.stdin.on("error", () => {})
  child.stdin.end(JSON.stringify(said))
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
        const said = { session_id: sessionID, cwd: event.location?.directory ?? process.cwd(), error: data.error }
        last = last.then(() => tell(SAYS[event.type], said))
      }
    })().catch(() => {})
    return () => controller.abort()
  },
}
