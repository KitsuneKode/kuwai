import { createRoot } from "react-dom/client";
import { KoiPond } from "./src/KoiPond";

const {width, height, fps, frames, fade, look, seed, start} = window.capture;
const root = document.getElementById("pond");
root.style.width = width + "px";
root.style.height = height + "px";
createRoot(root).render(<KoiPond look={look} seed={seed} interactive={false} cursor={false} scrollCurrent={false} />);

async function post(path, body) {
    const reply = await fetch(path, {method: "POST", body});
    if (!reply.ok) throw Error("Frame rejected");
}

async function record() {
    while (!window.__koiFrame) await new Promise(resolve => setTimeout(resolve, 20));
    const canvas = root.querySelector("canvas");
    const gl = canvas.getContext("webgl2");
    if (!gl || canvas.width !== width || canvas.height !== height) throw Error("WebGL capture unavailable");
    const info = gl.getExtension("WEBGL_debug_renderer_info");
    const device = info ? gl.getParameter(info.UNMASKED_RENDERER_WEBGL) : "";
    if (!device || /swiftshader|llvmpipe|software/i.test(device)) throw Error("Hardware WebGL unavailable: " + device);
    const pixels = new Uint8Array(width * height * 4);
    const stepsPerFrame = Math.ceil(60 / fps);
    const stepSeconds = 1 / (fps * stepsPerFrame);
    for (let i = 0; i < frames; i++) {
        for (let step = 0; step < stepsPerFrame; step++) window.__koiFrame(stepSeconds);
        if (gl.isContextLost()) throw Error("WebGL context lost");
        if (i < start) {
            if (i % 120 === 119) await post("./seek/" + i, "");
            continue;
        }
        if (i < fade) {
            await post("./frame/" + i, await new Promise(resolve => canvas.toBlob(resolve, "image/png")));
        } else {
            gl.readPixels(0, 0, width, height, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
            await post("./frame/" + i, pixels);
        }
    }
}
record().catch(error => fetch("./error", {method: "POST", body: String(error)}));
