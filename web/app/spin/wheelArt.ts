import type { Slice } from "./prizes";

// The turning part of the wheel, painted once on a canvas (the page then only rotates it, which costs nothing):
// beveled slices with a fixed light, a gold rim with pegs for the flapper, and toy lettering with an ink outline.

export const PEGS_PER_SLICE = 2;
const INK = "#181628";

/** The wheel's angle (degrees, clockwise) that leaves slice `index` under the pointer at the top. */
export function restAngle(index: number, count: number, jitter = 0) {
  const step = 360 / count;
  return (((360 - (index * step + step / 2 + jitter)) % 360) + 360) % 360;
}

function shade(hex: string, amount: number) {
  const n = parseInt(hex.slice(1), 16);
  const mix = (c: number) => Math.round(amount >= 0 ? c + (255 - c) * amount : c * (1 + amount));
  return `rgb(${mix(n >> 16)}, ${mix((n >> 8) & 255)}, ${mix(n & 255)})`;
}

function lettering(ctx: CanvasRenderingContext2D, text: string, y: number, size: number, maxWidth: number, family: string, weight: number, fill: string) {
  let px = size;
  ctx.font = `${weight} ${px}px ${family}`;
  const w = ctx.measureText(text).width;
  if (w > maxWidth) { px *= maxWidth / w; ctx.font = `${weight} ${px}px ${family}`; }
  ctx.lineJoin = "round";
  ctx.lineWidth = px * 0.24;
  ctx.strokeStyle = INK;
  ctx.fillStyle = INK;
  ctx.fillText(text, 0, y + px * 0.07); // the hard drop, like the site's buttons
  ctx.strokeText(text, 0, y);
  ctx.fillStyle = fill;
  ctx.fillText(text, 0, y);
}

