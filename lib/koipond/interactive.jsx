import * as THREE from "three";
import { RoomEnvironment } from "three/examples/jsm/environments/RoomEnvironment.js";
import { stonesFor } from "./wallpaper/pond/draw";
import { createProps3D } from "./wallpaper/pond/props3d";
import { createSprites } from "./wallpaper/pond/sprites";
import { COMPOSE, STRENGTH, WAVE, hex } from "./wallpaper/pond/water";
import { Pond } from "./wallpaper/pond/sim";
import { LOOKS } from "./wallpaper/pond/KoiPond";

const TAU = Math.PI * 2;
const RINGS = 22;
const SIDES = 10;
const UNDER_SCALE = 0.25;
const UNDER_MS = 50;
const SPLASH_COOLDOWN_MS = 140;
const WAKE_INTERVAL_MS = 30;
const SPARK_INTERVAL_MS = 65;
const MAX_DRAG_SPARKS = 120;
const WHEEL_STEP_MAX = 0.22;
const FLOW_MAX = 0.85;
const POND_FPS = 30;
const SIM_HZ = 60;
const WAVE_HZ = 120;
const MAX_FRAME_S = 0.05;
const PACE_SAMPLES = 31;
const PACE_GAP_MS = 100;
const PACE_SLACK = 0.02;
const VERT = "in vec3 position; out vec2 uv; void main(){ uv = position.xy * .5 + .5; gl_Position = vec4(position.xy, 0., 1.); }";
const stripVersion = (src) => src.replace(/^#version 300 es\s*/, "");
const clamp = (v, lo, hi) => (v < lo ? lo : v > hi ? hi : v);

const WIDTH_LUT = new Float32Array(RINGS + 1);
const SLOPE_LUT = new Float32Array(RINGS + 1);
const COS_TH = new Float32Array(SIDES + 1);
const SIN_TH = new Float32Array(SIDES + 1);
const bodyWidth = (s) => {
  if (s < 0.24) {
    const k = s / 0.24;
    return 0.36 + 0.64 * Math.sqrt(1 - (1 - k) * (1 - k));
  }
  const k = (s - 0.24) / 0.76;
  return 0.1 + 0.9 * Math.pow(Math.cos(k * Math.PI * 0.5), 1.25);
};
for (let i = 0; i <= RINGS; i++) {
  const s = i / RINGS;
  WIDTH_LUT[i] = bodyWidth(s);
  SLOPE_LUT[i] = (bodyWidth(Math.min(1, s + 0.02)) - bodyWidth(Math.max(0, s - 0.02))) / 0.04;
}
for (let j = 0; j <= SIDES; j++) {
  const th = (j / SIDES) * Math.PI;
  COS_TH[j] = Math.cos(th);
  SIN_TH[j] = Math.sin(th);
}

const FIN_SPECS = [
  [0.25, 1.9, 0.75],
  [0.6, 0.95, 0.6],
];
const FIN_SIN_LUT = new Float32Array(9);
const FIN_SWEEP_COS = [new Float32Array(9), new Float32Array(9)];
const FIN_SWEEP_SIN = [new Float32Array(9), new Float32Array(9)];
for (let q = 0; q <= 8; q++) {
  const u = q / 8;
  FIN_SIN_LUT[q] = Math.pow(Math.sin(Math.PI * (0.15 + u * 0.85)), 0.7);
  for (let fs = 0; fs < 2; fs++) {
    const ang = FIN_SPECS[fs][2] * (0.4 + u);
    FIN_SWEEP_COS[fs][q] = Math.cos(ang);
    FIN_SWEEP_SIN[fs][q] = Math.sin(ang);
  }
}

const TAIL_SPREAD_LUT = new Float32Array(15);
const TAIL_FORK_LUT = new Float32Array(15);
for (let q = 0; q <= 14; q++) {
  const s = q / 14;
  TAIL_SPREAD_LUT[q] = 0.12 + 1.15 * Math.pow(s, 1.1);
  TAIL_FORK_LUT[q] = Math.max(0, s - 0.6) * 4;
}

const DORSAL_LUT = new Float32Array(11);
const DORSAL_IDX = new Int32Array(11);
for (let q = 0; q <= 10; q++) {
  DORSAL_IDX[q] = Math.round((0.3 + q * 0.03) * RINGS);
  DORSAL_LUT[q] = 0.22 * Math.sin((q / 10) * Math.PI);
}

const poseX = new Float32Array(16);
const poseY = new Float32Array(16);
const ptsX = new Float32Array(RINGS + 1);
const ptsY = new Float32Array(RINGS + 1);
const tgX = new Float32Array(RINGS + 1);
const tgY = new Float32Array(RINGS + 1);
const chainX = new Float32Array(5);
const chainY = new Float32Array(5);
let cmX = 0;
let cmY = 0;

function fillPose(f) {
  const J = f.joints;
  const n = J.length;
  const eff = clamp(f.effort, 0, 1.2);
  const effScale = 0.15 + 0.85 * eff;
  for (let i = 0; i < n; i++) {
    const s = i / (n - 1);
    const a = J[i > 0 ? i - 1 : 0];
    const b = J[i < n - 1 ? i + 1 : n - 1];
    let tx = a.x - b.x;
    let ty = a.y - b.y;
    const tl = Math.sqrt(tx * tx + ty * ty) || 1;
    tx /= tl;
    ty /= tl;
    const w = Math.sin(f.beat - s * 5.4) * f.girth * (0.12 + 1.5 * s * s) * effScale;
    poseX[i] = J[i].x - ty * w;
    poseY[i] = J[i].y + tx * w;
  }
}

function catmullScalar(xs, ys, count, t) {
  const n = count - 1;
  const x = t * n;
  const i = Math.min(n - 1, Math.floor(x));
  const f = x - i;
  const i0 = i > 0 ? i - 1 : 0;
  const i2 = i + 1;
  const i3 = i + 2 <= n ? i + 2 : n;
  const f2 = f * f;
  const f3 = f2 * f;
  const c0 = 0.5 * (-f + 2 * f2 - f3);
  const c1 = 0.5 * (2 - 5 * f2 + 3 * f3);
  const c2 = 0.5 * (f + 4 * f2 - 3 * f3);
  const c3 = 0.5 * (-f2 + f3);
  cmX = xs[i0] * c0 + xs[i] * c1 + xs[i2] * c2 + xs[i3] * c3;
  cmY = ys[i0] * c0 + ys[i] * c1 + ys[i2] * c2 + ys[i3] * c3;
}

function makeRand(seed) {
  let s = seed >>> 0 || 1;
  return () => ((s = (s * 1664525 + 1013904223) >>> 0) / 4294967296);
}

function makeSkinTexture(f) {
  const W = 512;
  const H = 128;
  const c = document.createElement("canvas");
  c.width = W;
  c.height = H;
  const g = c.getContext("2d");
  const r = makeRand(f.id * 7919 + 13);
  const v = f.variety;
  g.fillStyle = v.base;
  g.fillRect(0, 0, W, H);
  const blob = (x, y, rx, ry, col) => {
    g.save();
    g.filter = "blur(2px)";
    g.fillStyle = col;
    g.beginPath();
    for (let i = 0; i <= 9; i++) {
      const a = (i / 9) * TAU;
      const wob = 0.75 + r() * 0.5;
      const px = x + Math.cos(a) * rx * wob;
      const py = y + Math.sin(a) * ry * wob;
      if (i) g.lineTo(px, py);
      else g.moveTo(px, py);
    }
    g.closePath();
    g.fill();
    g.restore();
  };
  if (v.name === "minnow") {
    const t = new THREE.CanvasTexture(c);
    t.colorSpace = THREE.SRGBColorSpace;
    return t;
  }
  if (v.name === "tancho") blob(W * 0.07, H * 0.5, W * 0.05, H * 0.22, "#e2380f");
  let cover = 0;
  while (cover < v.spotCover) {
    const x = W * (0.04 + r() * 0.82);
    const y = H * (0.5 + (r() - 0.5) * 0.45);
    const rx = W * (0.05 + r() * 0.09);
    const ry = H * (0.16 + r() * 0.2);
    const col = v.spots[Math.floor(r() * v.spots.length)];
    blob(x, y, rx, ry, col);
    blob(x + (r() - 0.5) * rx, y + (r() - 0.5) * ry, rx * 0.6, ry * 0.7, col);
    cover += (rx / W) * (ry / H) * 4;
  }
  const back = g.createLinearGradient(0, 0, 0, H);
  back.addColorStop(0, "rgba(255,255,255,0.18)");
  back.addColorStop(0.5, "rgba(0,0,0,0.08)");
  back.addColorStop(1, "rgba(255,255,255,0.18)");
  g.fillStyle = back;
  g.fillRect(0, 0, W, H);
  g.fillStyle = "#0a090c";
  for (const y of [H * 0.2, H * 0.8]) {
    g.beginPath();
    g.ellipse(W * 0.05, y, 4, 5, 0, 0, TAU);
    g.fill();
  }
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  t.anisotropy = 4;
  return t;
}

let cachedScaleTex = null;
function getScaleTexture() {
  if (cachedScaleTex) return cachedScaleTex;
  const W = 512;
  const H = 128;
  const c = document.createElement("canvas");
  c.width = W;
  c.height = H;
  const g = c.getContext("2d");
  g.fillStyle = "#808080";
  g.fillRect(0, 0, W, H);
  for (let row = 0; row < H / 9 + 1; row++) {
    for (let col = 0; col < W / 11 + 1; col++) {
      const x = col * 11 + (row % 2) * 5.5;
      const y = row * 9;
      const grd = g.createRadialGradient(x - 2, y, 0, x, y, 8.8);
      grd.addColorStop(0, "#b0b0b0");
      grd.addColorStop(0.8, "#808080");
      grd.addColorStop(1, "#505050");
      g.fillStyle = grd;
      g.beginPath();
      g.arc(x, y, 8.25, -Math.PI / 2, Math.PI / 2);
      g.fill();
    }
  }
  cachedScaleTex = new THREE.CanvasTexture(c);
  cachedScaleTex.wrapS = THREE.RepeatWrapping;
  cachedScaleTex.wrapT = THREE.RepeatWrapping;
  return cachedScaleTex;
}

let cachedFinTex = null;
function getFinTexture() {
  if (cachedFinTex) return cachedFinTex;
  const W = 256;
  const H = 256;
  const c = document.createElement("canvas");
  c.width = W;
  c.height = H;
  const g = c.getContext("2d");
  const grd = g.createLinearGradient(0, 0, W, 0);
  grd.addColorStop(0, "rgba(255,255,255,0.75)");
  grd.addColorStop(0.75, "rgba(255,255,255,0.45)");
  grd.addColorStop(1, "rgba(255,255,255,0)");
  g.fillStyle = grd;
  g.fillRect(0, 0, W, H);
  g.strokeStyle = "rgba(255,255,255,0.55)";
  g.lineWidth = 1.2;
  for (let i = 0; i <= 26; i++) {
    const y = (i / 26) * H;
    g.beginPath();
    g.moveTo(0, y);
    g.lineTo(W * 0.98, y + (i - 13) * 1.5);
    g.stroke();
  }
  cachedFinTex = new THREE.CanvasTexture(c);
  cachedFinTex.colorSpace = THREE.SRGBColorSpace;
  return cachedFinTex;
}

function createFastFish3D(renderer) {
  const target = new THREE.WebGLRenderTarget(1, 1, { samples: 4, depthBuffer: true });
  const scene = new THREE.Scene();
  const pmrem = new THREE.PMREMGenerator(renderer);
  scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
  scene.environmentIntensity = 0.18;
  const sun = new THREE.DirectionalLight(0xfff4e0, 1.7);
  sun.position.set(-0.45, -0.6, 1);
  scene.add(sun);
  scene.add(new THREE.HemisphereLight(0xf2efe4, 0x8a8a70, 1.25));
  const cam = new THREE.OrthographicCamera(0, 1, 0, 1, -500, 500);
  cam.position.set(0, 0, 100);
  cam.up.set(0, 1, 0);
  cam.lookAt(0, 0, 0);

  const kois = new Map();
  const alive = new Set();
  const waterColor = new THREE.Color("#3b5e58");
  const whiteColor = new THREE.Color(1, 1, 1);

  const stripCounts = [8, 8, 8, 8, 10, 14];
  const finVerts = stripCounts.reduce((acc, n) => acc + (n + 1) * 2, 0);
  const finUv = new Float32Array(finVerts * 2);
  const finIdx = [];
  let vo = 0;
  for (let s = 0; s < stripCounts.length; s++) {
    const n = stripCounts[s];
    const isTail = s === 5;
    for (let i = 0; i <= n; i++) {
      if (isTail) {
        finUv[(vo + i * 2) * 2] = i / n;
        finUv[(vo + i * 2) * 2 + 1] = 0;
        finUv[(vo + i * 2 + 1) * 2] = i / n;
        finUv[(vo + i * 2 + 1) * 2 + 1] = 1;
      } else {
        finUv[(vo + i * 2) * 2] = 0;
        finUv[(vo + i * 2) * 2 + 1] = i / n;
        finUv[(vo + i * 2 + 1) * 2] = 1;
        finUv[(vo + i * 2 + 1) * 2 + 1] = i / n;
      }
    }
    for (let i = 0; i < n; i++) {
      const a = vo + i * 2;
      finIdx.push(a, a + 1, a + 2, a + 1, a + 3, a + 2);
    }
    vo += (n + 1) * 2;
  }

  const bodyNv = (RINGS + 1) * (SIDES + 1);
  const bodyUv = new Float32Array(bodyNv * 2);
  const bodyIdx = [];
  for (let i = 0; i <= RINGS; i++) {
    for (let j = 0; j <= SIDES; j++) {
      const o = (i * (SIDES + 1) + j) * 2;
      bodyUv[o] = i / RINGS;
      bodyUv[o + 1] = j / SIDES;
    }
  }
  for (let i = 0; i < RINGS; i++) {
    for (let j = 0; j < SIDES; j++) {
      const a = i * (SIDES + 1) + j;
      const b = a + SIDES + 1;
      bodyIdx.push(a, b, a + 1, b, b + 1, a + 1);
    }
  }
  const sharedBodyUv = new THREE.BufferAttribute(bodyUv, 2);
  const sharedFinUv = new THREE.BufferAttribute(finUv, 2);

  const build = (f) => {
    const geo = new THREE.BufferGeometry();
    const pos = new THREE.BufferAttribute(new Float32Array(bodyNv * 3), 3);
    pos.setUsage(THREE.DynamicDrawUsage);
    const nrm = new THREE.BufferAttribute(new Float32Array(bodyNv * 3), 3);
    nrm.setUsage(THREE.DynamicDrawUsage);
    geo.setAttribute("position", pos);
    geo.setAttribute("normal", nrm);
    geo.setAttribute("uv", sharedBodyUv);
    geo.setIndex(bodyIdx);
    const gold = f.variety.name === "ogon" || f.variety.name === "yamabuki";
    const skinTex = makeSkinTexture(f);
    const mat = new THREE.MeshPhysicalMaterial({
      map: skinTex,
      bumpMap: getScaleTexture(),
      bumpScale: 0.35,
      roughness: gold ? 0.4 : 0.55,
      metalness: gold ? 0.3 : 0.0,
      clearcoat: 0.3,
      clearcoatRoughness: 0.4,
      side: THREE.DoubleSide,
    });
    const body = new THREE.Mesh(geo, mat);
    body.frustumCulled = false;
    scene.add(body);

    const finMat = new THREE.MeshBasicMaterial({
      map: getFinTexture(),
      color: new THREE.Color(f.variety.fin).lerp(new THREE.Color("#f3eee4"), 0.25),
      transparent: true,
      opacity: 0.68,
      side: THREE.DoubleSide,
      depthWrite: false,
      premultipliedAlpha: true,
    });
    finMat.forceSinglePass = true;
    const fgeo = new THREE.BufferGeometry();
    const finPos = new THREE.BufferAttribute(new Float32Array(finVerts * 3), 3);
    finPos.setUsage(THREE.DynamicDrawUsage);
    fgeo.setAttribute("position", finPos);
    fgeo.setAttribute("uv", sharedFinUv);
    fgeo.setIndex(finIdx);
    const finMesh = new THREE.Mesh(fgeo, finMat);
    finMesh.frustumCulled = false;
    scene.add(finMesh);
    return { body, pos, nrm, mat, skinTex, finMat, finMesh, finPos };
  };

  return {
    texture: target.texture,
    render(pond, w, h) {
      if (target.width !== w || target.height !== h) target.setSize(w, h);
      if (cam.right !== pond.w || cam.bottom !== pond.h) {
        cam.left = 0;
        cam.right = pond.w;
        cam.top = 0;
        cam.bottom = pond.h;
        cam.updateProjectionMatrix();
      }
      alive.clear();
      for (let fi = 0; fi < pond.fish.length; fi++) {
        const f = pond.fish[fi];
        alive.add(f.id);
        let k = kois.get(f.id);
        if (!k) {
          k = build(f);
          kois.set(f.id, k);
        }
        fillPose(f);
        for (let i = 0; i <= RINGS; i++) {
          catmullScalar(poseX, poseY, 16, i / RINGS);
          ptsX[i] = cmX;
          ptsY[i] = cmY;
        }
        for (let i = 0; i <= RINGS; i++) {
          const ia = i > 0 ? i - 1 : 0;
          const ib = i < RINGS ? i + 1 : RINGS;
          const dx = ptsX[ia] - ptsX[ib];
          const dy = ptsY[ia] - ptsY[ib];
          const l = Math.sqrt(dx * dx + dy * dy) || 1;
          tgX[i] = dx / l;
          tgY[i] = dy / l;
        }
        const z0 = -f.depth * f.girth * 3;
        const P = k.pos.array;
        const N = k.nrm.array;
        const invLen = f.girth / (f.length || 1);
        for (let i = 0; i <= RINGS; i++) {
          const wd = f.girth * WIDTH_LUT[i];
          const ht = wd * 0.78;
          const txi = tgX[i];
          const tyi = tgY[i];
          const nx = -tyi;
          const ny = txi;
          const slope = SLOPE_LUT[i] * invLen;
          const nose = i === 0 ? 0.0 : 1.0;
          const push = i === 0 ? f.girth * 0.25 : 0;
          const px0 = ptsX[i] + txi * push;
          const py0 = ptsY[i] + tyi * push;
          const invWd = 1 / wd;
          const invHt = 1 / ht;
          const rowOff = i * (SIDES + 1);
          for (let j = 0; j <= SIDES; j++) {
            const cx = COS_TH[j];
            const cz = SIN_TH[j];
            const v = (rowOff + j) * 3;
            const cwn = cx * wd * nose;
            P[v] = px0 + nx * cwn;
            P[v + 1] = py0 + ny * cwn;
            P[v + 2] = z0 + cz * ht;
            let ex = nx * cx * invWd;
            let ey = ny * cx * invWd;
            let ez = cz * invHt;
            const el = Math.sqrt(ex * ex + ey * ey + ez * ez) || 1;
            ex /= el;
            ey /= el;
            ez /= el;
            const lx = ex - txi * slope;
            const ly = ey - tyi * slope;
            const ll = Math.sqrt(lx * lx + ly * ly + ez * ez) || 1;
            N[v] = lx / ll;
            N[v + 1] = ly / ll;
            N[v + 2] = ez / ll;
          }
        }
        k.pos.needsUpdate = true;
        k.nrm.needsUpdate = true;
        k.mat.color.copy(whiteColor).lerp(waterColor, f.depth * 0.18);
        k.finMat.opacity = 0.68 - f.depth * 0.15;

        const F = k.finPos.array;
        let o = 0;
        const paddle = 0.85 + 0.2 * Math.sin(f.finPhase * 2.2);
        const zRoot = z0 + f.girth * 0.1;
        const zTip = z0 - f.girth * 0.05;
        for (let fs = 0; fs < 2; fs++) {
          const s0 = FIN_SPECS[fs][0];
          const size = FIN_SPECS[fs][1];
          const ri = Math.round(s0 * RINGS);
          const bx = ptsX[ri];
          const by = ptsY[ri];
          const txi = tgX[ri];
          const tyi = tgY[ri];
          const rootOff = f.girth * WIDTH_LUT[ri] * 0.8;
          const sc = FIN_SWEEP_COS[fs];
          const ss = FIN_SWEEP_SIN[fs];
          for (let side = 1; side >= -1; side -= 2) {
            const nx = -tyi * side;
            const ny = txi * side;
            const reach = f.girth * size * paddle * (1 - Math.max(0, side * f.turn) * 0.3);
            for (let q = 0; q <= 8; q++) {
              const u = q * 0.125;
              const rx = bx + nx * rootOff + txi * f.girth * (0.5 - u);
              const ry = by + ny * rootOff + tyi * f.girth * (0.5 - u);
              const ca = sc[q];
              const sa = ss[q];
              const dx = nx * ca - txi * sa;
              const dy = ny * ca - tyi * sa;
              const flen = reach * FIN_SIN_LUT[q];
              F[o] = rx;
              F[o + 1] = ry;
              F[o + 2] = zRoot;
              F[o + 3] = rx + dx * flen;
              F[o + 4] = ry + dy * flen;
              F[o + 5] = zTip;
              o += 6;
            }
          }
        }
        const zDorsal = z0 + f.girth * 0.8;
        for (let q = 0; q <= 10; q++) {
          const ri = DORSAL_IDX[q];
          const wd = f.girth * DORSAL_LUT[q] + 0.2;
          const nx = -tgY[ri];
          const ny = tgX[ri];
          const px = ptsX[ri];
          const py = ptsY[ri];
          F[o] = px - nx * wd;
          F[o + 1] = py - ny * wd;
          F[o + 2] = zDorsal;
          F[o + 3] = px + nx * wd;
          F[o + 4] = py + ny * wd;
          F[o + 5] = zDorsal;
          o += 6;
        }
        chainX[0] = ptsX[RINGS];
        chainY[0] = ptsY[RINGS];
        for (let ti = 0; ti < f.tail.length; ti++) {
          chainX[ti + 1] = f.tail[ti].x;
          chainY[ti + 1] = f.tail[ti].y;
        }
        const cLen = f.tail.length + 1;
        let tdx = chainX[cLen - 1] - chainX[0];
        let tdy = chainY[cLen - 1] - chainY[0];
        const tdl = Math.sqrt(tdx * tdx + tdy * tdy) || 1;
        tdx /= tdl;
        tdy /= tdl;
        for (let q = 0; q <= 14; q++) {
          const s = q / 14;
          catmullScalar(chainX, chainY, cLen, Math.min(1, s * 1.15));
          const spread = f.girth * TAIL_SPREAD_LUT[q];
          const fork = f.girth * TAIL_FORK_LUT[q];
          const fx = cmX + tdx * fork;
          const fy = cmY + tdy * fork;
          F[o] = fx - tdy * spread;
          F[o + 1] = fy + tdx * spread;
          F[o + 2] = z0;
          F[o + 3] = fx + tdy * spread;
          F[o + 4] = fy - tdx * spread;
          F[o + 5] = z0;
          o += 6;
        }
        k.finPos.needsUpdate = true;
      }
      for (const [id, k] of kois) {
        if (!alive.has(id)) {
          scene.remove(k.body, k.finMesh);
          k.body.geometry.dispose();
          k.finMesh.geometry.dispose();
          k.mat.dispose();
          k.skinTex.dispose();
          k.finMat.dispose();
          kois.delete(id);
        }
      }
      renderer.setRenderTarget(target);
      renderer.setClearColor(0x000000, 0);
      renderer.clear();
      renderer.render(scene, cam);
      renderer.setRenderTarget(null);
    },
    dispose() {
      target.dispose();
      pmrem.dispose();
    },
  };
}

function setColorUniform(vec, hexStr) {
  const rgb = hex(hexStr);
  vec.set(rgb[0], rgb[1], rgb[2]);
}

function createPondController({
  pond,
  getRect,
  getFishSizeRatio,
  setFishSizeRatio,
  isContextLost,
  onLookChange,
  drawGpuPass,
  requestFrame,
  cancelFrame,
  nowMs,
  initialPaused,
  initialFps,
  reduced,
}) {
  let paused = !!initialPaused;
  const pacer = createVsyncPacer(initialFps);
  let rafId = 0;

  const flow = { x: 0, y: 0 };
  const pendingMove = { clientX: 0, clientY: 0, buttons: 0, dirty: false };
  const lastWake = { active: false, x: 0, y: 0 };
  let dragging = false;
  let forwardedButtons = 0;
  let lastSplashAt = -1e9;
  let lastWakeAt = -1e9;
  let lastSparkAt = -1e9;

  const updateHoverPointer = (x, y, inside) => {
    const p = pond.pointer;
    if (!inside) {
      p.inside = false;
      p.speed = 0;
      return;
    }
    const unit = Math.min(pond.w, pond.h) * getFishSizeRatio();
    const moved = p.inside ? Math.hypot(x - p.x, y - p.y) : 0;
    p.speed = p.speed * 0.6 + Math.min(moved, unit * 0.5) * 0.4;
    p.x = x;
    p.y = y;
    p.inside = true;
    if (moved > 0.5) p.still = 0;
  };

  const emitDragWake = (x, y, now) => {
    const unit = Math.min(pond.w, pond.h) * getFishSizeRatio();
    if (!lastWake.active) {
      lastWake.active = true;
      lastWake.x = x;
      lastWake.y = y;
      return;
    }
    const dx = x - lastWake.x;
    const dy = y - lastWake.y;
    const d = Math.hypot(dx, dy);
    if (d > unit * 3) {
      lastWake.x = x;
      lastWake.y = y;
      return;
    }
    if (d < unit * 0.08 || now - lastWakeAt < WAKE_INTERVAL_MS) return;
    const power = Math.min(0.65, 0.24 + d / (unit * 0.55));
    pond.ripple(x, y, "wake", power);
    lastWakeAt = now;
    if (d >= unit * 0.12 && now - lastSparkAt >= SPARK_INTERVAL_MS && pond.sparks.length < MAX_DRAG_SPARKS) {
      const nx = -dy / d;
      const ny = dx / d;
      const sp = unit * 0.16;
      const sr = unit * 0.0085;
      pond.sparks.push(
        { x, y, vx: nx * sp, vy: ny * sp, age: 0, life: 0.38, r: sr },
        { x, y, vx: -nx * sp, vy: -ny * sp, age: 0, life: 0.38, r: sr }
      );
      lastSparkAt = now;
    }
    lastWake.x = x;
    lastWake.y = y;
  };

  const clientToPond = (clientX, clientY) => {
    const rect = getRect();
    const rw = rect.width || 1;
    const rh = rect.height || 1;
    return {
      x: ((clientX - rect.left) / rw) * pond.w,
      y: ((clientY - rect.top) / rh) * pond.h,
      inside: clientX >= rect.left && clientX <= rect.left + rw && clientY >= rect.top && clientY <= rect.top + rh,
    };
  };

  const applyPendingPointer = (now) => {
    if (!pendingMove.dirty) return;
    pendingMove.dirty = false;
    const p = clientToPond(pendingMove.clientX, pendingMove.clientY);
    const primaryHeld = (pendingMove.buttons & 1) !== 0;
    if (!primaryHeld) {
      dragging = false;
      lastWake.active = false;
    }
    updateHoverPointer(p.x, p.y, p.inside);
    if (dragging && p.inside && primaryHeld) {
      emitDragWake(p.x, p.y, now);
    }
  };

  const clearDrag = () => {
    dragging = false;
    lastWake.active = false;
  };

  const onPointerMove = (e) => {
    pendingMove.clientX = e.clientX;
    pendingMove.clientY = e.clientY;
    pendingMove.buttons = e.buttons;
    pendingMove.dirty = true;
  };

  const onPointerDown = (e) => {
    const p = clientToPond(e.clientX, e.clientY);
    if (!p.inside) return;
    pendingMove.dirty = false;
    const now = nowMs();
    updateHoverPointer(p.x, p.y, true);
    if (e.button === 2) {
      e.preventDefault();
      pond.feed(p.x, p.y);
      return;
    }
    if (e.button === 0) {
      if (now - lastSplashAt >= SPLASH_COOLDOWN_MS) {
        pond.splash(p.x, p.y);
        lastSplashAt = now;
      }
      dragging = true;
      lastWake.active = true;
      lastWake.x = p.x;
      lastWake.y = p.y;
    }
  };

  const onPointerLeave = () => {
    clearDrag();
    pendingMove.dirty = false;
    pond.pointer.inside = false;
    pond.pointer.speed = 0;
  };

  const onContextMenu = (e) => {
    e.preventDefault();
  };

  const onWheel = (e) => {
    const dx = clamp(e.deltaX * 0.0012, -WHEEL_STEP_MAX, WHEEL_STEP_MAX);
    const dy = clamp(e.deltaY * 0.0012, -WHEEL_STEP_MAX, WHEEL_STEP_MAX);
    flow.x = clamp(flow.x + dx, -FLOW_MAX, FLOW_MAX);
    flow.y = clamp(flow.y + dy, -FLOW_MAX, FLOW_MAX);
  };

  const renderFrame = (now, dt) => {
    applyPendingPointer(now);
    const fl = Math.hypot(flow.x, flow.y);
    if (fl > FLOW_MAX) {
      const sc = FLOW_MAX / fl;
      flow.x *= sc;
      flow.y *= sc;
    }
    const decay = Math.exp(-dt * 1.8);
    flow.x *= decay;
    flow.y *= decay;
    pond.current.x = flow.x;
    pond.current.y = flow.y;

    const steps = Math.max(1, Math.ceil(dt * SIM_HZ - 1e-6));
    for (let i = 0; i < steps; i++) pond.step(dt / steps);
    drawGpuPass(dt);
  };

  const loop = (t) => {
    rafId = 0;
    if (paused || isContextLost()) return;
    const ms = pacer.tick(t);
    if (ms > 0) renderFrame(t, Math.min(MAX_FRAME_S, ms / 1000));
    if (!paused && !reduced && !isContextLost()) rafId = requestFrame(loop);
  };

  const stopLoop = () => {
    if (rafId) {
      cancelFrame(rafId);
      rafId = 0;
    }
  };

  const startLoop = () => {
    if (paused || reduced || isContextLost() || rafId) return;
    pacer.restart();
    rafId = requestFrame(loop);
  };

  const koi = {
    set(s) {
      const wasPaused = paused;
      if (typeof s.paused === "boolean") paused = s.paused;
      if (typeof s.fps === "number" && s.fps > 0) pacer.setTarget(s.fps);
      if (typeof s.rain === "number") pond.rain = s.rain;
      if (typeof s.size === "number" && s.size > 0) {
        setFishSizeRatio(s.size);
        pond.setFishSize(s.size);
      }
      if (typeof s.fish === "number") pond.setFishCount(s.fish);
      if (typeof s.pads === "boolean") pond.setPadCount(s.pads ? 4 : 0);
      if (typeof s.petals === "boolean") pond.setPetalCount(s.petals ? 10 : 0);
      if (typeof s.look === "string") {
        onLookChange(s.look, paused || reduced);
      }
      if (paused) {
        clearDrag();
        forwardedButtons = 0;
        pendingMove.dirty = false;
        stopLoop();
      } else if (wasPaused) {
        startLoop();
      }
    },
    move(x, y, buttons) {
      pendingMove.clientX = x;
      pendingMove.clientY = y;
      pendingMove.buttons = buttons === undefined ? forwardedButtons : buttons;
      pendingMove.dirty = true;
    },
    down(x, y, button = 0) {
      if (button === 0) forwardedButtons = 1;
      onPointerDown({ clientX: x, clientY: y, button, preventDefault() {} });
    },
    up() {
      forwardedButtons = 0;
      clearDrag();
    },
    leave: () => {
      forwardedButtons = 0;
      onPointerLeave();
    },
    wheel(dx, dy) {
      onWheel({ deltaX: dx, deltaY: dy });
    },
    gather() {
      pond.ripple(pond.w * 0.5, pond.h * 0.5, "tap", 1);
      pond.feed(pond.w * 0.5, pond.h * 0.5);
    },
    edge() {},
    pond() {
      return pond;
    },
    pacing() {
      return { refreshHz: pacer.refreshHz(), every: pacer.every() };
    },
  };

  return {
    koi,
    loop,
    renderFrame,
    startLoop,
    stopLoop,
    clearDrag,
    onPointerMove,
    onPointerDown,
    onPointerLeave,
    onContextMenu,
    onWheel,
    isPaused: () => paused,
  };
}

function createVsyncPacer(initialFps) {
  const ring = new Float64Array(PACE_SAMPLES);
  const sorted = new Float64Array(PACE_SAMPLES);
  let count = 0;
  let head = 0;
  let target = initialFps > 0 ? initialFps : POND_FPS;
  let period = 0;
  let k = 1;
  let lastTick = 0;
  let owed = 0;
  let first = true;

  const measure = () => {
    for (let i = 0; i < count; i++) {
      const v = ring[i];
      let j = i;
      while (j > 0 && sorted[j - 1] > v) {
        sorted[j] = sorted[j - 1];
        j--;
      }
      sorted[j] = v;
    }
    const median = count & 1 ? sorted[count >> 1] : (sorted[count / 2 - 1] + sorted[count / 2]) / 2;
    let span = 0;
    let vsyncs = 0;
    for (let i = 0; i < count; i++) {
      span += ring[i];
      vsyncs += Math.max(1, Math.round(ring[i] / median));
    }
    period = span / vsyncs;
    k = Math.max(1, Math.floor((1000 / period / target) * (1 + PACE_SLACK)));
  };

  return {
    tick(t) {
      const gap = lastTick > 0 ? t - lastTick : 0;
      lastTick = t;
      if (gap > 0 && gap < PACE_GAP_MS) {
        ring[head] = gap;
        head = (head + 1) % PACE_SAMPLES;
        if (count < PACE_SAMPLES) count++;
        measure();
      }
      if (first || period <= 0) {
        first = false;
        owed = 0;
        return 1000 / SIM_HZ;
      }
      owed += gap > 0 ? Math.max(1, Math.round(gap / period)) : 1;
      if (owed < k) return 0;
      const ms = owed * period;
      owed = 0;
      return ms;
    },
    setTarget(fps) {
      if (fps > 0) target = fps;
      if (period > 0) measure();
    },
    restart() {
      lastTick = 0;
      first = true;
    },
    refreshHz: () => (period > 0 ? 1000 / period : 0),
    every: () => k,
  };
}

function mountPond() {
  if (document.documentElement) document.documentElement.style.background = "#062a33";
  if (document.body) document.body.style.background = "#062a33";

  const defaults = { look: "natural", fish: 10, rain: 0.25, pads: true, petals: true, fps: POND_FPS, paused: false, dpr: 1, size: 0.18 };
  const settings = { ...defaults, ...(window.__koiInit || {}) };
  const dpr = Math.min(2, settings.dpr || window.devicePixelRatio || 1);
  let fishSizeRatio = settings.size || 0.18;

  const root = document.getElementById("root") || document.body;
  root.innerHTML = "";
  const canvas = document.createElement("canvas");
  canvas.style.cssText = "position:fixed;inset:0;width:100%;height:100%;display:block;touch-action:manipulation";
  root.appendChild(canvas);

  const renderer = new THREE.WebGLRenderer({
    canvas,
    antialias: false,
    alpha: false,
    powerPreference: "high-performance",
    preserveDrawingBuffer: false,
  });
  renderer.setPixelRatio(1);
  renderer.autoClear = false;

  const quadCam = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1);
  const quadGeo = new THREE.PlaneGeometry(2, 2);
  const rtOpts = {
    type: THREE.HalfFloatType,
    format: THREE.RGBAFormat,
    minFilter: THREE.LinearFilter,
    magFilter: THREE.LinearFilter,
    depthBuffer: false,
    wrapS: THREE.ClampToEdgeWrapping,
    wrapT: THREE.ClampToEdgeWrapping,
  };
  let waveW = 0;
  let waveH = 0;
  let waveCur = 0;
  let waveStates = [new THREE.WebGLRenderTarget(1, 1, rtOpts), new THREE.WebGLRenderTarget(1, 1, rtOpts)];
  const drops = Array.from({ length: 16 }, () => new THREE.Vector4());
  const waveMat = new THREE.RawShaderMaterial({
    glslVersion: THREE.GLSL3,
    vertexShader: VERT,
    fragmentShader: stripVersion(WAVE),
    depthTest: false,
    depthWrite: false,
    uniforms: {
      state: { value: null },
      texel: { value: new THREE.Vector2() },
      drops: { value: drops },
      dropN: { value: 0 },
    },
  });
  const waveScene = new THREE.Scene();
  waveScene.add(new THREE.Mesh(quadGeo, waveMat));

  const makeCanvasTex = () => {
    const t = new THREE.Texture();
    t.minFilter = THREE.LinearFilter;
    t.magFilter = THREE.LinearFilter;
    t.generateMipmaps = false;
    t.colorSpace = THREE.NoColorSpace;
    t.flipY = false;
    t.premultiplyAlpha = true;
    return t;
  };
  let underTex = makeCanvasTex();
  let underKey = "";

  const composeMat = new THREE.RawShaderMaterial({
    glslVersion: THREE.GLSL3,
    vertexShader: VERT,
    fragmentShader: stripVersion(COMPOSE),
    depthTest: false,
    depthWrite: false,
    uniforms: {
      waves: { value: null },
      fish: { value: underTex },
      top: { value: null },
      fishgl: { value: null },
      props: { value: null },
      bakeMode: { value: 0 },
      useBake: { value: 0 },
      floorTex: { value: null },
      useGL: { value: 1 },
      fishPremul: { value: 1 },
      fishLinear: { value: 1 },
      useProps: { value: 1 },
      flipT: { value: 1 },
      topRT: { value: 1 },
      res: { value: new THREE.Vector2() },
      pond: { value: new THREE.Vector2() },
      wtexel: { value: new THREE.Vector2() },
      t: { value: 0 },
      px: { value: 1 },
      mode: { value: 1 },
      bright: { value: 1 },
      sand: { value: 0 },
      causticAmt: { value: 2.1 },
      clarity: { value: 1 },
      waveAmt: { value: 1.9 },
      film: { value: 0 },
      absorbK: { value: new THREE.Vector3(2.4, 0.92, 0.78) },
      waterDeep: { value: new THREE.Vector3() },
      waterShallow: { value: new THREE.Vector3() },
      tint: { value: new THREE.Vector3(1, 1, 1) },
      c0: { value: new THREE.Vector3() },
      c1: { value: new THREE.Vector3() },
      c2: { value: new THREE.Vector3() },
      c3: { value: new THREE.Vector3() },
    },
  });
  const composeScene = new THREE.Scene();
  composeScene.add(new THREE.Mesh(quadGeo, composeMat));

  let fish3d = createFastFish3D(renderer);
  let props3d = createProps3D(renderer);
  let sprites = createSprites(renderer);
  const injected = new WeakSet();
  let contextLost = false;

  const underCanvas = document.createElement("canvas");
  const underCtx = underCanvas.getContext("2d");
  const stoneCanvas = document.createElement("canvas");
  const stoneCtx = stoneCanvas.getContext("2d");

  let pond = null;
  let floorRT = null;
  let floorKey = "";
  let cachedStones = [];
  let drawW = 1;
  let drawH = 1;
  let rect = { left: 0, top: 0, width: 1, height: 1 };
  let frameIndex = 0;

  const resolveLook = (name) => {
    const base = LOOKS[name] || LOOKS.natural;
    return { ...base, caustics: 2.1, waves: 1.9 };
  };
  let activeLook = resolveLook(settings.look);

  const applyLookUniforms = (lk) => {
    const U = composeMat.uniforms;
    U.px.value = Math.max(1, lk.pixel * dpr);
    U.mode.value = lk.mode === "dither" ? 0 : lk.mode === "ink" ? 2 : 1;
    U.bright.value = lk.bright ?? 1;
    U.sand.value = lk.floor === "pebbles" ? 2 : lk.floor === "sand" ? 1 : 0;
    U.causticAmt.value = lk.caustics ?? 1;
    U.clarity.value = lk.clarity ?? 1;
    U.film.value = lk.film ? 1 : 0;
    U.waveAmt.value = lk.waves ?? 1;
    const ab = lk.absorb ?? [2.4, 0.92, 0.78];
    U.absorbK.value.set(ab[0], ab[1], ab[2]);
    setColorUniform(U.waterDeep.value, lk.deep);
    setColorUniform(U.waterShallow.value, lk.shallow);
    setColorUniform(U.tint.value, lk.tint ?? "#ffffff");
    for (let i = 0; i < 4; i++) setColorUniform(U[`c${i}`].value, lk.palette[i]);
  };

  const bakeStoneShadows = () => {
    if (!pond) return;
    const W = underCanvas.width;
    const H = underCanvas.height;
    stoneCanvas.width = W;
    stoneCanvas.height = H;
    stoneCtx.setTransform(1, 0, 0, 1, 0, 0);
    stoneCtx.clearRect(0, 0, W, H);
    cachedStones = pond.border > 0 ? stonesFor(pond).stones : [];
    if (!cachedStones.length) return;
    stoneCtx.setTransform(W / pond.w, 0, 0, H / pond.h, 0, 0);
    for (let i = 0; i < cachedStones.length; i++) {
      const st = cachedStones[i];
      const cx = st.x + st.rx * 0.3;
      const cy = st.y + st.ry * 0.45;
      const g = stoneCtx.createRadialGradient(cx, cy, st.rx * 0.3, cx, cy, st.rx * 1.35);
      g.addColorStop(0, "rgba(0,0,0,0.48)");
      g.addColorStop(1, "rgba(0,0,0,0)");
      stoneCtx.fillStyle = g;
      stoneCtx.beginPath();
      stoneCtx.arc(cx, cy, st.rx * 1.35, 0, TAU);
      stoneCtx.fill();
    }
  };

  const drawUnderFast = () => {
    const W = underCanvas.width;
    const H = underCanvas.height;
    const sx = W / pond.w;
    const sy = H / pond.h;
    const unit = Math.min(pond.w, pond.h) * 0.11;
    underCtx.setTransform(1, 0, 0, 1, 0, 0);
    underCtx.clearRect(0, 0, W, H);
    underCtx.drawImage(stoneCanvas, 0, 0);
    underCtx.setTransform(sx, 0, 0, sy, 0, 0);
    for (let i = 0; i < pond.weeds.length; i++) {
      const w = pond.weeds[i];
      const sway = Math.sin(pond.t * 0.6 + w.phase) * 0.3 + pond.current.x * 0.5;
      const a = w.dir + sway;
      const nx = -Math.sin(w.dir);
      const ny = Math.cos(w.dir);
      const mx = w.x + Math.cos(w.dir + sway * 0.4) * w.len * 0.5;
      const my = w.y + Math.sin(w.dir + sway * 0.4) * w.len * 0.5;
      const ex = w.x + Math.cos(a) * w.len;
      const ey = w.y + Math.sin(a) * w.len;
      const wd = w.len * 0.09;
      underCtx.fillStyle = w.phase > 3 ? "rgba(52,82,46,0.5)" : "rgba(72,98,52,0.42)";
      underCtx.beginPath();
      underCtx.moveTo(w.x + nx * wd, w.y + ny * wd);
      underCtx.quadraticCurveTo(mx + nx * wd * 1.4, my + ny * wd * 1.4, ex, ey);
      underCtx.quadraticCurveTo(mx - nx * wd * 1.4, my - ny * wd * 1.4, w.x - nx * wd, w.y - ny * wd);
      underCtx.closePath();
      underCtx.fill();
    }
    underCtx.fillStyle = "rgba(0,0,0,0.6)";
    for (let i = 0; i < pond.pads.length; i++) {
      const p = pond.pads[i];
      const px = p.x + p.r * 0.35;
      const py = p.y + p.r * 0.5;
      underCtx.beginPath();
      underCtx.moveTo(px, py);
      underCtx.arc(px, py, p.r, p.angle + p.notch * 0.5, p.angle + TAU - p.notch * 0.5);
      underCtx.closePath();
      underCtx.fill();
    }
    underCtx.fillStyle = "rgba(0,0,0,0.4)";
    for (let i = 0; i < pond.petals.length; i++) {
      const p = pond.petals[i];
      const o = unit * (0.06 + p.z * 0.8);
      const pr = p.r * (1 + p.z * 0.6);
      underCtx.beginPath();
      underCtx.ellipse(p.x + o, p.y + o * 1.4, pr, pr * 0.62, p.angle, 0, TAU);
      underCtx.fill();
    }
  };

  const ensureWaves = (aspect) => {
    const w = 384;
    const h = Math.max(32, Math.round(384 / aspect));
    if (w === waveW && h === waveH) return;
    waveW = w;
    waveH = h;
    waveStates.forEach((s) => s.dispose());
    waveStates = [new THREE.WebGLRenderTarget(w, h, rtOpts), new THREE.WebGLRenderTarget(w, h, rtOpts)];
    for (const s of waveStates) {
      renderer.setRenderTarget(s);
      renderer.setClearColor(0x000000, 1);
      renderer.clear();
    }
    renderer.setRenderTarget(null);
    waveMat.uniforms.texel.value.set(1 / waveW, 1 / waveH);
    composeMat.uniforms.wtexel.value.set(1 / waveW, 1 / waveH);
  };

  const ensureFloorBake = () => {
    if (!pond) return;
    const fk = `${activeLook.floor || ""}|${pond.w.toFixed(0)}x${pond.h.toFixed(0)}|${drawW}x${drawH}`;
    if (fk === floorKey && floorRT) return;
    floorKey = fk;
    const bw = Math.min(2048, drawW);
    const bh = Math.max(1, Math.round((bw * drawH) / drawW));
    floorRT?.dispose();
    floorRT = new THREE.WebGLRenderTarget(bw, bh, { minFilter: THREE.LinearFilter, magFilter: THREE.LinearFilter, depthBuffer: false });
    const U = composeMat.uniforms;
    U.bakeMode.value = 1;
    U.res.value.set(bw, bh);
    U.mode.value = 1;
    renderer.setRenderTarget(floorRT);
    renderer.render(composeScene, quadCam);
    renderer.setRenderTarget(null);
    U.bakeMode.value = 0;
    U.res.value.set(drawW, drawH);
    U.mode.value = activeLook.mode === "dither" ? 0 : activeLook.mode === "ink" ? 2 : 1;
    U.floorTex.value = floorRT.texture;
    U.useBake.value = 1;
  };

  const drawGpuPass = (dt = 1 / SIM_HZ) => {
    if (!pond || contextLost) return;
    if (frameIndex % Math.max(1, Math.round(UNDER_MS / 1000 / dt)) === 0) {
      drawUnderFast();
      underTex.needsUpdate = true;
    }
    props3d.render(pond, drawW, drawH, cachedStones);
    sprites.render(pond, drawW, drawH);
    fish3d.render(pond, drawW, drawH);

    let dropCount = 0;
    const shortSide = Math.min(pond.w, pond.h);
    for (let i = 0; i < pond.ripples.length; i++) {
      const rp = pond.ripples[i];
      if (injected.has(rp) || rp.age < 0 || dropCount >= 16) continue;
      injected.add(rp);
      const st = STRENGTH[rp.kind];
      drops[dropCount++].set(rp.x / pond.w, rp.y / pond.h, (st[0] * shortSide) / pond.w, st[1] * rp.power * 0.05);
    }
    const waveSteps = clamp(Math.round(dt * WAVE_HZ), 1, 6);
    for (let i = 0; i < waveSteps; i++) {
      waveMat.uniforms.state.value = waveStates[waveCur].texture;
      waveMat.uniforms.dropN.value = i === 0 ? dropCount : 0;
      renderer.setRenderTarget(waveStates[1 - waveCur]);
      renderer.render(waveScene, quadCam);
      waveCur = 1 - waveCur;
    }
    renderer.setRenderTarget(null);
    composeMat.uniforms.waves.value = waveStates[waveCur].texture;
    composeMat.uniforms.t.value = pond.t;
    renderer.render(composeScene, quadCam);
    frameIndex++;
    window.__frames = (window.__frames || 0) + 1;
  };

  const createPond = (cssW, cssH) => {
    pond = new Pond({
      width: cssW,
      height: cssH,
      fish: settings.fish,
      fishSize: fishSizeRatio,
      pads: settings.pads ? 4 : 0,
      petals: settings.petals ? 10 : 0,
      minnows: 4,
      seed: 7,
    });
    pond.rain = settings.rain;
    pond.style = settings.look;
    pond.border = Math.min(cssW, cssH) * 0.06;
  };

  const fit = (force = false) => {
    const r = canvas.getBoundingClientRect();
    rect = { left: r.left, top: r.top, width: Math.max(1, r.width), height: Math.max(1, r.height) };
    const cssW = Math.max(1, Math.round(rect.width));
    const cssH = Math.max(1, Math.round(rect.height));
    const nextDrawW = Math.max(1, Math.round(cssW * dpr));
    const nextDrawH = Math.max(1, Math.round(cssH * dpr));
    if (!force && pond && nextDrawW === drawW && nextDrawH === drawH && cssW === pond.w && cssH === pond.h) {
      return;
    }
    drawW = nextDrawW;
    drawH = nextDrawH;
    renderer.setSize(drawW, drawH, false);
    underCanvas.width = Math.max(1, Math.round(cssW * UNDER_SCALE));
    underCanvas.height = Math.max(1, Math.round(cssH * UNDER_SCALE));
    const uk = `${underCanvas.width}x${underCanvas.height}`;
    if (force || uk !== underKey) {
      underTex.dispose();
      underTex = makeCanvasTex();
      underTex.image = underCanvas;
      composeMat.uniforms.fish.value = underTex;
      underKey = uk;
    }
    if (!pond) {
      createPond(cssW, cssH);
    } else if (cssW !== pond.w || cssH !== pond.h) {
      pond.resize(cssW, cssH);
      pond.border = Math.min(cssW, cssH) * 0.06;
    }
    composeMat.uniforms.pond.value.set(pond.w, pond.h);
    composeMat.uniforms.res.value.set(drawW, drawH);
    composeMat.uniforms.fishgl.value = fish3d.texture;
    composeMat.uniforms.props.value = props3d.texture;
    composeMat.uniforms.top.value = sprites.texture;
    applyLookUniforms(activeLook);
    ensureWaves(pond.w / pond.h);
    bakeStoneShadows();
    drawUnderFast();
    underTex.needsUpdate = true;
    ensureFloorBake();
    frameIndex = 0;
    if (!contextLost && (controller.isPaused() || reduced)) {
      drawGpuPass();
    }
  };

  const onContextLost = (e) => {
    e.preventDefault();
    contextLost = true;
    controller.stopLoop();
  };

  const onContextRestored = () => {
    contextLost = false;
    fish3d.dispose();
    props3d.dispose();
    sprites.dispose();
    floorRT?.dispose();
    floorRT = null;
    floorKey = "";
    waveW = 0;
    waveH = 0;
    waveCur = 0;
    underKey = "";
    fish3d = createFastFish3D(renderer);
    props3d = createProps3D(renderer);
    sprites = createSprites(renderer);
    fit(true);
    if (!controller.isPaused() && !reduced) {
      controller.startLoop();
    }
  };

  const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  createPond(Math.max(1, Math.round(window.innerWidth)), Math.max(1, Math.round(window.innerHeight)));
  const controller = createPondController({
    pond,
    getRect: () => rect,
    getFishSizeRatio: () => fishSizeRatio,
    setFishSizeRatio: (v) => {
      fishSizeRatio = v;
    },
    isContextLost: () => contextLost,
    onLookChange: (lookName, stillDraw) => {
      pond.style = lookName;
      activeLook = resolveLook(lookName);
      applyLookUniforms(activeLook);
      ensureFloorBake();
      if (!contextLost && stillDraw) drawGpuPass();
    },
    drawGpuPass,
    requestFrame: (fn) => window.requestAnimationFrame(fn),
    cancelFrame: (id) => window.cancelAnimationFrame(id),
    nowMs: () => performance.now(),
    initialPaused: !!settings.paused,
    initialFps: settings.fps > 0 ? settings.fps : POND_FPS,
    reduced,
  });

  fit(true);
  const ro = new ResizeObserver(() => fit(false));
  ro.observe(canvas);
  window.addEventListener("resize", () => fit(false), { passive: true });
  canvas.addEventListener("webglcontextlost", onContextLost);
  canvas.addEventListener("webglcontextrestored", onContextRestored);
  canvas.addEventListener("pointermove", controller.onPointerMove, { passive: true });
  canvas.addEventListener("pointerdown", controller.onPointerDown);
  canvas.addEventListener("pointerleave", controller.onPointerLeave, { passive: true });
  canvas.addEventListener("pointercancel", controller.onPointerLeave, { passive: true });
  canvas.addEventListener("contextmenu", controller.onContextMenu);
  window.addEventListener("pointerup", controller.clearDrag, { passive: true });
  window.addEventListener("blur", controller.clearDrag, { passive: true });
  window.addEventListener("wheel", controller.onWheel, { passive: true });

  window.koi = controller.koi;

  if (reduced) {
    for (let i = 0; i < 120; i++) pond.step(1 / 60);
    controller.renderFrame(performance.now(), 1 / 60);
  } else {
    controller.startLoop();
  }
}

if (document.readyState === "loading") {
  window.addEventListener("DOMContentLoaded", mountPond, { once: true });
} else {
  mountPond();
}
