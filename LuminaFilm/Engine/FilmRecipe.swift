import Foundation

enum FilmGroup: String, CaseIterable, Identifiable {
    case fujifilm = "Fujifilm"
    case kodak = "Kodak"
    case eighties = "Thập niên 80s"
    case legends = "Huyền thoại"
    case vintage = "Hoài cổ"
    case seasons = "4 Mùa"
    case trend = "Hot Trend"
    case tet = "Tết"
    case dalat = "Đà Lạt"
    case vietnam = "Việt Nam"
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
    /// Nhuộm màu cho ảnh đen trắng (Oklab a, b), ví dụ nâu sepia.
    var monochromeTone = (a: 0.0, b: 0.0)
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
    /// Quang sai màu ở rìa ảnh (băng từ, ống kính rẻ).
    var chroma = 0.0
    /// Micro-contrast: độ nổi khối của chi tiết.
    var clarity = 0.0
    var fog = 0.0
    var leak = 0.0
    var dust = 0.0
    var vignette = 0.0

    static func builtIn(id: String) -> FilmRecipe? { builtIn.first { $0.id == id } }
}

// MARK: - Bộ sưu tập (sinh tự động bởi tools/sync-recipes.js, đừng sửa tay)

extension FilmRecipe {
    static let builtIn: [FilmRecipe] = fujifilm + kodak + eighties + legends + vintage + seasons + trend + tet + dalat + vietnam

    // MARK: Fujifilm

    private static let fujifilm: [FilmRecipe] = [
        FilmRecipe(id: "fuji.classic-chrome", name: "Classic Chrome", group: .fujifilm, source: .procedural(FilmLook(
            matrix: [[0.94, 0.05, 0.01], [0.03, 0.93, 0.04], [0.01, 0.07, 0.92]],
            master: ToneCurve([(0, 0.01), (0.12, 0.075), (0.3, 0.255), (0.5, 0.49), (0.75, 0.775), (1, 0.975)]),
            blue: ToneCurve([(0, 0.012), (0.5, 0.505), (1, 0.98)]),
            bands: [.red: BandShift(hue: 4, sat: 0.82, lum: 0.96), .orange: BandShift(sat: 0.86), .yellow: BandShift(hue: -5, sat: 0.72, lum: 0.97), .green: BandShift(hue: 10, sat: 0.62, lum: 0.92), .aqua: BandShift(hue: 6, sat: 0.75, lum: 0.94), .blue: BandShift(hue: -8, sat: 0.8, lum: 0.9), .purple: BandShift(sat: 0.75), .magenta: BandShift(sat: 0.75)],
            saturation: 0.92,
            shadowTint: (-0.004, -0.008),
            highlightTint: (0, 0.004),
            skinProtection: 0.45)), grain: 0.12),

        FilmRecipe(id: "fuji.classic-neg", name: "Classic Neg", group: .fujifilm, source: .procedural(FilmLook(
            matrix: [[0.95, 0.05, 0], [0.03, 0.94, 0.03], [0, 0.08, 0.92]],
            master: ToneCurve([(0, 0.02), (0.1, 0.065), (0.28, 0.225), (0.5, 0.505), (0.72, 0.775), (1, 0.97)]),
            red: ToneCurve([(0, 0), (0.25, 0.235), (0.6, 0.615), (1, 1)]),
            green: ToneCurve([(0, 0.012), (0.25, 0.258), (0.6, 0.6), (1, 0.985)]),
            blue: ToneCurve([(0, 0.02), (0.25, 0.262), (0.6, 0.59), (1, 0.955)]),
            bands: [.red: BandShift(hue: 3, sat: 1.05, lum: 0.96), .orange: BandShift(hue: -3, sat: 0.95), .yellow: BandShift(hue: -6, sat: 0.8), .green: BandShift(hue: 16, sat: 0.66, lum: 0.9), .aqua: BandShift(hue: -4, sat: 0.85, lum: 0.93), .blue: BandShift(hue: -14, sat: 0.78, lum: 0.92), .purple: BandShift(sat: 0.8), .magenta: BandShift(hue: 6, sat: 0.9)],
            shadowTint: (-0.018, -0.006),
            highlightTint: (0.006, 0.008),
            skinProtection: 0.5)), grain: 0.2),

        FilmRecipe(id: "fuji.classic-cuban", name: "Classic Cuban Neg", group: .fujifilm, source: .procedural(FilmLook(
            whiteBalance: RGB(1.09, 1, 0.86),
            exposure: 0.1,
            matrix: [[0.97, 0.03, 0], [0.04, 0.94, 0.02], [0, 0.1, 0.9]],
            master: ToneCurve([(0, 0.035), (0.12, 0.1), (0.3, 0.27), (0.5, 0.525), (0.75, 0.8), (1, 0.97)]),
            blue: ToneCurve([(0, 0.03), (0.3, 0.3), (0.7, 0.66), (1, 0.91)]),
            bands: [.red: BandShift(hue: 8, sat: 1.12), .orange: BandShift(hue: 4, sat: 1.12, lum: 1.02), .yellow: BandShift(hue: -12, sat: 1.12, lum: 1.01), .green: BandShift(hue: 14, sat: 0.8, lum: 0.94), .aqua: BandShift(hue: -6, sat: 1.15), .blue: BandShift(hue: -34, lum: 0.97), .purple: BandShift(sat: 0.75), .magenta: BandShift(hue: 10, sat: 0.9)],
            saturation: 1.04,
            shadowTint: (-0.016, 0.004),
            highlightTint: (0.004, 0.02),
            skinProtection: 0.45)), grain: 0.25, bloom: 0.08),

        FilmRecipe(id: "fuji.nostalgic-neg", name: "Nostalgic Neg", group: .fujifilm, source: .procedural(FilmLook(
            whiteBalance: RGB(1.04, 1, 0.94),
            matrix: [[0.96, 0.04, 0], [0.03, 0.95, 0.02], [0, 0.06, 0.94]],
            master: ToneCurve([(0, 0.03), (0.12, 0.125), (0.3, 0.31), (0.5, 0.525), (0.75, 0.775), (1, 0.965)]),
            blue: ToneCurve([(0, 0.015), (0.4, 0.39), (0.75, 0.71), (1, 0.9)]),
            bands: [.red: BandShift(hue: 4, sat: 1.05), .orange: BandShift(hue: 3, sat: 1.04), .yellow: BandShift(hue: -10), .green: BandShift(hue: -8, sat: 0.78), .aqua: BandShift(sat: 0.78), .blue: BandShift(hue: -10, sat: 0.78), .purple: BandShift(sat: 0.85)],
            shadowTint: (0.004, 0.004),
            highlightTint: (0.009, 0.03),
            skinProtection: 0.4)), grain: 0.16, bloom: 0.1),

        FilmRecipe(id: "fuji.velvia", name: "Velvia 50", group: .fujifilm, source: .procedural(FilmLook(
            matrix: [[1.12, -0.09, -0.03], [-0.05, 1.11, -0.06], [-0.02, -0.08, 1.1]],
            master: ToneCurve([(0, 0), (0.12, 0.075), (0.3, 0.265), (0.5, 0.515), (0.75, 0.81), (1, 1)]),
            bands: [.red: BandShift(sat: 1.1), .yellow: BandShift(sat: 1.1), .green: BandShift(hue: 4, sat: 1.2, lum: 0.96), .aqua: BandShift(sat: 1.12), .blue: BandShift(hue: 5, sat: 1.15, lum: 0.94), .magenta: BandShift(sat: 1.12)],
            saturation: 1.08,
            shadowTint: (0.003, -0.004),
            skinProtection: 0.65)), grain: 0.05),

        FilmRecipe(id: "fuji.acros", name: "Acros", group: .fujifilm, source: .procedural(FilmLook(
            master: ToneCurve([(0, 0.005), (0.12, 0.085), (0.3, 0.27), (0.5, 0.515), (0.72, 0.785), (1, 0.99)]),
            skinProtection: 0,
            monochrome: RGB(0.34, 0.52, 0.14))), grain: 0.32),

        FilmRecipe(id: "fuji.pro-400h", name: "Pro 400H", group: .fujifilm, source: .procedural(FilmLook(
            whiteBalance: RGB(0.99, 1.01, 1.02),
            exposure: 0.16,
            matrix: [[0.95, 0.05, 0], [0.02, 0.95, 0.03], [0.01, 0.05, 0.94]],
            master: ToneCurve([(0, 0.035), (0.12, 0.15), (0.3, 0.345), (0.5, 0.55), (0.75, 0.785), (1, 0.975)]),
            bands: [.red: BandShift(hue: -3, sat: 0.9, lum: 1.01), .orange: BandShift(hue: -4, sat: 0.9, lum: 1.02), .yellow: BandShift(hue: 6, sat: 0.76, lum: 1.01), .green: BandShift(hue: 20, sat: 0.74, lum: 1.03), .aqua: BandShift(hue: -8, sat: 0.9, lum: 1.02), .blue: BandShift(hue: -14, sat: 0.8, lum: 1.03), .purple: BandShift(sat: 0.8)],
            shadowTint: (-0.011, -0.001),
            highlightTint: (0.004, 0.002),
            skinProtection: 0.5)), grain: 0.1, bloom: 0.1),

        FilmRecipe(id: "fuji.superia-400", name: "Superia X-TRA 400", group: .fujifilm, source: .procedural(FilmLook(
            whiteBalance: RGB(1.02, 1.02, 0.97),
            matrix: [[1.03, -0.02, -0.01], [-0.01, 1.03, -0.02], [0, 0, 1]],
            master: ToneCurve([(0, 0.02), (0.12, 0.095), (0.3, 0.28), (0.5, 0.515), (0.75, 0.785), (1, 0.97)]),
            green: ToneCurve([(0, 0.018), (0.25, 0.268), (0.6, 0.605), (1, 0.99)]),
            bands: [.red: BandShift(hue: -2, sat: 1.12, lum: 0.98), .orange: BandShift(), .yellow: BandShift(hue: 4, sat: 0.98), .green: BandShift(hue: 10, sat: 1.02, lum: 0.95), .aqua: BandShift(hue: -6, sat: 0.95, lum: 0.97), .blue: BandShift(hue: -4, sat: 0.98, lum: 0.96), .magenta: BandShift(sat: 1.08)],
            shadowTint: (-0.02, 0.006),
            highlightTint: (0.003, 0.007),
            skinProtection: 0.5)), grain: 0.38, halation: 0.05)
    ]

