import Foundation

enum FilmGroup: String, CaseIterable, Identifiable {
    case fujifilm = "Fujifilm"
    case kodak = "Kodak"
    case trend = "Hot Trend"
    case custom = "LUT của tôi"
    var id: String { rawValue }
}

/// Chỉnh màu chọn lọc cho một dải hue. `hue` tính bằng độ OkLCh, `sat`/`lum` là hệ số nhân.
struct BandShift {
    var hue = 0.0
    var sat = 1.0
    var lum = 1.0
}

/// 8 dải màu theo hue OkLCh.
enum HueBand: Double, CaseIterable {
    case red = 28, orange = 58, yellow = 105, green = 143
    case aqua = 195, blue = 255, purple = 305, magenta = 345
}

/// Toàn bộ tham số color science của một loại phim.
struct FilmLook {
    /// Cân bằng trắng: gain R, G, B trên ánh sáng tuyến tính.
    var whiteBalance = RGB(1, 1, 1)
    /// Phơi sáng gốc (EV).
    var exposure = 0.0
    /// Crosstalk giữa ba lớp nhũ tương. Mỗi hàng có tổng 1 nên xám vẫn là xám.
    var matrix: [[Double]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
    var master = ToneCurve.identity
    var red = ToneCurve.identity
    var green = ToneCurve.identity
    var blue = ToneCurve.identity
    var bands: [HueBand: BandShift] = [:]
    var saturation = 1.0
    /// Ám màu Oklab (a: lục→đỏ, b: lam→vàng) cho vùng tối và vùng sáng.
    var shadowTint = (a: 0.0, b: 0.0)
    var highlightTint = (a: 0.0, b: 0.0)
    /// 0...1: mức kéo da người về sắc da tự nhiên của ảnh gốc.
    var skinProtection = 0.5
    /// Khác nil thì là phim đen trắng, với trọng số kính lọc R, G, B.
    var monochrome: RGB?
}

struct FilmRecipe: Identifiable {
    enum Source {
        case procedural(FilmLook)
        case cube(CubeLUT)
    }

    let id: String
    let name: String
    let group: FilmGroup
    let source: Source
    var grain = 0.0
    var halation = 0.0
    var bloom = 0.0
}

// MARK: - Procedural pipeline → 3D LUT

extension FilmLook {
    /// Biến đổi một màu encoded. Đây là "phản ứng của phim"; được bake thành LUT 33³ để chạy trên GPU.
    func apply(_ input: RGB) -> RGB {
        let source = input.map(ColorMath.toLinear)

        // 1. Cân bằng trắng + phơi sáng
        let gain = pow(2, exposure)
        let wb = RGB(source.r * whiteBalance.r * gain,
                     source.g * whiteBalance.g * gain,
                     source.b * whiteBalance.b * gain)

        // 2a. Đen trắng: trộn kênh qua kính lọc, rồi tone curve + tint
        if let w = monochrome {
            let y = wb.r * w.r + wb.g * w.g + wb.b * w.b
            let v = ColorMath.toLinear(master(ColorMath.clamp(ColorMath.toEncoded(y))))
            return tinted(OkLCh(linear: RGB(v, v, v))).gamutMappedLinear.map(ColorMath.toEncoded)
        }

        // 2b. Color matrix
        let mx = matrix.map { max($0[0] * wb.r + $0[1] * wb.g + $0[2] * wb.b, 0) }

        // 3. Tone curve chữ S chung, rồi curve riêng từng kênh
        let e = RGB(mx[0], mx[1], mx[2]).map { master(ColorMath.clamp(ColorMath.toEncoded($0))) }
        let curved = RGB(red(e.r), green(e.g), blue(e.b)).map { ColorMath.toLinear(ColorMath.clamp($0)) }

        // 4. HSL chọn lọc trong OkLCh
        var px = OkLCh(linear: curved)
        let shift = bandShift(hue: px.h)
        let presence = ColorMath.smoothstep(0.01, 0.06, px.c) // xám không bị ảnh hưởng
        px.h += shift.hue * presence
        px.c *= ColorMath.mix(1, shift.sat, presence) * saturation
        px.l *= ColorMath.mix(1, shift.lum, presence)

        // 5. Split toning
        px = tinted(px)

        // 6. Bảo vệ màu da: giữ độ sáng của phim, kéo hue/chroma về màu da gốc
        let original = OkLCh(linear: source)
        let skin = Self.skinWeight(original) * skinProtection
        if skin > 0 {
            let toneRatio = original.l > 0.001 ? min(px.l / original.l, 1.25) : 1
            let ref = OkLCh(l: px.l, c: original.c * toneRatio, h: original.h)
            px = OkLCh.fromLab(l: px.l,
                               a: ColorMath.mix(px.a, ref.a, skin),
                               b: ColorMath.mix(px.b, ref.b, skin))
        }
        px.l = ColorMath.clamp(px.l)
        return px.gamutMappedLinear.map(ColorMath.toEncoded)
    }

