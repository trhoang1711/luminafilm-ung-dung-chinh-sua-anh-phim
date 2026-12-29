// AI chạy trong luồng riêng (Worker) để giao diện không khựng. Trang tắt luồng này ngay khi xong việc,
// nhờ vậy toàn bộ bộ nhớ của AI được trả lại cho iPhone.
"use strict";

// ===== MediaPipe: nhận bối cảnh và khuôn mặt =====
function loadModels() {
  return (async () => {
    const base = new URL("vendor/", self.location).href, V = await import(base + "vision_bundle.mjs");
    const files = { wasmLoaderPath: base + "vision_wasm_internal.js", wasmBinaryPath: base + "vision_wasm_internal.wasm" };
    const options = (name, more) => ({ baseOptions: { modelAssetPath: base + name, delegate: "CPU" }, runningMode: "IMAGE", ...more });
    const classifier = await V.ImageClassifier.createFromOptions(files, options("efficientnet_lite0.tflite", { maxResults: 12 }));
    const faces = await V.FaceDetector.createFromOptions(files, options("blaze_face_short_range.tflite", { minDetectionConfidence: 0.6 }));
    return { classifier, faces };
  })();
}

async function look(image) {
  const { classifier, faces } = await loadModels();
  const cats = classifier.classify(image).classifications[0].categories.map(c => [c.categoryName, c.score]);
  const boxes = faces.detect(image).detections.map(({ boundingBox: b }) => ({ x: b.originX / image.width, y: b.originY / image.height, w: b.width / image.width, h: b.height / image.height })).sort((a, b) => b.w * b.h - a.w * a.h);
  return { cats, boxes };
}

// ===== TensorFlow.js: làm nét (Real-ESRGAN) và chấm thẩm mỹ (NIMA) =====
let tfReady = null;
const vendorFile = name => new URL("vendor/" + name, self.location).href;
function loadTF() {
  return tfReady ||= (async () => {
    importScripts(vendorFile("tf.min.js"));
    // Bản cho Safari của TF.js đòi canvas của trang, luồng riêng không có; tắt nhánh đó để nó dùng OffscreenCanvas.
    // Đọc kết quả kiểu chờ thẳng trên máy Apple: chắc chắn hơn và ở đây không làm đứng giao diện.
    tf.env().set("IS_SAFARI", false);
    if (/Apple/.test(navigator.vendor || "") || /iPhone|iPad|Macintosh.*Safari/.test(navigator.userAgent) && !/Chrome/.test(navigator.userAgent)) tf.env().set("WEBGL_FENCE_API_ENABLED", false);
    if (!await tf.setBackend("webgl")) throw Error("Máy không hỗ trợ GPU cho AI");
    await tf.ready();
    tf.env().set("WEBGL_DELETE_TEXTURE_THRESHOLD", 64 * 1024 * 1024); // trả bộ nhớ GPU sớm, iPhone đóng trang nếu dùng quá nhiều
  })().catch(e => { tfReady = null; throw e; });
}
async function weights(name) { // trọng số float16 xếp liền nhau
  const res = await fetch(vendorFile(name));
  if (!res.ok) throw Error("Không tải được " + name);
  const h = new Uint16Array(await res.arrayBuffer()), d = new Float32Array(h.length);
  for (let i = 0; i < h.length; i++) { const v = h[i], e = v >> 10 & 31, m = v & 1023; d[i] = (v >> 15 ? -1 : 1) * (e ? (1 + m / 1024) * 2 ** (e - 15) : m * 2 ** -24); }
  let p = 0;
  return (...shape) => tf.tensor(d.subarray(p, p += shape.reduce((a, b) => a * b)), shape);
}
const once = make => { let p = null; return () => p ||= make().catch(e => { p = null; throw e; }); };
const sharpenNet = once(async () => {
  await loadTF();
  const r = await weights("sharpen.bin"), layers = [];
  for (let i = 0; i < 33; i++) layers.push([r(3, 3, i ? 64 : 3, 64), r(64), r(64)]);
  layers.push([r(3, 3, 64, 48), r(48)]);
  return x => {
    let y = x;
    for (const [w, b, a] of layers) { // bỏ kết quả lớp trước ngay, nếu giữ cả 34 lớp thì tốn hơn 200MB
      const next = tf.tidy(() => { const q = tf.conv2d(y, w, 1, "same").add(b); return a ? tf.prelu(q, a) : q; });
      if (y !== x) y.dispose();
      y = next;
    }
    const out = tf.tidy(() => tf.depthToSpace(y, 4).add(tf.image.resizeNearestNeighbor(x, [x.shape[1] * 4, x.shape[2] * 4])).clipByValue(0, 1));
    y.dispose(); return out;
  };
});
const tasteNet = once(async () => {
  await loadTF();
  const r = await weights("taste.bin"), first = [r(3, 3, 3, 32), r(32)], blocks = [];
  let c = 32;
  for (const [o, s] of [[64, 1], [128, 2], [128, 1], [256, 2], [256, 1], [512, 2], [512, 1], [512, 1], [512, 1], [512, 1], [512, 1], [1024, 2], [1024, 1]]) { blocks.push([r(3, 3, c, 1), r(c), r(1, 1, c, o), r(o), s]); c = o; }
  const dense = [r(1024, 10), r(10)], pad = x => x.pad([[0, 0], [0, 1], [0, 1], [0, 0]]);
  return async image => { // điểm trung bình 1...10
    const out = tf.tidy(() => {
      let y = tf.image.resizeBilinear(tf.browser.fromPixels(image).toFloat(), [224, 224]).div(127.5).sub(1).expandDims(0);
      y = tf.relu6(tf.conv2d(pad(y), first[0], 2, "valid").add(first[1]));
      for (const [dw, db, pw, pb, s] of blocks) {
        y = tf.relu6(tf.depthwiseConv2d(s === 2 ? pad(y) : y, dw, s, s === 2 ? "valid" : "same").add(db));
        y = tf.relu6(tf.conv2d(y, pw, 1, "same").add(pb));
      }
      return y.mean([1, 2]).matMul(dense[0]).add(dense[1]).softmax().mul(tf.range(1, 11)).sum();
    });
    const v = (await out.data())[0]; out.dispose(); return v;
  };
});

