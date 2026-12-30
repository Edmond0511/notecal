const clamp = (value, low, high) => Math.min(Math.max(value, low), high);
const ease = (value, from, to) => {
  const p = clamp((value - from) / (to - from), 0, 1);
  return p * p * (3 - 2 * p);
};
const bell = (distance, width) => Math.exp(-((distance / width) ** 2));

const TILT = { cos: Math.cos(1), sin: Math.sin(1) };
const TURN = { cos: Math.cos(0.12), sin: Math.sin(0.12) };
const LENS = 640;

// The dot sea of the iOS app (DotSea.swift), seen from higher up. Rings start at `source`.
function makeSea(width, middle, source) {
  const scale = width > 900 ? 0.6 : 0.52;
  const places = [];
  for (let z = -520; z < 1600; z += 17 * (1 + Math.max(z, 0) / 380)) {
    const reach = (width / scale / 2) * (1 + ((z < 0 ? 0.7 : 1) * z) / LENS) + Math.abs(z) * 0.24 + 130;
    const columns = Math.ceil(reach / 21);
    for (let column = -columns; column <= columns; column++) {
      const share = column % 2 ? 1 - ease(z, 200, 460) : column % 4 ? 1 - ease(z, 760, 1100) : 1;
      if (share > 0.02) places.push({ x: column * 21, z, share });
    }
  }

  const drop = (source.y - middle) / scale;
  const back = (-LENS * drop) / (LENS * TILT.sin + drop * TILT.cos);
  const across = ((source.x - width / 2) / scale) * (1 + (back * TILT.cos) / LENS);
  const startX = across * TURN.cos - back * TURN.sin;
  const startZ = across * TURN.sin + back * TURN.cos;

  return (time, draw) => {
    const sweep = ((time * 70 + 500) % 2600) - 1300;
    for (const { x, z, share } of places) {
      const distance = Math.hypot(x - startX, (z - startZ) * 1.15);
      const wave = Math.sin(distance * 0.036 - time) * clamp(1.15 - distance / 1300, 0.42, 1);
      const crest = ease(wave, -0.55, 0.95);
      const light = bell(x + z * 0.35 - sweep, 190);

      const rise = -wave * 13;
      const behind = z * TURN.cos - x * TURN.sin;
      const away = rise * TILT.sin + behind * TILT.cos;
      if (away < -600) continue;
      const near = LENS / (LENS + away);
      const depth = clamp(0.62 - away / 420, 0, 1);
      const size = clamp(LENS / (LENS + z * 0.85), 0.3, 1.55) ** 0.8 * (1 + light * 0.15);
      const tone = (0.03 + (0.62 + light * 0.3) * crest) * Math.exp(-((Math.max(z, 0) / 2600) ** 1.6)) * share;

      draw(
        width / 2 + (x * TURN.cos + z * TURN.sin) * near * scale,
        middle + (rise * TILT.cos - behind * TILT.sin) * near * scale,
        2.5 * (0.58 + 0.46 * depth) * size * scale,
        tone * (0.3 + 0.7 * depth),
        distance,
      );
    }
  };
}

function clearOf(box, x, y) {
  const across = Math.abs(x - box.x) / box.halfWidth;
  const down = Math.abs(y - box.y) / box.halfHeight;
  return ease((across ** 4 + down ** 4) ** 0.25, 0.85, 1.5);
}

function fillDots(context, dots) {
  const steps = 24;
  const paths = Array.from({ length: steps + 1 }, () => new Path2D());
  dots((x, y, radius, opacity) => {
    const path = paths[Math.round(clamp(opacity, 0, 1) * steps)];
    path.moveTo(x + radius, y);
    path.arc(x, y, radius, 0, Math.PI * 2);
  });
  for (let step = 1; step <= steps; step++) {
    context.globalAlpha = step / steps;
    context.fill(paths[step]);
  }
}

function seaScene(width, middle, source, strength) {
  const sea = makeSea(width, middle, source);
  return (time, dot) => sea(time, (x, y, radius, tone, distance) => dot(x, y, radius, tone * strength(x, y, distance)));
}

