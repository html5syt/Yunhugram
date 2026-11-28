#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uTile;
uniform vec2 uAtlasScale;
uniform vec3 uFrom;
uniform vec3 uTo;
uniform float uProgress;
uniform sampler2D uGradients;
uniform sampler2D uPattern;

out vec4 fragColor;

vec3 sampleFrame(vec3 frame, vec2 uv, float strength) {
  vec3 base = texture(uGradients, (frame.xy + uv * frame.z) * uAtlasScale).rgb;
  // 黑色柔光为底色的平方，按原版 50% 强度与图案透明度混合。
  return mix(base, base * base, strength);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 uv = p / uSize;
  float tileX = fract((p.x - uTile.x) * uTile.y);
  float strength = texture(uPattern, vec2(tileX, uv.y)).a * 0.5;
  vec3 color = sampleFrame(uFrom, uv, strength);
  if (uProgress > 0.0) {
    color = mix(color, sampleFrame(uTo, uv, strength), uProgress);
  }
  fragColor = vec4(color, 1.0);
}
