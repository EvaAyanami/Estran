// A sea chart whose soundings keep shifting. The pointer raises the sea floor.
fragment float4 wallpaper(float4 position [[position]], constant Frame &f [[buffer(0)]]) {
    float aspect = f.resolution.x / f.resolution.y;
    float2 uv = position.xy / f.resolution;
    float2 p = float2(uv.x * aspect, uv.y);
    float height = fbm(p * 2.1 + float2(f.time * 0.008, 0), 4) + 0.18 * sin(f.time * 0.05 + p.x * 2);
    if (f.pointer.x >= 0) {
        float2 d = p - float2(f.pointer.x * aspect, f.pointer.y);
        height += 0.16 * exp(-dot(d, d) * 22);
    }
    float levels = height * 22;
    float slope = max(fwidth(levels), 0.0001);
    float minor = 1 - smoothstep(0.5, 1.5, abs(fract(levels - 0.5) - 0.5) / slope);
    float major = 1 - smoothstep(0.9, 2.1, abs(fract(levels / 5 - 0.5) - 0.5) * 5 / slope);
    float3 color = mix(float3(0.035, 0.105, 0.135), float3(0.075, 0.205, 0.235), floor(levels / 5) * 5 / 22);
    color = mix(color, float3(0.30, 0.52, 0.53), minor * 0.32);
    color = mix(color, float3(0.88, 0.76, 0.56), major * 0.62);
    return finish(color, position);
}
