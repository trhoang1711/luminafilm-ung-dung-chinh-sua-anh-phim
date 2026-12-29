import Accessibility
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct EditorView: View {
    private enum Panel: String, CaseIterable { case film = "Màu phim", tune = "Tinh chỉnh" }

    @State private var model = EditorModel()
    @State private var pickerItem: PhotosPickerItem?
    @State private var panel = Panel.film
    @State private var group = FilmGroup.fujifilm
    @State private var parameter = TuneParameter.exposure
    @State private var isImportingLUT = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if model.photo == nil { emptyState } else { editor }
        }
        .foregroundStyle(.white)
        .overlay(alignment: .top) { noticeView }
        .task { await model.start() }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            pickerItem = nil // cho phép chọn lại đúng ảnh này
            Task { await model.load(item) }
        }
        .fileImporter(isPresented: $isImportingLUT,
                      allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .plainText]) { result in
            Task { await model.importLUT(result) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            model.handleMemoryWarning()
        }
        .sensoryFeedback(trigger: model.notice) { _, new in
            new.map { $0.isError ? .error : .success }
        }
    }

    // MARK: Màn hình chọn ảnh

    private var emptyState: some View {
        VStack(spacing: 28) {
            Text("LuminaFilm").font(.largeTitle.weight(.light))
            if model.isLoading {
                ProgressView().tint(.white).frame(height: 52)
            } else {
                photoPicker {
                    Text("Chọn ảnh")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(width: 200, height: 52)
                        .background(.white, in: Capsule())
                }
            }
        }
    }

    private func photoPicker<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        // .current: nhận file gốc, không để hệ thống chuyển HEIC/ProRAW sang JPEG.
        PhotosPicker(selection: $pickerItem, matching: .images, preferredItemEncoding: .current, label: label)
    }

    // MARK: Màn hình chỉnh

    private var editor: some View {
        VStack(spacing: 0) {
            topBar
            PreviewCanvas(image: model.displayImage, photoID: model.photo?.id) { model.isComparing = $0 }
                .overlay(alignment: .top) {
                    if model.isComparing {
                        Text("Ảnh gốc")
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.black.opacity(0.6), in: Capsule())
                            .padding(.top, 12)
                    }
                }
                .overlay { if model.isLoading { ProgressView().tint(.white) } }
                .sensoryFeedback(.impact(weight: .light), trigger: model.isComparing)

            Group {
                switch panel {
                case .film: filmPanel
                case .tune: tunePanel
                }
            }
            .frame(height: 276)

            panelSwitcher
        }
    }

    private var topBar: some View {
        HStack {
            photoPicker {
                Image(systemName: "photo.on.rectangle")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Chọn ảnh khác")
            Spacer()
            Button {
                Task { await model.export() }
            } label: {
                Group {
                    if model.isExporting { ProgressView().tint(.black) } else { Text("Lưu") }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.black)
                .frame(width: 72, height: 36)
                .background(.white, in: Capsule())
                .frame(height: 44)
            }
            .disabled(model.isExporting || model.isLoading)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var panelSwitcher: some View {
        HStack(spacing: 0) {
            ForEach(Panel.allCases, id: \.self) { item in
                Button { panel = item } label: {
                    Text(item.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(panel == item ? 1 : 0.45))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityAddTraits(panel == item ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: panel)
    }

    // MARK: Màu phim

    private var filmPanel: some View {
        VStack(spacing: 8) {
            LuminaSlider(title: "Cường độ", value: $model.settings.intensity, range: 0...1, defaultValue: 1) {
                "\(Int(($0 * 100).rounded()))%"
            }
            .padding(.horizontal, 20)
            .opacity(model.recipe == nil ? 0.3 : 1)
            .disabled(model.recipe == nil)

            suggestionBar

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(FilmGroup.allCases) { item in
                            Button { group = item } label: {
                                Text(item.rawValue)
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(.white.opacity(group == item ? 1 : 0.45))
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 36)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityAddTraits(group == item ? .isSelected : [])
                            .id(item)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .onChange(of: group) { _, new in withAnimation { proxy.scrollTo(new, anchor: .center) } }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    FilmTile(name: "Gốc", image: model.thumbnails[EditorModel.originalID], isSelected: model.recipe == nil) {
                        model.recipe = nil
                    }
                    ForEach(model.recipes(in: group)) { recipe in
                        FilmTile(name: recipe.name, image: model.thumbnails[recipe.id],
                                 isSelected: model.recipe?.id == recipe.id) {
                            model.recipe = recipe
                        }
                    }
                    if group == .custom {
                        Button { isImportingLUT = true } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "plus")
                                    .frame(width: FilmTile.side, height: FilmTile.side)
                                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                                Text("Nhập .cube").font(.caption2)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .id(group) // mỗi nhóm bắt đầu cuộn từ đầu
        }
        .sensoryFeedback(.impact(weight: .light), trigger: model.recipe?.id)
        .sensoryFeedback(.selection, trigger: group)
    }

    // MARK: Gợi ý AI

    private var suggestionBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Label(model.suggestion.map { "\($0.scene.title) • Gợi ý bởi AI" } ?? "Đang nhận diện bối cảnh…", systemImage: "sparkles")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.65))
                ForEach(model.suggestion?.recipes ?? []) { recipe in
                    let isSelected = model.recipe?.id == recipe.id
                    Button {
                        model.recipe = recipe
                        group = recipe.group
                    } label: {
                        Text(recipe.name)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(isSelected ? .black : .white)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(.white.opacity(isSelected ? 1 : 0.12), in: Capsule())
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 38)
    }

    // MARK: Tinh chỉnh

    private var tunePanel: some View {
        VStack(spacing: 14) {
            LuminaSlider(title: parameter.title, value: $model.settings[dynamicMember: parameter.keyPath],
                         range: parameter.range, defaultValue: 0, format: parameter.format)
                .id(parameter)
                .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(TuneParameter.allCases) { item in
                        TuneButton(title: item.title, icon: item.icon, isSelected: parameter == item,
                                   isEdited: model.settings[keyPath: item.keyPath] != 0) { parameter = item }
                    }
                    TuneButton(title: "Ngày tháng", icon: "calendar", isSelected: false,
                               isEdited: model.settings.dateStamp) { model.settings.dateStamp.toggle() }
                        .accessibilityValue(model.settings.dateStamp ? "Bật" : "Tắt")
                }
                .padding(.horizontal, 12)
            }
        }
        .sensoryFeedback(.selection, trigger: parameter)
        .sensoryFeedback(.impact(weight: .light), trigger: model.settings.dateStamp)
    }

    // MARK: Thông báo

    @ViewBuilder private var noticeView: some View {
        if let notice = model.notice {
            Label(notice.text, systemImage: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.black)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(.white, in: RoundedRectangle(cornerRadius: 22))
                .padding(.horizontal, 20).padding(.top, 52)
                .transition(.opacity)
                .task(id: notice.id) {
                    AccessibilityNotification.Announcement(notice.text).post()
                    try? await Task.sleep(for: .seconds(notice.isError ? 4.5 : 2))
                    guard !Task.isCancelled else { return }
                    withAnimation { model.notice = nil }
                }
        }
    }
}

// MARK: - Thành phần

private struct FilmTile: View {
    static let side: CGFloat = 72
    let name: String
    let image: CGImage?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Color.white.opacity(0.08)
                    if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFill()
                    }
                }
                .frame(width: Self.side, height: Self.side)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    if isSelected { RoundedRectangle(cornerRadius: 6).strokeBorder(.white, lineWidth: 2) }
                }
                Text(name)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(isSelected ? 1 : 0.6))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: Self.side)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct TuneButton: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let isEdited: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3)
                    .frame(width: 48, height: 48)
                    .background(.white.opacity(isSelected ? 0.22 : 0.08), in: Circle())
                Text(title).font(.caption2)
                Circle().fill(.white).frame(width: 4, height: 4).opacity(isEdited ? 1 : 0)
            }
            .foregroundStyle(.white.opacity(isSelected || isEdited ? 1 : 0.6))
            .frame(width: 72)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

