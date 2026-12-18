#version 460 core
// Slime surface shading: the Flutter twin of SlimeStyle.Field.image(progress:ink:) on the Mac.
// One fragment per field texel. The glyph's signed distance arrives packed in a texture (16-bit
// fixed point in R,G); the pool's distance is analytic. Between the two the surface tension
// joins adjacent stems, and the shading follows the changing normal.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;   // field size in texels
uniform float uEm;    // one em in texels
uniform float uQ;     // 0 = pool, 1 = letters
uniform vec3 uInk;
uniform sampler2D uGlyph;

out vec4 fragColor;

const float kRange = 16.0;  // the packed distance spans [-kRange, kRange] em

float glyphAt(vec2 px) {
  vec4 c = texture(uGlyph, (px + 0.5) / uSize);
  float q = floor(c.r * 255.0 + 0.5) * 256.0 + floor(c.g * 255.0 + 0.5);
  return (q / 65535.0 * 2.0 * kRange - kRange) * uEm;
}

float poolAt(vec2 px) {
  float u = (px.x + 0.5) / uSize.x * 2.0 - 1.0;
  float bend = 0.034 * sin(u * 5.7) + 0.042 * cos(u * 3.8);
  float radius = 0.265 + 0.032 * cos(8.0 * u + 0.6) + 0.018 * sin(12.0 * u);
  float v = ((px.y + 0.5) - uSize.y * 0.5) / max(1.0, uEm) + bend;
  return (sqrt(u * u * 0.112 + v * v) - radius) * uEm;
}

float fieldAt(vec2 px) {
  float g = glyphAt(px);
  if (uQ >= 1.0) return g;
  float bridge = 0.087 * uEm * uQ * (1.0 - uQ);
  return g * uQ + poolAt(px) * (1.0 - uQ) - bridge;
}

void main() {
  // A single exit: several returns in main() can crash the Windows (Direct3D) backend.
  vec2 px = floor(FlutterFragCoord().xy);
  vec4 result = vec4(0.0);
  bool interior = px.x >= 1.0 && px.y >= 1.0 && px.x <= uSize.x - 2.0 && px.y <= uSize.y - 2.0;
  if (interior) {
    float f = fieldAt(px);
    if (f < 0.55) {
      float nx = (fieldAt(px + vec2(1.0, 0.0)) - fieldAt(px - vec2(1.0, 0.0))) * 0.5;
      float ny = (fieldAt(px + vec2(0.0, 1.0)) - fieldAt(px - vec2(0.0, 1.0))) * 0.5;
      float radius = max(1.4, uEm * (0.135 - 0.091 * uQ));
      float rim = clamp(1.0 + f / radius, 0.0, 1.0);
      float n = (-0.46 * nx - 0.88 * ny) * rim;
      float band = max(0.0, 1.0 - abs(n - 0.53) * 4.7);
      float glint = band * band * 0.80 + max(0.0, -n) * 0.26;
      float vertical = px.y / uSize.y;
      float sky = 0.64 + 0.16 * cos(vertical * 8.0 - 2.8) + 0.09 * cos(vertical * 17.0 + 0.6);
      float light = sky + 0.35 * n + 0.18 * (1.0 - rim) + 0.12 * uQ;
      float a = min(1.0, 0.55 - f);
      result = vec4(clamp(uInk * light + glint, 0.0, 1.0) * a, a);
    }
  }
  fragColor = result;
}
