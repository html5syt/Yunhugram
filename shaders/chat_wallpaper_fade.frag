#include <flutter/runtime_effect.glsl>

uniform vec4 uCover;
uniform vec2 uAtlasScale;
uniform vec2 uFirst;
uniform vec2 uNext;
uniform float uProgress;
uniform float uFadeStart;
uniform float uFadeDirection;
uniform sampler2D uAtlas;

out vec4 fragColor;

void main() {
  vec2 xy = FlutterFragCoord().xy;
  vec2 uv = (xy - uCover.xy) * uCover.zw;
  vec3 color = texture(uAtlas, (uFirst + uv) * uAtlasScale).rgb;
  if (uProgress > 0.0) {
    vec3 next = texture(uAtlas, (uNext + uv) * uAtlasScale).rgb;
    color = mix(color, next, uProgress);
  }

  // 原版在 48dp 内等距排列四个透明度色标，之后保留最后一个色标。
  float t = clamp((xy.y - uFadeStart) * uFadeDirection / 16.0, 0.0, 3.0);
  float alpha = (85.0 * min(t, 1.0) + 72.0 * clamp(t - 1.0, 0.0, 1.0)
      + 50.0 * max(t - 2.0, 0.0)) / 255.0;
  fragColor = vec4(color * alpha, alpha);
}
