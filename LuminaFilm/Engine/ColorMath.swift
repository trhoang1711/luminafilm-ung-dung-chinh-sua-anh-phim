import Foundation

// Toán màu thuần Swift (không phụ thuộc Apple framework) nên test được độc lập.
// Quy ước: "encoded" = tín hiệu gamma sRGB 0...1; "linear" = ánh sáng tuyến tính.

struct RGB: Equatable {
    var r: Double, g: Double, b: Double

    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }

    func map(_ f: (Double) -> Double) -> RGB { RGB(f(r), f(g), f(b)) }

    /// Độ chói Rec.709, dùng trên giá trị tuyến tính.
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
}

enum ColorMath {
    static func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(max(x, lo), hi) }

    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = clamp((x - a) / (b - a))
        return t * t * (3 - 2 * t)
    }

    static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    static func toLinear(_ v: Double) -> Double {
        v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    static func toEncoded(_ v: Double) -> Double {
        v <= 0.0031308 ? max(v, 0) * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }

    /// Khoảng cách góc có dấu, -180...180.
    static func hueDelta(_ a: Double, _ b: Double) -> Double {
        var d = (a - b).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }
}

/// OkLCh: không gian màu đồng đều theo cảm nhận. Xoay hue / đổi saturation ở đây
/// không làm lệch độ sáng như HSL/HSV.
struct OkLCh {
    var l: Double, c: Double, h: Double

    init(l: Double, c: Double, h: Double) { self.l = l; self.c = c; self.h = h }

    init(linear p: RGB) {
        let l_ = cbrt(max(0.4122214708 * p.r + 0.5363325363 * p.g + 0.0514459929 * p.b, 0))
        let m_ = cbrt(max(0.2119034982 * p.r + 0.6806995451 * p.g + 0.1073969566 * p.b, 0))
        let s_ = cbrt(max(0.0883024619 * p.r + 0.2817188376 * p.g + 0.6299787005 * p.b, 0))
        let a = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
        let b = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
        l = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_
        c = (a * a + b * b).squareRoot()
        let deg = atan2(b, a) * 180 / .pi
        h = deg < 0 ? deg + 360 : deg
    }

    var a: Double { c * cos(h * .pi / 180) }
    var b: Double { c * sin(h * .pi / 180) }

    static func fromLab(l: Double, a: Double, b: Double) -> OkLCh {
        let deg = atan2(b, a) * 180 / .pi
        return OkLCh(l: l, c: (a * a + b * b).squareRoot(), h: deg < 0 ? deg + 360 : deg)
    }

    var linear: RGB {
        let l_ = l + 0.3963377774 * a + 0.2158037573 * b
        let m_ = l - 0.1055613458 * a - 0.0638541728 * b
        let s_ = l - 0.0894841775 * a - 1.2914855480 * b
        let L = l_ * l_ * l_, M = m_ * m_ * m_, S = s_ * s_ * s_
        return RGB(4.0767416621 * L - 3.3077115913 * M + 0.2309699292 * S,
                   -1.2684380046 * L + 2.6097574011 * M - 0.3413193965 * S,
                   -0.0041960863 * L - 0.7034186147 * M + 1.7076147010 * S)
    }

    /// Đưa màu ngoài gamut về mép gamut theo đường thẳng tới xám trung tính (L = 0.5), giữ nguyên hue.
    /// Phép chiếu này liên tục. Nếu giữ cứng L, màu rực sát trắng sẽ sụp đột ngột thành trắng và gây gãy màu.
    var gamutMappedLinear: RGB {
        func inside(_ p: RGB) -> Bool {
            min(p.r, p.g, p.b) >= -0.0005 && max(p.r, p.g, p.b) <= 1.0005
        }
        func toward(_ t: Double) -> RGB {
            OkLCh(l: ColorMath.mix(0.5, l, t), c: c * t, h: h).linear
        }
        var out = linear
        if !inside(out) {
            var lo = 0.0, hi = 1.0
            for _ in 0..<14 {
                let mid = (lo + hi) / 2
                if inside(toward(mid)) { lo = mid } else { hi = mid }
            }
            out = toward(lo)
        }
        return out.map { ColorMath.clamp($0) }
    }
}

/// Tone curve nội suy cubic đơn điệu (Fritsch–Carlson): mượt, không vọt lố, không đảo tông.
struct ToneCurve {
    private let xs: [Double], ys: [Double], ms: [Double]

    static let identity = ToneCurve([(0, 0), (1, 1)])

    init(_ points: [(Double, Double)]) {
        precondition(points.count >= 2, "ToneCurve cần ít nhất 2 điểm")
        let p = points.sorted { $0.0 < $1.0 }
        let x = p.map(\.0), y = p.map(\.1)
        let n = x.count
        let d: [Double] = (0..<n - 1).map { i in
            let rise = y[i + 1] - y[i], run = x[i + 1] - x[i]
            return rise / run
        }
        var m = [Double](repeating: 0, count: n)
        m[0] = d[0]
        m[n - 1] = d[n - 2]
        for i in 1..<max(n - 1, 1) {
            m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2
        }
        for i in 0..<n - 1 {
            if d[i] == 0 { m[i] = 0; m[i + 1] = 0; continue }
            let a = m[i] / d[i], b = m[i + 1] / d[i]
            let s = a * a + b * b
            if s > 9 {
                let t = 3 / s.squareRoot()
                m[i] = t * a * d[i]
                m[i + 1] = t * b * d[i]
            }
        }
        xs = x; ys = y; ms = m
    }

    func callAsFunction(_ v: Double) -> Double {
        if v <= xs[0] { return ys[0] }
        if v >= xs[xs.count - 1] { return ys[ys.count - 1] }
        var i = 0
        while v > xs[i + 1] { i += 1 }
        let h = xs[i + 1] - xs[i], t = (v - xs[i]) / h
        let t2 = t * t, t3 = t2 * t
        return (2 * t3 - 3 * t2 + 1) * ys[i] + (t3 - 2 * t2 + t) * h * ms[i]
            + (-2 * t3 + 3 * t2) * ys[i + 1] + (t3 - t2) * h * ms[i + 1]
    }
}
