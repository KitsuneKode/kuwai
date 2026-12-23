import { spawnSync } from "node:child_process"

const HOOK = "@HOOK@"
const tell = (event: string, id: string, more = {}) => {
  spawnSync(HOOK, ["--agent", "amp", "--event", event], {
    input: JSON.stringify({ session_id: id, cwd: process.cwd(), ...more }),
    stdio: ["pipe", "ignore", "ignore"],
    timeout: 4000,
  })
}

export default function (amp: any) {
  amp.on("agent.start", async (event: any) => { tell("working", event.thread.id, { prompt: event.message }) })
  amp.on("agent.end", async (event: any) => { tell("stop", event.thread.id, { status: event.status }) })
}
