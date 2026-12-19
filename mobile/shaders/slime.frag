#version 460 core
// Slime surface: the Flutter twin of SlimeStyle.Field.shape(...) and Field.shade(...) on the Mac.
// One fragment per field texel. The word's softened signed distance (em) arrives packed in a
// texture (16-bit fixed point in R,G; its suspended bubbles in B). Per frame the Dart side sends
// the shape over time: the beads a word condenses from, the run of a melting word and the drips
// hanging from its feet. The field is evaluated at the texel and its four neighbours, and the
// shading follows the normal: a rounded body, thick wet highlights, light scattered through the
// thin lower edges, a sky reflection at grazing angles, bubbles and a faint transmitted glow.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;     // field size in texels
uniform float uEm;      // one em in texels
uniform vec2 uLines;    // baseline and cap-height rows
uniform float uMode;    // 0 settled, 1 condensing, 2 melting, 3 a free drop
uniform vec4 uGrow;     // gq, stretch, middle row, bead reach (em)
uniform vec4 uRun;      // strain, anchor row, sink (px), thin (em)
uniform vec4 uRun2;     // drain, fat, melt, phase
uniform vec2 uCounts;   // beads, drips
uniform vec4 uBeads[14];   // x, top (px), radius (em), vertical squash
uniform vec4 uDrips[16];   // x, top (px), neck radius, bulb radius (em)
uniform vec4 uDripLen[16]; // length (em)
uniform vec4 uLight;    // thin-edge colour, emission
uniform vec4 uCore;     // thick-core colour, glow gain
uniform vec4 uGlowInk;  // glow colour
uniform vec4 uSkyInk;   // reflected sky colour
uniform sampler2D uGlyph;

out vec4 fragColor;

const float kRange = 4.0;  // the packed distance spans [-kRange, kRange] em

float texel(float x, float y) {
  vec4 c = texture(uGlyph, (vec2(x, y) + 0.5) / uSize);
  float q = floor(c.r * 255.0 + 0.5) * 256.0 + floor(c.g * 255.0 + 0.5);
  return q / 65535.0 * 2.0 * kRange - kRange;
}

float bubbleAt(float x, float y) {
  return texture(uGlyph, (vec2(x, y) + 0.5) / uSize).b * 1.2;
}

