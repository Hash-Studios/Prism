#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uImageSize;
// Phone tilt, -1 to 1 on each axis.
uniform vec2 uTilt;
// Largest shift as a share of the visible image. Keep it small: the map is low resolution.
uniform float uStrength;
// Additive Lock Screen Composer top scrim uniforms (default 0.0 preserves plain tilt rendering).
uniform float uScrimStrength;
uniform float uScrimHeight;
uniform float uScrimDepthMask;
uniform float uFgThreshold;
uniform sampler2D uImage;
// Grey depth map, bright is near.
uniform sampler2D uDepth;

out vec4 fragColor;

void main() {
  vec2 p = FlutterFragCoord().xy / uSize;
  float viewAspect = uSize.x / uSize.y;
  float imageAspect = uImageSize.x / uImageSize.y;
  vec2 visible = viewAspect > imageAspect ? vec2(1.0, imageAspect / viewAspect) : vec2(viewAspect / imageAspect, 1.0);
  // Zoom in by the largest shift so a shifted sample never leaves the image.
  visible *= 1.0 - 2.0 * uStrength;
  vec2 uv = 0.5 + (p - 0.5) * visible;
  float near = texture(uDepth, uv).r - 0.5;
  vec2 shiftedUv = uv + uTilt * near * 2.0 * uStrength;
  vec4 color = texture(uImage, shiftedUv);
  if (uScrimStrength > 0.0 && uScrimHeight > 0.0) {
    float grad = smoothstep(uScrimHeight, uScrimHeight * 0.55, p.y);
    float fgMask = 1.0;
    if (uScrimDepthMask > 0.5) {
      float depthVal = texture(uDepth, clamp(shiftedUv, vec2(0.0), vec2(1.0))).r;
      float fgProtect = smoothstep(uFgThreshold - 0.08, uFgThreshold + 0.08, depthVal);
      fgMask = 1.0 - fgProtect * 0.85;
    }
    float finalScrim = clamp(uScrimStrength * grad * fgMask, 0.0, 0.9);
    color.rgb *= (1.0 - finalScrim);
  }
  fragColor = color;
}
