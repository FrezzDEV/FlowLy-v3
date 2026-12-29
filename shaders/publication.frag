#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 size;
uniform vec2 origin;
uniform vec2 backdropSize;
uniform vec2 light;
uniform sampler2D background;
uniform sampler2D frosted;
out vec4 fragColor;

void main() {
    vec2 p = FlutterFragCoord().xy;
    vec2 halfSize = size * 0.5;
    vec2 v = p - halfSize;
    // Rounded rectangle distance and analytic outward normal, in logical pixels.
    vec2 q = abs(v) - halfSize + 32.0;
    vec2 corner = max(q, vec2(0.0));
    float depth = max(0.0, 32.0 - length(corner) - min(max(q.x, q.y), 0.0));
    vec2 n = sign(v) * (length(corner) > 0.001 ? normalize(corner)
                    : (q.x > q.y ? vec2(1,0) : vec2(0,1)));
    float lens = 1.0 - smoothstep(0.0, 23.0, depth);
    vec2 tilt = light - v / halfSize;
    vec2 ray = origin + p - v * 0.035 - n * (25.0 * lens) + tilt * (2.4 + lens * 3.0);
    vec2 uv = clamp(ray / backdropSize, vec2(0.0), vec2(1.0));
    // Chromatic dispersion is limited to the very edge of the bevel.
    vec2 split = 1.35 * n * lens / backdropSize;
    vec3 edge = vec3(texture(background, uv + split).r,
                     texture(background, uv).g,
                     texture(background, uv - split).b);
    vec3 base = mix(texture(frosted, uv).rgb, edge, lens * 0.86);
    vec3 tint = vec3(0.046,0.049,0.063);
    float reflectivity = pow(max(0.0, dot(n, normalize(tilt + vec2(0.001)))), 3.0);
    float gleam = pow(max(0.0, dot(n, normalize(light + vec2(0.001)))), 3.0);
    float falloff = max(0.0, 1.0 - length(tilt) * 0.44);
    vec3 glass = mix(tint, base, 0.41 + 0.43 * lens);
    glass += 0.035 + 0.102 * falloff * falloff;
    // Limit brightness behind text even on white playlist covers.
    float luma = dot(glass, vec3(0.213, 0.715, 0.072));
    glass *= mix(min(1.0, 0.295 / max(luma, 0.001)), 1.0, lens);
    glass += lens * (0.03 + 0.18 * gleam + 0.09 * reflectivity);
    glass += (1.0 - smoothstep(0.15, 1.25, depth)) * (0.17 + 0.56 * gleam + 0.2 * reflectivity);
    fragColor = vec4(glass, 1.0);
}