float step01(float a, float b, float x) {
  float t = clamp((x - a) / (b - a), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

float sampleG(float x, float y) {
  float fx = clamp(x, 0.0, uSize.x - 1.001);
  float fy = clamp(y, 0.0, uSize.y - 1.001);
  float ix = floor(fx);
  float iy = floor(fy);
  float ax = fx - ix;
  float ay = fy - iy;
  float a = texel(ix, iy) + (texel(ix + 1.0, iy) - texel(ix, iy)) * ax;
  float b = texel(ix, iy + 1.0) + (texel(ix + 1.0, iy + 1.0) - texel(ix, iy + 1.0)) * ax;
  return a + (b - a) * ay;
}

float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - h * h * k * 0.25;
}

// A hanging drop: a neck of radius r1 at the top, a bulb of radius r2 `len` below it.
float capsule(float px, float py, float r1, float r2, float len) {
  float x = abs(px);
  float h = max(len, abs(r1 - r2) + 0.0005);
  float b = (r1 - r2) / h;
  float a = sqrt(max(0.0, 1.0 - b * b));
  float k = -b * x + a * py;
  float d = x * a + py * b - r1;
  if (k < 0.0) {
    d = sqrt(x * x + py * py) - r1;
  } else if (k > a * h) {
    float dy = py - h;
    d = sqrt(x * x + dy * dy) - r2;
  }
  return d;
}

// The field (em) at texel p, and the bubble shading carried along with the slime.
vec2 field(vec2 p) {
  float x = p.x;
  float y = p.y;
  float base = uLines.x;
  float height = max(1.0, base - uLines.y);
  float up = clamp((base - y) / height, 0.0, 1.0);
  float sy = y;
  float q = 1.0;
  float f = 0.0;
  float bub = 0.0;
  if (uMode < 0.5) {
    f = texel(x, y);
  } else if (uMode < 1.5) {
    float stretch = uGrow.y;
    sy = uGrow.z + (y - uGrow.z) / stretch;
    float gd = sampleG(x, sy) * stretch;
    float pool = 0.5;
    for (int i = 0; i < 14; i++) {
      if (float(i) >= uCounts.x) break;
      vec4 b = uBeads[i];
      float ex = (x - b.x) / uEm;
      if (abs(ex) <= uGrow.w) {
        float ey = (y - b.y) / uEm;
        pool = smin(pool, sqrt(ex * ex + ey * ey * b.w) - b.z, 0.13);
      }
    }
    q = step01(0.0, 1.0, uGrow.x * 1.6 - 0.6 * up);
    f = pool + (gd - pool) * q - 0.045 * 4.0 * q * (1.0 - q);
  } else if (uMode < 2.5) {
    // The slime stretches down from the anchor and drains from the top first.
    float u = x / uEm;
    float pace = 0.9 + 0.32 * sin(u * 6.1 + uRun2.w) + 0.22 * sin(u * 13.7 + 1.9 * uRun2.w);
    float s = uRun.x * pace;
    sy = uRun.y + (y - uRun.y - uRun.z) / (1.0 + s);
    float high = clamp((base - sy) / height, 0.0, 1.0);
    float front = uRun2.x - 0.3 * (pace - 0.9) * min(uRun.x * 4.0, 1.0);
    float gone = 0.12 * step01(front - 0.65, front + 0.2, high);
    float gather = 0.022 * (1.0 - high) * uRun2.y;
    f = sampleG(x, sy) + uRun.w + gone - gather + 0.01 * s;
    q = 1.0 - step01(0.5, 1.0, uRun2.z);
  } else {
    vec2 c = uSize * 0.5;
    f = length(p + 0.5 - c) / uEm - 0.07;
    q = 0.0;
  }
  for (int i = 0; i < 16; i++) {
    if (float(i) >= uCounts.y) break;
    vec4 d = uDrips[i];
    float ex = (x - d.x) / uEm;
    if (abs(ex) <= max(d.z, d.w) + 0.07) {
      f = smin(f, capsule(ex, (y - d.y) / uEm, d.z, d.w, uDripLen[i].x), 0.045);
    }
  }
  if (q > 0.0) {
    float by = clamp(floor(sy + 0.5), 0.0, uSize.y - 1.0);
    bub = bubbleAt(x, by) * q;
  }
  return vec2(f, bub);
}

void main() {
  // A single exit: several returns in main() can crash the Windows (Direct3D) backend.
  vec2 px = floor(FlutterFragCoord().xy);
  vec4 result = vec4(0.0);
  bool interior = px.x >= 1.0 && px.y >= 1.0 && px.x <= uSize.x - 2.0 && px.y <= uSize.y - 2.0;
  if (interior) {
    vec2 here = field(px);
    float f = here.x;
    if (f <= 0.2) {
      vec3 col = vec3(0.0);
      float alpha = 0.0;
      float cov = clamp(0.5 - f * uEm, 0.0, 1.0);
      if (cov > 0.0) {
        float gx = (field(px + vec2(1.0, 0.0)).x - field(px - vec2(1.0, 0.0)).x) * 0.5 * uEm;
        float gy = (field(px + vec2(0.0, 1.0)).x - field(px - vec2(0.0, 1.0)).x) * 0.5 * uEm;
        float glen = max(sqrt(gx * gx + gy * gy), 1e-4);
        float nx = gx / glen;
        float ny = gy / glen;
        float bevel = 0.06;
        float depth = clamp(-f / max(glen, 0.25), 0.0, bevel);
        float rise = sqrt(max(bevel * bevel - (bevel - depth) * (bevel - depth), 1e-7));
        float slope = min((bevel - depth) / max(rise, 0.2 * bevel), 4.5);
        vec3 n = normalize(vec3(nx * slope, ny * slope, 1.0));
        float thick = rise / bevel;
        vec3 light = normalize(vec3(-0.42, -0.7, 0.58));
        vec3 halfway = normalize(light + vec3(0.0, 0.0, 1.0));
        vec3 rim = normalize(normalize(vec3(0.5, 0.62, 0.6)) + vec3(0.0, 0.0, 1.0));
        float diffuse = max(dot(n, light), 0.0);
        float nh = max(dot(n, halfway), 0.0);
        float nh2 = max(dot(n, rim), 0.0);
        float h2 = nh * nh;
        float h4 = h2 * h2;
        float h8 = h4 * h4;
        float h16 = h8 * h8;
        float h64 = h16 * h16 * h16 * h16;
        float r2 = nh2 * nh2;
        float r4 = r2 * r2;
        float r8 = r4 * r4;
        float r16 = r8 * r8;
        float spec = 1.05 * h64 + 0.3 * h16;
        float spec2 = 0.36 * r16 * r16;
        float edge = 1.0 - n.z;
        float fres = edge * edge * edge;
        float sky = step01(-0.3, 0.75, -n.y);
        float thin = 1.0 - thick;
        float scatter = thin * sqrt(thin) * max(0.0, 0.5 * nx + 0.85 * ny);
        float tq = sqrt(thick);
        vec3 albedo = uLight.rgb + (uCore.rgb - uLight.rgb) * (tq * sqrt(tq));
        albedo += uGlowInk.rgb * uLight.a;
        col = albedo * (0.42 + 0.68 * diffuse) + uGlowInk.rgb * (scatter * 0.55 + spec2);
        col += vec3(spec) + uSkyInk.rgb * (fres * (0.05 + 0.42 * sky));
        col += vec3(here.y * 0.4 * thick);
        col = clamp(col, 0.0, 1.0);
        alpha = cov * (0.9 + 0.1 * thick);
        col *= alpha;
      }
      float fall = max(0.0, 1.0 - max(f, 0.0) / 0.2);
      float glow = 0.13 * fall * fall * fall * fall * (1.0 - alpha) * uCore.a;
      col += uGlowInk.rgb * glow;
      alpha += glow;
      result = vec4(min(col, vec3(1.0)), min(alpha, 1.0));
    }
  }
  fragColor = result;
}