// ----- Độ mờ và nhiễu -----
// Thu nhỏ d lần rồi phóng lại mà đường nét gần như không đổi thì chi tiết thật chỉ bằng 1/d ảnh.
// Chỉ đo trên đường nét và trừ phần nhiễu đo ở vùng phẳng, nếu không hạt nhiễu ban đêm bị tính là chi tiết.
// Có khuôn mặt thì lấy khuôn mặt làm chuẩn; không thì lấy 3 vùng nét nhất, để ảnh xoá phông không bị coi là mờ.
// strip: các ô n×n xếp dọc; 9 ô đầu rải khắp ảnh, các ô sau nằm trên khuôn mặt.
function blurOf(strip) {
  const n = strip.width, make = s => { const x = new OffscreenCanvas(s, s).getContext("2d", { willReadFrequently: true }); x.imageSmoothingQuality = "high"; return x; };
  const a = make(n), b = make(n), steps = [1.5, 2, 3, 4];
  const luma = x => { const d = x.getImageData(0, 0, n, n).data, o = new Float32Array(n * n); for (let i = 0; i < o.length; i++) o[i] = 0.2126 * d[i * 4] + 0.7152 * d[i * 4 + 1] + 0.0722 * d[i * 4 + 2]; return o; };
  const through = d => { const s = Math.round(n / d), t = make(s); t.drawImage(a.canvas, 0, 0, s, s); b.drawImage(t.canvas, 0, 0, n, n); return luma(b); };
  const zone = k => {
    a.putImageData(strip, 0, -k * n);
    const full = luma(a), soft = through(4), at = [], grad = [];
    for (let y = 8; y < n - 8; y++) for (let x = 8; x < n - 8; x++) { const i = y * n + x; at.push(i); grad.push(Math.hypot(soft[i + 3] - soft[i - 3], soft[i + 3 * n] - soft[i - 3 * n])); }
    const sorted = Float32Array.from(grad).sort(), hi = sorted[Math.floor(sorted.length * 0.96)], lo = sorted[Math.floor(sorted.length * 0.4)];
    if (hi < 14) return null; // vùng phẳng như trời, tường: không kết luận được
    const lost = q => { let e = 0, en = 0, f = 0, fn = 0; at.forEach((i, k) => { const v = (full[i] - q[i]) ** 2; if (grad[k] >= hi) { e += v; en++; } else if (grad[k] <= lo && full[i] > 12 && full[i] < 243) { f += v; fn++; } }); return [e / en, fn > 200 ? f / fn : 0]; };
    const [base] = lost(through(16)), out = { noise: Math.sqrt(lost(through(2))[1]) };
    for (const d of steps) { const [e, f] = lost(through(d)); out[d] = Math.sqrt(Math.max(e - f, 0) / base); }
    return out;
  };
  const all = Array.from({ length: strip.height / n }, (_, k) => zone(k)), list = all.slice(0, 9), own = all.slice(9).filter(Boolean);
  const seen = list.filter(Boolean), noise = seen.map(z => z.noise).sort((p, q) => p - q)[seen.length >> 1] || 0;
  let judge = seen.sort((p, q) => q[2] - p[2]).slice(0, 3);
  if (own.length) judge = own;
  const best = {}; let factor = 1;
  for (const d of steps) { best[d] = judge.length ? judge.reduce((s, z) => s + z[d], 0) / judge.length : 1; if (best[d] < BLUR_LIMIT) factor = d; }
  return { factor, best, noise, seen: seen.length };
}
const BLUR_LIMIT = 0.14;