    /// Xác suất là da người: hue cam–hồng, chroma vừa phải, không quá tối. Bao phủ da sáng đến da nâu.
    static func skinWeight(_ p: OkLCh) -> Double {
        let hue = 1 - ColorMath.smoothstep(14, 34, abs(ColorMath.hueDelta(p.h, 52)))
        let chroma = ColorMath.smoothstep(0.015, 0.045, p.c) * (1 - ColorMath.smoothstep(0.12, 0.17, p.c))
        return hue * chroma * ColorMath.smoothstep(0.14, 0.28, p.l)
    }

    private func tinted(_ p: OkLCh) -> OkLCh {
        // Giảm dần về 0 ở đen tuyệt đối / trắng tuyệt đối để không bẩn điểm đen và cháy sáng có màu.
        let s = (1 - ColorMath.smoothstep(0.15, 0.65, p.l)) * ColorMath.smoothstep(0, 0.12, p.l)
        let h = ColorMath.smoothstep(0.5, 0.9, p.l) * (1 - ColorMath.smoothstep(0.88, 1, p.l))
        return .fromLab(l: p.l,
                        a: p.a + shadowTint.a * s + highlightTint.a * h,
                        b: p.b + shadowTint.b * s + highlightTint.b * h)
    }

    /// Nội suy mượt giữa hai dải màu kề nhau trên vòng hue.
    private func bandShift(hue: Double) -> BandShift {
        guard !bands.isEmpty else { return BandShift() }
        let all = HueBand.allCases
        for i in all.indices {
            let a = all[i], b = all[(i + 1) % all.count]
            let span = ColorMath.hueDelta(b.rawValue, a.rawValue)
            let d = ColorMath.hueDelta(hue, a.rawValue)
            guard d >= 0, d < span else { continue }
            let t = ColorMath.smoothstep(0, 1, d / span)
            let x = bands[a] ?? BandShift(), y = bands[b] ?? BandShift()
            return BandShift(hue: ColorMath.mix(x.hue, y.hue, t),
                             sat: ColorMath.mix(x.sat, y.sat, t),
                             lum: ColorMath.mix(x.lum, y.lum, t))
        }
        return BandShift()
    }

    func bake(title: String, size n: Int = 33) -> CubeLUT {
        var values = [Float](repeating: 1, count: n * n * n * 4)
        let step = 1 / Double(n - 1)
        values.withUnsafeMutableBufferPointer { buf in
            let out = UncheckedLUTBuffer(base: buf.baseAddress!)
            // Mỗi lát B ghi vào vùng nhớ riêng nên chạy song song an toàn.
            DispatchQueue.concurrentPerform(iterations: n) { b in
                for g in 0..<n {
                    for r in 0..<n {
                        let c = apply(RGB(Double(r) * step, Double(g) * step, Double(b) * step))
                        let i = ((b * n + g) * n + r) * 4
                        out.base[i] = Float(c.r)
                        out.base[i + 1] = Float(c.g)
                        out.base[i + 2] = Float(c.b)
                    }
                }
            }
        }
        return CubeLUT(title: title, size: n, data: CubeLUT.pack(values))
    }
}

private struct UncheckedLUTBuffer: @unchecked Sendable {
    let base: UnsafeMutablePointer<Float>
}

extension FilmRecipe {
    func makeLUT() -> CubeLUT {
        switch source {
        case .procedural(let look): look.bake(title: name)
        case .cube(let lut): lut
        }
    }
}

// MARK: - Bộ sưu tập

extension FilmRecipe {
    static let builtIn: [FilmRecipe] = fujifilm + kodak + trend

