import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Vision

enum PhotoScene: String, CaseIterable {
    case portrait, night, food, landscape, street, everyday

    var title: String {
        switch self {
        case .portrait: "Chân dung"
        case .night: "Chụp đêm"
        case .food: "Đồ ăn & Cà phê"
        case .landscape: "Phong cảnh"
        case .street: "Đường phố & Kiến trúc"
        case .everyday: "Đời thường"
        }
    }

    func recipeIDs(isAutumn: Bool) -> [String] {
        switch self {
        case .portrait: ["kodak.portra-400", "fuji.pro-400h", "trend.airy-korean"]
        case .night: ["kodak.cinestill-800t", "80s.miami-1984", "trend.moody-tokyo"]
        case .food: ["trend.fresh-food", "trend.cafe-moody", "kodak.gold-200"]
        case .landscape: ["kodak.ektar-100", "fuji.classic-chrome", isAutumn ? "season.autumn" : "season.summer"]
        case .street: ["trend.ricoh-positive", "legend.leica", "legend.hp5"]
        case .everyday: ["fuji.classic-cuban", "vintage.indochine", "80s.summer"]
        }
    }
}

struct SceneSuggestion {
    let scene: PhotoScene
    let recipes: [FilmRecipe]
}

/// Số đo dùng để quyết định bối cảnh. Tách khỏi Vision để phần quyết định test được độc lập.
struct SceneFacts {
    /// Diện tích khuôn mặt lớn nhất so với ảnh.
    var face = 0.0
    var food = 0.0
    var nature = 0.0
    var urban = 0.0
    /// Độ sáng trung bình (gamma, 0...1).
    var luma = 0.5
    /// Tỉ lệ điểm ảnh gần đen.
    var dark = 0.0
    /// Tỉ lệ điểm ảnh cam, vàng mật ong, nâu.
    var autumn = 0.0

    var scene: PhotoScene {
        let isDark = luma < 0.2 || (luma < 0.32 && dark > 0.55)
        // Mặt nhỏ trong ảnh tối (người đứng giữa phố đêm) thì ánh đèn mới là chủ đề.
        if face >= 0.015 && !(isDark && face < 0.06) { return .portrait }
        if isDark { return .night }
        let best = max(food, nature, urban)
        guard best >= 0.25 else { return .everyday }
        if best == food { return .food }
        return best == nature ? .landscape : .street
    }
}

/// Nhận diện bối cảnh 100% trên thiết bị: Vision tìm mặt và phân loại ảnh, Core Image đo sáng.
enum AISceneAnalyzer {
    static func analyze(_ image: CIImage, context: CIContext) -> SceneSuggestion {
        var facts = measureLight(image, context: context)
        let handler = VNImageRequestHandler(ciImage: image, options: [:])

        // Chạy riêng từng yêu cầu: một cái lỗi (hay gặp trên Simulator) thì cái kia vẫn có kết quả.
        let faces = VNDetectFaceRectanglesRequest()
        run(faces, on: handler)
        facts.face = (faces.results ?? []).map { Double($0.boundingBox.width * $0.boundingBox.height) }.max() ?? 0

        let classify = VNClassifyImageRequest()
        run(classify, on: handler)
        for item in classify.results ?? [] where item.confidence > 0.1 {
            // Nhãn của Vision có dạng "sunset_sunrise": so từng từ.
            let words = Set(item.identifier.lowercased().split(separator: "_").map(String.init))
            let score = Double(item.confidence)
            if !words.isDisjoint(with: foodWords) { facts.food = max(facts.food, score) }
            if !words.isDisjoint(with: natureWords) { facts.nature = max(facts.nature, score) }
            if !words.isDisjoint(with: genericOutdoorWords) { facts.nature = max(facts.nature, score * 0.5) }
            if !words.isDisjoint(with: urbanWords) { facts.urban = max(facts.urban, score) }
        }

        let scene = facts.scene
        let ids = scene.recipeIDs(isAutumn: facts.autumn > 0.22)
        return SceneSuggestion(scene: scene, recipes: ids.compactMap(FilmRecipe.builtIn(id:)))
    }

    private static func run(_ request: VNRequest, on handler: VNImageRequestHandler) {
        do { try handler.perform([request]) } catch {
            print("LuminaFilm: Vision lỗi \(type(of: request)): \(error.localizedDescription)")
        }
    }

    private static let foodWords: Set<String> = [
        "food", "drink", "beverage", "coffee", "tea", "espresso", "dessert", "cake", "fruit", "vegetable", "meat", "seafood",
        "bread", "pizza", "sushi", "noodles", "pasta", "salad", "soup", "rice", "wine", "beer", "cocktail", "juice", "breakfast", "burger", "icecream"
    ]
    private static let natureWords: Set<String> = [
        "beach", "ocean", "sea", "shore", "coast", "mountain", "hill", "forest", "waterfall", "lake", "river", "valley", "canyon",
        "cliff", "desert", "volcano", "island", "jungle", "meadow", "field", "sunset", "sunrise", "snow", "underwater"
    ]
    /// Trời, cây, cỏ xuất hiện cả trong ảnh phố nên chỉ tính nửa điểm.
    private static let genericOutdoorWords: Set<String> = ["sky", "tree", "grass", "plant", "flower", "land", "cloudy", "blue"]
    private static let urbanWords: Set<String> = [
        "street", "road", "building", "architecture", "cityscape", "city", "skyscraper", "tower", "bridge", "car", "bus", "train",
        "motorcycle", "scooter", "bicycle", "temple", "church", "mosque", "castle", "storefront", "sidewalk", "alley", "market"
    ]

    // MARK: Đo sáng

    private static func measureLight(_ image: CIImage, context: CIContext) -> SceneFacts {
        var facts = SceneFacts()
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func luma(_ r: Double, _ g: Double, _ b: Double) -> Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

        // Thu ảnh về lưới 64×64, đủ cho thống kê và rất nhanh.
        let side = 64
        let scaled = image.transformed(by: CGAffineTransform(scaleX: CGFloat(side) / image.extent.width,
                                                             y: CGFloat(side) / image.extent.height),
                                       highQualityDownsample: true)
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        context.render(scaled, toBitmap: &pixels, rowBytes: side * 4, bounds: CGRect(x: 0, y: 0, width: side, height: side),
                       format: .RGBA8, colorSpace: space)
        var dark = 0, autumn = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            let high = max(r, g, b), low = min(r, g, b)
            if luma(r, g, b) < 0.16 { dark += 1 }
            let isWarm = r >= g && g > b && g > r * 0.35 && g < r * 0.9
            if isWarm && high > 0.3 && (high - low) / high > 0.45 { autumn += 1 }
        }
        facts.dark = Double(dark) / Double(side * side)
        facts.autumn = Double(autumn) / Double(side * side)

        // CIAreaAverage tính trong không gian tuyến tính sẽ bị vài bóng đèn kéo sáng lên,
        // nên lấy trung bình trên ảnh đã chuyển sang gamma.
        let average = CIFilter.areaAverage()
        average.inputImage = image.applyingFilter("CILinearToSRGBToneCurve")
        average.extent = image.extent
        if let output = average.outputImage {
            var pixel = [UInt8](repeating: 0, count: 4)
            // colorSpace nil: đọc thẳng giá trị gamma, không chuyển đổi lần nữa.
            context.render(output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: nil)
            facts.luma = luma(Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
        }
        return facts
    }
}
