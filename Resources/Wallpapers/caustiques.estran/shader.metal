// Sunlight bent by the surface onto a shallow floor.
fragment float4 wallpaper(float4 position [[position]], constant Frame &f [[buffer(0)]]) {
    float2 uv = position.xy / f.resolution;
    float2 p = float2(uv.x * f.resolution.x / f.resolution.y, uv.y) * 5.2;
    float t = f.time * 0.22;
    float2 q = p;
    float light = 0;
    for (int i = 1; i <= 4; i++) {
        float s = t * (1 - 0.35 / i);
        q = p + float2(cos(s - q.x) + sin(s + q.y), sin(s - q.y) + cos(s + q.x));
        light += exp(-9 * abs(sin(q.x * 0.9) * cos(q.y * 0.9)));
    }
    light = pow(light / 4, 2.1);
    float3 color = mix(float3(0.10, 0.45, 0.50), float3(0.03, 0.22, 0.32), uv.y + 0.15 * valueNoise(p * 0.5));
    color += float3(0.72, 0.92, 0.80) * light * 1.1;
    return finish(color, position);
}
