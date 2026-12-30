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

// ===== Tách người khỏi nền =====
// Chạy hai lượt: cả ảnh để biết người ở đâu, rồi riêng khung quanh người để viền mịn hơn. Sau đó nắn viền theo ảnh thật (guided filter).
// Trả về ảnh cùng cỡ: kênh đỏ = người, kênh lục = da. null nếu không thấy người.
async function person(image) {
  const base = new URL("vendor/", self.location).href, V = await import(base + "vision_bundle.mjs"), { width: W, height: H } = image;
  const seg = await V.ImageSegmenter.createFromOptions({ wasmLoaderPath: base + "vision_wasm_internal.js", wasmBinaryPath: base + "vision_wasm_internal.wasm" },
    { baseOptions: { modelAssetPath: base + "person.tflite", delegate: "CPU" }, runningMode: "IMAGE", outputConfidenceMasks: true, outputCategoryMask: false });
  const run = img => { const m = seg.segment(img).confidenceMasks, bg = m[0].getAsFloat32Array(), a = m[2].getAsFloat32Array(), b = m[3].getAsFloat32Array(), who = new Float32Array(bg.length), skin = new Float32Array(bg.length); // 0 nền, 1 tóc, 2 da thân, 3 da mặt, 4 quần áo, 5 khác
    for (let i = 0; i < bg.length; i++) { who[i] = ramp(0.25, 0.8, 1 - bg[i]); skin[i] = ramp(0.25, 0.8, a[i] + b[i]); } m.forEach(q => q.close()); return { who, skin }; };
  const out = run(image);
  let x0 = W, x1 = 0, y0 = H, y1 = 0, area = 0;
  for (let y = 0, i = 0; y < H; y++) for (let x = 0; x < W; x++, i++) if (out.who[i] > 0.5) { area++; if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
  if (area < W * H * 0.004) { seg.close(); return null; }
  const m = Math.round(Math.max(x1 - x0, y1 - y0) * 0.14) + 8; x0 = Math.max(0, x0 - m); y0 = Math.max(0, y0 - m); x1 = Math.min(W, x1 + m); y1 = Math.min(H, y1 + m);
  const w = x1 - x0, h = y1 - y0;
  if (w * h < W * H * 0.7) {
    const c = new OffscreenCanvas(W, H).getContext("2d"); c.putImageData(image, 0, 0);
    const near = run(c.getImageData(x0, y0, w, h)), edge = Math.min(w, h) * 0.06;
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) { // hoà vào kết quả lượt đầu ở mép khung
      const i = (y + y0) * W + x + x0, j = y * w + x, k = Math.min(1, (x0 ? x : edge) / edge, (y0 ? y : edge) / edge, (x1 < W ? w - x : edge) / edge, (y1 < H ? h - y : edge) / edge);
      out.who[i] += (near.who[j] - out.who[i]) * k; out.skin[i] += (near.skin[j] - out.skin[i]) * k;
    }
  }
  seg.close();
  // Bỏ những mảng rời nhỏ bị nhận nhầm là người; người đứng riêng, đủ lớn thì vẫn giữ
  const tag = new Int32Array(W * H), sizes = [0], stack = [];
  for (let s = 0; s < tag.length; s++) if (!tag[s] && out.who[s] > 0.1) {
    const n = sizes.length; let size = 0; tag[s] = n; stack.push(s);
    while (stack.length) { const i = stack.pop(), x = i % W; if (out.who[i] > 0.5) size++; for (const j of [x ? i - 1 : -1, x < W - 1 ? i + 1 : -1, i - W, i + W]) if (j >= 0 && j < tag.length && !tag[j] && out.who[j] > 0.1) { tag[j] = n; stack.push(j); } }
    sizes.push(size);
  }
  const largest = sizes.reduce((a, b) => Math.max(a, b)); for (let i = 0; i < tag.length; i++) if (sizes[tag[i]] < largest * 0.2) out.who[i] = out.skin[i] = 0;
  const gray = new Float32Array(W * H), d = image.data;
  for (let i = 0; i < gray.length; i++) gray[i] = (0.2126 * d[i * 4] + 0.7152 * d[i * 4 + 1] + 0.0722 * d[i * 4 + 2]) / 255;
  const who = guided(gray, out.who, W, H, Math.max(3, Math.round(Math.max(W, H) * 0.007)), 0.0012), o = new ImageData(W, H);
  for (let i = 0; i < who.length; i++) { o.data[i * 4] = ramp(0.08, 0.92, who[i]) * 255; o.data[i * 4 + 1] = out.skin[i] * 255; o.data[i * 4 + 3] = 255; }
  return o;
}
const ramp = (a, b, x) => { const t = Math.min(Math.max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t); };
function boxBlur(a, w, h, r) {
  const t = new Float32Array(a.length), o = new Float32Array(a.length);
  for (let y = 0; y < h; y++) { let s = 0, n = 0; const q = y * w; for (let x = -r; x < w; x++) { if (x + r < w) { s += a[q + x + r]; n++; } if (x - r - 1 >= 0) { s -= a[q + x - r - 1]; n--; } if (x >= 0) t[q + x] = s / n; } }
  for (let x = 0; x < w; x++) { let s = 0, n = 0; for (let y = -r; y < h; y++) { if (y + r < h) { s += t[(y + r) * w + x]; n++; } if (y - r - 1 >= 0) { s -= t[(y - r - 1) * w + x]; n--; } if (y >= 0) o[y * w + x] = s / n; } }
  return o;
}
function guided(I, p, w, h, r, eps) {
  const box = a => boxBlur(a, w, h, r), mul = (a, b) => a.map((v, i) => v * b[i]), mI = box(I), mp = box(p), cII = box(mul(I, I)), cIp = box(mul(I, p)), a = new Float32Array(I.length), b = new Float32Array(I.length);
  for (let i = 0; i < a.length; i++) { a[i] = (cIp[i] - mI[i] * mp[i]) / (cII[i] - mI[i] * mI[i] + eps); b[i] = mp[i] - a[i] * mI[i]; }
  const ma = box(a), mb = box(b);
  return ma.map((v, i) => v * I[i] + mb[i]);
}

