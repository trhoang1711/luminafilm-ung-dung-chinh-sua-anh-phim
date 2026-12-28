import Foundation

/// Nguồn LUT .cube: thư mục LUTs/ trong app và các file người dùng nhập từ ứng dụng Tệp.
enum LUTLibrary {
    private static var userFolder: URL {
        URL.documentsDirectory.appendingPathComponent("LUTs", isDirectory: true)
    }

    static func loadAll() -> [FilmRecipe] {
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("LUTs", isDirectory: true)
        return [bundled, userFolder].compactMap { $0 }.flatMap { folder in
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            return files.filter { $0.pathExtension.lowercased() == "cube" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .compactMap { url in
                    do { return try recipe(from: url) } catch {
                        print("LuminaFilm: bỏ qua \(url.lastPathComponent): \(error.localizedDescription)")
                        return nil
                    }
                }
        }
    }

    static func importFile(at url: URL) throws -> FilmRecipe {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        _ = try CubeLUTParser.parse(contentsOf: url) // kiểm tra trước khi chép

        try FileManager.default.createDirectory(at: userFolder, withIntermediateDirectories: true)
        let name = url.deletingPathExtension().lastPathComponent
        var target = userFolder.appendingPathComponent("\(name).cube")
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = userFolder.appendingPathComponent("\(name) \(n).cube")
            n += 1
        }
        try FileManager.default.copyItem(at: url, to: target)
        return try recipe(from: target)
    }

    private static func recipe(from url: URL) throws -> FilmRecipe {
        let lut = try CubeLUTParser.parse(contentsOf: url)
        return FilmRecipe(id: "cube." + url.path, name: url.deletingPathExtension().lastPathComponent,
                          group: .custom, source: .cube(lut))
    }
}
