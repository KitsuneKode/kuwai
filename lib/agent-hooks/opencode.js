import { spawn, spawnSync } from "node:child_process"

const HOOK = "@HOOK@"
const ANSWER = "@ANSWER@"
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
const ASKS_AS = { shell: "shell", read: "read", webfetch: "webfetch", edit: "edit", write: "edit" }
const CALLS_KEPT = 64
const REPLY_MAX = 4096

const { KITTY_PID, KITTY_WINDOW_ID, ...env } = process.env
const tell = (event, said) =>
  spawnSync(HOOK, ["--agent", "opencode", "--event", event], {
    input: JSON.stringify(said),
    stdio: ["pipe", "ignore", "ignore"],
    timeout: 4000,
    env,
  })

const calls = new Map()
const open = new Map()

const remember = (call) => {
  calls.set(`${call.sessionID}/${call.messageID}/${call.id}`, call)
  if (calls.size > CALLS_KEPT) calls.delete(calls.keys().next().value)
}

const askIsland = (ctx, data, said) => {
  const call = data.source?.type === "tool" && calls.get(`${data.sessionID}/${data.source.messageID}/${data.source.id}`)
  if (!call || !Object.hasOwn(ASKS_AS, call.tool) || ASKS_AS[call.tool] !== data.action) return false
  const hook = spawn(HOOK, ["--agent", "opencode", "--event", "PermissionRequest", "--ask", "answer"], {
    stdio: ["pipe", "pipe", "ignore"],
    env,
  })
  let out = ""
  open.set(data.id, hook)
  hook.on("error", () => open.delete(data.id))
  hook.stdin.on("error", () => {})
  hook.stdin.end(JSON.stringify({ ...said, tool_name: call.tool, tool_input: call.input }))
  hook.stdout.setEncoding("utf8")
  hook.stdout.on("data", (text) => (out = (out + text).slice(0, REPLY_MAX)))
  hook.on("close", (code) => {
    if (open.get(data.id) !== hook) return
    open.delete(data.id)
    if (code !== 0 || !out) return
    try {
      const { decision } = JSON.parse(out)
      if (decision !== "once" && decision !== "reject") return
      Promise.resolve(ctx.permission.reply({ sessionID: data.sessionID, requestID: data.id, decision })).catch(() => {})
    } catch {}
  })
  return true
}

const letGo = (id) => {
  const hook = open.get(id)
  open.delete(id)
  hook?.kill()
}

export default {
  id: "kuwai",
  async setup(ctx) {
    const controller = new AbortController()
    if (ANSWER) await ctx.tool.hook("execute.before", remember)
    void (async () => {
      for await (const event of ctx.event.subscribe({ types: Object.keys(SAYS), signal: controller.signal })) {
        const data = event.data ?? event.properties ?? {}
        const sessionID = data.sessionID ?? data.form?.sessionID
        if (!sessionID || !SAYS[event.type]) continue
        const said = { session_id: sessionID, cwd: event.location?.directory ?? process.cwd(), error: data.error }
        if (event.type === "permission.replied") letGo(data.requestID)
        if (ANSWER && event.type === "permission.asked" && askIsland(ctx, data, said)) continue
        tell(SAYS[event.type], said)
      }
    })().catch(() => {})
    return () => {
      controller.abort()
      for (const id of [...open.keys()]) letGo(id)
    }
  },
}