enum TuneParameter: String, CaseIterable, Identifiable {
    case exposure, contrast, warmth, highlights, shadows, grain, glow, clarity, chroma
    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure: "Phơi sáng"
        case .contrast: "Tương phản"
        case .warmth: "Độ ấm"
        case .highlights: "Vùng sáng"
        case .shadows: "Vùng tối"
        case .grain: "Hạt phim"
        case .glow: "Quầng sáng"
        case .clarity: "Độ nổi khối"
        case .chroma: "Quang sai"
        }
    }

    var icon: String {
        switch self {
        case .exposure: "plusminus.circle"
        case .contrast: "circle.lefthalf.filled"
        case .warmth: "thermometer.medium"
        case .highlights: "sun.max"
        case .shadows: "moon"
        case .grain: "circle.dotted"
        case .glow: "light.max"
        case .clarity: "triangle.lefthalf.filled"
        case .chroma: "camera.filters"
        }
    }

    var keyPath: WritableKeyPath<EditSettings, Double> {
        switch self {
        case .exposure: \.exposure
        case .contrast: \.contrast
        case .warmth: \.warmth
        case .highlights: \.highlights
        case .shadows: \.shadows
        case .grain: \.grain
        case .glow: \.glow
        case .clarity: \.clarity
        case .chroma: \.chroma
        }
    }

    var range: ClosedRange<Double> { self == .exposure ? -2...2 : -1...1 }

    func format(_ value: Double) -> String {
        if self == .exposure { return String(format: "%+.1f EV", value == 0 ? 0 : value) }
        let n = Int((value * 100).rounded())
        return n > 0 ? "+\(n)" : "\(n)"
    }
}
