#include <flutter/runtime_effect.glsl>

// Flutter 将当前背板纹理和大小传给第一个采样器和向量。
uniform vec2 uInputSize;
uniform sampler2D uInput;
uniform vec2 uViewportSize;
uniform vec2 uCenter;
uniform vec2 uHalfSize;
uniform float uRadius;
uniform float uThickness;
uniform vec3 uFrostTint;
uniform vec3 uLiquidTint;

out vec4 fragColor;

float roundedDistance(vec2 p) {
  vec2 q = abs(p) - uHalfSize + uRadius;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - uRadius;
}

vec4 sampleInput(vec2 pixel) {
  vec2 uv = pixel / uInputSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uInput, uv);
}

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  if (any(greaterThan(abs(uInputSize - uViewportSize), vec2(0.5)))) {
    // 独立合成层的纹理不以窗口为原点，只保留着色。
    fragColor = mix(sampleInput(pixel), vec4(uFrostTint, 1.0), 0.76);
    return;
  }

  // 按 Telegram 的液态玻璃公式，以一个纹素的差分估算法线。
  vec2 p = pixel - uCenter;
  float raw = roundedDistance(p);
  if (raw <= -uThickness) {
    fragColor = mix(sampleInput(pixel), vec4(uLiquidTint, 1.0), 0.85);
    return;
  }
  float sd = min(raw, 0.0);
  vec2 delta = vec2(roundedDistance(p + vec2(1.0, 0.0)),
                    roundedDistance(p + vec2(0.0, 1.0))) - raw;
  float c = max(uThickness + sd, 0.0) / uThickness;
  vec3 normal = normalize(vec3(delta * c, sqrt(1.0 - c * c)));
  vec3 ray = refract(vec3(0.0, 0.0, -1.0), normal, 1.0 / 1.5);
  float h = sqrt(sd * (-2.0 * uThickness - sd));
  vec2 shift = ray.xy * (h + 8.0 * uThickness) * 0.75 / -ray.z;
  vec2 uvPixel = clamp(pixel + shift, uCenter - uHalfSize + 0.5,
                      uCenter + uHalfSize - 0.5);
  fragColor = mix(sampleInput(uvPixel), vec4(uLiquidTint, 1.0), 0.85);
}