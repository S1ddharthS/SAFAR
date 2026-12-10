#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 u_size;
uniform float u_time;
uniform float u_mode;
uniform vec2 u_pointer;
uniform vec4 u_bg; // rgb + isDark (0 or 1)
uniform vec4 u_a;  // primary accent rgb + intensity (0.5..1.2)
uniform vec4 u_b;  // secondary accent rgb + strength

out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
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
  float amp = 0.5;
  for (int i = 0; i < 4; i++) {
    v += amp * vnoise(p);
    p = p * 2.03 + vec2(17.1, 9.2);
    amp *= 0.5;
  }
  return v;
}

float bess(float x) {
  return cos(x - 0.785398) / sqrt(1.0 + abs(x));
}

float ribbonCurve(vec2 uv, float off, float w, float ph) {
  float y = 0.54 + 0.19 * sin(uv.x * 2.3 + ph) + 0.055 * cos(uv.x * 5.6 - ph * 0.7);
  float d = abs(uv.y - y - off);
  return exp(-(d * d) / max(w, 0.0005));
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 res = max(u_size, vec2(1.0));
  vec2 uv = px / res;
  float aspect = res.x / res.y;
  vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
  vec2 ptr = (u_pointer - 0.5) * vec2(aspect, 1.0);
  float isDark = u_bg.a;
  float inten = u_a.a;
  float t = u_time;

  vec3 base = u_bg.rgb;
  vec3 col = base;
  vec3 colA = u_a.rgb;
  vec3 colB = u_b.rgb;

  // Ambient soft corner pools common to all atmospheres
  float p1 = exp(-3.4 * length(p - vec2(-0.42 * aspect, -0.38) - ptr * 0.18));
  float p2 = exp(-3.0 * length(p - vec2(0.42 * aspect, 0.36) + ptr * 0.14));
  col = mix(col, mix(col, colA, isDark > 0.5 ? 0.36 : 0.17), p1 * inten);
  col = mix(col, mix(col, colB, isDark > 0.5 ? 0.32 : 0.16), p2 * inten);

  if (u_mode < 0.5) {
    // 0: Editorial / Sahara Sculpted Topographic Relief
    vec2 q = p * 2.4 + vec2(t * 0.04, -t * 0.03) + ptr * 0.18;
    float h = fbm(q);
    float hx = fbm(q + vec2(0.025, 0.0));
    float hy = fbm(q + vec2(0.0, 0.025));
    float slope = clamp((h - hx) * 14.0 + (h - hy) * 10.0, -0.35, 0.45);
    float iso = abs(fract(h * 9.0) - 0.5);
    float line = 1.0 - smoothstep(0.0, 0.085, iso);
    vec3 relief = slope > 0.0 ? mix(base, colA, slope * 0.36) : mix(base, vec3(0.0), -slope * 0.14);
    col = mix(col, relief, 0.72 * inten);
    col = mix(col, mix(colA, colB, h), line * (isDark > 0.5 ? 0.36 : 0.24) * inten);
  } else if (u_mode < 1.5) {
    // 1: Obsidian Orbital Starfield & Molten Core
    vec2 q = p - ptr * 0.12 - vec2(0.24 * aspect, -0.18);
    float r = length(q);
    float ang = atan(q.y, q.x);
    float rings = exp(-pow(abs(r - 0.42) * 14.0, 2.0)) * (0.45 + 0.55 * sin(ang * 3.0 + t * 0.6));
    rings += exp(-pow(abs(r - 0.68) * 12.0, 2.0)) * (0.45 + 0.55 * cos(ang * 2.0 - t * 0.4));
    float stars = 0.0;
    for (int i = 0; i < 2; i++) {
      float fi = float(i);
      vec2 sp = vec2((ang / 6.28318 + 0.5) * (24.0 + fi * 12.0), 0.28 / max(r, 0.08) + t * (0.38 + fi * 0.22));
      vec2 cell = floor(sp);
      vec2 f = fract(sp);
      float h = hash21(cell + fi * 19.7);
      float d = length((f - vec2(0.5)) * vec2(1.0, 2.2));
      stars += step(0.76, h) * exp(-d * d * 24.0) * smoothstep(0.04, 0.36, r);
    }
    vec3 fx = colA * (rings * 0.72 + exp(-r * 3.2) * 0.42) + mix(colA, vec3(1.0, 0.93, 0.8), 0.5) * stars * 0.9;
    col += (isDark > 0.5 ? fx : -fx * 0.22) * inten;
  } else if (u_mode < 2.5) {
    // 2: Emerald Horizon Aurora Sheets (ThreeUI LUMINA shader)
    float drift = ptr.x * 0.25;
    float w1 = sin(uv.x * 3.4 + t * 0.55 + drift) * 0.11;
    float w2 = sin(uv.x * 5.8 - t * 0.35 - drift) * 0.055;
    float yBand = 1.0 - smoothstep(0.0, 0.62, abs((1.0 - uv.y) - (0.34 + w1 + w2)));
    float mist = vnoise(vec2(uv.x * 3.5 + t * 0.15, uv.y * 2.2)) * 0.55 + 0.45;
    float aura = pow(clamp(yBand * mist * 1.45, 0.0, 1.2), 1.35);
    vec3 glow = mix(colA, colB, uv.x + 0.25 * sin(t * 0.3));
    float ridge = smoothstep(0.03, 0.0, abs((1.0 - uv.y) - (0.28 + w1 * 0.85)));
    if (isDark > 0.5) {
      col += glow * aura * 0.62 * inten + colB * ridge * 0.35 * inten;
    } else {
      col = mix(col, mix(colA, colB, 0.5), clamp(aura * 0.26 + ridge * 0.14, 0.0, 0.42) * inten);
    }
  } else if (u_mode < 3.5) {
    // 3 & 6: Ribbon Field + Halftone Dot Matrix (ThreeUI RIBBON_FIELD shader)
    vec2 rUv = vec2(uv.x + (ptr.x - 0.5) * 0.08, 1.0 - uv.y);
    float r1 = ribbonCurve(rUv, 0.04, 0.0085, t * 0.45 + 0.8);
    float r2 = ribbonCurve(rUv, -0.20, 0.011, t * 0.45 + 2.9);
    float r3 = ribbonCurve(rUv, 0.22, 0.016, t * 0.45 + 1.7);
    vec2 g = fract(px / 8.0) - 0.5;
    float dotMask = smoothstep(0.32, 0.10, length(g));
    float ribbonSum = r1 * 1.1 + r2 * 0.95 + r3 * 0.55;
    vec3 rbCol = colA * (r1 * 0.9 + r3 * 0.4) + colB * (r2 * 0.95 + r3 * 0.5);
    float dotLit = mix(0.42, 1.0, dotMask);
    if (isDark > 0.5) {
      col += rbCol * dotLit * 0.68 * inten;
    } else {
      col = mix(col, mix(colA, colB, r2 / max(ribbonSum, 0.001)), clamp(ribbonSum * dotLit * 0.24, 0.0, 0.38) * inten);
    }
  } else if (u_mode < 4.5) {
    // 4: Bell Field Standing Harmonic Waves (ThreeUI BELL_FIELD shader)
    vec2 q = p - ptr * 0.14;
    q.y += 0.06;
    float r = length(q);
    float a = atan(q.y, q.x);
    float angMode = 3.0 + 1.4 * sin(t * 0.32);
    float k = 3.2 + 0.9 * cos(t * 0.23);
    float f1 = bess(r * k * 3.14159 - t * 1.4) * cos(angMode * a + t * 0.4);
    float f2 = bess(r * k * 1.65 * 3.14159 + t * 0.9) * cos((angMode * 2.0 + 1.0) * a);
    float f = f1 + f2 * 0.32;
    float node = (1.0 - smoothstep(0.0, 0.08 + 0.06 * r, abs(f))) * smoothstep(0.10, 0.85, r);
    float anti = smoothstep(0.42, 0.96, abs(f)) * smoothstep(0.12, 0.9, r);
    if (isDark > 0.5) {
      col = mix(col, colA, node * 0.44 * inten);
      col += colB * anti * 0.24 * inten;
    } else {
      col = mix(col, colA, node * 0.22 * inten);
      col = mix(col, colB, anti * 0.12 * inten);
    }
  } else if (u_mode < 5.5) {
    // 5: Kyoto Sakura Floating Bokeh & Silk Breeze
    float silk = sin(uv.x * 3.0 + uv.y * 2.2 - t * 0.35 + fbm(p * 1.4) * 2.0);
    col = mix(col, mix(colA, colB, 0.5 + 0.5 * silk), (isDark > 0.5 ? 0.28 : 0.14) * inten);
    float bokeh = 0.0;
    for (int i = 0; i < 6; i++) {
      float fi = float(i);
      vec2 center = vec2(
        fract(0.18 + fi * 0.27 + t * 0.025 * (1.0 + mod(fi, 2.0))) * aspect - 0.5 * aspect,
        fract(0.85 - fi * 0.19 - t * 0.04 * (0.8 + 0.2 * fi)) - 0.5
      ) - ptr * 0.1;
      float d = length(p - center);
      bokeh += smoothstep(0.16, 0.02, d) * (0.45 + 0.35 * sin(t + fi));
    }
    col += mix(colA, vec3(1.0, 0.85, 0.90), 0.45) * bokeh * (isDark > 0.5 ? 0.32 : 0.18) * inten;
  } else {
    // 7: Sahara Sculpted Sun-Swept Dune Ridges
    vec2 q = p * vec2(1.4, 2.1) - ptr * 0.14;
    float wave1 = sin(q.x * 2.8 + t * 0.35 + fbm(q * 1.6) * 2.5);
    float wave2 = cos(q.x * 1.7 - q.y * 2.2 - t * 0.25);
    float ridge = pow(smoothstep(0.45, 0.99, 0.5 + 0.5 * wave1), 2.2);
    float dune = smoothstep(-0.3, 0.85, wave1 * 0.6 + wave2 * 0.4);
    vec3 tint = mix(colA, colB, dune);
    col = mix(col, tint, (isDark > 0.5 ? 0.36 : 0.22) * inten);
    col += (isDark > 0.5 ? 1.0 : -0.3) * colA * ridge * 0.22 * inten;
  }

  // Subtle film micro-grain
  float grain = (hash21(px + fract(t) * 100.0) - 0.5) * 0.018;
  col = clamp(col + grain, 0.0, 1.0);
  fragColor = vec4(col, 1.0);
}
