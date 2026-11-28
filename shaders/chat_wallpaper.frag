#include <flutter/runtime_effect.glsl>

uniform vec4 uCover;
uniform vec2 uAtlasScale;
uniform vec2 uFirst;
uniform vec2 uNext;
uniform float uProgress;
uniform float uNegativeIntensity;
uniform sampler2D uAtlas;
uniform sampler2D uPattern;

out vec4 fragColor;

vec3 sampleFrame(vec2 origin, vec2 uv, float mask) {
  // 每格 60×80，柔光版存放在图集下半部。
  vec2 pixel = origin + uv * vec2(60.0, 80.0);
  vec3 base = texture(uAtlas, pixel * uAtlasScale).rgb;
  if (uNegativeIntensity > 0.0) return base * (mask * uNegativeIntensity);
  vec3 soft = texture(uAtlas, pixel * uAtlasScale + vec2(0.0, 0.5)).rgb;
  return mix(base, soft, mask);
}

void main() {
  vec2 uv = (FlutterFragCoord().xy - uCover.xy) * uCover.zw;
  float mask = texture(uPattern, uv).a;
  vec3 color = sampleFrame(uFirst, uv, mask);
  if (uProgress > 0.0) {
    color = mix(color, sampleFrame(uNext, uv, mask), uProgress);
  }
  fragColor = vec4(color, 1.0);
}
