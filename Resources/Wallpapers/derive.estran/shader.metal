// Broad, slow colour fields.
fragment float4 wallpaper(float4 position [[position]], constant Frame &f [[buffer(0)]]) {
    float2 uv = position.xy / f.resolution;
    float t = f.time * 0.05;
    float2 q = uv + 0.22 * float2(sin(uv.y * 3.1 + t * 1.7), cos(uv.x * 2.7 - t * 1.3));
    float a = 0.5 + 0.5 * sin(q.x * 2.6 + q.y * 1.4 + t * 2);
    float b = 0.5 + 0.5 * sin(q.y * 3.3 - q.x * 1.1 - t * 1.6 + 1.7);
    float3 color = mix(float3(0.07, 0.19, 0.25), float3(0.23, 0.46, 0.47), a);
    color = mix(color, float3(0.90, 0.72, 0.55), b * b * smoothstep(0.1, 0.9, uv.y));
    color = mix(color, float3(0.78, 0.36, 0.28), pow(a * b, 2.0) * 0.9);
    return finish(color, position);
}
