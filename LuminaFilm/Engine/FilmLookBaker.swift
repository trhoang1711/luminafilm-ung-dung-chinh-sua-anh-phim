import Foundation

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
            let p = tinted(OkLCh(linear: RGB(v, v, v)))
            let t = ColorMath.smoothstep(0.05, 0.35, p.l) * (1 - 0.7 * ColorMath.smoothstep(0.8, 1, p.l))
            return OkLCh.fromLab(l: p.l, a: p.a + monochromeTone.a * t, b: p.b + monochromeTone.b * t)
                .gamutMappedLinear.map(ColorMath.toEncoded)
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
