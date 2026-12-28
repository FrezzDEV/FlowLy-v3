// Composite thin orbital paths once, keeping the page idle after load.
const c = document.querySelector('canvas').getContext('2d');
let seed = 77;
function random() {
  seed = (1664525 * seed + 1013904223) >>> 0;
  return seed / 4294967296;
}
c.translate(750, 750);
c.rotate(-0.29);
c.globalCompositeOperation = 'lighter';
for (let i = 0; i < 1700; i++) {
  const x = random() * 1500 - 750, y = random() * 1500 - 750;
  if (Math.hypot(x, y) < 331) continue;
  const r = 0.3 + 2 * random() ** 5;
  c.fillStyle = 'rgba(220,219,255,' + random() * 0.62 + ')';
  c.fillRect(x, y, r, r);
}
for (let i = 0; i < 120; i++) {
  c.strokeStyle = 'rgba(214,207,255,' + (0.35 / (i + 1)) + ')';
  c.lineWidth = 1 + i * 0.15;
  c.beginPath();
  c.arc(0, 0, 330 + i * 0.75, 0, 2 * Math.PI);
  c.stroke();
}
for (let i = 0; i < 650; i++) {
  const depth = (random() * 2 - 1) ** 3;
  const phase = random() * 6.28;
  const spread = 1.8 + Math.abs(depth) * 8;
  c.lineWidth = 0.55 + random() ** 4 * 7;
  c.strokeStyle = 'rgba(220,216,255,' + (0.017 + random() * 0.049) + ')';
  c.beginPath();
  for (let j = 0; j <= 800; j++) {
    const a = j * Math.PI / 400;
    const x = Math.cos(a) * (1150 + depth * 150);
    const y = Math.sin(a);
    const bend = Math.exp(-10 * Math.cos(a) ** 2);
    const height = y > 0 ? 40 + 80 * bend : 42 + 322 * bend;
    const fuzz = Math.sin(phase + 25 * a) + Math.cos(phase + a * 53) * 0.4;
    c.lineTo(x, y * (height + depth * (48 + 38 * bend)) + spread * fuzz);
  }
  c.stroke();
}
const fade = c.createRadialGradient(0,0,340,0,0,745);
fade.addColorStop(0,'black');
fade.addColorStop(1,'transparent');
c.globalCompositeOperation = 'destination-in';
c.fillStyle = fade;
c.fillRect(-1100,-1100,2200,2200);
