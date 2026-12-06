// Glint's liquid: a pool of liquid chrome on black, drawn by one fragment shader.
// liquid(canvas, {time, speed, focus, reach}) draws one frame at `time`, or animates when speed > 0.
// focus = [x, y] in 0..1 (from the left, from the top): where the colour gathers; past `reach` it falls to black.
// cover: how much of the frame the liquid fills (0.15 by default; lower is more black).
// fall: how hard it thins past `reach` (0.22 by default; 0.5 leaves only black there).
// from: where the thinning starts (0.2 by default), in frame heights from the focus.
// leftOnly: thin out only to the left of the focus, so the words beside the liquid stay on black.
// The look: a domain-warped field gives the liquid's shape; its rim curls over and folds follow its
// contours; the surface mirrors a black studio of white softboxes, warm and cool gels and thin ring
// lights, split into a narrow prismatic fringe at every edge. Black and silver dominate; colour
// lives in the sheens. Cost per pixel: three field() calls, one noise(), eight env() lookups.
(function () {
  const VERT = "attribute vec2 p; void main() { gl_Position = vec4(p, 0.0, 1.0); }";
  const FRAG = `
precision highp float;
uniform vec2 uRes;
uniform float uTime;
uniform vec2 uFocus;
uniform float uReach;
uniform float uCover;
uniform float uFall;
uniform float uFrom;
uniform float uLeft;

vec2 hash2(vec2 p) {
  p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
  return -1.0 + 2.0 * fract(sin(p) * 43758.5453123);
}
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(mix(dot(hash2(i), f), dot(hash2(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0)), u.x),
             mix(dot(hash2(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0)), dot(hash2(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0)), u.x), u.y);
}
float fbm3(vec2 p) {
  float s = 0.0, a = 0.5;
  mat2 m = mat2(1.6, 1.2, -1.2, 1.6);
  for (int i = 0; i < 3; i++) { s += a * noise(p); p = m * p; a *= 0.42; }
  return s;
}
float field(vec2 p, float t) {
  vec2 q = vec2(fbm3(0.9 * p + vec2(0.0, t)), fbm3(0.9 * p + vec2(4.7, 2.1) - t));
  vec2 r = vec2(fbm3(p + 1.7 * q + vec2(1.7, 9.2) + 0.6 * t), fbm3(p + 1.7 * q + vec2(8.3, 2.8) - 0.5 * t));
  return fbm3(0.8 * p + 2.0 * r) + 0.3 * q.x;
}

// A band of light centred on c with half-width w, blurred by b (antialiasing, or the out-of-focus
// glow). It keeps its area as it blurs, so a thin line fades instead of spreading into a wash.
float band(float x, float c, float w, float b) {
  return min(1.0, w / b) * (1.0 - smoothstep(abs(w - b), w + b, abs(x - c)));
}

// The studio the chrome reflects: black, with softboxes, gelled side lights and thin ring lights.
// c is the reflection's z: 1 looks back at the camera (black), -1 straight behind the liquid,
// which is what its rim sees. Which lights a surface sees depends on the way it faces; those
// masks are worked out once per pixel in main() and passed in as m0, m1, m2.
vec3 env(float c, float b, vec4 m0, vec4 m1, vec3 m2) {
  vec3 L = vec3(0.0);
  // The key: a wide white softbox, up and to the left.
  L += vec3(1.35) * band(c, 0.15, 0.15, b) * m0.x;
  // A white strip low on the left, so a cut-back edge reads as silver.
  L += vec3(1.10) * band(c, -0.34, 0.09, b) * m0.y;
  // Gels: warm up and to the right, cool down and to the right, a little violet down to the left.
  // They are narrow, and faint in the out-of-focus glow, so under frosted glass they blur to a tint, not to brown.
  float gb = 1.1 - 0.75 * smoothstep(0.1, 0.2, b);
  L += gb * vec3(1.00, 0.33, 0.14) * band(c, -0.27, 0.065, b) * m0.z;
  L += gb * vec3(0.05, 0.48, 1.00) * band(c, -0.21, 0.065, b) * m0.w;
  L += gb * vec3(0.55, 0.18, 0.75) * band(c, -0.04, 0.05, b) * m1.x;
  // Thin ring lights: fine lines that run along every edge.
  L += vec3(0.95) * band(c, -0.55, 0.022, b);
  L += vec3(0.80) * band(c, -0.68, 0.014, b) * m1.y;
  L += vec3(0.80) * band(c, -0.80, 0.016, b) * m1.z;
  // Long white strips seen in the gentle slopes inside.
  L += vec3(1.25) * band(c, 0.32, 0.050, b) * m1.w;
  L += vec3(1.10) * band(c, 0.62, 0.040, b) * m2.x;
  L += vec3(0.70) * band(c, 0.45, 0.035, b) * m2.y;
  L += vec3(0.60) * band(c, 0.76, 0.030, b) * m2.z;
  // The light behind, caught by the very rim.
  L += vec3(0.60) * smoothstep(-0.90, -0.98, c);
  return L;
}

void main() {
  vec2 frag = gl_FragCoord.xy;
  vec2 uv = (frag - 0.5 * uRes) / uRes.y;
  float t = uTime * 0.03;
  const float SC = 0.64;
  vec2 p = uv * SC + vec2(1.3, 0.4);
  float F = field(p, t);
  float e = 2.0 / uRes.y;
  vec2 gF = vec2(field(p + vec2(e, 0.0), t) - F, field(p + vec2(0.0, e), t) - F) / e * SC;

  // Away from the focus the liquid thins out into black.
  vec2 fp = vec2(uFocus.x, 1.0 - uFocus.y) * uRes;
  vec2 v = (frag - fp) / uRes.y;
  float d = uLeft > 0.5 ? max(-v.x, 0.0) : length(v);
  vec2 gd = uLeft > 0.5 ? (v.x < 0.0 ? vec2(-1.0, 0.0) : vec2(0.0)) : v / max(length(v), 1e-4);
  float span = max(uReach - uFrom, 1e-3);
  float x = clamp((d - uFrom) / span, 0.0, 1.0);
  float fallH = uFall * x * x * (3.0 - 2.0 * x);
  vec2 fallG = uFall * 6.0 * x * (1.0 - x) / span * gd;
  float h = F + uCover - fallH;
  vec2 gh = gF - fallG;
  float g = length(gh) + 1e-4;
  float px = 1.0 / uRes.y;

  // A crisp antialiased edge.
  float sheet = smoothstep(0.0, 1.6 * g * px, h);

  // The surface: a pool whose rim curls over (its height rises as the square root of h), and
  // folds that follow the liquid's contours inwards, close near the shore and wider apart deeper in.
  // The folds feel only a third of the thinning, so a cut-back edge does not crowd them.
  const float A = 0.50;
  const float R = 0.50;
  const float P = 0.13;
  const float EPS = 0.0006;
  float hh = max(h, 0.0);
  float hf = max(h + 0.67 * fallH, 0.0);
  vec2 gf = gh + 0.67 * fallG;
  float ph = 6.2832 * sqrt(hf) / P;
  // The rim curls over the same width on screen however steeply the liquid is cut back:
  // its height goes as the square root of the distance to the edge, h / g.
  float dist = hh / g;
  float k1 = 0.5 * A * inversesqrt(dist + 0.002) / g;
  float k2 = 0.5 * R * cos(ph) * inversesqrt(hf + EPS);
  vec2 gz = k1 * gh + k2 * gf;
  float s = length(gz) + 1e-5;           // the slope
  float c = 2.0 / (1.0 + s * s) - 1.0;   // the reflection's z
  vec2 a = -gz / s;                      // the way the surface faces
  float tw = 2.2 * noise(0.45 * p + vec2(7.3, -2.1) + 0.7 * t);
  vec2 ag = mat2(cos(tw), sin(tw), -sin(tw), cos(tw)) * a;
  // How far c moves across one pixel, so the finest lines blur instead of aliasing.
  float g2 = dot(gf, gf);
  float dk = 0.25 * A * pow(dist + 0.002, -1.5) + (0.25 * R * pow(hf + EPS, -1.5) + 1.5708 * R / P * abs(sin(ph)) / (hf + EPS)) * g2;
  float b = min(0.012 + 1.2 * (4.0 * s / ((1.0 + s * s) * (1.0 + s * s))) * dk * px, 0.4);

  // Which lights this surface faces (see env()).
  float diag = dot(a, vec2(0.6, 0.8)), anti = dot(a, vec2(-0.8, 0.6));
  vec4 m0 = vec4(smoothstep(0.1, 0.8, dot(a, vec2(-0.6, 0.8))), smoothstep(0.3, 0.9, -a.x),
                 smoothstep(0.0, 0.75, dot(ag, vec2(0.5, 0.866))), smoothstep(0.0, 0.75, dot(ag, vec2(0.5, -0.866))));
  vec4 m1 = vec4(smoothstep(0.2, 0.9, dot(ag, vec2(-0.6, -0.8))), 0.5 + 0.5 * anti, 0.55 + 0.45 * a.y,
                 smoothstep(0.2, 0.9, dot(a, vec2(0.95, -0.3))));
  vec3 m2 = vec3(smoothstep(0.3, 0.9, diag), smoothstep(0.2, 0.9, -diag), smoothstep(0.3, 0.9, anti));

  // Dispersion: the studio seen through seven wavelengths, each shifted a little.
  // The spread follows how fast the reflection changes on screen, so every edge gets a fringe of
  // about the same width, and a broad highlight keeps a white core instead of a wide rainbow.
  // The rate is signed this time (the rim's curl and the folds can cancel), so where the reflection
  // barely moves, such as the bottom of a shallow dip, the spread drops and no wide oil stain appears.
  vec2 dgz = (-0.25 * A * pow(dist + 0.002, -1.5) / g) * gh
           + (-1.5708 * R / P * sin(ph) / (hf + EPS) - 0.25 * R * cos(ph) * pow(hf + EPS, -1.5)) * dot(gf, gh / g) * gf;
  float rate = 4.0 * s / ((1.0 + s * s) * (1.0 + s * s)) * abs(dot(gz, dgz)) / s;   // change in c per frame height
  float D = 0.004 + min(0.014 * rate, 0.28);
  vec3 sum = vec3(0.0), wsum = vec3(0.0);
  for (int i = 0; i < 7; i++) {
    float w = float(i) / 6.0;
    vec3 sw = vec3(
      clamp(1.0 - w / 0.55, 0.0, 1.0) + 0.4 * clamp(1.0 - (1.0 - w) / 0.25, 0.0, 1.0),
      clamp(1.0 - abs(w - 0.42) / 0.36, 0.0, 1.0),
      clamp(1.0 - abs(w - 0.78) / 0.35, 0.0, 1.0));
    sum += sw * env(c + D * (w - 0.5), b, m0, m1, m2);
    wsum += sw;
  }
  vec3 col = sum / wsum;
  // A soft, out-of-focus glow of the same studio.
  col += 0.30 * env(c, 0.25, m0, m1, m2);
  // A coloured sheen on the steep slopes, warm one way and cool the other; calm liquid stays black.
  vec3 gel = vec3(1.00, 0.30, 0.16) * m0.z + vec3(0.05, 0.48, 1.00) * m0.w + vec3(0.60, 0.15, 0.70) * m1.x;
  col += 0.28 * gel * smoothstep(-0.35, -0.8, c);
  // A little more colour in the coloured parts; white stays white.
  float lum = dot(col, vec3(0.30, 0.55, 0.15));
  col = max(mix(vec3(lum), col, 1.3), 0.0);
  // Dim orange reads as brown: as a warm colour fades, let it turn red instead.
  float warm = clamp((col.r - col.b) / (col.r + 1e-3), 0.0, 1.0);
  col.g *= mix(1.0, smoothstep(0.05, 0.6, col.r), warm);

  gl_FragColor = vec4(col * sheet, 1.0);
}`;

  function compile(gl, type, src) {
    const s = gl.createShader(type);
    gl.shaderSource(s, src);
    gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
    return s;
  }

  window.liquid = function (canvas, opts) {
    const o = Object.assign({ time: 0, speed: 0, focus: [0.7, 0.5], reach: 1.1, cover: 0.15, fall: 0.22, from: 0.2, leftOnly: false }, opts || {});
    const gl = canvas.getContext("webgl", { preserveDrawingBuffer: true, antialias: false, premultipliedAlpha: false });
    if (!gl) return null;
    const prog = gl.createProgram();
    gl.attachShader(prog, compile(gl, gl.VERTEX_SHADER, VERT));
    gl.attachShader(prog, compile(gl, gl.FRAGMENT_SHADER, FRAG));
    gl.linkProgram(prog);
    gl.useProgram(prog);
    const buf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
    const loc = gl.getAttribLocation(prog, "p");
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
    const u = (n) => gl.getUniformLocation(prog, n);
    const uRes = u("uRes"), uTime = u("uTime"), uFocus = u("uFocus"), uReach = u("uReach"), uCover = u("uCover"), uFall = u("uFall"), uFrom = u("uFrom"), uLeft = u("uLeft");
    function draw(time) {
      gl.viewport(0, 0, canvas.width, canvas.height);
      gl.uniform2f(uRes, canvas.width, canvas.height);
      gl.uniform1f(uTime, time);
      gl.uniform2f(uFocus, o.focus[0], o.focus[1]);
      gl.uniform1f(uReach, o.reach);
      gl.uniform1f(uCover, o.cover);
      gl.uniform1f(uFall, o.fall);
      gl.uniform1f(uFrom, o.from);
      gl.uniform1f(uLeft, o.leftOnly ? 1 : 0);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    }
    draw(o.time);
    if (o.speed > 0) {
      const start = performance.now();
      const tick = (now) => { draw(o.time + (now - start) / 1000 * o.speed); requestAnimationFrame(tick); };
      requestAnimationFrame(tick);
    }
    return { draw };
  };
})();
