import Foundation

/// 3D LUT đã sẵn sàng cho CIColorCube: RGBA Float32, kênh R chạy nhanh nhất.
struct CubeLUT: Equatable {
    var title: String
    let size: Int
    let data: Data

    static func pack(_ values: [Float]) -> Data { values.withUnsafeBufferPointer { Data(buffer: $0) } }
}

enum CubeLUTError: LocalizedError, Equatable {
    case unreadable
    case oneDimensional
    case missingSize
    case unsupportedSize(Int)
    case unsupportedDomain
    case malformedLine(Int)
    case wrongEntryCount(expected: Int, found: Int)

    var errorDescription: String? {
        switch self {
        case .unreadable: "Không đọc được file .cube."
        case .oneDimensional: "Đây là LUT 1D. LuminaFilm chỉ nhận LUT 3D."
        case .missingSize: "File thiếu dòng LUT_3D_SIZE."
        case .unsupportedSize(let n): "Kích thước LUT \(n) không hỗ trợ (cho phép 2–64)."
        case .unsupportedDomain: "DOMAIN_MIN / DOMAIN_MAX không hợp lệ."
        case .malformedLine(let n): "Dòng \(n) trong file .cube bị lỗi."
        case .wrongEntryCount(let e, let f): "LUT cần \(e) điểm màu nhưng file có \(f)."
        }
    }
}

/// Bộ đọc .cube theo đặc tả Adobe/IRIDAS: comment, TITLE, DOMAIN_MIN/MAX, LUT_3D_SIZE,
/// xuống dòng LF/CRLF, BOM. DOMAIN khác 0...1 được resample về 0...1.
enum CubeLUTParser {
    static let sizeRange = 2...64

    static func parse(contentsOf url: URL) throws -> CubeLUT {
        guard let raw = try? Data(contentsOf: url) else { throw CubeLUTError.unreadable }
        guard let text = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) else {
            throw CubeLUTError.unreadable
        }
        return try parse(text, fallbackTitle: url.deletingPathExtension().lastPathComponent)
    }

    static func parse(_ text: String, fallbackTitle: String = "LUT") throws -> CubeLUT {
        var title = fallbackTitle
        var size: Int?
        var lo = [0.0, 0.0, 0.0], hi = [1.0, 1.0, 1.0]
        var values: [Float] = []
        var number = 0

        // "\r\n" là MỘT Character trong Swift; isNewline xử lý đúng cả LF, CR và CRLF.
        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            number += 1
            let line = rawLine.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: \.isWhitespace)

            switch parts[0].uppercased() {
            case "TITLE":
                let t = line.dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
                if !t.isEmpty { title = t }
            case "LUT_1D_SIZE":
                throw CubeLUTError.oneDimensional
            case "LUT_3D_SIZE":
                guard parts.count == 2, let n = Int(parts[1]) else { throw CubeLUTError.malformedLine(number) }
                guard sizeRange.contains(n) else { throw CubeLUTError.unsupportedSize(n) }
                size = n
                values.reserveCapacity(n * n * n * 4)
            case "DOMAIN_MIN":
                lo = try triple(parts.dropFirst(), number)
            case "DOMAIN_MAX":
                hi = try triple(parts.dropFirst(), number)
            case "LUT_3D_INPUT_RANGE":
                let r = parts.dropFirst().compactMap { Double($0) }
                guard r.count == 2 else { throw CubeLUTError.malformedLine(number) }
                lo = [r[0], r[0], r[0]]
                hi = [r[1], r[1], r[1]]
            case let key where key.first?.isLetter == true && Double(key) == nil:
                continue // Từ khoá mở rộng của phần mềm khác: bỏ qua theo đặc tả.
            default:
                guard size != nil else { throw CubeLUTError.missingSize }
                let v = try triple(parts[...], number)
                values.append(contentsOf: [Float(v[0]), Float(v[1]), Float(v[2]), 1])
            }
        }

        guard let n = size else { throw CubeLUTError.missingSize }
        guard values.count == n * n * n * 4 else {
            throw CubeLUTError.wrongEntryCount(expected: n * n * n, found: values.count / 4)
        }
        guard zip(lo, hi).allSatisfy({ $0 < $1 }) else { throw CubeLUTError.unsupportedDomain }
        if lo != [0, 0, 0] || hi != [1, 1, 1] {
            values = resample(values, size: n, lo: lo, hi: hi)
        }
        return CubeLUT(title: title, size: n, data: CubeLUT.pack(values))
    }

    private static func triple(_ parts: ArraySlice<Substring>, _ line: Int) throws -> [Double] {
        let v = parts.compactMap { Double($0) }
        guard parts.count == 3, v.count == 3, v.allSatisfy(\.isFinite) else {
            throw CubeLUTError.malformedLine(line)
        }
        return v
    }

    /// Lấy mẫu lại lưới từ miền [lo, hi] về [0, 1] bằng nội suy trilinear.
    private static func resample(_ src: [Float], size n: Int, lo: [Double], hi: [Double]) -> [Float] {
        let last = Double(n - 1)
        func axis(_ i: Int, _ c: Int) -> (Int, Float) {
            let p = min(max((Double(i) / last - lo[c]) / (hi[c] - lo[c]), 0), 1) * last
            let base = min(Int(p), n - 2)
            return (base, Float(p - Double(base)))
        }
        var out = [Float](repeating: 1, count: src.count)
        for b in 0..<n {
            let (b0, fb) = axis(b, 2)
            for g in 0..<n {
                let (g0, fg) = axis(g, 1)
                for r in 0..<n {
                    let (r0, fr) = axis(r, 0)
                    for c in 0..<3 {
                        var sum: Float = 0
                        for k in 0..<8 {
                            let dr = k & 1, dg = (k >> 1) & 1, db = k >> 2
                            let w = (dr == 1 ? fr : 1 - fr) * (dg == 1 ? fg : 1 - fg) * (db == 1 ? fb : 1 - fb)
                            sum += w * src[(((b0 + db) * n + g0 + dg) * n + r0 + dr) * 4 + c]
                        }
                        out[((b * n + g) * n + r) * 4 + c] = sum
                    }
                }
            }
        }
        return out
    }
}
