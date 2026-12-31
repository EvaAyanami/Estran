// Fireflies over tall grass. They gather near the pointer.
fragment float4 wallpaper(float4 position [[position]], constant Frame &f [[buffer(0)]]) {
    float aspect = f.resolution.x / f.resolution.y;
    float2 uv = position.xy / f.resolution;
    float2 p = float2(uv.x * aspect, uv.y);
    float3 color = mix(float3(0.030, 0.075, 0.095), float3(0.085, 0.165, 0.125), smoothstep(0.0, 0.95, uv.y));
    color += float3(0.10, 0.11, 0.05) * exp(-abs(uv.y - 0.72) * 7) * 0.5;

    for (int layer = 0; layer < 2; layer++) {
        float scale = 4.0 + layer * 2.5;
        float2 grid = p * scale + float2(f.time * 0.02 * (layer + 1), layer * 17.0);
        float2 cell = floor(grid);
        for (int dy = -1; dy <= 1; dy++) {
            for (int dx = -1; dx <= 1; dx++) {
                float2 id = cell + float2(dx, dy);
                float2 seed = hash22(id + layer * 31);
                if (seed.x > 0.62) continue;
                float2 spot = id + 0.5 + 0.42 * sin(f.time * (0.25 + 0.35 * seed) + seed.yx * 40);
                float d = length(grid - spot) / scale;
                float blink = pow(0.5 + 0.5 * sin(f.time * (0.5 + seed.y) + seed.x * 50), 3.0);
                color += float3(0.98, 0.84, 0.36) * blink * (0.000022 / (d * d + 0.000018) + 0.0011 / (d + 0.02)) * (0.8 - 0.2 * layer);
            }
        }
    }
    if (f.pointer.x >= 0) {
        float d = length(p - float2(f.pointer.x * aspect, f.pointer.y));
        color += float3(0.85, 0.70, 0.28) * 0.10 * exp(-d * 6);
    }
    for (int i = 0; i < 3; i++) {
        float x = p.x * (46 - i * 11) + i * 7.3;
        float id = floor(x);
        float top = 0.80 + 0.05 * i - 0.17 * hash21(float2(id, i + 3.0));
        float sway = 0.35 * sin(f.time * 0.5 + id * 0.7) * (1 - smoothstep(top, 1.0, uv.y));
        float width = 0.46 * saturate((uv.y - top) / (1.05 - top));
        float blade = smoothstep(width, width - 0.12, abs(fract(x) - 0.5 + sway * 0.4)) * step(top, uv.y);
        color = mix(color, float3(0.018, 0.045, 0.042) * (1.5 - i * 0.45), blade);
    }
    return finish(color, position);
}
