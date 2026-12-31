// A field of dots that swells as waves pass through it.
fragment float4 wallpaper(float4 position [[position]], constant Frame &f [[buffer(0)]]) {
    float aspect = f.resolution.x / f.resolution.y;
    float2 p = float2(position.x / f.resolution.x * aspect, position.y / f.resolution.y);
    float pitch = 1.0 / 46;
    float2 cell = (floor(p / pitch) + 0.5) * pitch;
    float wave = 0.5 + 0.5 * sin(length(cell - float2(aspect * 0.2, 1.15)) * 13 - f.time * 0.7);
    wave *= 0.45 + 0.55 * valueNoise(cell * 2.4 + f.time * 0.06);
    if (f.pointer.x >= 0) {
        float d = length(cell - float2(f.pointer.x * aspect, f.pointer.y));
        wave = max(wave, exp(-d * 7));
    }
    float radius = pitch * (0.055 + 0.31 * wave);
    float edge = 1.0 / f.resolution.y;
    float dot = smoothstep(radius + edge, radius - edge, length(p - cell));
    float3 ground = float3(0.055, 0.060, 0.066);
    float3 tint = mix(float3(0.22, 0.28, 0.29), float3(0.93, 0.62, 0.36), smoothstep(0.35, 0.95, wave));
    return finish(mix(ground, tint, dot), position);
}
