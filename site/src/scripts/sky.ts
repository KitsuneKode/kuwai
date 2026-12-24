import { altitude, HORIZON, palette, sunX, type RGB } from "../lib/sky";
import { still } from "./spring";

const v = (c: RGB) => `vec3(${c.map((n) => n.toFixed(4)).join(",")})`;
const p = palette;

const FRAGMENT = `precision highp float;
uniform vec2 r;uniform vec4 s;uniform float w,dim,hz,sc;
float H(vec2 q){vec3 t=fract(q.xyx*.1031);t+=dot(t,t.yzx+33.33);return fract((t.x+t.y)*t.z);}
float B(vec2 q,float k){return exp(-dot(q,q)*k);}
float N(vec2 q){vec2 i=floor(q),f=fract(q);f=f*f*(3.-2.*f);return mix(mix(H(i),H(i+vec2(1,0)),f.x),mix(H(i+vec2(0,1)),H(i+1.),f.x),f.y);}
vec3 C(float e,vec3 a,vec3 b,vec3 c){return mix(mix(a,b,smoothstep(0.,.3,e)),c,smoothstep(.18,.95,e));}
float day,night;
vec3 sky(vec2 q){
float ar=r.x/r.y,dx=abs(q.x-s.x)*ar;
vec3 low=mix(${v([0.4, 0.29, 0.36])},${v(p.duskLow)},exp(-dx*dx*2.2));
vec3 c=mix(C(q.y,low,${v(p.duskMid)},${v(p.duskTop)}),C(q.y,${v(p.nightLow)},${v(p.nightMid)},${v(p.nightTop)}),night);
c=mix(c,C(q.y,${v(p.dayLow)},${v(p.dayMid)},${v(p.dayTop)}),day);
float d=length(vec2(dx,(q.y-s.y)*(1.-hz)));
vec3 warm=mix(vec3(1.,.5,.24),vec3(1.,.97,.9),smoothstep(.05,.6,s.z));
c+=warm*(exp(-d*4.5)*.34+exp(-d*13.)*.4)*(1.-night)*(1.-.55*day);
return mix(c,c*${v(p.dim)},dim*day);}
void main(){
vec2 u=gl_FragCoord.xy/r;float ar=r.x/r.y;
day=smoothstep(.02,.4,s.z);night=smoothstep(.02,-.36,s.z);
vec3 c;vec2 m=ar<.8?vec2(.78,.24):vec2(.74,.66);
if(u.y>hz){
float e=(u.y-hz)/(1.-hz);vec2 q=vec2(u.x,e);
c=sky(q);
vec2 a=vec2(u.x*ar,u.y);
float haze=N(vec2(u.x*ar*1.6+w*.02,e*7.))*.6+N(vec2(u.x*ar*4.-w*.03,e*19.))*.4;
c+=(haze-.5)*(.05+.07*(1.-day)*(1.-night))*smoothstep(.0,.12,e)*smoothstep(.75,.2,e)*(1.-dim*day*.7);
float d=length(vec2((u.x-s.x)*ar,(e-s.y)*(1.-hz)));
vec3 disc=mix(vec3(1.,.72,.46),vec3(1.,.985,.95),smoothstep(.0,.5,s.z));
c=mix(c,disc,smoothstep(.0365+.004*day,.0345-(.007+.009*dim)*day,d)*(1.-night)*mix(1.,.72,dim*day));
vec2 g=floor(a*150.),f=fract(a*150.)-.5;float h=H(g);
c+=night*step(.9875,h)*smoothstep(.42,.0,length(f+vec2(H(g+7.)-.5,H(g+3.)-.5)*.5))*(.25+.75*H(g+1.))*smoothstep(.04,.4,e);
vec2 mv=vec2((u.x-m.x)*ar,(e-m.y)*(1.-hz));float md=length(mv);mv/=.03;
c+=night*vec3(.62,.7,.85)*(exp(-md*7.)*.13+exp(-md*22.)*.2);
if(md<.031&&night>.4){
float mo=smoothstep(.0305,.029,md);
float sea=B(mv-vec2(-.34,.3),7.)+B(mv-vec2(.2,.42),14.)*.8+B(mv-vec2(-.46,-.2),12.)*.7+B(mv-vec2(.42,.02),16.)*.7+B(mv-vec2(.05,-.55),30.)*.35;
c=mix(c,vec3(.95,.955,.97)*(1.-.17*min(sea,1.))*(1.-.16*dot(mv,mv)),mo*smoothstep(.4,.95,night));}
}else{
float d=(hz-u.y)/hz,z=1./(d+.045);
vec2 q=vec2((u.x-.5)*ar*z,z*1.9);
float n=N(q*vec2(3.4,5.)+vec2(w*.35,w*.5))*.55+N(q*vec2(8.,13.)-vec2(w*.3,w*.62))*.3+N(q*vec2(19.,31.)+vec2(w*.5,-w))*.15;
float k=(n-.5)*smoothstep(0.,.35,d);
c=sky(vec2(u.x+k*.09,clamp(d*.8+.03+k*.55,0.,1.)));
vec3 deep=mix(mix(${v(p.duskSea)},${v(p.nightSea)},night),${v(p.daySea)},day);
deep=mix(deep,deep*${v(p.dim)},dim*day);
c=mix(c,deep,clamp(.4+.3*d-k*.8,0.,1.));
float t=N(q*vec2(7.,24.)+vec2(0.,w*1.4))*.6+N(q*vec2(15.,52.)-vec2(0.,w*1.9))*.4;
float sp=exp(-pow(abs(u.x-s.x)*ar/(.035+.2*d),2.));
float low=smoothstep(-.16,.02,s.z);
c+=mix(vec3(1.,.6,.34),vec3(1.,.97,.9),day)*sp*smoothstep(.5,.78,t)*low*(.75-.45*day)*(1.-.45*d)*mix(1.,.5,dim);
float mp=exp(-pow(abs(u.x-m.x)*ar/(.03+.17*d),2.));
c+=vec3(.7,.78,.92)*mp*smoothstep(.5,.8,t)*night*.55*(1.-.5*d);
c=mix(c,sky(vec2(u.x,.0)),smoothstep(.05,0.,d)*.6);
}
c+=(H(gl_FragCoord.xy+w)-.5)*.014;
gl_FragColor=vec4(c,1.);}`;