    // MARK: Kodak

    private static let kodak: [FilmRecipe] = [
        FilmRecipe(id: "kodak.portra-400", name: "Portra 400", group: .kodak, source: .procedural(FilmLook(
            whiteBalance: RGB(1.03, 1, 0.95),
            exposure: 0.12,
            matrix: [[0.95, 0.05, 0], [0.03, 0.95, 0.02], [0.01, 0.06, 0.93]],
            master: ToneCurve([(0, 0.03), (0.12, 0.135), (0.3, 0.32), (0.5, 0.525), (0.75, 0.76), (1, 0.965)]),
            blue: ToneCurve([(0, 0.01), (0.5, 0.49), (1, 0.955)]),
            bands: [.red: BandShift(hue: 4, sat: 0.92), .orange: BandShift(sat: 0.97, lum: 1.015), .yellow: BandShift(hue: -6, sat: 0.88), .green: BandShift(hue: -8, sat: 0.74, lum: 1.01), .aqua: BandShift(sat: 0.8), .blue: BandShift(hue: -8, sat: 0.8, lum: 1.02), .purple: BandShift(sat: 0.85), .magenta: BandShift(sat: 0.9)],
            shadowTint: (-0.002, 0.002),
            highlightTint: (0.005, 0.011),
            skinProtection: 0.55)), grain: 0.14, halation: 0.08, bloom: 0.08),

        FilmRecipe(id: "kodak.gold-200", name: "Gold 200", group: .kodak, source: .procedural(FilmLook(
            whiteBalance: RGB(1.08, 1, 0.86),
            exposure: 0.08,
            matrix: [[0.99, 0.01, 0], [0.03, 0.96, 0.01], [0, 0.06, 0.94]],
            master: ToneCurve([(0, 0.025), (0.12, 0.11), (0.3, 0.295), (0.5, 0.53), (0.75, 0.795), (1, 0.975)]),
            blue: ToneCurve([(0, 0.012), (0.4, 0.385), (1, 0.92)]),
            bands: [.red: BandShift(hue: 5, sat: 1.1), .orange: BandShift(hue: 4, sat: 1.1), .yellow: BandShift(hue: -8, sat: 1.15, lum: 1.01), .green: BandShift(hue: -6, sat: 0.9), .aqua: BandShift(sat: 0.92), .blue: BandShift(hue: -6, sat: 0.95), .purple: BandShift(sat: 0.85)],
            saturation: 1.04,
            shadowTint: (0.004, 0.006),
            highlightTint: (0.004, 0.022),
            skinProtection: 0.45)), grain: 0.22, halation: 0.12, bloom: 0.08),

        FilmRecipe(id: "kodak.ultramax-400", name: "Ultramax 400", group: .kodak, source: .procedural(FilmLook(
            whiteBalance: RGB(1.03, 1, 0.96),
            matrix: [[1.05, -0.04, -0.01], [-0.02, 1.04, -0.02], [-0.01, -0.03, 1.04]],
            master: ToneCurve([(0, 0.02), (0.12, 0.09), (0.3, 0.275), (0.5, 0.52), (0.75, 0.805), (1, 0.98)]),
            bands: [.red: BandShift(hue: 2, sat: 1.12), .orange: BandShift(sat: 1.05), .yellow: BandShift(hue: -5, sat: 1.08), .green: BandShift(hue: 4, sat: 0.98, lum: 0.97), .aqua: BandShift(hue: 6, sat: 1.1), .blue: BandShift(hue: 4, sat: 1.25, lum: 0.95), .purple: BandShift()],
            saturation: 1.05,
            shadowTint: (-0.005, -0.005),
            highlightTint: (0.004, 0.011),
            skinProtection: 0.55)), grain: 0.28, halation: 0.12),

        FilmRecipe(id: "kodak.cinestill-800t", name: "CineStill 800T", group: .kodak, source: .procedural(FilmLook(
            whiteBalance: RGB(0.8, 0.98, 1.3),
            exposure: 0.12,
            matrix: [[0.95, 0.04, 0.01], [0.02, 0.95, 0.03], [0.01, 0.06, 0.93]],
            master: ToneCurve([(0, 0.025), (0.12, 0.115), (0.3, 0.3), (0.5, 0.52), (0.75, 0.78), (1, 0.97)]),
            bands: [.red: BandShift(hue: 4, sat: 1.15), .orange: BandShift(sat: 1.05), .yellow: BandShift(sat: 0.92), .green: BandShift(hue: 14, sat: 0.85), .aqua: BandShift(sat: 1.05), .blue: BandShift(hue: -10, sat: 0.95), .purple: BandShift(sat: 0.95)],
            shadowTint: (-0.014, -0.014),
            highlightTint: (0, 0.003),
            skinProtection: 0.3)), grain: 0.36, halation: 0.85, bloom: 0.2),

        FilmRecipe(id: "kodak.ektar-100", name: "Ektar 100", group: .kodak, source: .procedural(FilmLook(
            whiteBalance: RGB(1.02, 1, 0.98),
            exposure: -0.02,
            matrix: [[1.12, -0.09, -0.03], [-0.03, 1.07, -0.04], [-0.01, -0.07, 1.08]],
            master: ToneCurve([(0, 0.005), (0.12, 0.08), (0.3, 0.27), (0.5, 0.505), (0.75, 0.79), (1, 0.985)]),
            bands: [.red: BandShift(hue: -2, sat: 1.18, lum: 0.97), .orange: BandShift(hue: -2, sat: 1.08), .yellow: BandShift(hue: -6, sat: 1.08, lum: 1.01), .green: BandShift(hue: 2, sat: 1.02, lum: 0.95), .aqua: BandShift(hue: 8, sat: 1.12, lum: 0.96), .blue: BandShift(hue: 2, sat: 1.12, lum: 0.92), .magenta: BandShift(sat: 1.1)],
            shadowTint: (0, -0.006),
            highlightTint: (0.003, 0.006),
            skinProtection: 0.6)), grain: 0.03, halation: 0.03, clarity: 0.12)
    ]

    // MARK: Thập niên 80s

    private static let eighties: [FilmRecipe] = [
        FilmRecipe(id: "vintage.polaroid", name: "Polaroid 600", group: .eighties, source: .procedural(FilmLook(
            whiteBalance: RGB(1.03, 1.01, 0.93),
            exposure: 0.12,
            matrix: [[0.93, 0.06, 0.01], [0.04, 0.92, 0.04], [0.02, 0.1, 0.88]],
            master: ToneCurve([(0, 0.085), (0.12, 0.17), (0.3, 0.34), (0.5, 0.55), (0.75, 0.785), (1, 0.945)]),
            bands: [.red: BandShift(hue: 6, sat: 0.95), .yellow: BandShift(sat: 0.85), .green: BandShift(hue: 12, sat: 0.65, lum: 0.98), .aqua: BandShift(hue: -6, sat: 0.85), .blue: BandShift(hue: -20, sat: 0.72)],
            saturation: 0.94,
            shadowTint: (-0.009, -0.008),
            highlightTint: (0.001, 0.024),
            skinProtection: 0.4)), grain: 0.14, bloom: 0.25, leak: 0.12, vignette: 0.2),

        FilmRecipe(id: "80s.summer", name: "80s Summer", group: .eighties, source: .procedural(FilmLook(
            whiteBalance: RGB(1.07, 1.01, 0.88),
            exposure: 0.12,
            matrix: [[1.1, -0.08, -0.02], [-0.03, 1.06, -0.03], [-0.02, -0.06, 1.08]],
            master: ToneCurve([(0, 0.03), (0.12, 0.115), (0.3, 0.3), (0.5, 0.545), (0.75, 0.82), (1, 0.975)]),
            bands: [.red: BandShift(hue: -3, sat: 1.25, lum: 0.99), .orange: BandShift(hue: 2, sat: 1.12, lum: 1.01), .yellow: BandShift(hue: -6, sat: 1.22, lum: 1.02), .green: BandShift(hue: -4, sat: 0.95, lum: 0.98), .aqua: BandShift(hue: 4, sat: 1.2), .blue: BandShift(hue: 2, sat: 1.22, lum: 0.96), .magenta: BandShift(hue: 4, sat: 1.15)],
            shadowTint: (0.007, -0.002),
            highlightTint: (0.001, 0.022),
            skinProtection: 0.45)), grain: 0.2, halation: 0.12, bloom: 0.14, chroma: 0.12),

        FilmRecipe(id: "80s.vhs-1988", name: "VHS 1988", group: .eighties, source: .procedural(FilmLook(
            whiteBalance: RGB(0.98, 0.99, 1.04),
            exposure: 0.05,
            matrix: [[0.9, 0.08, 0.02], [0.05, 0.9, 0.05], [0.04, 0.08, 0.88]],
            master: ToneCurve([(0, 0.085), (0.12, 0.165), (0.3, 0.325), (0.5, 0.525), (0.75, 0.765), (1, 0.93)]),
            bands: [.red: BandShift(hue: -6, sat: 1.05), .orange: BandShift(sat: 0.8), .yellow: BandShift(hue: 6, sat: 0.72), .green: BandShift(hue: 12, sat: 0.75), .aqua: BandShift(sat: 0.9), .blue: BandShift(hue: 10, sat: 0.95, lum: 0.98), .purple: BandShift(sat: 1.05), .magenta: BandShift(sat: 1.1)],
            saturation: 0.84,
            shadowTint: (0.013, -0.03),
            highlightTint: (-0.004, -0.003),
            skinProtection: 0.3)), grain: 0.45, bloom: 0.22, chroma: 0.75, vignette: 0.15),

        FilmRecipe(id: "80s.miami-1984", name: "Miami 1984", group: .eighties, source: .procedural(FilmLook(
            whiteBalance: RGB(1.04, 0.95, 1.1),
            exposure: 0.06,
            matrix: [[1.08, -0.08, 0], [-0.04, 1.04, 0], [0.02, -0.05, 1.03]],
            master: ToneCurve([(0, 0.025), (0.12, 0.1), (0.3, 0.28), (0.5, 0.52), (0.75, 0.8), (1, 0.97)]),
            bands: [.red: BandShift(hue: -20, sat: 1.3), .orange: BandShift(hue: -22, sat: 1.1, lum: 1.01), .yellow: BandShift(hue: -26, sat: 0.9), .green: BandShift(hue: 30, sat: 0.95, lum: 0.96), .aqua: BandShift(hue: 4, sat: 1.35, lum: 1.02), .blue: BandShift(hue: -16, sat: 1.2), .purple: BandShift(hue: 18, sat: 1.3, lum: 1.02), .magenta: BandShift(hue: 2, sat: 1.4, lum: 1.02)],
            shadowTint: (0.006, -0.034),
            highlightTint: (0.022, -0.004),
            skinProtection: 0.3)), grain: 0.16, halation: 0.3, bloom: 0.32, chroma: 0.25),

        FilmRecipe(id: "80s.disposable", name: "Disposable 80s", group: .eighties, source: .procedural(FilmLook(
            whiteBalance: RGB(1.03, 1.03, 0.92),
            exposure: 0.14,
            matrix: [[1.04, -0.03, -0.01], [-0.02, 1.04, -0.02], [0, 0.02, 0.98]],
            master: ToneCurve([(0, 0.03), (0.12, 0.085), (0.3, 0.27), (0.5, 0.55), (0.72, 0.84), (0.9, 0.96), (1, 0.98)]),
            bands: [.red: BandShift(hue: 2, sat: 1.12, lum: 0.98), .orange: BandShift(hue: 2, sat: 1.02), .yellow: BandShift(hue: 4), .green: BandShift(hue: 8, sat: 1.12, lum: 0.88), .aqua: BandShift(hue: -14, sat: 0.95, lum: 0.95), .blue: BandShift(hue: -10, sat: 0.92, lum: 0.94)],
            shadowTint: (-0.017, 0.009),
            highlightTint: (-0.001, 0.016),
            skinProtection: 0.4)), grain: 0.75, halation: 0.08, bloom: 0.1, chroma: 0.3, vignette: 0.5)
    ]

