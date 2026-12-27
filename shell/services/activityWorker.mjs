import { parseFrame } from "./running.mjs";

WorkerScript.onMessage = line => WorkerScript.sendMessage({ frame: parseFrame(line) });
