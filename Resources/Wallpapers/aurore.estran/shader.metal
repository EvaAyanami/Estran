// Curtains of light over a dark ridge.
fragment float4 wallpaper(float4 position [[position]], constant Frame &f [[buffer(0)]]) {
    float2 uv = position.xy / f.resolution;
    float x = uv.x * f.resolution.x / f.resolution.y;
    float3 color = mix(float3(0.010, 0.022, 0.055), float3(0.035, 0.085, 0.13), uv.y);

    float2 cell = floor(position.xy / f.resolution.y * 260);
    float star = step(0.9965, hash21(cell)) * (0.35 + 0.65 * hash21(cell + 9));
    color += star * (1 - uv.y) * 0.75;

    for (int i = 0; i < 3; i++) {
        float t = f.time * (0.03 + 0.008 * i);
        float bend = valueNoise(float2(x * 1.3 + t + i * 5, t * 0.7)) - 0.5;
        float base = 0.56 - 0.09 * i + 0.30 * bend;
        float height = base - uv.y;
        float rays = 0.45 + 0.55 * valueNoise(float2(x * 24 + bend * 18 + i * 13, t * 4));
        float curtain = smoothstep(-0.025, 0.02, height) * exp(-max(height, 0.0) * (5.2 - i)) * rays;
        float3 tint = mix(float3(0.16, 0.86, 0.52), float3(0.42, 0.28, 0.74), saturate(height * 2.6));
        color += tint * curtain * (0.58 - 0.13 * i);
    }
    float ridge = 0.83 - 0.11 * fbm(float2(x * 1.9 + 3, 1), 4) - 0.025 * valueNoise(float2(x * 13, 4));
    color = mix(color, float3(0.008, 0.015, 0.026), smoothstep(0.0, 0.004, uv.y - ridge));
    return finish(color, position);
}
