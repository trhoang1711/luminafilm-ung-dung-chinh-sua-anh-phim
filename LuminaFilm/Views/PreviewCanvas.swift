import CoreImage
import MetalKit
import SwiftUI

/// Khung ảnh vẽ bằng Metal: chụm để zoom, kéo để di chuyển, chạm đúp để phóng/thu, nhấn giữ để xem ảnh gốc.
struct PreviewCanvas: UIViewRepresentable {
    let image: CIImage?
    let photoID: UUID?
    let onCompare: (Bool) -> Void

    func makeUIView(context: Context) -> FilmPreviewView { FilmPreviewView(engine: .shared) }

    func updateUIView(_ view: FilmPreviewView, context: Context) {
        view.onCompare = onCompare
        if view.photoID != photoID {
            view.photoID = photoID
            view.resetZoom()
        }
        view.image = image
    }
}

final class FilmPreviewView: MTKView, MTKViewDelegate, UIGestureRecognizerDelegate {
    var image: CIImage? { didSet { setNeedsDisplay() } }
    var photoID: UUID?
    var onCompare: ((Bool) -> Void)?

    private let engine: PhotoColorEngine
    private let maxZoom: CGFloat = 8
    private var zoom: CGFloat = 1
    private var offset = CGPoint.zero // pixel, hệ toạ độ Core Image (y hướng lên)

    init(engine: PhotoColorEngine) {
        self.engine = engine
        super.init(frame: .zero, device: engine.device)
        delegate = self
        isPaused = true               // chỉ vẽ khi có thay đổi: không tốn pin lúc đứng yên
        enableSetNeedsDisplay = true
        framebufferOnly = false       // Core Image ghi trực tiếp vào drawable
        colorPixelFormat = .bgra8Unorm
        (layer as? CAMetalLayer)?.colorspace = engine.displayColorSpace
        backgroundColor = .black
        isAccessibilityElement = true
        accessibilityLabel = "Ảnh đang chỉnh"
        accessibilityHint = "Nhấn giữ để xem ảnh gốc"

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        doubleTap.numberOfTapsRequired = 2
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.18
        for g in [pinch, pan, doubleTap, hold] {
            g.delegate = self
            addGestureRecognizer(g)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) không được dùng") }

    // MARK: Vẽ

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { setNeedsDisplay() }

    func draw(in view: MTKView) {
        guard drawableSize.width > 0, drawableSize.height > 0,
              let drawable = currentDrawable,
              let buffer = engine.commandQueue.makeCommandBuffer() else { return }
        let bounds = CGRect(origin: .zero, size: drawableSize)
        var frame = CIImage(color: .black).cropped(to: bounds)

        if let image {
            clampOffset()
            let scale = fitScale(image.extent) * zoom
            let transform = CGAffineTransform(translationX: bounds.midX + offset.x, y: bounds.midY + offset.y)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: -image.extent.midX, y: -image.extent.midY)
            frame = image.transformed(by: transform, highQualityDownsample: true)
                .cropped(to: bounds)
                .composited(over: frame)
        }

        let destination = CIRenderDestination(width: Int(drawableSize.width), height: Int(drawableSize.height),
                                              pixelFormat: colorPixelFormat, commandBuffer: buffer,
                                              mtlTextureProvider: { drawable.texture })
        destination.colorSpace = engine.displayColorSpace
        do {
            _ = try engine.context.startTask(toRender: frame, from: bounds, to: destination, at: .zero)
        } catch {
            print("LuminaFilm: lỗi vẽ preview: \(error)")
        }
        buffer.present(drawable)
        buffer.commit()
    }

    private func fitScale(_ extent: CGRect) -> CGFloat {
        min(drawableSize.width / extent.width, drawableSize.height / extent.height)
    }

    // MARK: Zoom / Pan

    func resetZoom() {
        zoom = 1
        offset = .zero
        setNeedsDisplay()
    }

    private func clampOffset() {
        guard let image else { return }
        let s = fitScale(image.extent) * zoom
        let x = max((image.extent.width * s - drawableSize.width) / 2, 0)
        let y = max((image.extent.height * s - drawableSize.height) / 2, 0)
        offset.x = min(max(offset.x, -x), x)
        offset.y = min(max(offset.y, -y), y)
    }

    /// Zoom quanh một điểm chạm, để chi tiết dưới ngón tay đứng yên.
    private func setZoom(_ value: CGFloat, around point: CGPoint) {
        let new = min(max(value, 1), maxZoom)
        let k = contentScaleFactor
        let anchor = CGPoint(x: (point.x - bounds.midX) * k, y: (bounds.midY - point.y) * k)
        let ratio = new / zoom
        offset = CGPoint(x: anchor.x - (anchor.x - offset.x) * ratio, y: anchor.y - (anchor.y - offset.y) * ratio)
        zoom = new
        setNeedsDisplay()
    }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        setZoom(zoom * g.scale, around: g.location(in: self))
        g.scale = 1
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        offset.x += t.x * contentScaleFactor
        offset.y -= t.y * contentScaleFactor
        setNeedsDisplay()
    }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        if zoom > 1.01 { resetZoom() } else { setZoom(3, around: g.location(in: self)) }
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began: onCompare?(true)
        case .ended, .cancelled, .failed: onCompare?(false)
        default: break
        }
    }

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        g is UIPanGestureRecognizer ? zoom > 1.01 : true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        let pair = [g, other]
        return pair.contains { $0 is UIPinchGestureRecognizer } && pair.contains { $0 is UIPanGestureRecognizer }
    }
}
