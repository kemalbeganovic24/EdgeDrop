#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// Kartica se "usisava" u rub ekrana: strana okrenuta prema rubu se suzi i izduži.
/// progress: 0 = normalna kartica, 1 = potpuno usisana
/// direction: 1 = rub je desno, -1 = rub je lijevo
[[ stitchable ]] float2 edgeSuck(float2 position, float2 size, float progress, float direction) {
    float u = clamp(position.x / size.x, 0.0, 1.0);
    float t = direction > 0.0 ? u : 1.0 - u;          // 1 na strani prema rubu
    float pull = progress * t * t;
    float squeeze = max(1.0 - 0.85 * pull, 0.04);
    float cy = size.y * 0.5;
    float y = cy + (position.y - cy) / squeeze;          // suzi prema sredini
    float x = position.x - direction * pull * size.x * 0.3; // razvuci prema rubu
    return float2(x, y);
}

/// Svjetleći "tečni" sjaj na rubu ekrana (kao NameDrop / Apple Intelligence).
/// y: visina centra sjaja u tačkama, strength: 0...1, baseline: stalna tanka linija,
/// side: 1 = rub je desno u ovom pogledu, 0 = lijevo
[[ stitchable ]] half4 edgeGlow(float2 position, half4 color, float2 size, float y,
                                float strength, float baseline, float side, float time) {
    float dx = side > 0.5 ? size.x - position.x : position.x;
    float dy = position.y - y;

    // mrlja koja "izlazi" iz ruba i blago se talasa
    float wobble = sin(time * 5.0 + position.y * 0.04) * 4.0 * strength;
    float r = 8.0 + 85.0 * strength;
    float fx = max(dx + wobble, 0.0) / r;
    float fy = dy / (r * 2.4);
    float field = fx * fx + fy * fy;
    float blob = (1.0 - smoothstep(0.0, 1.0, field)) * strength;

    // tanka linija uz cijeli rub
    float line = exp(-dx / 5.0) * (baseline + 0.6 * strength);

    float alpha = clamp(blob + line, 0.0, 1.0);

    // boje se polako prelijevaju duž ruba
    float hue = 0.5 + 0.5 * sin(position.y * 0.012 - time * 1.6);
    float3 blue = float3(0.20, 0.55, 1.00);
    float3 purple = float3(0.72, 0.36, 1.00);
    float3 cyan = float3(0.35, 0.95, 1.00);
    float3 rgb = mix(mix(blue, purple, hue), cyan, clamp(blob, 0.0, 1.0) * 0.6);
    rgb = min(rgb + blob * 0.3, float3(1.0));

    return half4(half3(rgb * alpha), half(alpha));
}

/// Talas koji se širi preko ekrana iz tačke `origin`.
[[ stitchable ]] half4 ripple(float2 position, SwiftUI::Layer layer, float2 origin, float time,
                              float amplitude, float frequency, float decay, float speed) {
    float2 delta = position - origin;
    float dist = length(delta);
    float t = max(0.0, time - dist / speed);
    float amount = amplitude * sin(frequency * t) * exp(-decay * t);
    float2 dir = dist > 0.001 ? delta / dist : float2(0.0);

    half4 sampled = layer.sample(position + amount * dir);
    sampled.rgb += half3(half(0.3 * amount / amplitude)) * sampled.a;
    return sampled;
}