    // MARK: Fujifilm

    static let fujifilm: [FilmRecipe] = [
        FilmRecipe(id: "fuji.classic-chrome", name: "Classic Chrome", group: .fujifilm, source: .procedural(FilmLook(
            matrix: [[0.94, 0.05, 0.01], [0.03, 0.93, 0.04], [0.01, 0.07, 0.92]],
            master: ToneCurve([(0, 0.01), (0.12, 0.075), (0.3, 0.255), (0.5, 0.49), (0.75, 0.775), (1, 0.975)]),
            blue: ToneCurve([(0, 0.012), (0.5, 0.505), (1, 0.98)]),
            bands: [.red: BandShift(hue: 4, sat: 0.82, lum: 0.96), .orange: BandShift(sat: 0.86),
                    .yellow: BandShift(hue: -5, sat: 0.72, lum: 0.97), .green: BandShift(hue: 10, sat: 0.62, lum: 0.92),
                    .aqua: BandShift(hue: 6, sat: 0.75, lum: 0.94), .blue: BandShift(hue: -8, sat: 0.8, lum: 0.9),
                    .purple: BandShift(sat: 0.75), .magenta: BandShift(sat: 0.75)],
            saturation: 0.92,
            shadowTint: (-0.004, -0.008), highlightTint: (0.0, 0.004),
            skinProtection: 0.45)), grain: 0.12),

        FilmRecipe(id: "fuji.classic-neg", name: "Classic Neg", group: .fujifilm, source: .procedural(FilmLook(
            matrix: [[0.95, 0.05, 0], [0.03, 0.94, 0.03], [0, 0.08, 0.92]],
            master: ToneCurve([(0, 0.02), (0.1, 0.065), (0.28, 0.225), (0.5, 0.505), (0.72, 0.775), (1, 0.97)]),
            red: ToneCurve([(0, 0), (0.25, 0.235), (0.6, 0.615), (1, 1)]),
            green: ToneCurve([(0, 0.012), (0.25, 0.258), (0.6, 0.6), (1, 0.985)]),
            blue: ToneCurve([(0, 0.02), (0.25, 0.262), (0.6, 0.59), (1, 0.955)]),
            bands: [.red: BandShift(hue: 3, sat: 1.05, lum: 0.96), .orange: BandShift(hue: -3, sat: 0.95),
                    .yellow: BandShift(hue: -6, sat: 0.8), .green: BandShift(hue: 16, sat: 0.66, lum: 0.9),
                    .aqua: BandShift(hue: -4, sat: 0.85, lum: 0.93), .blue: BandShift(hue: -14, sat: 0.78, lum: 0.92),
                    .purple: BandShift(sat: 0.8), .magenta: BandShift(hue: 6, sat: 0.9)],
            shadowTint: (-0.018, -0.006), highlightTint: (0.006, 0.008),
            skinProtection: 0.5)), grain: 0.2),

        FilmRecipe(id: "fuji.classic-cuban", name: "Classic Cuban Neg", group: .fujifilm, source: .procedural(FilmLook(
            whiteBalance: RGB(1.09, 1.0, 0.86),
            exposure: 0.1,
            matrix: [[0.97, 0.03, 0], [0.04, 0.94, 0.02], [0, 0.1, 0.9]],
            master: ToneCurve([(0, 0.035), (0.12, 0.1), (0.3, 0.27), (0.5, 0.525), (0.75, 0.8), (1, 0.97)]),
            blue: ToneCurve([(0, 0.03), (0.3, 0.3), (0.7, 0.66), (1, 0.91)]),
            bands: [.red: BandShift(hue: 8, sat: 1.12), .orange: BandShift(hue: 4, sat: 1.12, lum: 1.02),
                    .yellow: BandShift(hue: -12, sat: 1.12, lum: 1.01), .green: BandShift(hue: 14, sat: 0.8, lum: 0.94),
                    .aqua: BandShift(hue: -6, sat: 1.15), .blue: BandShift(hue: -34, sat: 1.0, lum: 0.97),
                    .purple: BandShift(sat: 0.75), .magenta: BandShift(hue: 10, sat: 0.9)],
            saturation: 1.04,
            shadowTint: (-0.016, 0.004), highlightTint: (0.004, 0.02),
            skinProtection: 0.45)), grain: 0.25, bloom: 0.08),

        FilmRecipe(id: "fuji.nostalgic-neg", name: "Nostalgic Neg", group: .fujifilm, source: .procedural(FilmLook(
            whiteBalance: RGB(1.04, 1.0, 0.94),
            matrix: [[0.96, 0.04, 0], [0.03, 0.95, 0.02], [0, 0.06, 0.94]],
            master: ToneCurve([(0, 0.03), (0.12, 0.125), (0.3, 0.31), (0.5, 0.525), (0.75, 0.775), (1, 0.965)]),
            blue: ToneCurve([(0, 0.015), (0.4, 0.39), (0.75, 0.71), (1, 0.9)]),
            bands: [.red: BandShift(hue: 4, sat: 1.05), .orange: BandShift(hue: 3, sat: 1.04),
                    .yellow: BandShift(hue: -10, sat: 1.0), .green: BandShift(hue: -8, sat: 0.78),
                    .aqua: BandShift(sat: 0.78), .blue: BandShift(hue: -10, sat: 0.78),
                    .purple: BandShift(sat: 0.85)],
            shadowTint: (0.004, 0.004), highlightTint: (0.009, 0.03),
            skinProtection: 0.4)), grain: 0.16, bloom: 0.1),

        FilmRecipe(id: "fuji.velvia", name: "Velvia 50", group: .fujifilm, source: .procedural(FilmLook(
            matrix: [[1.12, -0.09, -0.03], [-0.05, 1.11, -0.06], [-0.02, -0.08, 1.1]],
            master: ToneCurve([(0, 0), (0.12, 0.075), (0.3, 0.265), (0.5, 0.515), (0.75, 0.81), (1, 1)]),
            bands: [.red: BandShift(sat: 1.1), .yellow: BandShift(sat: 1.1),
                    .green: BandShift(hue: 4, sat: 1.2, lum: 0.96), .aqua: BandShift(sat: 1.12),
                    .blue: BandShift(hue: 5, sat: 1.15, lum: 0.94), .magenta: BandShift(sat: 1.12)],
            saturation: 1.08,
            shadowTint: (0.003, -0.004),
            skinProtection: 0.65)), grain: 0.05),

        FilmRecipe(id: "fuji.acros", name: "Acros", group: .fujifilm, source: .procedural(FilmLook(
            master: ToneCurve([(0, 0.005), (0.12, 0.085), (0.3, 0.27), (0.5, 0.515), (0.72, 0.785), (1, 0.99)]),
            skinProtection: 0,
            monochrome: RGB(0.34, 0.52, 0.14))), grain: 0.32)
    ]

