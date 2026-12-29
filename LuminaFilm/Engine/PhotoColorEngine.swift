import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import Metal
import UniformTypeIdentifiers

/// Ảnh đã nạp: file gốc nằm trên đĩa, trong RAM chỉ có bản preview và bản thumbnail.
struct LoadedPhoto {
    let id = UUID()
    let fileURL: URL
    let type: UTType
    let isRAW: Bool
    let preview: CIImage
    let thumbnail: CIImage
    let captureDate: Date?
}

enum PhotoEngineError: LocalizedError {
    case unreadable, renderFailed, writeFailed

    var errorDescription: String? {
        switch self {
        case .unreadable: "Không đọc được ảnh này."
        case .renderFailed: "Không xử lý được ảnh ở độ phân giải gốc."
        case .writeFailed: "Không ghi được file ảnh."
        }
    }
}

/// Pipeline: Exposure → Tone → Quang sai → Micro-contrast → Halation/Bloom → LUT phim → Intensity → Effects → Grain → Date stamp.
/// Preview và export dùng chung đúng một hàm `render`, nên ảnh lưu ra khớp với ảnh xem trước.
final class PhotoColorEngine: @unchecked Sendable {
    static let shared = PhotoColorEngine()

    static let previewLongSide: CGFloat = 2048
    static let thumbnailLongSide: CGFloat = 240

    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let displayColorSpace = CGColorSpace(name: CGColorSpace.displayP3)!
    /// Context cho màn hình và thumbnail. Export dùng context riêng, huỷ ngay sau khi xong.
    let context: CIContext

    private let kernels: Kernels
    private let lock = NSLock()
    private var lutCache: [String: CubeLUT] = [:]
    private var stampCache: (key: String, image: CIImage)?

    private struct Kernels {
        let tone, clarity, mask, halation, mix, effects, grain: CIColorKernel
        let chroma: CIKernel

        init() throws {
            guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let data = try Data(contentsOf: url)
            func load(_ name: String) throws -> CIColorKernel {
                try CIColorKernel(functionName: name, fromMetalLibraryData: data)
            }
            tone = try load("toneAdjust")
            clarity = try load("localContrast")
            effects = try load("filmEffects")
            chroma = try CIKernel(functionName: "chromaticAberration", fromMetalLibraryData: data)
            mask = try load("highlightMask")
            halation = try load("halationComposite")
            mix = try load("intensityMix")
            grain = try load("organicGrain")
        }
    }

