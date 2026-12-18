// Draw 字 with six pressure-sensitive strokes in a 100 unit square.
// Run with Node, then use rsvg-convert for the opaque 1024 px asset.
// The Euler spiral has tangent angle pi*s*s/2, so curvature grows linearly.
import { writeFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

process.chdir(fileURLToPath(new URL("./", import.meta.url)));
const { sin, cos, PI, hypot, pow } = Math;
const ink = "#FFF6DF";
const cinnabar = "#C53725";

function cornu(u, v, n = 180) {
  const result = [[0, 0]];
  const h = (v - u) / n;
  let x = 0, y = 0;
  for (let i = 0; i < n; i++) {
    const a = u + i * h;
    const angles = [a, a + h / 2, a + h].map(s => PI * s * s / 2);
    const step = f => (f(angles[0]) + 4 * f(angles[1]) + f(angles[2])) * h / 6;
    result.push([x += step(cos), y += step(sin)]);
  }
  return result;
}

// Normalize the Cornu chord to two brush anchors. Compression across the chord
// controls the throw of the curl while leaving both endpoints fixed.
function plume([x, y], [x1, y1], a, b, depth, bend = 0) {
  const p = cornu(a, b);
  const [u, v] = p.at(-1);
  return p.map(([px, py], i) => {
    const t = i / (p.length - 1);
    const s = (px * u + py * v) / (u * u + v * v);
    const r = depth * (py * u - px * v) / (u * u + v * v) + bend * sin(PI * t);
    return [x + s * (x1 - x) - r * (y1 - y), y + s * (y1 - y) + r * (x1 - x)];
  });
}

// Brush angle modulates a beta pressure curve. All coordinates are analytic
// centerlines and offsets. No font glyph or raster trace enters the mark.
function ribbon(points, width, center, taper, tilt, minimum = 0) {
  function edge(sign) {
    return points.map(([x, y], i) => {
      const t = i / (points.length - 1);
      const [x0, y0] = points[Math.max(0, i - 1)];
      const [x1, y1] = points[Math.min(points.length - 1, i + 1)];
      const dx = x1 - x0, dy = y1 - y0, d = hypot(dx, dy);
      const envelope = pow(t / center, center * taper) * pow((1 - t) / (1 - center), (1 - center) * taper);
      const w = sign * (minimum + (width - minimum) * envelope) / 2;
      return [x - dy / d * w + tilt * w, y + dx / d * w - 0.17 * tilt * w];
    });
  }
  return "M" + edge(1).concat(edge(-1).reverse())
    .map(p => p.map(x => x.toFixed(3)).join(" ")).join("L") + "Z";
}

function draw(id, p, width, center, taper, tilt) {
  return {id, d: ribbon(p, width, center, taper, tilt)};
}

const strokes = [
  draw("dot", plume([44, 8.5], [51.5, 19], -1.28, 1.22, -.77), 7.6, .50, 2.42, -.02),
  draw("shelter-left", plume([24, 20], [18, 42], -1.31, 1.31, -.67), 7.25, .50, 2.36, -.06),
  draw("shelter", plume([19, 32], [76, 37], -1.24, 1.51, .355, -.082), 8.1, .61, 2.25, .06),
  draw("child-turn", plume([32, 41], [54, 50.5], -1.34, 1.60, .69, -.12), 6.8, .53, 2.13, .05),
  draw("child-hook", plume([47, 46.5], [37, 79], -.67, 1.59, .90, .017), 8.55, .55, 1.91, -.055),
  draw("cross-stroke", plume([12, 63], [88, 62], -1.31, 1.28, .345, -.011), 7.2, .51, 1.98, -.05),
];
const body = strokes.map(({id, d}, i) =>
  '<path id="' + id + '"' + (i === 4 ? ' mask="url(#slit)"' : '') + ' d="' + d + '"/>').join("\n");
function svg(background) {
  const bg = background ? '<rect width="100" height="100" fill="' + cinnabar + '"/>' : "";
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="1024" height="1024" role="img" aria-label="Hanzi">' +
    bg + '<defs><mask id="slit" maskUnits="userSpaceOnUse" x="0" y="0" width="100" height="100">' +
    '<rect width="100" height="100" fill="white"/><path d="' + strokes[5].d +
    '" stroke="black" fill="black" stroke-width="2.55"/></mask></defs>\n<g fill="' +
    (background ? ink : cinnabar) + '">' + '<g transform="translate(1.5 3) scale(.97 .94)">' + body + '</g>' + '</g></svg>\n';
}
writeFileSync("Hanzi.svg", svg(true));
writeFileSync("Seal.svg", svg(false));
execFileSync("rsvg-convert", ["-b", cinnabar, "--width", "1024", "-o",
  "../App/Assets.xcassets/AppIcon.appiconset/Hanzi.png", "Hanzi.svg"]);
execFileSync("rsvg-convert", ["--width", "210", "-o",
  "../App/Assets.xcassets/Seal.imageset/seal.png", "Hanzi.svg"]);