    // MARK: Kodak

    static let kodak: [FilmRecipe] = [
        FilmRecipe(id: "kodak.portra-400", name: "Portra 400", group: .kodak, source: .procedural(FilmLook(
            whiteBalance: RGB(1.03, 1.0, 0.95),
            exposure: 0.12,
            matrix: [[0.95, 0.05, 0], [0.03, 0.95, 0.02], [0.01, 0.06, 0.93]],
            master: ToneCurve([(0, 0.03), (0.12, 0.135), (0.3, 0.32), (0.5, 0.525), (0.75, 0.76), (1, 0.965)]),
            blue: ToneCurve([(0, 0.01), (0.5, 0.49), (1, 0.955)]),
            bands: [.red: BandShift(hue: 4, sat: 0.92), .orange: BandShift(sat: 0.97, lum: 1.015),
                    .yellow: BandShift(hue: -6, sat: 0.88), .green: BandShift(hue: -8, sat: 0.74, lum: 1.01),
                    .aqua: BandShift(sat: 0.8), .blue: BandShift(hue: -8, sat: 0.8, lum: 1.02),
                    .purple: BandShift(sat: 0.85), .magenta: BandShift(sat: 0.9)],
            shadowTint: (-0.002, 0.002), highlightTint: (0.005, 0.011),
            skinProtection: 0.55)), grain: 0.14, halation: 0.08, bloom: 0.08),

        FilmRecipe(id: "kodak.gold-200", name: "Gold 200", group: .kodak, source: .procedural(FilmLook(
            whiteBalance: RGB(1.08, 1.0, 0.86),
            exposure: 0.08,
            matrix: [[0.99, 0.01, 0], [0.03, 0.96, 0.01], [0, 0.06, 0.94]],
            master: ToneCurve([(0, 0.025), (0.12, 0.11), (0.3, 0.295), (0.5, 0.53), (0.75, 0.795), (1, 0.975)]),
            blue: ToneCurve([(0, 0.012), (0.4, 0.385), (1, 0.92)]),
            bands: [.red: BandShift(hue: 5, sat: 1.1), .orange: BandShift(hue: 4, sat: 1.1),
                    .yellow: BandShift(hue: -8, sat: 1.15, lum: 1.01), .green: BandShift(hue: -6, sat: 0.9),
                    .aqua: BandShift(sat: 0.92), .blue: BandShift(hue: -6, sat: 0.95),
                    .purple: BandShift(sat: 0.85)],
            saturation: 1.04,
            shadowTint: (0.004, 0.006), highlightTint: (0.004, 0.022),
            skinProtection: 0.45)), grain: 0.22, halation: 0.12, bloom: 0.08),

        FilmRecipe(id: "kodak.ultramax-400", name: "Ultramax 400", group: .kodak, source: .procedural(FilmLook(
            whiteBalance: RGB(1.03, 1.0, 0.96),
            matrix: [[1.05, -0.04, -0.01], [-0.02, 1.04, -0.02], [-0.01, -0.03, 1.04]],
            master: ToneCurve([(0, 0.02), (0.12, 0.09), (0.3, 0.275), (0.5, 0.52), (0.75, 0.805), (1, 0.98)]),
            bands: [.red: BandShift(hue: 2, sat: 1.12), .orange: BandShift(sat: 1.05),
                    .yellow: BandShift(hue: -5, sat: 1.08), .green: BandShift(hue: 4, sat: 0.98, lum: 0.97),
                    .aqua: BandShift(hue: 6, sat: 1.1), .blue: BandShift(hue: 4, sat: 1.25, lum: 0.95),
                    .purple: BandShift(sat: 1.0)],
            saturation: 1.05,
            shadowTint: (-0.005, -0.005), highlightTint: (0.004, 0.011),
            skinProtection: 0.55)), grain: 0.28, halation: 0.12),

        FilmRecipe(id: "kodak.cinestill-800t", name: "CineStill 800T", group: .kodak, source: .procedural(FilmLook(
            whiteBalance: RGB(0.8, 0.98, 1.3),
            exposure: 0.12,
            matrix: [[0.95, 0.04, 0.01], [0.02, 0.95, 0.03], [0.01, 0.06, 0.93]],
            master: ToneCurve([(0, 0.025), (0.12, 0.115), (0.3, 0.3), (0.5, 0.52), (0.75, 0.78), (1, 0.97)]),
            bands: [.red: BandShift(hue: 4, sat: 1.15), .orange: BandShift(sat: 1.05),
                    .yellow: BandShift(sat: 0.92), .green: BandShift(hue: 14, sat: 0.85),
                    .aqua: BandShift(sat: 1.05), .blue: BandShift(hue: -10, sat: 0.95),
                    .purple: BandShift(sat: 0.95)],
            shadowTint: (-0.014, -0.014), highlightTint: (0.0, 0.003),
            skinProtection: 0.3)), grain: 0.36, halation: 0.85, bloom: 0.2)
    ]