    private init() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            fatalError("Thiết bị không hỗ trợ Metal.")
        }
        do {
            kernels = try Kernels()
        } catch {
            fatalError("Không nạp được FilmShaders.metal. Kiểm tra Build Settings: Other Metal Compiler Flags = -fcikernel, Other Metal Linker Flags = -cikernel. Chi tiết: \(error)")
        }
        self.device = device
        commandQueue = queue
        context = CIContext(mtlCommandQueue: queue, options: [.cacheIntermediates: false, .name: "LuminaFilm.preview"])
    }

    /// Giải phóng bộ nhớ GPU tạm (gọi khi có memory warning).
    func purge() {
        context.clearCaches()
        lock.withLock { stampCache = nil }
    }

    // MARK: - Nạp ảnh

    func load(fileURL: URL) throws -> LoadedPhoto {
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
              let identifier = CGImageSourceGetType(source) as String?,
              let type = UTType(identifier) else { throw PhotoEngineError.unreadable }
        let isRAW = type.conforms(to: .rawImage) || fileURL.pathExtension.lowercased() == "dng"

        let previewCG: CGImage?
        if isRAW {
            previewCG = try autoreleasepool {
                let image = try rawImage(at: fileURL, longSide: Self.previewLongSide)
                return context.createCGImage(image, from: image.extent, format: .RGBAh, colorSpace: displayColorSpace)
            }
        } else {
            previewCG = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: Self.previewLongSide
            ] as CFDictionary)
        }
        guard let previewCG else { throw PhotoEngineError.unreadable }
        let preview = CIImage(cgImage: previewCG)

        let scale = min(1, Self.thumbnailLongSide / max(preview.extent.width, preview.extent.height))
        let small = Self.atOrigin(preview.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale]))
        guard let thumbCG = context.createCGImage(small, from: small.extent,
                                                  format: .RGBA8, colorSpace: displayColorSpace) else {
            throw PhotoEngineError.renderFailed
        }
        return LoadedPhoto(fileURL: fileURL, type: type, isRAW: isRAW, preview: preview,
                           thumbnail: CIImage(cgImage: thumbCG),
                           captureDate: Self.captureDate(properties(of: source)))
    }

    private func rawImage(at url: URL, longSide: CGFloat?) throws -> CIImage {
        guard let filter = CIRAWFilter(imageURL: url) else { throw PhotoEngineError.unreadable }
        if let longSide {
            let native = max(filter.nativeSize.width, filter.nativeSize.height)
            if native > longSide { filter.scaleFactor = Float(longSide / native) }
        }
        guard let image = filter.outputImage else { throw PhotoEngineError.unreadable }
        return Self.atOrigin(image)
    }

    // MARK: - Render

    func render(_ input: CIImage, recipe: FilmRecipe?, settings: EditSettings, stampDate: Date) -> CIImage {
        let extent = input.extent
        let longSide = max(extent.width, extent.height)
        let intensity = recipe == nil ? 0 : settings.intensity
        var image = input

        if settings.exposure != 0 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = image
            f.ev = Float(settings.exposure)
            image = f.outputImage ?? image
        }
        if settings.hasToneChange {
            image = kernels.tone.apply(extent: extent, arguments: [
                image, settings.contrast, settings.warmth, settings.highlights, settings.shadows
            ]) ?? image
        }

        let chroma = min(max((recipe?.chroma ?? 0) * intensity + settings.chroma, 0), 1)
        if chroma > 0.001 {
            image = addChromaticAberration(to: image, extent: extent, amount: chroma)
        }
        let clarity = min(max((recipe?.clarity ?? 0) * intensity + settings.clarity, -1), 1)
        if abs(clarity) > 0.001 {
            let around = image.clampedToExtent().applyingGaussianBlur(sigma: Double(longSide) * 0.014).cropped(to: extent)
            image = kernels.clarity.apply(extent: extent, arguments: [image, around, clarity]) ?? image
        }

        // Halation xảy ra khi phim đang phơi sáng, nên phải nằm TRƯỚC phản ứng màu của phim (LUT).
        let halation = min(max((recipe?.halation ?? 0) * intensity + settings.glow, 0), 1.4)
        let bloom = min(max((recipe?.bloom ?? 0) * intensity + settings.glow * 0.35, 0), 0.7)
        if halation > 0.001 || bloom > 0.001 {
            image = addGlow(to: image, extent: extent, longSide: longSide, halation: halation, bloom: bloom)
        }

        if let recipe, intensity > 0 {
            let graded = applyLUT(of: recipe, to: image)
            image = intensity >= 1 ? graded
                : kernels.mix.apply(extent: extent, arguments: [image, graded, intensity]) ?? graded
        }

        if let recipe, intensity > 0, recipe.fog + recipe.leak + recipe.dust + recipe.vignette > 0 {
            image = kernels.effects.apply(extent: extent, arguments: [
                image, Double(extent.width), Double(extent.height), recipe.fog * intensity, recipe.leak * intensity,
                recipe.dust * intensity, recipe.vignette * intensity
            ]) ?? image
        }

        let grain = min(max((recipe?.grain ?? 0) * intensity + settings.grain, 0), 1)
        if grain > 0.001 {
            // Cỡ hạt tỉ lệ theo ảnh, nên ảnh 12MP hay 48MP đều có cùng độ thô khi xem toàn khung.
            image = kernels.grain.apply(extent: extent, arguments: [
                image, grain, Double(longSide) / 2600, recipe?.isMonochrome == true ? 1.0 : 0.0
            ]) ?? image
        }

        if settings.dateStamp {
            image = stamp(for: extent, date: stampDate).composited(over: image)
        }
        return image.cropped(to: extent)
    }

    private func applyLUT(of recipe: FilmRecipe, to image: CIImage) -> CIImage {
        let lut = cachedLUT(for: recipe)
        let f = CIFilter.colorCubeWithColorSpace()
        f.inputImage = image
        f.cubeDimension = Float(lut.size)
        f.cubeData = lut.data
        // Công thức dựng sẵn chạy trong Display P3 để giữ gamut rộng của iPhone; file .cube theo chuẩn sRGB.
        if case .cube = recipe.source {
            f.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        } else {
            f.colorSpace = displayColorSpace
        }
        return f.outputImage ?? image
    }

    private func cachedLUT(for recipe: FilmRecipe) -> CubeLUT {
        if let cached = lock.withLock({ lutCache[recipe.id] }) { return cached }
        let lut = recipe.makeLUT()
        lock.withLock { lutCache[recipe.id] = lut }
        return lut
    }

    private func addChromaticAberration(to image: CIImage, extent: CGRect, amount: Double) -> CIImage {
        // Độ lệch lớn nhất ở góc ảnh là 0.25 * 0.03 * amount cạnh ảnh; ROI phải bao đủ phần lệch này.
        let reach = max(extent.width, extent.height) * 0.008 * CGFloat(amount) + 2
        return kernels.chroma.apply(extent: extent, roiCallback: { _, rect in rect.insetBy(dx: -reach, dy: -reach) },
                                    arguments: [image.clampedToExtent(), Double(extent.width), Double(extent.height), amount]) ?? image
    }

    private func addGlow(to image: CIImage, extent: CGRect, longSide: CGFloat,
                         halation: Double, bloom: Double) -> CIImage {
        guard let core = kernels.mask.apply(extent: extent, arguments: [image]) else { return image }
        let edge = core.clampedToExtent()
        let tight = edge.applyingGaussianBlur(sigma: longSide * 0.0045).cropped(to: extent)
        let wide = edge.applyingGaussianBlur(sigma: longSide * 0.018).cropped(to: extent)
        return kernels.halation.apply(extent: extent, arguments: [image, core, tight, wide, halation, bloom]) ?? image
    }

    private func stamp(for extent: CGRect, date: Date) -> CIImage {
        let text = DateStamp.text(for: date)
        let key = "\(text)|\(extent)"
        if let hit = lock.withLock({ stampCache }), hit.key == key { return hit.image }
        let image = DateStamp.image(text: text, in: extent, colorSpace: displayColorSpace)
        lock.withLock { stampCache = (key, image) }
        return image
    }

    // MARK: - Thumbnail

    func thumbnail(for photo: LoadedPhoto, recipe: FilmRecipe?) -> CGImage? {
        // Hạt phim ở cỡ thumbnail chỉ là nhiễu, nên trừ hẳn đi.
        var settings = EditSettings()
        settings.grain = -1
        let image = render(photo.thumbnail, recipe: recipe, settings: settings, stampDate: .now)
        return context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: displayColorSpace)
    }

    // MARK: - Export

    /// Render độ phân giải gốc rồi ghi ra file tạm, giữ EXIF/GPS/TIFF. HEIC và JPEG giữ định dạng; RAW thành HEIC.
    func export(_ photo: LoadedPhoto, recipe: FilmRecipe?, settings: EditSettings) throws -> URL {
        try autoreleasepool {
            let input: CIImage
            if photo.isRAW {
                input = try rawImage(at: photo.fileURL, longSide: nil)
            } else {
                guard let full = CIImage(contentsOf: photo.fileURL, options: [.applyOrientationProperty: true]) else {
                    throw PhotoEngineError.unreadable
                }
                input = Self.atOrigin(full)
            }
            let output = render(input, recipe: recipe, settings: settings, stampDate: photo.captureDate ?? .now)

            let exportContext = CIContext(mtlDevice: device,
                                          options: [.cacheIntermediates: false, .name: "LuminaFilm.export"])
            defer { exportContext.clearCaches() }
            // deferred: ImageIO kéo pixel khi ghi file, không cần thêm một bản sao bitmap đầy đủ từ trước.
            guard let cgImage = exportContext.createCGImage(output, from: output.extent, format: .RGBA8,
                                                            colorSpace: displayColorSpace, deferred: true) else {
                throw PhotoEngineError.renderFailed
            }

            let outputType: UTType = photo.type.conforms(to: .jpeg) ? .jpeg : .heic
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("LuminaFilm-\(UUID().uuidString)")
                .appendingPathExtension(outputType == .jpeg ? "jpg" : "heic")
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, outputType.identifier as CFString, 1, nil) else {
                throw PhotoEngineError.writeFailed
            }
            var metadata = exportMetadata(from: photo.fileURL, width: cgImage.width, height: cgImage.height)
            metadata[kCGImageDestinationLossyCompressionQuality] = outputType == .jpeg ? 0.96 : 0.92
            CGImageDestinationAddImage(destination, cgImage, metadata as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                try? FileManager.default.removeItem(at: url)
                throw PhotoEngineError.writeFailed
            }
            return url
        }
    }

    // MARK: - Metadata

    private func properties(of source: CGImageSource) -> [CFString: Any] {
        CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    }

    private func exportMetadata(from url: URL, width: Int, height: Int) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [:] }
        let original = properties(of: source)
        // Chỉ chép các nhóm mô tả cảnh chụp. Bỏ MakerApple/DNG/profile: chúng mô tả pixel gốc
        // (HDR, Live Photo, dữ liệu RAW) và sẽ sai với ảnh đã lên màu.
        let kept: [CFString] = [kCGImagePropertyExifDictionary, kCGImagePropertyExifAuxDictionary,
                                kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary,
                                kCGImagePropertyIPTCDictionary, kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight]
        var result = original.filter { kept.contains($0.key) }

        // Pixel đã được xoay đúng chiều, nên orientation phải về 1.
        result[kCGImagePropertyOrientation] = 1
        var tiff = result[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        tiff[kCGImagePropertyTIFFOrientation] = 1
        result[kCGImagePropertyTIFFDictionary] = tiff
        var exif = result[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        exif[kCGImagePropertyExifPixelXDimension] = width
        exif[kCGImagePropertyExifPixelYDimension] = height
        result[kCGImagePropertyExifDictionary] = exif
        return result
    }

    private static func captureDate(_ properties: [CFString: Any]) -> Date? {
        guard let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }

    /// Đưa ảnh về gốc (0, 0) với kích thước nguyên, tránh viền bán trong suốt ở mép.
    private static func atOrigin(_ image: CIImage) -> CIImage {
        let e = image.extent
        let size = CGRect(x: 0, y: 0, width: max((e.width + 0.001).rounded(.down), 1),
                          height: max((e.height + 0.001).rounded(.down), 1))
        return image.transformed(by: CGAffineTransform(translationX: -e.origin.x, y: -e.origin.y)).cropped(to: size)
    }
}

private extension FilmRecipe {
    var isMonochrome: Bool {
        if case .procedural(let look) = source { return look.monochrome != nil }
        return false
    }
}
