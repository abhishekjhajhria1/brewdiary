// The venue app's icon, in every size Android and iOS need — from one drawing here.
// Run from the repo root after changing it:  node mobile-bar/tool/gen-icons.mjs
//
// The brewdiary family: the guest app is the diary's mosaic on paper; the venue app is
// the same tiles on the night colour, with the middle row lit amber — the bar.
import sharp from "sharp";
import { mkdirSync } from "node:fs";

const NIGHT = "#0B0C12";
const tiles = (mono = false) => {
  const size = 200, gap = 44, off = (1024 - (3 * size + 2 * gap)) / 2, r = 44;
  const fill = [
    ["#3A3B45", "#5A5B66", "#3A3B45"],
    ["#C9872F", "#E6A64B", "#D69A40"], // the bar, lit
    ["#25262D", "#46474F", "#25262D"],
  ];
  let out = "";
  for (let row = 0; row < 3; row++)
    for (let col = 0; col < 3; col++) {
      const x = off + col * (size + gap), y = off + row * (size + gap);
      out += `<rect x="${x}" y="${y}" width="${size}" height="${size}" rx="${r}" fill="${mono ? "#FFFFFF" : fill[row][col]}"${mono && row !== 1 ? ' fill-opacity="0.55"' : ""}/>`;
    }
  return out;
};
const svg = ({ bg, rounded = false, mono = false }) =>
  Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">${bg ? `<rect width="1024" height="1024" ${rounded ? 'rx="225"' : ""} fill="${bg}"/>` : ""}${tiles(mono)}</svg>`);

const res = "mobile-bar/android/app/src/main/res";
const densities = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
const jobs = [];
for (const [d, k] of Object.entries(densities)) {
  mkdirSync(`${res}/mipmap-${d}`, { recursive: true });
  mkdirSync(`${res}/drawable-${d}`, { recursive: true });
  jobs.push([svg({ bg: NIGHT, rounded: true }), 48 * k, `${res}/mipmap-${d}/ic_launcher.png`]); // before Android 8
  jobs.push([svg({}), 108 * k, `${res}/drawable-${d}/ic_launcher_foreground.png`]); // adaptive: the tiles
  jobs.push([svg({ mono: true }), 108 * k, `${res}/drawable-${d}/ic_launcher_monochrome.png`]); // themed icons (13+)
}
const ios = "mobile-bar/ios/Runner/Assets.xcassets/AppIcon.appiconset";
for (const [pt, scales] of [[20, [1, 2, 3]], [29, [1, 2, 3]], [40, [1, 2, 3]], [60, [2, 3]], [76, [1, 2]], [83.5, [2]], [1024, [1]]])
  for (const s of scales) jobs.push([svg({ bg: NIGHT }), Math.round(pt * s), `${ios}/Icon-App-${pt}x${pt}@${s}x.png`, true]);

for (const [src, size, out, opaque] of jobs) {
  let img = sharp(src).resize(size, size);
  if (opaque) img = img.flatten({ background: NIGHT }); // the App Store refuses an icon with transparency
  await img.png().toFile(out);
}
console.log(`venue icons: ${jobs.length} files`);