export function drawWheel(ctx: CanvasRenderingContext2D, size: number, slices: Slice[], family: string) {
  const R = size / 2;
  const n = slices.length;
  const step = (Math.PI * 2) / n;
  const face = R * 0.885; // where the slices end and the gold rim begins
  const start = (i: number) => i * step - Math.PI / 2;

  ctx.clearRect(0, 0, size, size);
  ctx.save();
  ctx.translate(R, R);

  // Ink edge, then the gold rim.
  ctx.beginPath(); ctx.arc(0, 0, R * 0.995, 0, Math.PI * 2); ctx.fillStyle = INK; ctx.fill();
  const gold = ctx.createLinearGradient(-R, -R, R, R);
  gold.addColorStop(0, "#fff0b0"); gold.addColorStop(0.35, "#ffc85a"); gold.addColorStop(0.7, "#d98a1f"); gold.addColorStop(1, "#9c5a14");
  ctx.beginPath(); ctx.arc(0, 0, R * 0.965, 0, Math.PI * 2); ctx.fillStyle = gold; ctx.fill();

  // Slices.
  for (let i = 0; i < n; i++) {
    const s = slices[i];
    ctx.save();
    ctx.beginPath(); ctx.moveTo(0, 0); ctx.arc(0, 0, face, start(i), start(i + 1)); ctx.closePath();
    ctx.clip();
    ctx.fillStyle = s.color;
    ctx.fillRect(-R, -R, size, size);
    if (s.candy) {
      // Candy-cane stripes on the jackpot.
      ctx.save();
      ctx.rotate(start(i) + step / 2);
      ctx.fillStyle = "#e8484a";
      for (let k = -12; k < 12; k++) {
        ctx.beginPath();
        const x = k * R * 0.16;
        ctx.moveTo(x, -R); ctx.lineTo(x + R * 0.07, -R); ctx.lineTo(x + R * 0.07 + R * 0.6, R); ctx.lineTo(x + R * 0.6, R);
        ctx.fill();
      }
      ctx.restore();
    }
    // Bevel: a light inner edge on the slice.
    ctx.beginPath(); ctx.moveTo(0, 0); ctx.arc(0, 0, face, start(i), start(i + 1)); ctx.closePath();
    ctx.lineWidth = R * 0.07;
    ctx.strokeStyle = s.candy ? "rgba(255,255,255,0.35)" : shade(s.color, 0.35);
    ctx.globalAlpha = 0.55;
    ctx.stroke();
    ctx.restore();
  }

  // One light for the whole face: darker in the middle and at the edge, a soft bright band between.
  const light = ctx.createRadialGradient(0, 0, R * 0.12, 0, 0, face);
  light.addColorStop(0, "rgba(0,0,0,0.35)");
  light.addColorStop(0.42, "rgba(0,0,0,0)");
  light.addColorStop(0.78, "rgba(255,255,255,0.14)");
  light.addColorStop(1, "rgba(0,0,0,0.22)");
  ctx.beginPath(); ctx.arc(0, 0, face, 0, Math.PI * 2); ctx.fillStyle = light; ctx.fill();

  // Ink lines between slices and around the face.
  ctx.strokeStyle = INK;
  ctx.lineCap = "round";
  ctx.lineWidth = R * 0.022;
  for (let i = 0; i < n; i++) {
    ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(Math.cos(start(i)) * face, Math.sin(start(i)) * face); ctx.stroke();
  }
  ctx.beginPath(); ctx.arc(0, 0, face, 0, Math.PI * 2); ctx.stroke();

  // Lettering along each slice, from the hub out to the rim (slices are narrow with a dozen prizes).
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  const room = 2 * R * 0.45 * Math.sin(step / 2); // the slice's width near the hub
  for (let i = 0; i < n; i++) {
    const s = slices[i];
    ctx.save();
    ctx.rotate(start(i) + step / 2);
    ctx.translate(R * 0.6, 0);
    lettering(ctx, s.big, -room * 0.13, Math.min(R * 0.13, room * 0.5), R * 0.44, family, 800, s.candy ? "#ffe27a" : "#ffffff");
    lettering(ctx, s.small, room * 0.3, Math.min(R * 0.058, room * 0.24), R * 0.42, family, 800, "#ffffff");
    ctx.restore();
  }

  // Pegs on the rim: the flapper ticks over each one.
  const pegs = n * PEGS_PER_SLICE;
  const pegR = (face + R * 0.965) / 2;
  for (let k = 0; k < pegs; k++) {
    const a = (k / pegs) * Math.PI * 2 - Math.PI / 2;
    const x = Math.cos(a) * pegR, y = Math.sin(a) * pegR, r = R * (k % PEGS_PER_SLICE === 0 ? 0.03 : 0.022);
    const g = ctx.createRadialGradient(x - r * 0.4, y - r * 0.4, r * 0.1, x, y, r);
    g.addColorStop(0, "#ffffff"); g.addColorStop(0.45, "#ffe08a"); g.addColorStop(1, "#a8661a");
    ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fillStyle = g; ctx.fill();
    ctx.lineWidth = R * 0.008; ctx.strokeStyle = INK; ctx.stroke();
  }

  // A wooden ring around the hub (the button sits on it), with rivets.
  ctx.beginPath(); ctx.arc(0, 0, R * 0.25, 0, Math.PI * 2);
  const wood = ctx.createRadialGradient(-R * 0.06, -R * 0.06, R * 0.02, 0, 0, R * 0.25);
  wood.addColorStop(0, "#b8723a"); wood.addColorStop(1, "#6a3517");
  ctx.fillStyle = wood; ctx.fill();
  ctx.lineWidth = R * 0.02; ctx.strokeStyle = INK; ctx.stroke();
  for (let k = 0; k < n; k++) {
    const a = start(k);
    ctx.beginPath(); ctx.arc(Math.cos(a) * R * 0.215, Math.sin(a) * R * 0.215, R * 0.014, 0, Math.PI * 2);
    ctx.fillStyle = "#ffd77a"; ctx.fill();
  }
  ctx.restore();
}
