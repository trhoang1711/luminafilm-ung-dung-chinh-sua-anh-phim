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

    Exposure → Tone → Quang sai → Độ nổi khối → Halation/Bloom → LUT phim 33³ → Intensity → Sương/Lọt sáng/Bụi/Tối góc → Grain → Date stamp

Mỗi màu là một `FilmLook`: white balance → color matrix → tone curve → HSL chọn lọc → split toning → bảo vệ da.
`Engine/FilmLookBaker.swift` bake chuỗi này thành LUT 33³ một lần, sau đó GPU chỉ tra bảng.

## Thêm hoặc sửa màu

Kho 70 màu dùng chung cho web và iOS, bản gốc là mảng `RECIPES` trong `web/index.html`. Sửa ở đó rồi chạy:

    node tools/sync-recipes.js

Lệnh này sinh lại phần dữ liệu của `Engine/FilmRecipe.swift`. Hoa đào, hoa mai và đốm sáng chỉ có trên web.

## Gợi ý màu theo bối cảnh

Chạy hoàn toàn trên máy, ảnh không gửi đi đâu.

- iOS: `Engine/AISceneAnalyzer.swift`, dùng Vision (khuôn mặt, phân loại ảnh) và Core Image (độ sáng).
- Web: AI chạy trong luồng riêng `web/ai.js` rồi tắt để trả bộ nhớ, dùng MediaPipe trong `web/vendor/` (khoảng 41MB gồm cả AI làm nét và tách người, phần nào dùng tới mới tải, tải một lần rồi lưu lại). Trong lúc tải hoặc khi không tải được, app gợi ý theo màu và độ sáng của ảnh.

Hai bản dùng hai mô hình khác nhau nên đôi khi gợi ý khác nhau.

## Làm nét và chỉnh sáng (chỉ bản web)

- **Làm nét AI:** app đo độ mờ của đường nét (ưu tiên vùng mặt, đã trừ nhiễu) và độ nhiễu của ảnh đêm khi mở ảnh. Ảnh mờ được thu nhỏ về đúng lượng chi tiết thật rồi Real-ESRGAN dựng lại từng ô trên GPU. Khuôn mặt được trộn lại 35% ảnh gốc. Ảnh rung tay mạnh không cứu được.
- **Chỉnh sáng:** đo độ sáng, cháy sáng, bết tối và ám màu rồi đặt các thanh Tinh chỉnh.
- **Xếp hạng màu:** thử các màu hợp bối cảnh lên chính ảnh đang mở, NIMA chấm điểm rồi chọn 3. `TASTE_BIAS` trừ đi thiên vị sẵn của mạng, mới đo trên 7 ảnh.

## Chân dung, trang trí, khớp màu (chỉ bản web)

- **Tách người:** MediaPipe chạy hai lượt trong `web/ai.js`, viền được nắn theo ảnh thật. Xoá phông, mịn da, sáng/màu riêng cho người và nền dùng chung mặt nạ này. Mịn da không đổi hình dáng khuôn mặt.
- **Xoá vật thừa:** PatchMatch nhiều tầng, tự viết, không dùng mô hình AI. Kết quả là miếng vá đè lên ảnh nên hoàn tác được. Hợp với vật nhỏ trên nền đều; vật lớn che người hoặc chữ thì khó sạch.
- **Khớp màu:** đo phân bố sáng và hướng màu của ảnh mẫu trong Oklab (`matchLook`), lưu 12 màu gần nhất trong nhóm LUT của tôi.
- **Trang trí:** chữ, icon, đóng dấu tên hoặc logo. Phông trong `web/fonts/` theo giấy phép OFL.

## Bản web

Thư mục `web/` không cần build: WebGL2, chạy trên Safari iOS 16.4+ và Chrome, dùng được khi mất mạng sau lần mở đầu.
Riêng bản web có thêm cắt/xoay/làm thẳng, hoàn tác, màu yêu thích và công thức riêng. 12 màu có mã `gu.` được ghim sẵn vào Yêu thích và ưu tiên trong gợi ý; bỏ tim thì không tự quay lại. Yêu thích và công thức lưu trong trình duyệt của từng máy (`localStorage`).
Mỗi lần push vào `main`, GitHub Pages tự cập nhật. Khi thay file trong `web/vendor/`, tăng số phiên bản `VENDOR` trong `web/sw.js`.
