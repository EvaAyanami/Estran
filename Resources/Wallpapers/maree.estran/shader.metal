// Thin sheets of water sliding up wet sand, seen from above.
fragment float4 wallpaper(float4 position [[position]], constant Frame &f [[buffer(0)]]) {
    float2 uv = position.xy / f.resolution;
    float2 p = float2(uv.x * f.resolution.x / f.resolution.y, uv.y);

    float ripples = valueNoise(float2(p.x * 7 + p.y * 3, p.y * 46 + 3 * valueNoise(p * 5)));
    float3 sand = mix(float3(0.57, 0.49, 0.40), float3(0.69, 0.61, 0.50), ripples * 0.5 + 0.35 * fbm(p * 3, 2));
    sand *= 0.97 + 0.05 * hash21(floor(position.xy));

    float3 color = sand;
    for (int i = 0; i < 3; i++) {
        float phase = f.time * 0.11 + i * 2.1;
        float reach = 0.50 + 0.13 * i + 0.11 * sin(phase);
        float edge = reach + 0.09 * (fbm(float2(p.x * 2.2 + i * 7, f.time * 0.035 + i), 3) - 0.5)
                   + 0.012 * sin(p.x * 17 + f.time * 0.4 + i);
        float depth = edge - uv.y;
        float wet = smoothstep(-0.16, 0.0, depth);
        color = mix(color, color * 0.80, wet * 0.5);
        float water = smoothstep(0.0, 0.5, depth);
        float3 tint = mix(float3(0.42, 0.60, 0.58), float3(0.05, 0.24, 0.31), saturate(water * 1.5));
        color = mix(color, tint, step(0.0, depth) * mix(0.28, 0.86, saturate(water * 1.9)));
        float foam = exp(-abs(depth) * 190);
        if (depth > 0 && depth < 0.16) {
            // Foam breaks into a net of thin threads, the ridges of a warped noise.
            float2 drift = p * 13 + float2(i * 9, f.time * 0.07);
            float net = valueNoise(drift + 1.6 * valueNoise(drift * 1.7));
            foam += exp(-abs(net - 0.5) * 34) * exp(-depth * 20) * 0.85;
        }
        color = mix(color, float3(0.95, 0.96, 0.93), saturate(foam * 0.72));
    }
    return finish(color, position);
}
