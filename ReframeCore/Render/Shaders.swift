// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// Compiled when the first picture is drawn: the command line tools of Swift do not build Metal files.
///
/// A picture is drawn in two steps. `across` scales the rows, `down` the columns. `down` is a function and not a step
/// of its own, so that each kernel that finishes a plane, or a picture for the screen, starts from the same samples.
let shaders = """
#include <metal_stdlib>
using namespace metal;

struct Across { int taps, top; int2 span; };

kernel void across(texture2d<float, access::read> stored [[texture(0)]],
                   texture2d<float, access::write> scaled [[texture(1)]],
                   const device int *first [[buffer(0)]], const device float *weights [[buffer(1)]],
                   constant Across &a [[buffer(2)]], uint2 p [[thread_position_in_grid]]) {
    const uint row = p.y + a.top, start = first[p.x];
    float2 sum = 0;
    for (int tap = 0; tap < a.taps; tap++) {
        sum += weights[p.x * a.taps + tap] * stored.read(uint2(start + tap, row)).xy;
    }
    scaled.write(float4(sum, 0, 1), uint2(p.x, row));
}

// The same for a picture that is halved on the way in, along the sides that have a span of 2: a sample from between two
// is their mean.
kernel void acrossQuick(texture2d<float, access::sample> stored [[texture(0)]],
                        texture2d<float, access::write> scaled [[texture(1)]],
                        const device int *first [[buffer(0)]], const device float *weights [[buffer(1)]],
                        constant Across &a [[buffer(2)]], uint2 p [[thread_position_in_grid]]) {
    constexpr sampler between(coord::pixel, filter::linear, address::clamp_to_edge);
    const uint row = p.y + a.top, start = first[p.x];
    const float2 span = float2(a.span);
    float2 sum = 0;
    for (int tap = 0; tap < a.taps; tap++) {
        sum += weights[p.x * a.taps + tap] * stored.sample(between, (float2(start + tap, row) + 0.5f) * span).xy;
    }
    scaled.write(float4(sum, 0, 1), uint2(p.x, row));
}

// The same layout as Finish in PictureDrawing.swift.
struct Finish {
    float4 signal;                      // gain and bias of brightness, gain and bias of colour
    float4 rgb;                         // red from Cr, green from Cb and Cr, blue from Cb
    float4 primaries[3];                // rows
    float gain, bias, highest, unit;
    int taps, colorTaps, isTurned, isColor;
    int isPQ, unused0, unused1, unused2;
};

static float2 down(texture2d<float, access::read> scaled, const device int *first, const device float *weights,
                   int taps, uint2 p, int isTurned) {
    const uint column = isTurned ? p.y : p.x, index = isTurned ? p.x : p.y;
    float2 sum = 0;
    for (int tap = 0; tap < taps; tap++) {
        sum += weights[index * taps + tap] * scaled.read(uint2(column, first[index] + tap)).xy;
    }
    return sum;
}

static float4 store(float2 value, constant Finish &f) {
    return float4(rint(clamp(value * f.gain + f.bias, 0.0f, f.highest)) * f.unit, 0, 1);
}

// The values stay what they are, whatever they mean.
kernel void finishPlane(texture2d<float, access::read> scaled [[texture(0)]],
                        texture2d<float, access::write> result [[texture(1)]],
                        const device int *first [[buffer(0)]], const device float *weights [[buffer(1)]],
                        constant Finish &f [[buffer(4)]], uint2 p [[thread_position_in_grid]]) {
    result.write(store(down(scaled, first, weights, f.taps, p, f.isTurned), f), p);
}

// Light of the display for a signal of HLG (BT.2100, a display of 1000 cd/m²) or PQ, in Rec.709 primaries. White on
// paper is 1 in both: 203 cd/m² (BT.2408).
static float3 light(float3 signal, constant Finish &f) {
    signal = max(signal, 0.0f);
    float3 linear;
    if (f.isPQ) {
        const float3 n = pow(min(signal, 1.0f), 1 / 78.84375f);
        linear = 10000 * pow(max(n - 0.8359375f, 0.0f) / (18.8515625f - 18.6875f * n), 1 / 0.1593017578125f);
    } else {
        linear = select((exp((signal - 0.55991073f) / 0.17883277f) + 0.28466892f) / 12, signal * signal / 3, signal <= 0.5f);
    }
    const float3 rec709 = float3(dot(f.primaries[0].xyz, linear), dot(f.primaries[1].xyz, linear), dot(f.primaries[2].xyz, linear));
    const float system = f.isPQ ? 1 : 1000 * pow(max(dot(rec709, float3(0.2126f, 0.7152f, 0.0722f)), 0.0f), 0.2f);
    return rec709 * system / 203;
}

// Up to half of white nothing changes. Above, the light is bent so that 1000 cd/m² just reaches the end of Rec.709.
// The strongest of the three colours decides for all, so no highlight changes its hue.
static float3 soften(float3 light) {
    const float knee = 0.5f, room = 1 - knee, end = (1000.0f / 203 - knee) / room;
    light = max(light, 0.0f);
    const float strongest = max3(light.r, light.g, light.b);
    if (strongest <= knee) { return light; }
    const float over = min((strongest - knee) / room, end);
    return light * ((knee + room * over * (1 + over / (end * end)) / (1 + over)) / strongest);
}

// Red, green and blue of a sample as the file stores them, 0 to 1.
static float3 storedColor(texture2d<float, access::read> scaled, texture2d<float, access::read> scaledColor,
                          const device int *first, const device float *weights,
                          const device int *firstColor, const device float *weightsColor, constant Finish &f, uint2 p) {
    const float y = down(scaled, first, weights, f.taps, p, f.isTurned).x * f.signal.x + f.signal.y;
    const float2 c = down(scaledColor, firstColor, weightsColor, f.colorTaps, p, f.isTurned) * f.signal.z + f.signal.w;
    return y + float3(f.rgb.x * c.y, f.rgb.y * c.x + f.rgb.z * c.y, f.rgb.w * c.x);
}

// The layer on the screen has a colour space with the primaries and the curve of the film, so nothing else is to do.
kernel void finishScreen(texture2d<float, access::read> scaled [[texture(0)]],
                         texture2d<float, access::read> scaledColor [[texture(1)]],
                         texture2d<float, access::write> result [[texture(2)]],
                         const device int *first [[buffer(0)]], const device float *weights [[buffer(1)]],
                         const device int *firstColor [[buffer(2)]], const device float *weightsColor [[buffer(3)]],
                         constant Finish &f [[buffer(4)]], uint2 p [[thread_position_in_grid]]) {
    result.write(float4(saturate(storedColor(scaled, scaledColor, first, weights, firstColor, weightsColor, f, p)), 1), p);
}

kernel void finishRec709(texture2d<float, access::read> scaled [[texture(0)]],
                         texture2d<float, access::read> scaledColor [[texture(1)]],
                         texture2d<float, access::write> result [[texture(2)]],
                         const device int *first [[buffer(0)]], const device float *weights [[buffer(1)]],
                         const device int *firstColor [[buffer(2)]], const device float *weightsColor [[buffer(3)]],
                         constant Finish &f [[buffer(4)]], uint2 p [[thread_position_in_grid]]) {
    const float3 stored = storedColor(scaled, scaledColor, first, weights, firstColor, weightsColor, f, p);
    // Rec.709 is shown with a gamma of 2.4 (BT.1886).
    const float3 rgb = pow(soften(light(stored, f)), 1 / 2.4f);
    const float brightness = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
    const float2 color = float2((rgb.b - brightness) / 1.8556f, (rgb.r - brightness) / 1.5748f);
    result.write(store(f.isColor ? color : float2(brightness, 0), f), p);
}
"""
