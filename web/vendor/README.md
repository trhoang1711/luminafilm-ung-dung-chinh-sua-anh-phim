AI nhận diện bối cảnh, chạy ngay trên trình duyệt. Giấy phép Apache-2.0 (Google).

- `vision_bundle.mjs`, `vision_wasm_internal.*`: npm `@mediapipe/tasks-vision` 0.10.21
- `efficientnet_lite0.tflite`: phân loại ảnh (1.000 nhãn ImageNet, int8)
- `blaze_face_short_range.tflite`: tìm khuôn mặt
- `person.tflite`: tách người, tóc, da khỏi nền (MediaPipe `selfie_multiclass_256x256`, float32), chỉ tải khi dùng Chân dung

Làm nét và chấm thẩm mỹ:

- `tf.min.js`: npm `@tensorflow/tfjs` 4.22.0 (Apache-2.0)
- `sharpen.bin`: Real-ESRGAN `realesr-general-x4v3` trộn 50% `realesr-general-wdn-x4v3` (BSD-3, xem `LICENSE-real-esrgan`), trọng số float16
- `taste.bin`: NIMA MobileNet aesthetic của idealo (Apache-2.0, xem `LICENSE-nima`), đã gộp BatchNorm, trọng số float16
