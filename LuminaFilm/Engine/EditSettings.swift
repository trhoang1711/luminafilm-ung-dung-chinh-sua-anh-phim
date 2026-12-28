import Foundation

/// Trạng thái chỉnh sửa của người dùng. Hạt phim và quầng sáng là giá trị CỘNG THÊM vào công thức phim,
/// nên kéo sang trái sẽ tắt được hiệu ứng có sẵn của phim.
struct EditSettings: Equatable {
    var intensity = 1.0
    var exposure = 0.0
    var contrast = 0.0
    var warmth = 0.0
    var highlights = 0.0
    var shadows = 0.0
    var grain = 0.0
    var glow = 0.0
    var dateStamp = false

    var hasToneChange: Bool { contrast != 0 || warmth != 0 || highlights != 0 || shadows != 0 }
}
