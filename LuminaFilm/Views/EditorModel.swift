import CoreImage
import CoreTransferable
import Observation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// File ảnh gốc nhận từ PhotosPicker. Nhận theo file (không phải Data) để ảnh ProRAW 75MB không nằm trong RAM.
struct PickedPhotoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        // RAW đứng đầu: ảnh RAW+JPEG sẽ được lấy bản RAW.
        FileRepresentation(importedContentType: .rawImage) { try Self(copying: $0) }
        FileRepresentation(importedContentType: .heic) { try Self(copying: $0) }
        FileRepresentation(importedContentType: .jpeg) { try Self(copying: $0) }
        FileRepresentation(importedContentType: .image) { try Self(copying: $0) }
    }

    private init(copying received: ReceivedTransferredFile) throws {
        // File hệ thống đưa sẽ bị xoá khi closure kết thúc, nên phải chép ra ngay.
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("source-\(UUID().uuidString)")
            .appendingPathExtension(received.file.pathExtension)
        try FileManager.default.copyItem(at: received.file, to: target)
        url = target
    }
}

struct Notice: Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

@MainActor
@Observable
final class EditorModel {
    private(set) var photo: LoadedPhoto?
    private(set) var isLoading = false
    private(set) var isExporting = false
    private(set) var thumbnails: [String: CGImage] = [:]
    private(set) var customRecipes: [FilmRecipe] = []
    private(set) var suggestion: SceneSuggestion?
    var notice: Notice?

    var recipe: FilmRecipe?
    var settings = EditSettings()
    var isComparing = false

    static let originalID = "original"

    @ObservationIgnored private let engine = PhotoColorEngine.shared
    @ObservationIgnored private var loadToken = UUID()
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?

    /// Đồ thị Core Image cho khung hiện tại. Dựng rất rẻ; GPU chỉ chạy khi MTKView vẽ.
    var displayImage: CIImage? {
        guard let photo else { return nil }
        if isComparing { return photo.preview }
        return engine.render(photo.preview, recipe: recipe, settings: settings, stampDate: photo.captureDate ?? .now)
    }

    func recipes(in group: FilmGroup) -> [FilmRecipe] {
        group == .custom ? customRecipes : FilmRecipe.builtIn.filter { $0.group == group }
    }

    func start() async {
        guard customRecipes.isEmpty else { return }
        customRecipes = await Task.detached { LUTLibrary.loadAll() }.value
        refreshThumbnails()
    }

    func load(_ item: PhotosPickerItem) async {
        let token = UUID()
        loadToken = token
        isLoading = true
        defer { if loadToken == token { isLoading = false } }
        do {
            guard let file = try await item.loadTransferable(type: PickedPhotoFile.self) else {
                throw PhotoEngineError.unreadable
            }
            let engine = engine
            let loaded: LoadedPhoto
            do {
                loaded = try await Task.detached(priority: .userInitiated) { try engine.load(fileURL: file.url) }.value
            } catch {
                try? FileManager.default.removeItem(at: file.url)
                throw error
            }
            guard loadToken == token else { // người dùng đã chọn ảnh khác trong lúc chờ
                try? FileManager.default.removeItem(at: file.url)
                return
            }
            if let old = photo { try? FileManager.default.removeItem(at: old.fileURL) }
            photo = loaded
            thumbnails = [:]
            suggestion = nil
            settings = EditSettings(intensity: settings.intensity) // giữ phim đang chọn, bỏ tinh chỉnh của ảnh cũ
            refreshThumbnails()
            suggest(for: loaded)
        } catch {
            if loadToken == token { notice = Notice(text: error.localizedDescription, isError: true) }
        }
    }

    private func suggest(for photo: LoadedPhoto) {
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                AISceneAnalyzer.analyze(photo.preview, context: PhotoColorEngine.shared.context)
            }.value
            if self.photo?.id == photo.id { suggestion = result }
        }
    }

    private func refreshThumbnails() {
        thumbnailTask?.cancel()
        guard let photo else { return }
        let engine = engine
        let jobs: [FilmRecipe?] = [nil] + FilmRecipe.builtIn + customRecipes
        thumbnailTask = Task {
            for job in jobs {
                let id = job?.id ?? Self.originalID
                if thumbnails[id] != nil { continue }
                let image = await Task.detached(priority: .userInitiated) {
                    engine.thumbnail(for: photo, recipe: job)
                }.value
                if Task.isCancelled { return }
                thumbnails[id] = image
            }
        }
    }

    func export() async {
        guard let photo, !isExporting else { return }
        isExporting = true
        defer { isExporting = false }
        do {
            try await PhotoExportManager.exportToLibrary(photo, recipe: recipe, settings: settings)
            notice = Notice(text: "Đã lưu vào Thư viện ảnh", isError: false)
        } catch {
            notice = Notice(text: error.localizedDescription, isError: true)
        }
    }

    func importLUT(_ result: Result<URL, Error>) async {
        do {
            let url = try result.get()
            let imported = try await Task.detached { try LUTLibrary.importFile(at: url) }.value
            customRecipes.append(imported)
            recipe = imported
            refreshThumbnails()
        } catch {
            notice = Notice(text: error.localizedDescription, isError: true)
        }
    }

    func handleMemoryWarning() { engine.purge() }
}