    // MARK: Huyền thoại

    private static let legends: [FilmRecipe] = [
        FilmRecipe(id: "vintage.kodachrome", name: "Kodachrome 64", group: .legends, source: .procedural(FilmLook(
            whiteBalance: RGB(1.04, 1, 0.95),
            exposure: -0.04,
            matrix: [[1.09, -0.07, -0.02], [-0.02, 1.04, -0.02], [0, -0.03, 1.03]],
            master: ToneCurve([(0, 0.005), (0.12, 0.07), (0.3, 0.25), (0.5, 0.505), (0.75, 0.8), (1, 0.98)]),
            bands: [.red: BandShift(hue: -2, sat: 1.2, lum: 0.95), .orange: BandShift(sat: 1.02), .yellow: BandShift(hue: -8, sat: 1.08), .green: BandShift(hue: 6, sat: 0.78, lum: 0.9), .aqua: BandShift(hue: 6, sat: 0.95, lum: 0.94), .blue: BandShift(hue: -4, sat: 1.02, lum: 0.88)],
            shadowTint: (0.004, 0.001),
            highlightTint: (0.003, 0.011),
            skinProtection: 0.5)), grain: 0.12, halation: 0.05, vignette: 0.15),

        FilmRecipe(id: "vintage.tri-x", name: "Tri-X 400", group: .legends, source: .procedural(FilmLook(
            master: ToneCurve([(0, 0.01), (0.12, 0.07), (0.3, 0.255), (0.5, 0.525), (0.72, 0.81), (1, 0.985)]),
            skinProtection: 0,
            monochrome: RGB(0.4, 0.42, 0.18))), grain: 0.55, bloom: 0.05, vignette: 0.2),

        FilmRecipe(id: "vintage.lomo", name: "Lomo", group: .legends, source: .procedural(FilmLook(
            matrix: [[1.1, -0.08, -0.02], [-0.04, 1.08, -0.04], [-0.02, -0.06, 1.08]],
            master: ToneCurve([(0, 0.005), (0.12, 0.065), (0.3, 0.25), (0.5, 0.53), (0.75, 0.84), (1, 0.99)]),
            red: ToneCurve([(0, 0), (0.25, 0.225), (0.6, 0.63), (1, 1)]),
            blue: ToneCurve([(0, 0.045), (0.3, 0.3), (0.7, 0.67), (1, 0.93)]),
            bands: [.red: BandShift(sat: 1.12), .green: BandShift(hue: 6, sat: 1.05, lum: 0.96), .blue: BandShift(hue: -8, sat: 1.12, lum: 0.95)],
            shadowTint: (-0.006, -0.008),
            highlightTint: (0.001, 0.013),
            skinProtection: 0.45)), grain: 0.2, bloom: 0.05, vignette: 0.65),

        FilmRecipe(id: "vintage.cross", name: "Cross Process", group: .legends, source: .procedural(FilmLook(
            exposure: 0.05,
            master: ToneCurve([(0, 0.015), (0.12, 0.09), (0.3, 0.28), (0.5, 0.53), (0.75, 0.81), (1, 0.98)]),
            red: ToneCurve([(0, 0), (0.3, 0.265), (0.7, 0.73), (1, 0.985)]),
            green: ToneCurve([(0, 0.005), (0.3, 0.3), (0.7, 0.72), (1, 0.985)]),
            blue: ToneCurve([(0, 0.055), (0.3, 0.32), (0.7, 0.65), (1, 0.88)]),
            bands: [.green: BandShift(hue: 6, sat: 1.05), .blue: BandShift(hue: -16), .magenta: BandShift(sat: 1.1)],
            shadowTint: (-0.012, -0.012),
            highlightTint: (-0.004, 0.01),
            skinProtection: 0.35)), grain: 0.18, bloom: 0.06, vignette: 0.25),

        FilmRecipe(id: "legend.leica", name: "Leica Classic", group: .legends, source: .procedural(FilmLook(
            whiteBalance: RGB(1.01, 1, 0.98),
            exposure: -0.03,
            matrix: [[1.06, -0.04, -0.02], [-0.02, 1.04, -0.02], [-0.01, -0.03, 1.04]],
            master: ToneCurve([(0, 0), (0.12, 0.052), (0.3, 0.225), (0.5, 0.48), (0.75, 0.79), (1, 0.985)]),
            bands: [.red: BandShift(sat: 1.15, lum: 0.92), .orange: BandShift(sat: 0.96, lum: 0.99), .yellow: BandShift(hue: -4, sat: 0.86, lum: 0.98), .green: BandShift(hue: 6, sat: 0.76, lum: 0.88), .aqua: BandShift(hue: 6, sat: 0.9, lum: 0.92), .blue: BandShift(sat: 1.06, lum: 0.86), .magenta: BandShift(lum: 0.95)],
            saturation: 0.97,
            shadowTint: (0.001, -0.005),
            highlightTint: (0.001, 0.007),
            skinProtection: 0.55)), grain: 0.08, clarity: 0.45, vignette: 0.15),

        FilmRecipe(id: "legend.agfa-vista", name: "Agfa Vista 400", group: .legends, source: .procedural(FilmLook(
            whiteBalance: RGB(1.08, 0.99, 0.93),
            exposure: 0.05,
            matrix: [[1.12, -0.1, -0.02], [-0.02, 1.03, -0.01], [0, -0.03, 1.03]],
            master: ToneCurve([(0, 0.02), (0.12, 0.095), (0.3, 0.285), (0.5, 0.525), (0.75, 0.8), (1, 0.975)]),
            bands: [.red: BandShift(hue: -4, sat: 1.35, lum: 0.99), .orange: BandShift(hue: -4, sat: 1.14), .yellow: BandShift(hue: -12, sat: 1.16, lum: 1.01), .green: BandShift(hue: -6, sat: 0.86, lum: 0.95), .aqua: BandShift(hue: 4, sat: 0.95, lum: 0.97), .blue: BandShift(hue: 6, sat: 0.98, lum: 0.94), .magenta: BandShift(hue: 6, sat: 1.2)],
            shadowTint: (0.009, 0.002),
            highlightTint: (0.007, 0.014),
            skinProtection: 0.5)), grain: 0.26, halation: 0.12, bloom: 0.04),

        FilmRecipe(id: "legend.hp5", name: "Ilford HP5 Plus", group: .legends, source: .procedural(FilmLook(
            master: ToneCurve([(0, 0.04), (0.12, 0.13), (0.3, 0.305), (0.5, 0.5), (0.75, 0.745), (1, 0.95)]),
            skinProtection: 0,
            monochrome: RGB(0.28, 0.52, 0.2))), grain: 0.7, clarity: 0.2)
    ]

    // MARK: Hoài cổ

