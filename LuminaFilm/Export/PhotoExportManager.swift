import Foundation
import Photos

enum PhotoExportError: LocalizedError {
    case notAuthorized

    var errorDescription: String? {
        "Chưa có quyền lưu ảnh. Mở Cài đặt › LuminaFilm › Ảnh và cho phép thêm ảnh."
    }
}

/// Render full-res rồi lưu vào Thư viện ảnh. Chỉ xin quyền "thêm ảnh", không đọc thư viện.
enum PhotoExportManager {
    static func exportToLibrary(_ photo: LoadedPhoto, recipe: FilmRecipe?, settings: EditSettings) async throws {
        // Xin quyền trước, để không render full-res rồi mới bị từ chối.
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw PhotoExportError.notAuthorized }

        let url = try await Task.detached(priority: .userInitiated) {
            try PhotoColorEngine.shared.export(photo, recipe: recipe, settings: settings)
        }.value
        defer { try? FileManager.default.removeItem(at: url) }

        // Đưa nguyên file vào thư viện (không qua UIImage) để EXIF và chất lượng nén không đổi.
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
        }
    }
}
