# LuminaFilm

iOS 17+, Swift 5.9+, Xcode 15.3 trở lên. Không dùng thư viện ngoài.

## Chạy trên iPhone

1. Mở `LuminaFilm.xcodeproj`.
2. Target **LuminaFilm › Signing & Capabilities**: chọn Team, đổi Bundle Identifier `com.example.LuminaFilm` thành tên của bạn.
3. Chọn iPhone rồi bấm Run (⌘R).

Project đã cấu hình sẵn. Nếu tự tạo project mới và chép mã vào, cần đặt lại:

| Build Setting | Giá trị |
|---|---|
| Other Metal Compiler Flags (`MTL_COMPILER_FLAGS`) | `-fcikernel` |
| Other Metal Linker Flags (`MTLLINKER_FLAGS`) | `-cikernel` |
| Info.plist | `NSPhotoLibraryAddUsageDescription` (chỉ quyền thêm ảnh; PhotosPicker không cần quyền đọc) |

## Thêm LUT `.cube`

- Trong app: nhóm **LUT của tôi › Nhập .cube**.
- Đóng gói sẵn: thả file vào `LuminaFilm/LUTs/` rồi build lại.

LUT phải là 3D, kích thước 2–64, dành cho ảnh sRGB/Rec.709 (không dùng LUT cho footage log).

## Pipeline

    Exposure → Tone → Halation/Bloom → LUT phim 33³ → Intensity → Grain → Date stamp

Công thức màu nằm trong `Engine/FilmRecipe.swift` (`FilmLook`): white balance → color matrix → tone curve
→ HSL chọn lọc → split toning → bảo vệ da. Swift bake chuỗi này thành LUT 33³ một lần, sau đó GPU chỉ tra bảng.
Thêm phim mới = thêm một `FilmRecipe` vào mảng `fujifilm`, `kodak` hoặc `trend`.

## Bản web

`web/index.html` là một file duy nhất, không cần build: 40 công thức màu, WebGL2, chạy trên Safari iOS 16.4+ và Chrome.
Muốn có link công khai riêng: bật GitHub Pages hoặc đưa file này lên bất kỳ host tĩnh nào.
Thêm màu mới: thêm một mục vào mảng `RECIPES`.
