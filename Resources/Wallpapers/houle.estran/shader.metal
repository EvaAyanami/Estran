// Layers of swell under a low sun.
fragment float4 wallpaper(float4 position [[position]], constant Frame &f [[buffer(0)]]) {
    float2 uv = position.xy / f.resolution;
    float aspect = f.resolution.x / f.resolution.y;
    float x = uv.x * aspect;
    float3 color = mix(float3(0.93, 0.80, 0.66), float3(0.89, 0.56, 0.42), smoothstep(0.0, 0.5, uv.y));
    float sun = length(float2(x - aspect * 0.68, uv.y - 0.34));
    color = mix(color, float3(0.99, 0.93, 0.82), smoothstep(0.0832, 0.0815, sun));
    float blur = 1.5 / f.resolution.y;
    for (int i = 0; i < 7; i++) {
        float depth = i / 6.0;
        float t = f.time * (0.10 + 0.07 * depth);
        float line = 0.42 + 0.088 * i
            + (0.010 + 0.026 * depth) * sin(x * (5.2 - 2.6 * depth) + t * 2 + i * 1.9)
            + (0.004 + 0.011 * depth) * sin(x * (11 - 4 * depth) - t * 1.4 + i * 4.1);
        float3 tint = mix(float3(0.72, 0.50, 0.44), float3(0.045, 0.15, 0.21), pow(depth, 0.72));
        tint *= 1 - 0.16 * saturate((uv.y - line) * 5);
        color = mix(color, tint, smoothstep(-blur, blur, uv.y - line));
    }
    return finish(color, position);
}
