#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 u_size;
uniform float u_time;
uniform float u_warp;
uniform float u_flash;
uniform vec4 u_core; // base button dark core rgb + light factor
uniform vec4 u_glow; // accent energy rgb + unused

out vec4 fragColor;

float hash21(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
    mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
    u.y
  );
}

float fbm(vec2 p) {
  float v = 0.0;
  float a = 0.5;
  for (int i = 0; i < 4; i++) {
    v += a * vnoise(p);
    p = p * 2.07 + vec2(13.1, 5.7);
    a *= 0.5;
  }
  return v;
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 res = max(u_size, vec2(1.0));
  vec2 sc = px / res;
  vec2 uv = (px - 0.5 * res) / res.y;
  float r = length(uv);
  float rr = max(r, 0.08);
  float a = atan(uv.y, uv.x);
  float t = u_time;

  vec3 col = u_core.rgb;
  float hz = fbm(uv * 2.8 + vec2(t * 0.35, 1.7));
  col += u_glow.rgb * hz * (0.28 + 0.32 * u_warp);

  // Swirling portal stars / sparks (inspired by ThreeUI ignition-terminal shader)
  for (int i = 0; i < 3; i++) {
    float fi = float(i);
    float ringN = 22.0 + fi * 9.0;
    vec2 sp = vec2(
      (a / 6.28318 + 0.5) * ringN,
      (0.32 + fi * 0.22) / rr + t * (1.2 + fi * 0.7)
    );
    vec2 cell = floor(sp);
    vec2 f = fract(sp);
    float h = hash21(cell + fi * 17.31);
    float on = step(0.68, h);
    vec2 c = vec2(0.2 + 0.6 * hash21(cell + 4.7), 0.5);
    vec2 dlt = f - c;
    float sy = mix(110.0, 8.0, u_warp);
    float star = on * exp(-(dlt.x * dlt.x * 130.0 + dlt.y * dlt.y * sy));
    float tw = 0.7 + 0.3 * sin(h * 81.0 + t * 7.0);
    vec3 sCol = mix(vec3(1.0, 0.96, 0.90), u_glow.rgb * 1.4, step(0.75, h));
    float fade = smoothstep(0.02, 0.24, r);
    col += sCol * star * tw * fade * (0.95 + 0.65 * u_warp);
  }

  // Central warp flare + edge vignette
  col += u_glow.rgb * (0.14 + u_warp * 0.28) * exp(-r * 3.4);
  vec2 e = sc * (1.0 - sc);
  col *= 0.45 + 0.55 * pow(max(0.0, e.x * e.y * 16.0), 0.25);
  col = mix(col, vec3(1.0, 0.98, 0.94), clamp(u_flash, 0.0, 1.0));

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