    // MARK: Hot Trend

    static let trend: [FilmRecipe] = [
        FilmRecipe(id: "trend.ricoh-positive", name: "Ricoh GR Positive", group: .trend, source: .procedural(FilmLook(
            matrix: [[1.07, -0.05, -0.02], [-0.03, 1.06, -0.03], [-0.01, -0.05, 1.06]],
            master: ToneCurve([(0, 0), (0.12, 0.06), (0.3, 0.235), (0.5, 0.5), (0.75, 0.825), (1, 1)]),
            bands: [.red: BandShift(sat: 1.06, lum: 0.96), .yellow: BandShift(hue: -4, sat: 1.0),
                    .green: BandShift(hue: 5, sat: 0.9, lum: 0.92), .aqua: BandShift(sat: 1.02),
                    .blue: BandShift(hue: -4, sat: 1.1, lum: 0.9)],
            shadowTint: (-0.002, -0.008), highlightTint: (0.0, 0.006),
            skinProtection: 0.55)), grain: 0.12),

        FilmRecipe(id: "trend.ccd-2000s", name: "Vintage CCD 2000s", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(0.95, 1.01, 1.07),
            exposure: 0.2,
            matrix: [[1.05, -0.04, -0.01], [-0.02, 1.05, -0.03], [0, -0.04, 1.04]],
            master: ToneCurve([(0, 0.03), (0.12, 0.1), (0.3, 0.295), (0.5, 0.555), (0.72, 0.85), (0.9, 0.985), (1, 1)]),
            bands: [.red: BandShift(hue: -4, sat: 1.08), .orange: BandShift(hue: -4, sat: 0.95),
                    .yellow: BandShift(hue: 5, sat: 0.95), .green: BandShift(hue: 6, sat: 0.95),
                    .aqua: BandShift(sat: 1.1), .blue: BandShift(hue: -6, sat: 1.1)],
            shadowTint: (-0.008, -0.014), highlightTint: (-0.007, -0.006),
            skinProtection: 0.45)), grain: 0.2, bloom: 0.28),