// ===== Xoá vật thừa =====
// Lấp vùng tô bằng các mảng 7×7 giống nhất ở phần còn lại (PatchMatch nhiều tầng), rồi chép lại ở độ phân giải cao để giữ nét.
// image: vùng cắt quanh vật, cạnh chia hết cho k; hole: 1 = cần xoá, đo trên ảnh đã thu nhỏ k lần.
function erase({ image, hole, k }) {
  const R = 3, W = image.width / k, H = image.height / k, hi = image.data;
  let seed = 9; const rnd = n => { seed = (Math.imul(seed, 1103515245) + 12345) >>> 0; return Math.floor((seed >>> 8) / 16777216 * n); };
  let top = { w: W, h: H, hole, px: new Float32Array(W * H * 3) };
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) for (let c = 0; c < 3; c++) { let s = 0; for (let j = 0; j < k; j++) for (let i = 0; i < k; i++) s += hi[((y * k + j) * image.width + x * k + i) * 4 + c]; top.px[(y * W + x) * 3 + c] = s / k / k; }
  const pyramid = [top];
  while (Math.min(top.w, top.h) > 40) { // thu nhỏ một nửa, bỏ qua điểm nằm trong vùng xoá
    const w = top.w >> 1, h = top.h >> 1, q = { w, h, hole: new Uint8Array(w * h), px: new Float32Array(w * h * 3) };
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
      let n = 0; const s = [0, 0, 0];
      for (let j = 0; j < 2; j++) for (let i = 0; i < 2; i++) { const p = (y * 2 + j) * top.w + x * 2 + i; if (top.hole[p]) q.hole[y * w + x] = 1; else { n++; for (let c = 0; c < 3; c++) s[c] += top.px[p * 3 + c]; } }
      if (n) for (let c = 0; c < 3; c++) q.px[(y * w + x) * 3 + c] = s[c] / n;
    }
    pyramid.push(top = q);
  }
  let prev = null;
  for (let level = pyramid.length - 1; level >= 0; level--) {
    const { w, h, hole: hm, px } = pyramid[level], ok = new Uint8Array(w * h), src = [], work = [], fill = [];
    const sum = new Int32Array((w + 1) * (h + 1));
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) sum[(y + 1) * (w + 1) + x + 1] = hm[y * w + x] + sum[y * (w + 1) + x + 1] + sum[(y + 1) * (w + 1) + x] - sum[y * (w + 1) + x];
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
      const a = Math.max(0, x - R), b = Math.min(w, x + R + 1), c = Math.max(0, y - R), d = Math.min(h, y + R + 1), n = sum[d * (w + 1) + b] - sum[c * (w + 1) + b] - sum[d * (w + 1) + a] + sum[c * (w + 1) + a], i = y * w + x;
      if (n) work.push(i); else if (x >= R && y >= R && x < w - R && y < h - R) { ok[i] = 1; src.push(i); }
      if (hm[i]) fill.push(i);
    }
    if (!src.length) throw Error("Vùng cần xoá quá lớn");
    const nn = new Int32Array(w * h), dist = new Float32Array(w * h).fill(Infinity);
    if (prev) {
      for (const i of work) { // kế thừa kết quả tầng nhỏ hơn
        const x = i % w, y = (i / w) | 0, px0 = Math.min(x >> 1, prev.w - 1), py0 = Math.min(y >> 1, prev.h - 1), j = prev.nn[py0 * prev.w + px0], sx = (j % prev.w) * 2 + (x & 1), sy = ((j / prev.w) | 0) * 2 + (y & 1), s = Math.min(sy, h - 1) * w + Math.min(sx, w - 1);
        nn[i] = prev.set[py0 * prev.w + px0] && ok[s] ? s : src[rnd(src.length)];
      }
      for (const i of fill) for (let c = 0; c < 3; c++) px[i * 3 + c] = px[nn[i] * 3 + c];
    } else {
      for (const i of work) nn[i] = src[rnd(src.length)];
      let left = fill.slice(); const done = new Uint8Array(w * h).map((_, i) => 1 - hm[i]); // loang màu từ mép vào
      while (left.length) { const next = [], now = []; for (const i of left) { const x = i % w; let n = 0; const s = [0, 0, 0]; for (const j of [x && i - 1, x < w - 1 && i + 1, i - w, i + w]) if (j !== false && j >= 0 && j < done.length && done[j] && !(x === 0 && j === 0 && i !== w && i !== 1)) { n++; for (let c = 0; c < 3; c++) s[c] += px[j * 3 + c]; } if (n) { for (let c = 0; c < 3; c++) px[i * 3 + c] = s[c] / n; now.push(i); } else next.push(i); } if (!now.length) break; for (const i of now) done[i] = 1; left = next; }
    }
    const cost = (i, s, best) => {
      const x = i % w, y = (i / w) | 0; let e = 0;
      for (let v = -R; v <= R; v++) { const yy = y + v; if (yy < 0 || yy >= h) continue;
        for (let u = -R; u <= R; u++) { const xx = x + u; if (xx < 0 || xx >= w) continue; const p = yy * w + xx, a = p * 3, b = (s + v * w + u) * 3, d0 = px[a] - px[b], d1 = px[a + 1] - px[b + 1], d2 = px[a + 2] - px[b + 2]; e += (d0 * d0 + d1 * d1 + d2 * d2) * (hm[p] ? 1 : 3); }
        if (e >= best) return e; }
      return e;
    };
    const rounds = level > 2 ? 10 : level === 2 ? 7 : level ? 5 : 3;
    for (let it = 0; it < rounds; it++) {
      for (const i of work) dist[i] = cost(i, nn[i], Infinity);
      for (let pass = 0; pass < 2; pass++) {
        const dir = pass ? 1 : -1, n = work.length;
        for (let q = 0; q < n; q++) {
          const i = work[pass ? n - 1 - q : q], x = i % w, y = (i / w) | 0;
          const attempt = s => { if (s >= 0 && s < ok.length && ok[s] && s !== nn[i]) { const e = cost(i, s, dist[i]); if (e < dist[i]) { dist[i] = e; nn[i] = s; } } };
          if (x + dir >= 0 && x + dir < w && dist[i + dir] < Infinity) attempt(nn[i + dir] - dir);
          if (y + dir >= 0 && y + dir < h && dist[i + dir * w] < Infinity) attempt(nn[i + dir * w] - dir * w);
          const bx = nn[i] % w, by = (nn[i] / w) | 0;
          for (let r = Math.max(w, h); r >= 1; r >>= 1) { const sx = bx + rnd(2 * r + 1) - r, sy = by + rnd(2 * r + 1) - r; if (sx >= 0 && sy >= 0 && sx < w && sy < h) attempt(sy * w + sx); }
        }
      }
      const sharpness = it / rounds; // càng về cuối càng nghiêng về mảng khớp nhất để không bị nhoè
      const next = new Float32Array(fill.length * 3);
      fill.forEach((i, f) => {
        const x = i % w, y = (i / w) | 0; let low = Infinity, tw = 0;
        for (let v = -R; v <= R; v++) for (let u = -R; u <= R; u++) { const xx = x + u, yy = y + v; if (xx >= 0 && yy >= 0 && xx < w && yy < h) low = Math.min(low, dist[yy * w + xx]); }
        const scale = (low + 60) * (1.2 - sharpness);
        for (let v = -R; v <= R; v++) for (let u = -R; u <= R; u++) { const xx = x + u, yy = y + v; if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue; const j = yy * w + xx, g = Math.exp(-(dist[j] - low) / scale), s = (nn[j] - v * w - u) * 3; tw += g; for (let c = 0; c < 3; c++) next[f * 3 + c] += g * px[s + c]; }
        for (let c = 0; c < 3; c++) next[f * 3 + c] /= tw;
      });
      fill.forEach((i, f) => { for (let c = 0; c < 3; c++) px[i * 3 + c] = next[f * 3 + c]; });
    }
    const set = new Uint8Array(w * h); for (const i of work) set[i] = 1;
    prev = { w, h, nn, set, dist, fill, px };
  }
  // Dựng lại ở độ phân giải cao: trung bình có trọng số của các mảng 3×3 quanh mỗi điểm
  const { nn, dist, fill, set } = prev, IW = image.width, out = new Uint8ClampedArray(hi);
  for (const i of fill) {
    const x = i % W, y = (i / W) | 0, use = []; let low = Infinity;
    for (let v = -1; v <= 1; v++) for (let u = -1; u <= 1; u++) { const xx = x + u, yy = y + v, j = yy * W + xx; if (xx >= 0 && yy >= 0 && xx < W && yy < H && set[j]) { low = Math.min(low, dist[j]); use.push([j, (nn[j] - v * W - u)]); } }
    const g = use.map(([j]) => Math.exp(-(dist[j] - low) / (low * 0.15 + 20))), total = g.reduce((a, b) => a + b);
    for (let b = 0; b < k; b++) for (let a = 0; a < k; a++) { const q = ((y * k + b) * IW + x * k + a) * 4; for (let c = 0; c < 3; c++) { let s = 0; for (let n = 0; n < use.length; n++) { const p = use[n][1]; s += g[n] * hi[((((p / W) | 0) * k + b) * IW + p % W * k + a) * 4 + c]; } out[q + c] = s / total; } }
  }
  image.data.set(out);
  return image;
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
const work = { person, erase, look, blur: blurOf, taste: async image => (await tasteNet())(image), sharpen };
self.onmessage = async ({ data: { id, op, arg } }) => {
  if (op === "go") return go?.();
  try {
    const send = tile => new Promise(ok => { go = ok; self.postMessage({ id, tile }, [tile.img.data.buffer]); });
    self.postMessage({ id, ok: await work[op](arg, send) });
  } catch (e) { self.postMessage({ id, error: String(e?.message || e) }); }
};