export interface Look {
  hour: number;
  dim: number;
}

export class Sky {
  ok = false;
  private gl: WebGLRenderingContext | null = null;
  private at: Record<string, WebGLUniformLocation | null> = {};
  private wave = 0;
  private energy = 0;
  private last = 0;
  private raf = 0;
  private detail = 1;
  private slow = 16;
  private seen = 0;
  private look: Look = { hour: 6.2, dim: 0 };
  hidden = false;
  constructor(readonly canvas: HTMLCanvasElement) {}

  start(): boolean {
    const forced = location.search.includes("sky");
    const gl = this.canvas.getContext("webgl", { alpha: false, antialias: false, depth: false, powerPreference: "low-power", failIfMajorPerformanceCaveat: !forced });
    if (!gl) return false;
    const named = gl.getExtension("WEBGL_debug_renderer_info");
    if (!forced && named && /swiftshader|llvmpipe|software|basic render/i.test(String(gl.getParameter(named.UNMASKED_RENDERER_WEBGL)))) return false;
    const program = gl.createProgram()!;
    for (const [kind, source] of [[gl.VERTEX_SHADER, "attribute vec2 a;void main(){gl_Position=vec4(a,0,1);}"], [gl.FRAGMENT_SHADER, FRAGMENT]] as const) {
      const shader = gl.createShader(kind)!;
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      gl.attachShader(program, shader);
    }
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return false;
    gl.useProgram(program);
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    gl.enableVertexAttribArray(0);
    gl.bindAttribLocation(program, 0, "a");
    gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
    for (const name of ["r", "s", "w", "dim", "hz"]) this.at[name] = gl.getUniformLocation(program, name);
    this.gl = gl;
    this.ok = true;
    this.canvas.addEventListener("webglcontextlost", () => this.stop());
    this.size();
    return true;
  }

  private stop() {
    this.ok = false;
    delete document.documentElement.dataset.sky;
  }

  private pace(ms: number) {
    if (ms > 160 || location.search.includes("sky")) return;
    this.slow = this.slow * 0.96 + ms * 0.04;
    if (++this.seen < 40 || this.slow < 34) return;
    this.seen = 0;
    this.slow = 16;
    this.detail *= 0.6;
    if (this.detail < 0.2) this.stop();
    else this.size();
  }

  size() {
    if (!this.gl) return;
    const w = innerWidth;
    const h = this.canvas.clientHeight || innerHeight;
    const most = w < 700 ? 520_000 : 1_500_000;
    const scale = Math.min(devicePixelRatio, Math.sqrt(most / (w * h))) * Math.sqrt(this.detail);
    this.canvas.width = Math.round(w * scale);
    this.canvas.height = Math.round(h * scale);
    this.draw();
  }

  set(look: Look, moved: number) {
    this.look = look;
    if (!this.ok || this.hidden) return;
    if (!still()) this.energy = Math.min(1, this.energy + moved);
    if (!this.raf) this.raf = requestAnimationFrame(this.frame);
  }

  stir(amount: number) {
    this.set(this.look, amount);
  }

  private frame = (now: number) => {
    const dt = this.last ? Math.min(0.05, (now - this.last) / 1000) : 1 / 60;
    if (this.last) this.pace(now - this.last);
    this.last = now;
    this.wave += dt * this.energy * 1.5;
    this.energy *= Math.exp(-dt / 0.9);
    this.draw();
    if (this.energy > 0.02 && !this.hidden && !document.hidden) this.raf = requestAnimationFrame(this.frame);
    else {
      this.raf = 0;
      this.last = 0;
    }
  };

  draw() {
    const gl = this.gl;
    if (!gl || !this.ok) return;
    const { hour, dim } = this.look;
    const alt = altitude(hour);
    gl.viewport(0, 0, this.canvas.width, this.canvas.height);
    gl.uniform2f(this.at.r, this.canvas.width, this.canvas.height);
    gl.uniform4f(this.at.s, sunX(hour), this.canvas.width > this.canvas.height * 0.8 ? alt * 0.72 : alt < 0 ? alt * 0.3 : 0.32 * (1 - Math.exp(-5 * alt)), alt, 0);
    gl.uniform1f(this.at.w, this.wave);
    gl.uniform1f(this.at.dim, dim);
    gl.uniform1f(this.at.hz, HORIZON);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }
}