// ===== Làm nét từng ô =====
// image: ảnh đã thu nhỏ. Mỗi ô xong thì gửi về rồi chờ trang cho đi tiếp, để khi người dùng đang thao tác thì GPU được nhường.
const CRISP = 0.9;
async function sharpen({ image, p3 }, send) {
  const net = await sharpenNet(), { width: iw, height: ih, data: px } = image, space = p3 ? { colorSpace: "display-p3" } : undefined;
  const T = 128, P = 14, tw = Math.min(T + 2 * P, iw), th = Math.min(T + 2 * P, ih), cols = Math.ceil(iw / T), total = cols * Math.ceil(ih / T);
  for (let i = 0; i < total; i++) {
    const x = i % cols * T, y = Math.floor(i / cols) * T, ox = Math.max(0, Math.min(x - P, iw - tw)), oy = Math.max(0, Math.min(y - P, ih - th)), rgb = new Float32Array(tw * th * 3);
    for (let r = 0, q = 0; r < th; r++) for (let c = 0, s = ((oy + r) * iw + ox) * 4; c < tw; c++, s += 4) { rgb[q++] = px[s] / 255; rgb[q++] = px[s + 1] / 255; rgb[q++] = px[s + 2] / 255; }
    const input = tf.tensor(rgb, [1, th, tw, 3]), raw = net(input);
    // Tăng nhẹ độ gắt đường nét; lúc này nhiễu đã hết nên không bị nổi hạt.
    const result = tf.tidy(() => raw.mul(1 + CRISP).sub(tf.avgPool(raw, 7, 1, "same").mul(CRISP)).clipByValue(0, 1)); raw.dispose();
    const v = await result.data(), img = new ImageData(tw * 4, th * 4, space), d = img.data;
    input.dispose(); result.dispose();
    for (let q = 0, s = 0, n = tw * th * 64; q < n; q += 4) { d[q] = v[s++] * 255 + 0.5; d[q + 1] = v[s++] * 255 + 0.5; d[q + 2] = v[s++] * 255 + 0.5; d[q + 3] = 255; }
    // chồng 2px sang ô bên để không lộ đường ghép
    const x0 = Math.max(x - 2, 0), y0 = Math.max(y - 2, 0), x1 = Math.min(x + T, iw), y1 = Math.min(y + T, ih);
    await send({ img, ox, oy, x0, y0, x1, y1, done: i + 1, total });
  }
}

let go = null;
const work = { look, blur: blurOf, taste: async image => (await tasteNet())(image), sharpen };
self.onmessage = async ({ data: { id, op, arg } }) => {
  if (op === "go") return go?.();
  try {
    const send = tile => new Promise(ok => { go = ok; self.postMessage({ id, tile }, [tile.img.data.buffer]); });
    self.postMessage({ id, ok: await work[op](arg, send) });
  } catch (e) { self.postMessage({ id, error: String(e?.message || e) }); }
};
