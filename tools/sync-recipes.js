// Kho màu gốc nằm trong mảng RECIPES của web/index.html. Lệnh này chép sang app iOS:
//   node tools/sync-recipes.js
// Hoa đào, hoa mai, đốm sáng chỉ có trên web nên không được chép.
const fs = require("fs"), path = require("path"), root = path.join(__dirname, "..");
const html = fs.readFileSync(path.join(root, "web/index.html"), "utf8");
const RECIPES = new Function(html.split('<script id="color">')[1].split("</script>")[0] + "; return RECIPES;")();
const GROUPS = { "Fujifilm": "fujifilm", "Kodak": "kodak", "Thập niên 80s": "eighties", "Huyền thoại": "legends", "Hoài cổ": "vintage", "4 Mùa": "seasons", "Hot Trend": "trend", "Tết": "tet", "Đà Lạt": "dalat", "Việt Nam": "vietnam" };

const rgb = v => `RGB(${v.join(", ")})`, tuple = v => `(${v.join(", ")})`;
const curve = p => `ToneCurve([${p.map(tuple).join(", ")}])`;
const band = ([n, [h, s, l]]) => `.${n}: BandShift(${[h !== 0 && `hue: ${h}`, s !== 1 && `sat: ${s}`, l !== 1 && `lum: ${l}`].filter(Boolean).join(", ")})`;
function look(k) {
  const known = ["wb", "ev", "m", "master", "red", "green", "blue", "bands", "sat", "sh", "hi", "skin", "mono", "tone"];
  for (const key of Object.keys(k)) if (!known.includes(key)) throw Error("Tham số lạ: " + key);
  return [k.wb && `whiteBalance: ${rgb(k.wb)}`, k.ev && `exposure: ${k.ev}`, k.m && `matrix: ${JSON.stringify(k.m).replace(/,/g, ", ")}`,
    ...["master", "red", "green", "blue"].map(c => k[c] && `${c}: ${curve(k[c])}`),
    k.bands && `bands: [${Object.entries(k.bands).map(band).join(", ")}]`, k.sat !== undefined && `saturation: ${k.sat}`,
    k.sh && `shadowTint: ${tuple(k.sh)}`, k.hi && `highlightTint: ${tuple(k.hi)}`, k.skin !== undefined && `skinProtection: ${k.skin}`,
    k.mono && `monochrome: ${rgb(k.mono)}`, k.tone && `monochromeTone: ${tuple(k.tone)}`].filter(Boolean).join(",\n            ");
}
const recipe = r => {
  const fx = r.fx || {}, extra = ["grain", "halation", "bloom", "chroma", "clarity"].map(k => [k, r[k]]).concat(["fog", "leak", "dust", "vignette"].map(k => [k, fx[k]])).filter(([, v]) => v).map(([k, v]) => `, ${k}: ${v}`).join("");
  return `        FilmRecipe(id: "${r.id}", name: "${r.name}", group: .${GROUPS[r.group]}, source: .procedural(FilmLook(\n            ${look(r.look)}))${extra})`;
};
const groups = Object.entries(GROUPS).map(([name, id]) => `    // MARK: ${name}\n\n    private static let ${id}: [FilmRecipe] = [\n${RECIPES.filter(r => r.group === name).map(recipe).join(",\n\n")}\n    ]`);
const file = path.join(root, "LuminaFilm/Engine/FilmRecipe.swift"), mark = "// MARK: - Bộ sưu tập";
const head = fs.readFileSync(file, "utf8").split(mark)[0];
fs.writeFileSync(file, `${head}${mark} (sinh tự động bởi tools/sync-recipes.js, đừng sửa tay)

extension FilmRecipe {
    static let builtIn: [FilmRecipe] = ${Object.values(GROUPS).join(" + ")}

${groups.join("\n\n")}
}
`);
console.log(`${RECIPES.length} màu`);
