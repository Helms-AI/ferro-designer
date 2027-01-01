import { reducedMotion } from './motion';

interface Point { x: number; y: number }
/** The four numbers of a CSS cubic-bezier. */
type Curve = readonly [number, number, number, number];
type Pair = readonly [Point, Point];
/** Where a weight is, and how fast it moves. */
interface Knot extends Point { vx: number; vy: number }

const clamp = (value: number, low: number, high: number): number => Math.min(high, Math.max(low, value));
const round = (value: number): number => Math.round(value * 100) / 100;

/** The places a third and two thirds along the strip, where the weights hold it. */
function knots([a, b, c, d]: Curve): Pair {
  const at = (first: number, second: number, t: number): number => 3 * (1 - t) ** 2 * t * first + 3 * (1 - t) * t ** 2 * second + t ** 3;
  return [{ x: at(a, c, 1 / 3), y: at(b, d, 1 / 3) }, { x: at(a, c, 2 / 3), y: at(b, d, 2 / 3) }];
}

/** The curve through two weights. */
function through([one, two]: Pair): Curve {
  const solve = (p: number, q: number): [number, number] => {
    const first = p - 1 / 27;
    const second = q - 8 / 27;
    return [3 * first - 1.5 * second, 3 * second - 1.5 * first];
  };
  const [a, c] = solve(one.x, two.x);
  const [b, d] = solve(one.y, two.y);
  return [a, b, c, d];
}

/** A curve that CSS accepts. */
const allowed = ([a, b, c, d]: Curve): Curve => [round(clamp(a, 0, 1)), round(clamp(b, -0.5, 1.5)), round(clamp(c, 0, 1)), round(clamp(d, -0.5, 1.5))];