const scenes = {
  hero(width, height, source, words) {
    return seaScene(width, height * 0.52, source, (x, y, distance) =>
      (1.35 * bell(distance, 980) + 0.16) * (0.05 + 0.95 * clearOf(words, x, y)) *
      ease(y, 0, 130) * (1 - ease(y, height - 190, height - 10)));
  },
  closing(width, height, source, words) {
    return seaScene(width, height * 0.5, source, (x, y, distance) =>
      1.05 * bell(distance, 1250) * clearOf(words, x, y) * ease(y, 0, height * 0.3) * (1 - ease(y, height * 0.72, height)));
  },
  legal(width, height) {
    return seaScene(width, height * 0.5, { x: width * 0.86, y: -30 }, (x, y, distance) =>
      0.6 * bell(distance, 740) * ease(x, width * 0.45, width * 0.75) * ease(y, 0, 60) * (1 - ease(y, height * 0.5, height)));
  },
  voice(width, height) {
    const step = width > 700 ? 18 : 12;
    const columns = Math.floor(Math.min(width, 760) / step / 2);
    const most = height / 2 / (step * 0.72);
    return (time, dot) => {
      for (let column = -columns; column <= columns; column++) {
        const shape = Math.cos((column / (columns + 1)) * (Math.PI / 2)) ** 1.3;
        const loudness = 0.5 + 0.28 * Math.sin(column * 0.9 + time * 2.1) + 0.22 * Math.sin(column * 0.37 - time * 1.4);
        const tall = shape * loudness * most;
        for (let row = Math.ceil(-tall); row < tall; row++) {
          const opacity = clamp(tall - Math.abs(row), 0, 1) * (1 - (0.55 * Math.abs(row)) / most);
          dot(width / 2 + column * step, height / 2 + row * step * 0.72, step * 0.2, opacity);
        }
      }
    };
  },
};

function boxWithin(canvas, element) {
  const outer = canvas.getBoundingClientRect();
  const inner = element.getBoundingClientRect();
  return {
    x: inner.left - outer.left + inner.width / 2,
    y: inner.top - outer.top + inner.height / 2,
    halfWidth: inner.width / 2,
    halfHeight: inner.height / 2,
  };
}

const views = [...document.querySelectorAll('[data-ripples]')].map((canvas) => ({ canvas, isVisible: false }));
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
let time = 2.4;
let lastFrame = 0;
let request = 0;

function fit(view) {
  const { canvas } = view;
  const { clientWidth: width, clientHeight: height } = canvas;
  const ratio = Math.min(devicePixelRatio, 2);
  canvas.width = width * ratio;
  canvas.height = height * ratio;
  const [source, words] = ['[data-source]', '[data-clear]'].map((selector) => {
    const element = canvas.parentElement.querySelector(selector);
    return element && boxWithin(canvas, element);
  });
  view.scene = scenes[canvas.dataset.ripples](width, height, source, words);
  paint(view);
}

function paint({ canvas, scene }) {
  const context = canvas.getContext('2d');
  const ratio = canvas.width / canvas.clientWidth;
  context.setTransform(ratio, 0, 0, ratio, 0, 0);
  context.clearRect(0, 0, canvas.clientWidth, canvas.clientHeight);
  context.fillStyle = getComputedStyle(canvas).color;
  fillDots(context, (dot) => scene(time, dot));
}

function animate(now) {
  if (lastFrame) time += Math.min((now - lastFrame) / 1000, 0.034) * 0.9;
  lastFrame = now;
  views.filter((view) => view.isVisible && view.scene).forEach(paint);
  request = requestAnimationFrame(animate);
}

function updateMotion() {
  cancelAnimationFrame(request);
  lastFrame = 0;
  if (!reducedMotion.matches) request = requestAnimationFrame(animate);
}

const viewOf = (entry) => views.find((view) => view.canvas === entry.target);
const sizes = new ResizeObserver((entries) => entries.forEach((entry) => fit(viewOf(entry))));
const sight = new IntersectionObserver((entries) => entries.forEach((entry) => { viewOf(entry).isVisible = entry.isIntersecting; }));

views.forEach(({ canvas }) => {
  sizes.observe(canvas);
  sight.observe(canvas);
});
reducedMotion.addEventListener('change', updateMotion);
matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => views.filter((view) => view.scene).forEach(paint));
updateMotion();