        FilmRecipe(id: "trend.airy-korean", name: "Airy Korean Soft", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.0, 1.0, 1.03),
            exposure: 0.22,
            master: ToneCurve([(0, 0.06), (0.12, 0.185), (0.3, 0.38), (0.5, 0.58), (0.75, 0.805), (1, 0.985)]),
            bands: [.red: BandShift(hue: -5, sat: 0.9, lum: 1.02), .orange: BandShift(hue: -8, sat: 0.8, lum: 1.03),
                    .yellow: BandShift(sat: 0.72, lum: 1.02), .green: BandShift(hue: 8, sat: 0.7, lum: 1.03),
                    .aqua: BandShift(sat: 0.82, lum: 1.02), .blue: BandShift(hue: -6, sat: 0.82, lum: 1.03)],
            saturation: 0.95,
            shadowTint: (0.002, -0.006), highlightTint: (0.005, -0.001),
            skinProtection: 0.3)), grain: 0.04, bloom: 0.2),

        FilmRecipe(id: "trend.moody-tokyo", name: "Moody Tokyo", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.02, 1.0, 0.92),
            exposure: -0.12,
            matrix: [[0.94, 0.06, 0], [0.03, 0.94, 0.03], [0, 0.12, 0.88]],
            master: ToneCurve([(0, 0.025), (0.12, 0.085), (0.3, 0.25), (0.5, 0.485), (0.75, 0.775), (1, 0.95)]),
            blue: ToneCurve([(0, 0.02), (0.5, 0.47), (1, 0.89)]),
            bands: [.red: BandShift(hue: 4, sat: 1.15, lum: 0.96), .orange: BandShift(sat: 1.02),
                    .yellow: BandShift(hue: -5, sat: 0.95), .green: BandShift(hue: 14, sat: 0.9, lum: 0.92),
                    .aqua: BandShift(hue: -14, sat: 1.0), .blue: BandShift(hue: -36, sat: 0.8, lum: 0.92),
                    .purple: BandShift(sat: 0.7)],
            shadowTint: (-0.034, 0.006), highlightTint: (0.0, 0.03),
            skinProtection: 0.4)), grain: 0.32, halation: 0.35, bloom: 0.15),

        FilmRecipe(id: "trend.old-money", name: "Old Money", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.04, 1.0, 0.92),
            matrix: [[0.93, 0.06, 0.01], [0.05, 0.92, 0.03], [0.02, 0.09, 0.89]],
            master: ToneCurve([(0, 0.035), (0.12, 0.115), (0.3, 0.29), (0.5, 0.51), (0.75, 0.77), (1, 0.955)]),
            bands: [.red: BandShift(hue: 5, sat: 0.82, lum: 0.97), .orange: BandShift(sat: 0.86),
                    .yellow: BandShift(hue: -10, sat: 0.68), .green: BandShift(hue: -14, sat: 0.48, lum: 0.94),
                    .aqua: BandShift(sat: 0.42), .blue: BandShift(sat: 0.42, lum: 0.94),
                    .purple: BandShift(sat: 0.5), .magenta: BandShift(sat: 0.65)],
            saturation: 0.9,
            shadowTint: (0.005, 0.007), highlightTint: (0.004, 0.017),
            skinProtection: 0.5)), grain: 0.12, bloom: 0.06)
    ]
}
