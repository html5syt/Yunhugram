#include <flutter/runtime_effect.glsl>

uniform vec2 uOrigin;
uniform vec2 uTextureScale;
uniform vec2 uHalfSize;
uniform float uRadius;
uniform float uThickness;
uniform float uPixel;
uniform vec3 uTint;
uniform float uTintAmount;
uniform sampler2D uInput;

out vec4 fragColor;

float roundedDistance(vec2 p) {
  vec2 q = abs(p) - uHalfSize + uRadius;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - uRadius;
}

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  vec2 p = pixel - uHalfSize;
  float raw = roundedDistance(p);
  if (raw > -uThickness) {
    // 用相邻物理像素估算法线，仅折射圆角边缘。
    float sd = min(raw, 0.0);
    vec2 delta = (vec2(roundedDistance(p + vec2(uPixel, 0.0)),
                       roundedDistance(p + vec2(0.0, uPixel))) - raw) / uPixel;
    float c = max(uThickness + sd, 0.0) / uThickness;
    vec3 normal = normalize(vec3(delta * c, sqrt(1.0 - c * c)));
    vec3 ray = refract(vec3(0.0, 0.0, -1.0), normal, 1.0 / 1.5);
    float h = sqrt(sd * (-2.0 * uThickness - sd));
    pixel += ray.xy * (h + 8.0 * uThickness) * 0.75 / -ray.z;
    pixel = clamp(pixel, vec2(uPixel * 0.5), uHalfSize * 2.0 - uPixel * 0.5);
  }
  vec4 source = texture(uInput, (pixel + uOrigin) * uTextureScale);
  fragColor = vec4(mix(source.rgb + uTint * (1.0 - source.a), uTint, uTintAmount), 1.0);
}
