#include <metal_stdlib>
#include <CoreImage/CoreImage.h>
using namespace metal;

// Các kernel này chạy trong working space tuyến tính của Core Image, alpha nhân sẵn (ảnh luôn đục).
// Target phải build với -fcikernel (Metal compiler) và -cikernel (Metal linker).

static float lumaOf(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
static float3 encodeGamma(float3 c) { return pow(max(c, float3(0.0)), float3(1.0 / 2.2)); }
static float3 decodeGamma(float3 c) { return pow(max(c, float3(0.0)), float3(2.2)); }

// Hash nguyên 32-bit (PCG): không lặp hoa văn như hash dùng sin().
static float hashCell(int2 p, uint seed) {
    uint h = uint(p.x) * 1664525u + uint(p.y) * 22695477u + seed * 2891336453u;
    h = ((h >> ((h >> 28u) + 4u)) ^ h) * 277803737u;
    h = (h >> 22u) ^ h;
    h = h * 747796405u + 2891336453u;
    h = ((h >> ((h >> 28u) + 4u)) ^ h) * 277803737u;
    h = (h >> 22u) ^ h;
    return float(h) * (1.0 / 4294967295.0);
}

// Nhiễu giá trị nội suy mượt, kết quả trong -1...1.
static float softNoise(float2 p, uint seed) {
    float2 cell = floor(p);
    float2 f = p - cell;
    f = f * f * (3.0 - 2.0 * f);
    int2 i = int2(cell);
    float a = hashCell(i, seed);
    float b = hashCell(i + int2(1, 0), seed);
    float c = hashCell(i + int2(0, 1), seed);
    float d = hashCell(i + int2(1, 1), seed);
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y) * 2.0 - 1.0;
}

// Hai cỡ hạt xoay lệch trục nhau: cụm tinh thể bạc to nhỏ xen kẽ, không lộ lưới.
static float grainField(float2 p, uint seed) {
    float2 q = float2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y);
    return 0.65 * softNoise(p, seed) + 0.55 * softNoise(q * 0.53 + 17.3, seed + 7u);
}

extern "C" { namespace coreimage {

// Tinh chỉnh thủ công: tương phản, độ ấm, vùng sáng, vùng tối (mỗi giá trị -1...1).
float4 toneAdjust(sample_t s, float contrast, float warmth, float highlights, float shadows) {
    float3 c = max(s.rgb, float3(0.0));
    c *= float3(1.0 + 0.22 * warmth, 1.0 + 0.02 * warmth, 1.0 - 0.24 * warmth);

    // Nhân theo độ sáng để giữ nguyên hue và saturation.
    float y = max(lumaOf(c), 1e-5);
    float e = pow(y, 1.0 / 2.2);
    float t = clamp(e, 0.0, 1.0);
    float lift = shadows * 0.9 * t * pow(1.0 - t, 3.0);
    float roll = highlights * 0.9 * t * t * t * (1.0 - t) + highlights * 0.06 * smoothstep(0.6, 1.0, t);
    float target = max(e + lift + roll, 0.0);
    c *= pow(target / e, 2.2);

    float3 g = encodeGamma(c);
    float3 k = clamp(g, float3(0.0), float3(1.0));
    // Đường cong chữ S quanh điểm giữa, cố định tại 0, 0.5 và 1.
    g += contrast * 0.9 * k * (1.0 - k) * (2.0 * k - 1.0);
    return float4(decodeGamma(g), s.a);
}

// Tách vùng sáng mạnh, nơi ánh sáng đủ năng lượng để xuyên lớp nhũ tương.
float4 highlightMask(sample_t s) {
    float peak = max(s.r, max(s.g, s.b));
    float w = smoothstep(0.55, 0.95, peak);
    return float4(max(s.rgb, float3(0.0)) * w, 1.0);
}

// Halation: ánh sáng dội từ đế phim, phơi lại lớp đỏ trước nên viền có màu đỏ cam.
// Bloom: tán xạ mềm, giữ màu nguồn sáng.
float4 halationComposite(sample_t s, sample_t core, sample_t tight, sample_t wide,
                         float halation, float bloom) {
    float3 base = max(s.rgb, float3(0.0));
    // Trừ phần lõi để quầng nằm quanh nguồn sáng, không nhuộm đỏ chính nguồn sáng.
    float ring = max(lumaOf(tight.rgb) - 0.85 * lumaOf(core.rgb), 0.0);
    float aura = max(lumaOf(wide.rgb) - 0.85 * lumaOf(core.rgb), 0.0);
    float3 glow = halation * (ring * float3(1.5, 0.30, 0.05) + aura * float3(1.1, 0.16, 0.03));
    glow += bloom * (0.45 * tight.rgb + 0.55 * wide.rgb) * 0.7;
    // Screen blend: không vượt quá trắng.
    float3 b = min(base, float3(1.0));
    float3 lit = b + glow * (1.0 - b);
    return float4(max(lit, base), s.a);
}

// Trộn ảnh gốc và ảnh đã lên màu theo Intensity, trong không gian gamma để thanh trượt đều tay.
float4 intensityMix(sample_t original, sample_t graded, float amount) {
    float3 m = mix(encodeGamma(original.rgb), encodeGamma(graded.rgb), amount);
    return float4(decodeGamma(m), original.a);
}

// Hạt phim hữu cơ. `cell` = cỡ hạt tính bằng pixel của ảnh đang render.
float4 organicGrain(sample_t s, float amount, float cell, float mono, destination dest) {
    float size = max(cell, 1.0);
    float2 p = dest.coord() / size;
    float n = grainField(p, 11u);
    float3 chroma = float3(grainField(p, 101u), grainField(p, 211u), grainField(p, 307u));
    float3 noise = mix(mix(float3(n), chroma, 0.28), float3(n), mono);

    float3 g = encodeGamma(s.rgb);
    float y = clamp(lumaOf(g), 0.0, 1.0);
    // Mạnh nhất ở vùng tối–trung tính, gần như biến mất ở highlight và đen tuyệt đối.
    float response = smoothstep(0.0, 0.18, y) * (1.0 - 0.88 * smoothstep(0.42, 0.95, y));
    // Khi hạt nhỏ hơn 1 pixel (preview), giảm biên độ như khi thu nhỏ ảnh full-res.
    float visible = min(cell, 1.0);
    g += noise * amount * 0.15 * response * visible;
    return float4(decodeGamma(g), s.a);
}

}}