    private static let vintage: [FilmRecipe] = [
        FilmRecipe(id: "vintage.70s", name: "Thập Niên 70", group: .vintage, source: .procedural(FilmLook(
            whiteBalance: RGB(1.12, 1, 0.8),
            exposure: 0.05,
            matrix: [[0.96, 0.04, 0], [0.06, 0.92, 0.02], [0.02, 0.12, 0.86]],
            master: ToneCurve([(0, 0.06), (0.12, 0.14), (0.3, 0.31), (0.5, 0.52), (0.75, 0.765), (1, 0.935)]),
            bands: [.red: BandShift(hue: 10, sat: 1.05), .orange: BandShift(hue: 4, sat: 1.08), .yellow: BandShift(hue: -12, lum: 0.99), .green: BandShift(hue: -18, sat: 0.7, lum: 0.95), .aqua: BandShift(sat: 0.6), .blue: BandShift(hue: -20, sat: 0.55, lum: 0.98), .purple: BandShift(sat: 0.6)],
            shadowTint: (0.012, 0.011),
            highlightTint: (0.006, 0.026),
            skinProtection: 0.3)), grain: 0.28, halation: 0.12, bloom: 0.12, vignette: 0.25),

        FilmRecipe(id: "vintage.super-8", name: "Super 8", group: .vintage, source: .procedural(FilmLook(
            whiteBalance: RGB(1.09, 1, 0.87),
            exposure: 0.05,
            master: ToneCurve([(0, 0.035), (0.12, 0.105), (0.3, 0.285), (0.5, 0.53), (0.75, 0.81), (1, 0.96)]),
            bands: [.red: BandShift(hue: 4, sat: 1.15), .orange: BandShift(hue: 2, sat: 1.08), .yellow: BandShift(hue: -8, sat: 1.05), .green: BandShift(hue: 8, sat: 0.8, lum: 0.94), .blue: BandShift(hue: -16, sat: 0.85, lum: 0.96)],
            shadowTint: (-0.008, 0.006),
            highlightTint: (0.003, 0.022),
            skinProtection: 0.35)), grain: 0.6, halation: 0.3, bloom: 0.2, leak: 0.15, dust: 0.4, vignette: 0.45),

        FilmRecipe(id: "vintage.phai-mau", name: "Faded Memory", group: .vintage, source: .procedural(FilmLook(
            whiteBalance: RGB(1.06, 0.99, 0.93),
            exposure: 0.1,
            matrix: [[0.88, 0.1, 0.02], [0.07, 0.86, 0.07], [0.04, 0.12, 0.84]],
            master: ToneCurve([(0, 0.15), (0.12, 0.23), (0.3, 0.38), (0.5, 0.565), (0.75, 0.77), (1, 0.92)]),
            saturation: 0.76,
            shadowTint: (0.013, 0.001),
            highlightTint: (0.005, 0.021),
            skinProtection: 0.25)), grain: 0.2, bloom: 0.08, dust: 0.25),

        FilmRecipe(id: "vintage.sepia", name: "Nâu Xưa", group: .vintage, source: .procedural(FilmLook(
            master: ToneCurve([(0, 0.05), (0.12, 0.13), (0.3, 0.3), (0.5, 0.51), (0.75, 0.765), (1, 0.93)]),
            skinProtection: 0,
            monochrome: RGB(0.3, 0.55, 0.15),
            monochromeTone: (0.014, 0.046))), grain: 0.3, bloom: 0.1, dust: 0.2, vignette: 0.35),

        FilmRecipe(id: "vintage.indochine", name: "Indochine Sài Gòn Xưa", group: .vintage, source: .procedural(FilmLook(
            whiteBalance: RGB(1.09, 1.01, 0.8),
            exposure: -0.03,
            matrix: [[0.9, 0.09, 0.01], [0.07, 0.89, 0.04], [0.04, 0.14, 0.82]],
            master: ToneCurve([(0, 0.035), (0.12, 0.11), (0.3, 0.27), (0.5, 0.485), (0.75, 0.74), (1, 0.915)]),
            bands: [.red: BandShift(hue: 8, sat: 0.82, lum: 0.96), .orange: BandShift(hue: 6, sat: 0.88, lum: 0.99), .yellow: BandShift(sat: 0.8, lum: 0.98), .green: BandShift(hue: 2, sat: 0.6, lum: 0.9), .aqua: BandShift(hue: -30, sat: 0.5, lum: 0.94), .blue: BandShift(hue: -55, sat: 0.36, lum: 0.94), .purple: BandShift(sat: 0.4, lum: 0.95), .magenta: BandShift(hue: 10, sat: 0.6, lum: 0.95)],
            saturation: 0.86,
            shadowTint: (-0.008, 0.014),
            highlightTint: (0.004, 0.026),
            skinProtection: 0.35)), grain: 0.26, halation: 0.06, bloom: 0.1, vignette: 0.28),

        FilmRecipe(id: "vintage.warm-antique", name: "Warm Antique", group: .vintage, source: .procedural(FilmLook(
            whiteBalance: RGB(1.1, 0.99, 0.84),
            matrix: [[0.95, 0.05, 0], [0.05, 0.92, 0.03], [0.02, 0.08, 0.9]],
            master: ToneCurve([(0, 0.018), (0.12, 0.095), (0.3, 0.268), (0.5, 0.49), (0.75, 0.76), (1, 0.95)]),
            bands: [.red: BandShift(hue: 8, lum: 0.96), .orange: BandShift(sat: 1.04, lum: 0.98), .yellow: BandShift(hue: -16, sat: 0.95, lum: 0.98), .green: BandShift(hue: -12, sat: 0.72, lum: 0.93), .aqua: BandShift(sat: 0.72, lum: 0.97), .blue: BandShift(hue: -4, sat: 0.78, lum: 0.94), .purple: BandShift(hue: 6, sat: 0.8, lum: 0.97)],
            shadowTint: (0.017, 0.016),
            highlightTint: (0.007, 0.019),
            skinProtection: 0.4)), grain: 0.16, halation: 0.08, bloom: 0.08, vignette: 0.2),

        FilmRecipe(id: "vintage.bookstore", name: "Old Bookstore", group: .vintage, source: .procedural(FilmLook(
            whiteBalance: RGB(1.2, 0.99, 0.68),
            exposure: -0.06,
            master: ToneCurve([(0, 0.06), (0.12, 0.15), (0.3, 0.31), (0.5, 0.49), (0.75, 0.725), (1, 0.92)]),
            bands: [.red: BandShift(hue: 6, sat: 0.98), .orange: BandShift(hue: 2, lum: 1.01), .yellow: BandShift(hue: -12, sat: 0.95, lum: 1.01), .green: BandShift(hue: -20, sat: 0.6, lum: 0.96), .aqua: BandShift(sat: 0.5), .blue: BandShift(sat: 0.45, lum: 0.98), .purple: BandShift(sat: 0.6)],
            saturation: 0.92,
            shadowTint: (0.01, 0.007),
            highlightTint: (0.007, 0.018),
            skinProtection: 0.35)), grain: 0.18, halation: 0.25, bloom: 0.3, vignette: 0.22)
    ]

    // MARK: 4 Mùa

    private static let seasons: [FilmRecipe] = [
        FilmRecipe(id: "season.spring", name: "Xuân — Spring Bloom", group: .seasons, source: .procedural(FilmLook(
            whiteBalance: RGB(1.02, 1.01, 0.99),
            exposure: 0.2,
            master: ToneCurve([(0, 0.05), (0.12, 0.17), (0.3, 0.37), (0.5, 0.575), (0.75, 0.805), (1, 0.985)]),
            bands: [.red: BandShift(hue: -14, lum: 1.03), .orange: BandShift(hue: -10, sat: 0.92, lum: 1.03), .yellow: BandShift(hue: 10, sat: 0.95, lum: 1.02), .green: BandShift(hue: -12, sat: 1.02, lum: 1.05), .aqua: BandShift(sat: 0.9, lum: 1.03), .blue: BandShift(hue: -4, sat: 0.88, lum: 1.03), .purple: BandShift(hue: 12, lum: 1.02), .magenta: BandShift(hue: 2, sat: 1.12, lum: 1.03)],
            shadowTint: (0.002, 0.002),
            highlightTint: (0.007, 0.002),
            skinProtection: 0.45)), grain: 0.04, bloom: 0.22),

        FilmRecipe(id: "season.summer", name: "Hạ — Tropical Summer", group: .seasons, source: .procedural(FilmLook(
            whiteBalance: RGB(1.04, 1.01, 0.95),
            exposure: 0.1,
            matrix: [[1.07, -0.05, -0.02], [-0.02, 1.05, -0.03], [-0.01, -0.05, 1.06]],
            master: ToneCurve([(0, 0.01), (0.12, 0.09), (0.3, 0.29), (0.5, 0.54), (0.75, 0.83), (1, 0.99)]),
            bands: [.red: BandShift(sat: 1.12), .orange: BandShift(sat: 1.06, lum: 1.01), .yellow: BandShift(hue: -6, sat: 1.25, lum: 1.02), .green: BandShift(hue: 2, sat: 1.08, lum: 0.98), .aqua: BandShift(hue: -4, sat: 1.35, lum: 1.02), .blue: BandShift(hue: -22, sat: 1.22, lum: 1.01), .magenta: BandShift(sat: 1.1)],
            shadowTint: (-0.004, -0.004),
            highlightTint: (0.001, 0.014),
            skinProtection: 0.6)), grain: 0.05, halation: 0.05, bloom: 0.08, clarity: 0.1),

        FilmRecipe(id: "season.autumn", name: "Thu — Autumn Maple", group: .seasons, source: .procedural(FilmLook(
            whiteBalance: RGB(1.07, 0.99, 0.89),
            exposure: 0.02,
            matrix: [[1.02, -0.01, -0.01], [0.03, 0.95, 0.02], [0, 0.06, 0.94]],
            master: ToneCurve([(0, 0.02), (0.12, 0.1), (0.3, 0.28), (0.5, 0.505), (0.75, 0.775), (1, 0.96)]),
            bands: [.red: BandShift(hue: 6, sat: 1.15, lum: 0.98), .orange: BandShift(sat: 1.18), .yellow: BandShift(hue: -28, sat: 1.18, lum: 0.99), .green: BandShift(hue: -62, sat: 0.98, lum: 0.96), .aqua: BandShift(hue: -10, sat: 0.55, lum: 0.97), .blue: BandShift(hue: -6, sat: 0.72, lum: 0.96), .purple: BandShift(hue: 10, sat: 0.85)],
            shadowTint: (0.008, 0.008),
            highlightTint: (0.004, 0.018),
            skinProtection: 0.55)), grain: 0.12, halation: 0.08, bloom: 0.1),

        FilmRecipe(id: "season.winter", name: "Đông — Nordic Winter", group: .seasons, source: .procedural(FilmLook(
            whiteBalance: RGB(0.95, 1, 1.07),
            exposure: 0.12,
            matrix: [[0.9, 0.08, 0.02], [0.04, 0.91, 0.05], [0.02, 0.06, 0.92]],
            master: ToneCurve([(0, 0.025), (0.12, 0.115), (0.3, 0.305), (0.5, 0.54), (0.75, 0.81), (1, 0.995)]),
            bands: [.red: BandShift(sat: 0.72, lum: 0.99), .orange: BandShift(sat: 0.62), .yellow: BandShift(hue: 8, sat: 0.38, lum: 1.01), .green: BandShift(hue: 26, sat: 0.36, lum: 0.95), .aqua: BandShift(hue: 8, sat: 0.72, lum: 0.99), .blue: BandShift(hue: -8, sat: 0.82, lum: 0.97), .purple: BandShift(hue: -14, sat: 0.55), .magenta: BandShift(sat: 0.6)],
            saturation: 0.84,
            shadowTint: (-0.007, -0.017),
            highlightTint: (-0.002, -0.004),
            skinProtection: 0.5)), grain: 0.06, bloom: 0.1)
    ]

