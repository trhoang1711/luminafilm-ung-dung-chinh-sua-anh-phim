import CoreGraphics
import CoreImage
import Foundation

/// Dấu ngày LED 7 đoạn màu cam như máy phim thập niên 90: '26 12 28
enum DateStamp {
    static func text(for date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "'%02d %02d %02d", (c.year ?? 0) % 100, c.month ?? 0, c.day ?? 0)
    }

    //    A
    //  F   B
    //    G
    //  E   C
    //    D
    private static let segments: [Character: String] = [
        "0": "ABCDEF", "1": "BC", "2": "ABGED", "3": "ABGCD", "4": "FGBC",
        "5": "AFGCD", "6": "AFGECD", "7": "ABC", "8": "ABCDEFG", "9": "ABCDFG"
    ]

    static func image(text: String, in extent: CGRect, colorSpace: CGColorSpace) -> CIImage {
        let height = min(extent.width, extent.height) * 0.034
        let width = height * 0.52, stroke = height * 0.115, gap = height * 0.22
        let pad = height * 0.8

        func advance(_ c: Character) -> CGFloat {
            switch c {
            case " ": return width * 0.6
            case "'": return stroke + gap
            default: return width + gap
            }
        }
        let total = text.reduce(0) { $0 + advance($1) } + pad * 2
        guard let ctx = CGContext(data: nil, width: Int(total.rounded(.up)), height: Int((height + pad * 2).rounded(.up)),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .empty() }
        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 0.47, 0.14, 0.95])!)
        ctx.setLineWidth(stroke)
        ctx.setLineCap(.round)

        var x = pad
        func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
            ctx.move(to: CGPoint(x: x + x0, y: pad + y0))
            ctx.addLine(to: CGPoint(x: x + x1, y: pad + y1))
            ctx.strokePath()
        }
        let k = stroke * 0.75, mid = height / 2
        for c in text {
            if c == "'" { line(stroke / 2, height, 0, height * 0.78) }
            for s in segments[c] ?? "" {
                switch s {
                case "A": line(k, height, width - k, height)
                case "B": line(width, height - k, width, mid + k)
                case "C": line(width, mid - k, width, k)
                case "D": line(k, 0, width - k, 0)
                case "E": line(0, mid - k, 0, k)
                case "F": line(0, height - k, 0, mid + k)
                default: line(k, mid, width - k, mid)
                }
            }
            x += advance(c)
        }
        guard let cg = ctx.makeImage() else { return .empty() }
        let digits = CIImage(cgImage: cg)
        let glow = digits.applyingGaussianBlur(sigma: Double(height) * 0.12)
        let margin = min(extent.width, extent.height) * 0.045
        return digits.composited(over: glow).cropped(to: digits.extent)
            .transformed(by: CGAffineTransform(translationX: (extent.maxX - digits.extent.width + pad - margin).rounded(),
                                               y: (extent.minY - pad + margin).rounded()))
    }
}