/** The bent strip, its two weights, and the parts that move with the curve. */
export function startSpline(): void {
  const table = document.querySelector<HTMLElement>('.table');
  const canvas = table?.querySelector('canvas');
  const pen = canvas?.getContext('2d');
  const weights = [...document.querySelectorAll<HTMLElement>('.weight')];
  const form = document.querySelector<HTMLFormElement>('.set');
  const label = document.querySelector('.curve');
  const [firstWeight, secondWeight] = weights;
  if (!table || !canvas || !pen || !form || !label || !firstWeight || !secondWeight) return;
  const radios = [...form.querySelectorAll<HTMLInputElement>('input[type=radio]')];
  const numbers = [...form.querySelectorAll<HTMLInputElement>('input[type=number]')];
  const parts = [...document.querySelectorAll<HTMLElement>('.lane i')];

  let curve: Curve = [0.1, 0.8, 0.2, 1];
  let goal = knots(curve);
  const now: readonly [Knot, Knot] = [{ ...goal[0], vx: 0, vy: 0 }, { ...goal[1], vx: 0, vy: 0 }];
  let held: 0 | 1 | null = null;
  let frame = 0;
  let wide = 0;
  let high = 0;

  // The square where time runs across and progress runs up.
  const edge = (): { left: number; top: number; w: number; h: number } => ({ left: wide * 0.12, top: high * 0.24, w: wide * 0.74, h: high * 0.52 });
  const place = ({ x, y }: Point): Point => { const e = edge(); return { x: e.left + x * e.w, y: e.top + (1 - y) * e.h }; };
  const unplace = ({ x, y }: Point): Point => { const e = edge(); return { x: (x - e.left) / e.w, y: 1 - (y - e.top) / e.h }; };

  const draw = (): void => {
    const c = through([now[0], now[1]]);
    const start = place({ x: 0, y: 0 });
    const one = place({ x: c[0], y: c[1] });
    const two = place({ x: c[2], y: c[3] });
    const end = place({ x: 1, y: 1 });
    const scale = canvas.width / wide;
    pen.setTransform(scale, 0, 0, scale, 0, 0);
    pen.clearRect(0, 0, wide, high);
    // The strip runs on a little past both ends, as a real one does.
    const run = (from: Point, to: Point): Point => {
      const dx = to.x - from.x; const dy = to.y - from.y; const size = Math.hypot(dx, dy) || 1;
      return { x: from.x - (dx / size) * wide * 0.09, y: from.y - (dy / size) * wide * 0.09 };
    };
    const before = run(start, Math.hypot(one.x - start.x, one.y - start.y) > 4 ? one : two);
    const after = run(end, Math.hypot(two.x - end.x, two.y - end.y) > 4 ? two : one);
    const strip = new Path2D();
    strip.moveTo(before.x, before.y);
    strip.lineTo(start.x, start.y);
    strip.bezierCurveTo(one.x, one.y, two.x, two.y, end.x, end.y);
    strip.lineTo(after.x, after.y);
    const thick = clamp(wide / 75, 6, 12);
    pen.lineJoin = 'round';
    pen.save();
    pen.shadowColor = 'rgb(15 23 42 / 0.45)'; pen.shadowBlur = thick * 1.6 * scale; pen.shadowOffsetY = thick * 1.1 * scale;
    pen.strokeStyle = '#1f2937'; pen.lineWidth = thick; pen.stroke(strip);
    pen.restore();
    const steel = pen.createLinearGradient(start.x, start.y, end.x, end.y);
    for (const [at, color] of [[0, '#64748b'], [0.25, '#cbd5e1'], [0.45, '#64748b'], [0.7, '#e2e8f0'], [1, '#64748b']] as const) steel.addColorStop(at, color);
    pen.strokeStyle = steel; pen.lineWidth = thick * 0.66; pen.stroke(strip);
    for (const point of [start, end]) { pen.beginPath(); pen.arc(point.x, point.y, thick * 0.85, 0, Math.PI * 2); pen.fillStyle = '#0f172a'; pen.fill(); }
    weights.forEach((weight, index) => {
      const at = place(now[index === 0 ? 0 : 1]);
      weight.style.translate = `${at.x.toFixed(1)}px ${at.y.toFixed(1)}px`;
    });
  };

  // Each weight is pulled to its place by a soft spring, so the strip sways and settles.
  const step = (): void => {
    frame = 0;
    let moving = false;
    now.forEach((knot, index) => {
      const target = goal[index === 0 ? 0 : 1];
      if (reducedMotion.matches || held === index) { knot.x = target.x; knot.y = target.y; knot.vx = 0; knot.vy = 0; return; }
      knot.vx = (knot.vx + (target.x - knot.x) * 0.09) * 0.82;
      knot.vy = (knot.vy + (target.y - knot.y) * 0.09) * 0.82;
      knot.x += knot.vx; knot.y += knot.vy;
      if (Math.abs(knot.vx) + Math.abs(knot.vy) + Math.abs(target.x - knot.x) + Math.abs(target.y - knot.y) > 0.0006) moving = true;
      else { knot.x = target.x; knot.y = target.y; }
    });
    draw();
    if (moving) frame = requestAnimationFrame(step);
  };
  const wake = (): void => { if (!frame) frame = requestAnimationFrame(step); };

  const play = (): void => {
    for (const part of parts) {
      part.getAnimations().forEach(old => { old.cancel(); });
      if (reducedMotion.matches) continue;
      const frames = part.classList.contains('fill') ? [{ transform: 'scaleX(0)' }, { transform: 'scaleX(1)' }] : [{ left: '0%', translate: '0 0' }, { left: '100%', translate: '-100% 0' }];
      part.animate(frames, { duration: 1100, easing: `cubic-bezier(${curve.join(', ')})`, fill: 'both' });
    }
  };

  const set = (next: Curve, replay: boolean): void => {
    curve = allowed(next);
    goal = knots(curve);
    const text = curve.join(', ');
    label.textContent = text;
    for (const radio of radios) radio.checked = radio.value === text;
    numbers.forEach((input, index) => { if (document.activeElement !== input) input.value = String(curve[index] ?? 0); });
    wake();
    if (replay) play();
  };

  const move = (event: PointerEvent): void => {
    if (held === null) return;
    const box = table.getBoundingClientRect();
    const point = unplace({ x: event.clientX - box.left, y: event.clientY - box.top });
    set(through(held === 0 ? [point, goal[1]] : [goal[0], point]), false);
  };
  // Press anywhere: the nearer weight comes to that place. So a click does what a drag does.
  table.addEventListener('pointerdown', event => {
    const box = table.getBoundingClientRect();
    const away = (knot: Point): number => { const at = place(knot); return Math.hypot(at.x - (event.clientX - box.left), at.y - (event.clientY - box.top)); };
    const grabbed = weights.indexOf(event.target as HTMLElement);
    held = grabbed === 0 || grabbed === 1 ? grabbed : away(now[0]) < away(now[1]) ? 0 : 1;
    table.setPointerCapture(event.pointerId);
    if (grabbed < 0) move(event);
  });
  table.addEventListener('pointermove', move);
  const drop = (): void => { if (held !== null) { held = null; play(); } };
  table.addEventListener('pointerup', drop);
  table.addEventListener('pointercancel', drop);

  const read = (text: string): Curve => { const [a = 0, b = 0, c = 1, d = 1] = text.split(',').map(Number); return [a, b, c, d]; };
  for (const radio of radios) radio.addEventListener('change', () => { set(read(radio.value), true); });
  for (const input of numbers) input.addEventListener('change', () => { set(read(numbers.map(each => each.value || '0').join(',')), true); });
  for (const weight of weights) weight.addEventListener('error', () => { weight.hidden = true; });
  form.addEventListener('submit', event => { event.preventDefault(); });

  new ResizeObserver(() => {
    wide = table.clientWidth; high = table.clientHeight;
    const scale = Math.min(2, devicePixelRatio);
    canvas.width = Math.round(wide * scale); canvas.height = Math.round(high * scale);
    draw();
  }).observe(table);
  set(curve, true);
}
