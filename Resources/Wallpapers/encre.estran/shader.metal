// Pigment folding into water. The pointer stirs it.
fragment float4 wallpaper(float4 position [[position]], constant Frame &f [[buffer(0)]]) {
    float aspect = f.resolution.x / f.resolution.y;
    float2 uv = position.xy / f.resolution;
    float2 p = float2(uv.x * aspect, uv.y) * 1.7;
    if (f.pointer.x >= 0) {
        float2 away = p - float2(f.pointer.x * aspect, f.pointer.y) * 1.7;
        float pull = 0.5 * exp(-dot(away, away) * 5);
        p += float2(-away.y, away.x) * pull * 1.6;
    }
    float t = f.time * 0.035;
    float2 q = float2(fbm(p + t, 4), fbm(p + float2(5.2, 1.3) - t, 4));
    float2 r = float2(fbm(p + 3.2 * q + float2(1.7, 9.2) + t * 1.3, 4), fbm(p + 3.2 * q + float2(8.3, 2.8), 3));
    float ink = fbm(p + 3.0 * r, 4);
    float3 color = mix(float3(0.93, 0.90, 0.84), float3(0.16, 0.36, 0.42), smoothstep(0.30, 0.62, ink));
    color = mix(color, float3(0.05, 0.10, 0.16), smoothstep(0.42, 0.72, ink * (0.6 + r.x)));
    color = mix(color, float3(0.76, 0.33, 0.22), smoothstep(0.52, 0.74, q.y) * 0.75);
    return finish(color, position);
}