    // MARK: Hot Trend

    private static let trend: [FilmRecipe] = [
        FilmRecipe(id: "trend.ricoh-positive", name: "Ricoh GR Positive", group: .trend, source: .procedural(FilmLook(
            matrix: [[1.07, -0.05, -0.02], [-0.03, 1.06, -0.03], [-0.01, -0.05, 1.06]],
            master: ToneCurve([(0, 0), (0.12, 0.06), (0.3, 0.235), (0.5, 0.5), (0.75, 0.825), (1, 1)]),
            bands: [.red: BandShift(sat: 1.06, lum: 0.96), .yellow: BandShift(hue: -4), .green: BandShift(hue: 5, sat: 0.9, lum: 0.92), .aqua: BandShift(sat: 1.02), .blue: BandShift(hue: -4, sat: 1.1, lum: 0.9)],
            shadowTint: (-0.002, -0.008),
            highlightTint: (0, 0.006),
            skinProtection: 0.55)), grain: 0.12),

        FilmRecipe(id: "trend.ccd-2000s", name: "Vintage CCD 2000s", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(0.95, 1.01, 1.07),
            exposure: 0.2,
            matrix: [[1.05, -0.04, -0.01], [-0.02, 1.05, -0.03], [0, -0.04, 1.04]],
            master: ToneCurve([(0, 0.03), (0.12, 0.1), (0.3, 0.295), (0.5, 0.555), (0.72, 0.85), (0.9, 0.985), (1, 1)]),
            bands: [.red: BandShift(hue: -4, sat: 1.08), .orange: BandShift(hue: -4, sat: 0.95), .yellow: BandShift(hue: 5, sat: 0.95), .green: BandShift(hue: 6, sat: 0.95), .aqua: BandShift(sat: 1.1), .blue: BandShift(hue: -6, sat: 1.1)],
            shadowTint: (-0.008, -0.014),
            highlightTint: (-0.007, -0.006),
            skinProtection: 0.45)), grain: 0.2, bloom: 0.28),

        FilmRecipe(id: "trend.airy-korean", name: "Airy Korean Soft", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1, 1, 1.03),
            exposure: 0.22,
            master: ToneCurve([(0, 0.06), (0.12, 0.185), (0.3, 0.38), (0.5, 0.58), (0.75, 0.805), (1, 0.985)]),
            bands: [.red: BandShift(hue: -5, sat: 0.9, lum: 1.02), .orange: BandShift(hue: -8, sat: 0.8, lum: 1.03), .yellow: BandShift(sat: 0.72, lum: 1.02), .green: BandShift(hue: 8, sat: 0.7, lum: 1.03), .aqua: BandShift(sat: 0.82, lum: 1.02), .blue: BandShift(hue: -6, sat: 0.82, lum: 1.03)],
            saturation: 0.95,
            shadowTint: (0.002, -0.006),
            highlightTint: (0.005, -0.001),
            skinProtection: 0.3)), grain: 0.04, bloom: 0.2),

        FilmRecipe(id: "trend.moody-tokyo", name: "Moody Tokyo", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.02, 1, 0.92),
            exposure: -0.12,
            matrix: [[0.94, 0.06, 0], [0.03, 0.94, 0.03], [0, 0.12, 0.88]],
            master: ToneCurve([(0, 0.025), (0.12, 0.085), (0.3, 0.25), (0.5, 0.485), (0.75, 0.775), (1, 0.95)]),
            blue: ToneCurve([(0, 0.02), (0.5, 0.47), (1, 0.89)]),
            bands: [.red: BandShift(hue: 4, sat: 1.15, lum: 0.96), .orange: BandShift(sat: 1.02), .yellow: BandShift(hue: -5, sat: 0.95), .green: BandShift(hue: 14, sat: 0.9, lum: 0.92), .aqua: BandShift(hue: -14), .blue: BandShift(hue: -36, sat: 0.8, lum: 0.92), .purple: BandShift(sat: 0.7)],
            shadowTint: (-0.034, 0.006),
            highlightTint: (0, 0.03),
            skinProtection: 0.4)), grain: 0.32, halation: 0.35, bloom: 0.15),

        FilmRecipe(id: "trend.old-money", name: "Old Money", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.04, 1, 0.92),
            matrix: [[0.93, 0.06, 0.01], [0.05, 0.92, 0.03], [0.02, 0.09, 0.89]],
            master: ToneCurve([(0, 0.035), (0.12, 0.115), (0.3, 0.29), (0.5, 0.51), (0.75, 0.77), (1, 0.955)]),
            bands: [.red: BandShift(hue: 5, sat: 0.82, lum: 0.97), .orange: BandShift(sat: 0.86), .yellow: BandShift(hue: -10, sat: 0.68), .green: BandShift(hue: -14, sat: 0.48, lum: 0.94), .aqua: BandShift(sat: 0.42), .blue: BandShift(sat: 0.42, lum: 0.94), .purple: BandShift(sat: 0.5), .magenta: BandShift(sat: 0.65)],
            saturation: 0.9,
            shadowTint: (0.005, 0.007),
            highlightTint: (0.004, 0.017),
            skinProtection: 0.5)), grain: 0.12, bloom: 0.06),

        FilmRecipe(id: "gu.den-vang", name: "Đèn Vàng Ấm", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.08, 1, 0.8),
            exposure: 0.06,
            matrix: [[0.96, 0.04, 0], [0.04, 0.94, 0.02], [0, 0.08, 0.92]],
            master: ToneCurve([(0, 0.03), (0.12, 0.115), (0.3, 0.295), (0.5, 0.52), (0.75, 0.775), (1, 0.965)]),
            bands: [.red: BandShift(hue: 2, sat: 1.12, lum: 0.98), .orange: BandShift(hue: 4, sat: 1.08), .yellow: BandShift(hue: -8, sat: 1.05), .green: BandShift(hue: -16, sat: 0.65, lum: 0.92), .aqua: BandShift(hue: -20, sat: 0.6, lum: 0.95), .blue: BandShift(hue: -20, sat: 0.5, lum: 0.92), .purple: BandShift(sat: 0.6)],
            shadowTint: (-0.002, 0.016),
            highlightTint: (0.01, 0.03),
            skinProtection: 0.35)), grain: 0.14, halation: 0.3, bloom: 0.25),

        FilmRecipe(id: "gu.ga-tau", name: "Ga Tàu Điện", group: .trend, source: .procedural(FilmLook(
            matrix: [[0.95, 0.05, 0], [0.02, 0.96, 0.02], [0, 0.07, 0.93]],
            master: ToneCurve([(0, 0.015), (0.12, 0.08), (0.3, 0.25), (0.5, 0.505), (0.75, 0.81), (1, 0.99)]),
            bands: [.red: BandShift(hue: 2, sat: 0.95, lum: 0.95), .orange: BandShift(hue: 4, sat: 0.95), .yellow: BandShift(hue: 4, sat: 0.85, lum: 0.98), .green: BandShift(hue: 12, sat: 0.85, lum: 0.9), .aqua: BandShift(hue: 4, sat: 1.15), .blue: BandShift(hue: -28, sat: 0.95, lum: 0.96), .purple: BandShift(hue: -20, sat: 0.6)],
            saturation: 0.95,
            shadowTint: (-0.03, 0.006),
            highlightTint: (-0.008, -0.002),
            skinProtection: 0.6)), grain: 0.2, halation: 0.12, bloom: 0.1),

        FilmRecipe(id: "gu.xe-dien", name: "Xe Điện Phố Đêm", group: .trend, source: .procedural(FilmLook(
            exposure: 0.08,
            matrix: [[0.98, 0.02, 0], [0.03, 0.95, 0.02], [0, 0.06, 0.94]],
            master: ToneCurve([(0, 0.03), (0.12, 0.11), (0.3, 0.29), (0.5, 0.515), (0.75, 0.785), (1, 0.97)]),
            bands: [.red: BandShift(hue: 1, sat: 1.08, lum: 0.92), .orange: BandShift(hue: 3, sat: 1.05, lum: 1.01), .yellow: BandShift(hue: -6), .green: BandShift(hue: 24, sat: 0.75, lum: 0.9), .aqua: BandShift(sat: 1.1, lum: 0.97), .blue: BandShift(hue: -32, sat: 0.9, lum: 0.95), .purple: BandShift(hue: -30, sat: 0.6)],
            shadowTint: (-0.034, -0.012),
            highlightTint: (0.006, 0.02),
            skinProtection: 0.65)), grain: 0.18, halation: 0.35, bloom: 0.2),

        FilmRecipe(id: "gu.kem-be", name: "Kem Be Tối Giản", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.03, 1, 0.93),
            exposure: 0.15,
            matrix: [[0.93, 0.06, 0.01], [0.05, 0.92, 0.03], [0.02, 0.1, 0.88]],
            master: ToneCurve([(0, 0.06), (0.12, 0.165), (0.3, 0.35), (0.5, 0.55), (0.75, 0.775), (1, 0.95)]),
            bands: [.red: BandShift(hue: 6, sat: 0.7, lum: 1.01), .orange: BandShift(hue: 6, sat: 0.82, lum: 1.01), .yellow: BandShift(hue: -18, sat: 0.62, lum: 1.01), .green: BandShift(hue: -34, sat: 0.36), .aqua: BandShift(sat: 0.3), .blue: BandShift(sat: 0.3), .purple: BandShift(sat: 0.35), .magenta: BandShift(sat: 0.5)],
            saturation: 0.92,
            shadowTint: (0.005, 0.014),
            highlightTint: (0.004, 0.02),
            skinProtection: 0.4)), grain: 0.08, bloom: 0.1),

        FilmRecipe(id: "gu.trong-treo", name: "Trong Trẻo Xanh Ngọc", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(0.99, 1, 1.02),
            exposure: 0.16,
            master: ToneCurve([(0, 0.01), (0.12, 0.115), (0.3, 0.305), (0.5, 0.535), (0.75, 0.8), (1, 0.995)]),
            bands: [.red: BandShift(hue: 6, sat: 1.06, lum: 0.96), .orange: BandShift(hue: 2, sat: 1.04), .yellow: BandShift(hue: 6, sat: 0.92), .green: BandShift(hue: 8, sat: 0.88, lum: 0.95), .aqua: BandShift(sat: 1.1, lum: 1.01), .blue: BandShift(hue: -20, sat: 1.02, lum: 1.03), .purple: BandShift(hue: -14, sat: 0.8)],
            shadowTint: (-0.013, -0.008),
            highlightTint: (-0.005, -0.004),
            skinProtection: 0.6)), grain: 0.04, bloom: 0.08),

        FilmRecipe(id: "gu.tram-thep", name: "Trầm Xanh Thép", group: .trend, source: .procedural(FilmLook(
            exposure: -0.22,
            matrix: [[0.95, 0.04, 0.01], [0.04, 0.92, 0.04], [0.02, 0.06, 0.92]],
            master: ToneCurve([(0, 0.03), (0.12, 0.085), (0.3, 0.235), (0.5, 0.455), (0.75, 0.74), (1, 0.95)]),
            bands: [.red: BandShift(hue: -10, sat: 0.92, lum: 0.84), .orange: BandShift(hue: -3, sat: 0.86), .yellow: BandShift(hue: -16, sat: 0.5, lum: 0.95), .green: BandShift(hue: 10, sat: 0.25, lum: 0.88), .aqua: BandShift(hue: 15, sat: 0.5, lum: 0.92), .blue: BandShift(hue: -4, sat: 0.55, lum: 0.9), .purple: BandShift(sat: 0.55, lum: 0.95), .magenta: BandShift(hue: 10, sat: 0.8, lum: 0.9)],
            saturation: 0.9,
            shadowTint: (-0.006, -0.014),
            highlightTint: (0.009, 0.018),
            skinProtection: 0.5)), grain: 0.18, bloom: 0.06, vignette: 0.2),

        FilmRecipe(id: "gu.nang-chieu", name: "Nắng Chiều Rực", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.04, 1, 0.94),
            matrix: [[1.06, -0.05, -0.01], [-0.02, 1.05, -0.03], [-0.01, -0.03, 1.04]],
            master: ToneCurve([(0, 0.005), (0.12, 0.09), (0.3, 0.28), (0.5, 0.52), (0.75, 0.815), (1, 0.99)]),
            bands: [.red: BandShift(hue: 2, sat: 1.08, lum: 0.9), .orange: BandShift(hue: 2, sat: 1.04, lum: 0.99), .yellow: BandShift(hue: 6, sat: 1.2, lum: 1.03), .green: BandShift(hue: -18, sat: 1.2, lum: 1.03), .aqua: BandShift(hue: -6, sat: 0.9), .blue: BandShift(hue: -6, sat: 0.85, lum: 0.98)],
            shadowTint: (0.012, 0.01),
            highlightTint: (0.002, 0.012),
            skinProtection: 0.6)), grain: 0.06, halation: 0.08, bloom: 0.08),

        FilmRecipe(id: "gu.may-cu", name: "Máy Ảnh Số Cũ", group: .trend, source: .procedural(FilmLook(
            exposure: 0.18,
            matrix: [[0.96, 0.04, 0], [0.03, 0.94, 0.03], [0.01, 0.07, 0.92]],
            master: ToneCurve([(0, 0.05), (0.12, 0.135), (0.3, 0.305), (0.5, 0.53), (0.72, 0.83), (0.88, 0.985), (1, 1)]),
            bands: [.red: BandShift(hue: -4, sat: 0.85), .orange: BandShift(hue: -6, sat: 0.82, lum: 1.01), .yellow: BandShift(hue: 2, sat: 0.66), .green: BandShift(hue: -10, sat: 0.55, lum: 0.96), .aqua: BandShift(sat: 0.55), .blue: BandShift(sat: 0.55), .purple: BandShift(sat: 0.65)],
            saturation: 0.9,
            shadowTint: (-0.007, 0.016),
            highlightTint: (0.006, 0.004),
            skinProtection: 0.4)), grain: 0.26, halation: 0.1, bloom: 0.4, fog: 0.12, leak: 0.18),

        FilmRecipe(id: "gu.toi-oliu", name: "Tối Nâu Ô Liu", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.03, 1, 0.92),
            exposure: -0.12,
            matrix: [[0.96, 0.04, 0], [0.04, 0.93, 0.03], [0.01, 0.08, 0.91]],
            master: ToneCurve([(0, 0), (0.12, 0.035), (0.3, 0.2), (0.5, 0.475), (0.75, 0.81), (1, 0.995)]),
            bands: [.red: BandShift(hue: 8, sat: 0.88, lum: 0.94), .orange: BandShift(hue: 6, sat: 0.86), .yellow: BandShift(hue: -10, sat: 0.62, lum: 0.96), .green: BandShift(hue: -22, sat: 0.42, lum: 0.88), .aqua: BandShift(hue: -20, sat: 0.35, lum: 0.95), .blue: BandShift(hue: -10, sat: 0.35, lum: 0.9), .purple: BandShift(sat: 0.4)],
            saturation: 0.94,
            shadowTint: (0, 0.012),
            highlightTint: (0.004, 0.022),
            skinProtection: 0.4)), grain: 0.12, clarity: 0.15, vignette: 0.25),

        FilmRecipe(id: "gu.cam-teal", name: "Cam Teal Rực", group: .trend, source: .procedural(FilmLook(
            exposure: -0.06,
            matrix: [[1.06, -0.05, -0.01], [-0.02, 1.04, -0.02], [-0.02, -0.02, 1.04]],
            master: ToneCurve([(0, 0.01), (0.12, 0.075), (0.3, 0.255), (0.5, 0.49), (0.75, 0.77), (1, 0.97)]),
            bands: [.red: BandShift(hue: 3, sat: 1.18), .orange: BandShift(hue: -2, sat: 1.12), .yellow: BandShift(hue: -8, lum: 0.98), .green: BandShift(hue: 18, sat: 0.7, lum: 0.88), .aqua: BandShift(hue: 6, sat: 1.12, lum: 0.9), .blue: BandShift(hue: -34, lum: 0.86), .purple: BandShift(hue: -10, sat: 0.8, lum: 0.9)],
            shadowTint: (-0.014, -0.006),
            highlightTint: (0.004, 0.014),
            skinProtection: 0.6)), grain: 0.1, halation: 0.05, bloom: 0.05),

        FilmRecipe(id: "gu.bien-teal", name: "Biển Chiều Teal", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.01, 1, 0.95),
            matrix: [[0.96, 0.04, 0], [0.02, 0.95, 0.03], [0, 0.1, 0.9]],
            master: ToneCurve([(0, 0.03), (0.12, 0.105), (0.3, 0.285), (0.5, 0.505), (0.75, 0.755), (1, 0.93)]),
            bands: [.red: BandShift(hue: 4, sat: 0.98, lum: 0.98), .orange: BandShift(hue: 4, sat: 1.04), .yellow: BandShift(hue: -12, sat: 0.85), .green: BandShift(hue: 26, sat: 0.6, lum: 0.92), .aqua: BandShift(hue: 2, sat: 0.92, lum: 0.95), .blue: BandShift(hue: -36, sat: 0.72, lum: 0.93), .purple: BandShift(hue: -40, sat: 0.45), .magenta: BandShift(sat: 0.75)],
            saturation: 0.96,
            shadowTint: (-0.024, -0.008),
            highlightTint: (0.003, 0.014),
            skinProtection: 0.65)), grain: 0.1, halation: 0.05, bloom: 0.12),

        FilmRecipe(id: "gu.nguoc-sang", name: "Nắng Vàng Ngược Sáng", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.02, 1, 0.95),
            exposure: 0.05,
            matrix: [[0.98, 0.02, 0], [0.03, 0.95, 0.02], [0, 0.07, 0.93]],
            master: ToneCurve([(0, 0.045), (0.12, 0.125), (0.3, 0.295), (0.5, 0.51), (0.75, 0.78), (1, 0.965)]),
            bands: [.red: BandShift(hue: 3, sat: 1.04, lum: 0.98), .orange: BandShift(hue: 6, sat: 1.1, lum: 1.01), .yellow: BandShift(hue: -6, sat: 0.98), .green: BandShift(hue: -26, sat: 0.8, lum: 0.92), .aqua: BandShift(sat: 0.95, lum: 0.95), .blue: BandShift(hue: -22, sat: 0.85, lum: 0.96), .purple: BandShift(sat: 0.6)],
            shadowTint: (-0.008, 0.024),
            highlightTint: (0.001, 0.01),
            skinProtection: 0.45)), grain: 0.08, halation: 0.2, bloom: 0.28),

        FilmRecipe(id: "trend.cafe-moody", name: "Cafe Moody", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.06, 1, 0.89),
            exposure: -0.14,
            matrix: [[0.97, 0.03, 0], [0.04, 0.93, 0.03], [0.01, 0.07, 0.92]],
            master: ToneCurve([(0, 0.03), (0.12, 0.09), (0.3, 0.245), (0.5, 0.465), (0.75, 0.75), (1, 0.94)]),
            bands: [.red: BandShift(hue: 8, sat: 0.98, lum: 0.96), .orange: BandShift(sat: 1.08, lum: 0.99), .yellow: BandShift(hue: -16, sat: 0.86, lum: 0.98), .green: BandShift(hue: -14, sat: 0.42, lum: 0.9), .aqua: BandShift(sat: 0.4, lum: 0.95), .blue: BandShift(sat: 0.4, lum: 0.92), .purple: BandShift(sat: 0.4, lum: 0.95), .magenta: BandShift(hue: 8, sat: 0.7, lum: 0.97)],
            saturation: 0.95,
            shadowTint: (0.007, 0.009),
            highlightTint: (0.003, 0.014),
            skinProtection: 0.45)), grain: 0.12, halation: 0.05, bloom: 0.06, clarity: 0.1, vignette: 0.25),

        FilmRecipe(id: "trend.fresh-food", name: "Fresh Food", group: .trend, source: .procedural(FilmLook(
            whiteBalance: RGB(1.015, 1, 0.985),
            exposure: 0.17,
            matrix: [[1.06, -0.04, -0.02], [-0.02, 1.05, -0.03], [-0.01, -0.03, 1.04]],
            master: ToneCurve([(0, 0.008), (0.12, 0.115), (0.3, 0.325), (0.5, 0.56), (0.75, 0.825), (1, 0.998)]),
            bands: [.red: BandShift(sat: 1.18, lum: 1.01), .orange: BandShift(hue: -2, sat: 1.12, lum: 1.02), .yellow: BandShift(hue: -4, sat: 1.12, lum: 1.03), .green: BandShift(hue: -6, sat: 1.12, lum: 1.02), .aqua: BandShift(sat: 0.85), .blue: BandShift(sat: 0.75), .purple: BandShift(sat: 0.95)],
            highlightTint: (0.0005, 0.001),
            skinProtection: 0.6)), bloom: 0.04, clarity: 0.18)
    ]

    // MARK: Tết

    private static let tet: [FilmRecipe] = [
        FilmRecipe(id: "tet.do-tham", name: "Tết Đỏ Thắm", group: .tet, source: .procedural(FilmLook(
            whiteBalance: RGB(1.05, 1, 0.92),
            exposure: 0.06,
            matrix: [[1.06, -0.04, -0.02], [-0.02, 1.03, -0.01], [0, -0.02, 1.02]],
            master: ToneCurve([(0, 0.015), (0.12, 0.095), (0.3, 0.28), (0.5, 0.52), (0.75, 0.8), (1, 0.98)]),
            bands: [.red: BandShift(hue: -2, sat: 1.28, lum: 0.98), .orange: BandShift(sat: 1.08, lum: 1.01), .yellow: BandShift(hue: -8, sat: 1.2, lum: 1.01), .green: BandShift(hue: 4, sat: 0.72, lum: 0.94), .aqua: BandShift(sat: 0.75, lum: 0.95), .blue: BandShift(hue: -6, sat: 0.7, lum: 0.93), .purple: BandShift(sat: 0.8), .magenta: BandShift(hue: 10, sat: 1.2)],
            shadowTint: (0.006, 0.004),
            highlightTint: (0.004, 0.018),
            skinProtection: 0.6)), grain: 0.08, halation: 0.12, bloom: 0.08, vignette: 0.15),

        FilmRecipe(id: "tet.hoa-dao", name: "Hoa Đào", group: .tet, source: .procedural(FilmLook(
            whiteBalance: RGB(1.03, 0.99, 1.02),
            exposure: 0.15,
            master: ToneCurve([(0, 0.045), (0.12, 0.155), (0.3, 0.35), (0.5, 0.555), (0.75, 0.79), (1, 0.98)]),
            bands: [.red: BandShift(hue: -10, sat: 1.08, lum: 1.02), .orange: BandShift(hue: -6, sat: 0.9, lum: 1.02), .yellow: BandShift(hue: -6, sat: 0.75, lum: 1.01), .green: BandShift(hue: 8, sat: 0.62, lum: 0.98), .aqua: BandShift(sat: 0.7), .blue: BandShift(hue: 6, sat: 0.72, lum: 1.01), .purple: BandShift(hue: 14, sat: 0.95, lum: 1.02), .magenta: BandShift(hue: 4, sat: 1.28, lum: 1.02)],
            shadowTint: (0.007, -0.004),
            highlightTint: (0.013, 0.001),
            skinProtection: 0.5)), grain: 0.05, bloom: 0.2),

        FilmRecipe(id: "tet.mai-vang", name: "Mai Vàng", group: .tet, source: .procedural(FilmLook(
            whiteBalance: RGB(1.06, 1.01, 0.88),
            exposure: 0.12,
            master: ToneCurve([(0, 0.025), (0.12, 0.125), (0.3, 0.315), (0.5, 0.54), (0.75, 0.8), (1, 0.98)]),
            bands: [.red: BandShift(hue: 2, sat: 1.1), .orange: BandShift(hue: 6, sat: 1.12, lum: 1.01), .yellow: BandShift(hue: -4, sat: 1.32, lum: 1.02), .green: BandShift(hue: -4, sat: 1.02, lum: 0.98), .aqua: BandShift(sat: 0.85), .blue: BandShift(hue: -6, sat: 0.8), .purple: BandShift(sat: 0.8)],
            shadowTint: (0.002, 0.006),
            highlightTint: (-0.001, 0.026),
            skinProtection: 0.55)), grain: 0.06, halation: 0.05, bloom: 0.12),

        FilmRecipe(id: "tet.cho-hoa", name: "Chợ Hoa", group: .tet, source: .procedural(FilmLook(
            whiteBalance: RGB(1.03, 1, 0.97),
            exposure: 0.08,
            matrix: [[1.08, -0.06, -0.02], [-0.03, 1.07, -0.04], [-0.01, -0.06, 1.07]],
            master: ToneCurve([(0, 0.02), (0.12, 0.105), (0.3, 0.3), (0.5, 0.53), (0.75, 0.8), (1, 0.985)]),
            bands: [.red: BandShift(sat: 1.15), .yellow: BandShift(hue: -4, sat: 1.15, lum: 1.01), .green: BandShift(hue: 2, sat: 1.05, lum: 0.98), .blue: BandShift(sat: 1.05, lum: 0.98), .purple: BandShift(sat: 1.12), .magenta: BandShift(sat: 1.2)],
            saturation: 1.05,
            highlightTint: (0.003, 0.009),
            skinProtection: 0.65)), grain: 0.1, bloom: 0.04),

        FilmRecipe(id: "tet.giao-thua", name: "Giao Thừa", group: .tet, source: .procedural(FilmLook(
            whiteBalance: RGB(1.06, 1, 0.92),
            exposure: 0.15,
            master: ToneCurve([(0, 0.015), (0.12, 0.095), (0.3, 0.29), (0.5, 0.53), (0.75, 0.79), (1, 0.97)]),
            bands: [.red: BandShift(hue: 2, sat: 1.2), .orange: BandShift(hue: 4, sat: 1.15, lum: 1.02), .yellow: BandShift(hue: -10, sat: 1.15, lum: 1.02), .green: BandShift(hue: 8, sat: 0.75, lum: 0.94), .blue: BandShift(hue: 8, sat: 0.95, lum: 0.92), .purple: BandShift(lum: 0.95)],
            shadowTint: (0.006, -0.014),
            highlightTint: (0.004, 0.022),
            skinProtection: 0.5)), grain: 0.18, halation: 0.4, bloom: 0.25, vignette: 0.25),

        FilmRecipe(id: "tet.ao-dai", name: "Áo Dài", group: .tet, source: .procedural(FilmLook(
            whiteBalance: RGB(1.02, 1, 0.98),
            exposure: 0.17,
            master: ToneCurve([(0, 0.035), (0.12, 0.14), (0.3, 0.335), (0.5, 0.55), (0.75, 0.79), (1, 0.985)]),
            bands: [.red: BandShift(sat: 1.06), .orange: BandShift(hue: -4, sat: 0.88, lum: 1.02), .yellow: BandShift(hue: -4, sat: 0.85, lum: 1.01), .green: BandShift(hue: -4, sat: 0.62), .aqua: BandShift(sat: 0.75), .blue: BandShift(hue: -4, sat: 0.75, lum: 1.01), .magenta: BandShift(sat: 1.05, lum: 1.01)],
            shadowTint: (0.002, 0.001),
            highlightTint: (0.005, 0.005),
            skinProtection: 0.45)), grain: 0.04, bloom: 0.16)
    ]

    // MARK: Đà Lạt

    private static let dalat: [FilmRecipe] = [
        FilmRecipe(id: "dalat.mua-dong", name: "Mùa Đông", group: .dalat, source: .procedural(FilmLook(
            whiteBalance: RGB(0.94, 1, 1.09),
            exposure: 0.05,
            matrix: [[0.93, 0.06, 0.01], [0.03, 0.93, 0.04], [0.02, 0.07, 0.91]],
            master: ToneCurve([(0, 0.05), (0.12, 0.14), (0.3, 0.31), (0.5, 0.505), (0.75, 0.745), (1, 0.95)]),
            bands: [.red: BandShift(sat: 0.9), .orange: BandShift(sat: 0.82), .yellow: BandShift(hue: 6, sat: 0.6, lum: 0.99), .green: BandShift(hue: 18, sat: 0.55, lum: 0.94), .aqua: BandShift(hue: 6, sat: 0.75, lum: 0.98), .blue: BandShift(hue: -6, sat: 0.78, lum: 0.98), .purple: BandShift(sat: 0.8)],
            saturation: 0.92,
            shadowTint: (-0.009, -0.014),
            highlightTint: (-0.003, -0.006),
            skinProtection: 0.5)), grain: 0.12, bloom: 0.12, fog: 0.3),

        FilmRecipe(id: "dalat.suong-som", name: "Sương Sớm", group: .dalat, source: .procedural(FilmLook(
            whiteBalance: RGB(1.02, 1, 0.99),
            exposure: 0.12,
            master: ToneCurve([(0, 0.085), (0.12, 0.195), (0.3, 0.37), (0.5, 0.555), (0.75, 0.77), (1, 0.965)]),
            bands: [.red: BandShift(sat: 0.85), .yellow: BandShift(hue: -4, sat: 0.72, lum: 1.01), .green: BandShift(hue: 8, sat: 0.6), .aqua: BandShift(sat: 0.7), .blue: BandShift(hue: -6, sat: 0.68, lum: 1.02)],
            saturation: 0.92,
            shadowTint: (-0.004, -0.009),
            highlightTint: (0.004, 0.011),
            skinProtection: 0.45)), grain: 0.08, bloom: 0.3, fog: 0.55),

        FilmRecipe(id: "dalat.rung-thong", name: "Rừng Thông", group: .dalat, source: .procedural(FilmLook(
            whiteBalance: RGB(0.98, 1.01, 0.99),
            exposure: -0.08,
            matrix: [[0.95, 0.05, 0], [0.02, 0.96, 0.02], [0.01, 0.09, 0.9]],
            master: ToneCurve([(0, 0.025), (0.12, 0.09), (0.3, 0.255), (0.5, 0.48), (0.75, 0.76), (1, 0.95)]),
            bands: [.red: BandShift(hue: 4, sat: 0.95, lum: 0.98), .orange: BandShift(sat: 0.92), .yellow: BandShift(hue: 10, sat: 0.75, lum: 0.96), .green: BandShift(hue: 18, sat: 0.85, lum: 0.88), .aqua: BandShift(hue: -8, sat: 0.8, lum: 0.93), .blue: BandShift(hue: -14, sat: 0.65, lum: 0.95)],
            shadowTint: (-0.018, 0.001),
            highlightTint: (0.001, 0.012),
            skinProtection: 0.55)), grain: 0.18, bloom: 0.05, fog: 0.12, vignette: 0.25),

        FilmRecipe(id: "dalat.da-quy", name: "Dã Quỳ", group: .dalat, source: .procedural(FilmLook(
            whiteBalance: RGB(1.05, 1, 0.9),
            exposure: 0.08,
            master: ToneCurve([(0, 0.02), (0.12, 0.11), (0.3, 0.3), (0.5, 0.53), (0.75, 0.8), (1, 0.975)]),
            bands: [.red: BandShift(hue: 6, sat: 1.05), .orange: BandShift(hue: 6, sat: 1.12, lum: 1.01), .yellow: BandShift(hue: -12, sat: 1.35, lum: 1.01), .green: BandShift(hue: 6, sat: 0.8, lum: 0.93), .aqua: BandShift(), .blue: BandShift(hue: -6, sat: 1.05, lum: 0.96)],
            shadowTint: (-0.007, -0.004),
            highlightTint: (0.003, 0.018),
            skinProtection: 0.55)), grain: 0.1, halation: 0.05, bloom: 0.1),

        FilmRecipe(id: "dalat.doi-che", name: "Hoàng Hôn Đồi Chè", group: .dalat, source: .procedural(FilmLook(
            whiteBalance: RGB(1.13, 0.99, 0.84),
            exposure: 0.05,
            master: ToneCurve([(0, 0.03), (0.12, 0.115), (0.3, 0.29), (0.5, 0.51), (0.75, 0.775), (1, 0.965)]),
            bands: [.red: BandShift(hue: 6, sat: 1.12), .orange: BandShift(hue: 2, sat: 1.12, lum: 1.01), .yellow: BandShift(hue: -14, sat: 1.1), .green: BandShift(hue: -6, sat: 0.82, lum: 0.95), .aqua: BandShift(sat: 0.8), .blue: BandShift(hue: 14, sat: 0.8, lum: 0.98), .purple: BandShift(hue: 10)],
            shadowTint: (0.008, -0.011),
            highlightTint: (0.014, 0.022),
            skinProtection: 0.4)), grain: 0.12, halation: 0.2, bloom: 0.22, leak: 0.2),

        FilmRecipe(id: "dalat.pho-dem", name: "Phố Đêm Đà Lạt", group: .dalat, source: .procedural(FilmLook(
            whiteBalance: RGB(0.92, 0.99, 1.13),
            exposure: 0.15,
            master: ToneCurve([(0, 0.03), (0.12, 0.12), (0.3, 0.3), (0.5, 0.515), (0.75, 0.77), (1, 0.96)]),
            bands: [.red: BandShift(hue: 4, sat: 1.08), .orange: BandShift(hue: 2, sat: 1.15, lum: 1.02), .yellow: BandShift(hue: -8, sat: 1.05, lum: 1.02), .green: BandShift(hue: 16, sat: 0.75, lum: 0.94), .blue: BandShift(hue: -4, sat: 0.95, lum: 0.95)],
            shadowTint: (-0.008, -0.02),
            highlightTint: (0.004, 0.012),
            skinProtection: 0.4)), grain: 0.26, halation: 0.45, bloom: 0.25, fog: 0.15)
    ]

    // MARK: Việt Nam

    private static let vietnam: [FilmRecipe] = [
        FilmRecipe(id: "vn.hanoi-thu", name: "Hà Nội Thu", group: .vietnam, source: .procedural(FilmLook(
            whiteBalance: RGB(1.05, 1, 0.9),
            exposure: 0.03,
            matrix: [[0.96, 0.04, 0], [0.04, 0.93, 0.03], [0.01, 0.09, 0.9]],
            master: ToneCurve([(0, 0.035), (0.12, 0.12), (0.3, 0.3), (0.5, 0.515), (0.75, 0.77), (1, 0.955)]),
            bands: [.red: BandShift(hue: 6, sat: 0.98), .orange: BandShift(hue: 2, sat: 1.02), .yellow: BandShift(hue: -14, sat: 1.02), .green: BandShift(hue: -30, sat: 0.72, lum: 0.97), .aqua: BandShift(sat: 0.6), .blue: BandShift(hue: -10, sat: 0.6)],
            shadowTint: (0.002, 0.004),
            highlightTint: (0.004, 0.02),
            skinProtection: 0.45)), grain: 0.14, halation: 0.05, bloom: 0.14, fog: 0.08),

        FilmRecipe(id: "vn.hoi-an", name: "Hội An Đèn Lồng", group: .vietnam, source: .procedural(FilmLook(
            whiteBalance: RGB(1.12, 1, 0.8),
            exposure: 0.08,
            master: ToneCurve([(0, 0.02), (0.12, 0.1), (0.3, 0.285), (0.5, 0.525), (0.75, 0.79), (1, 0.965)]),
            bands: [.red: BandShift(hue: 2, sat: 1.2), .orange: BandShift(hue: 2, sat: 1.15, lum: 1.01), .yellow: BandShift(hue: -10, sat: 1.18, lum: 1.01), .green: BandShift(hue: 16, sat: 0.78, lum: 0.92), .aqua: BandShift(hue: -6, sat: 0.95, lum: 0.96), .blue: BandShift(hue: -24, sat: 0.85, lum: 0.94), .magenta: BandShift(hue: 6, sat: 1.1)],
            shadowTint: (-0.008, -0.004),
            highlightTint: (0.007, 0.026),
            skinProtection: 0.4)), grain: 0.18, halation: 0.35, bloom: 0.25, vignette: 0.2),

        FilmRecipe(id: "vn.saigon-mua", name: "Sài Gòn Mưa Đêm", group: .vietnam, source: .procedural(FilmLook(
            whiteBalance: RGB(0.88, 1, 1.12),
            exposure: 0.1,
            master: ToneCurve([(0, 0.02), (0.12, 0.1), (0.3, 0.28), (0.5, 0.51), (0.75, 0.785), (1, 0.96)]),
            bands: [.red: BandShift(hue: -4, sat: 1.2), .orange: BandShift(sat: 1.08), .yellow: BandShift(sat: 0.95), .green: BandShift(hue: 20, sat: 0.9, lum: 0.94), .aqua: BandShift(sat: 1.15), .blue: BandShift(hue: -14, sat: 1.02, lum: 0.95), .purple: BandShift(hue: 8, sat: 1.1), .magenta: BandShift(sat: 1.25)],
            shadowTint: (-0.018, -0.017),
            highlightTint: (0.002, 0.003),
            skinProtection: 0.35)), grain: 0.3, halation: 0.5, bloom: 0.25)
    ]
}
