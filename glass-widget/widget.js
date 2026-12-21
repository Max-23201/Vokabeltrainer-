// Glass clock: small = time + analog dial, medium = weekday + 7-day strip.
// Monochrome frosted glass. iOS has no script font in widgets: thin italic serif is the nearest.
const FULL = { maxWidth: "infinity", maxHeight: "infinity" };
const DAY = 86400000;
const dayAt = (year, month, day) => Date.UTC(year, month - 1, day) / DAY;
const FORMATS = new Map(), formatOf = (locale, options) => { const key = locale + JSON.stringify(options); if (!FORMATS.has(key)) FORMATS.set(key, new Intl.DateTimeFormat(locale, options)); return FORMATS.get(key); };
const dayOf = (when, zone) => {
  if (typeof when === "string" && /^\d{4}-\d{2}-\d{2}([T ][\d:.]+)?$/.test(when)) return dayAt(+when.slice(0, 4), +when.slice(5, 7), +when.slice(8, 10));
  if (typeof when === "number" && Math.abs(when) < 1e7) return when;
  const date = new Date(typeof when === "number" && when >= 1e9 && when < 4e9 ? when * 1000 : when ?? NaN), p = {};
  if (isNaN(date)) return NaN;
  for (const { type, value } of formatOf("en-US", { timeZone: zone, year: "numeric", month: "numeric", day: "numeric" }).formatToParts(date)) p[type] = +value;
  return dayAt(p.year, p.month, p.day);
};
const partsOf = day => { const d = new Date(day * DAY); return { year: d.getUTCFullYear(), month: d.getUTCMonth() + 1, n: d.getUTCDate(), weekday: d.getUTCDay() }; };
const daysFrom = (first, n) => Array.from({ length: n }, (_, i) => first + i);

const WHITE = "#FFFFFF", SOFT = "#FFFFFFEB", FAINT = { color: WHITE, opacity: 0.5 };
const GROUND = { linear: [{ light: "#5E5E5E", dark: "#4A4A4A" }, { light: "#3E3E3E", dark: "#2C2C2C" }], from: "topLeading", to: "bottomTrailing" };
const SCRIPT = { design: "serif", italic: true, weight: "light", color: WHITE, lineLimit: 1 };

// Time of day in the iPhone's zone, always 24 h like the reference ("17:23").
const clockOf = ctx => {
  const p = {};
  for (const { type, value } of formatOf("en-GB", { timeZone: ctx.timeZone, hour: "2-digit", minute: "2-digit", hourCycle: "h23" }).formatToParts(new Date(ctx.now))) p[type] = value;
  return { h: +p.hour % 24, m: +p.minute, text: p.hour.padStart(2, "0") + ":" + p.minute.padStart(2, "0") };
};
const weekdayOf = ctx => formatOf("en-US", { timeZone: ctx.timeZone, weekday: "long" }).format(new Date(ctx.now));

// Dial: ticks as 2 Paths, both hands as 1 Path, a center dot. Coordinates 0..1 in the dial's box.
const r3 = v => Math.round(v * 1000) / 1000;
const ticks = (from, to, every, skip, longEvery) => {
  const d = [];
  for (let i = 0; i < 60; i += every) {
    if (skip && i % skip === 0) continue;
    const a = i * Math.PI / 30, s = Math.sin(a), c = -Math.cos(a), inner = longEvery && i % longEvery === 0 ? to - 0.04 : to;
    d.push(["M", r3(0.5 + s * from), r3(0.5 + c * from)], ["L", r3(0.5 + s * inner), r3(0.5 + c * inner)]);
  }
  return d;
};
const MINOR = ticks(0.485, 0.455, 1, 5), MAJOR = ticks(0.485, 0.42, 5, 0, 15);
const dial = (ctx, size) => {
  const { h, m, text } = clockOf(ctx), ha = (h % 12 + m / 60) * Math.PI / 6, ma = m * Math.PI / 30;
  const tip = (a, len) => ["L", r3(0.5 + Math.sin(a) * len), r3(0.5 - Math.cos(a) * len)];
  return ZStack({ width: size, height: size, label: "Analog clock, " + text, accentable: true },
    Path({ d: MINOR, stroke: FAINT, lineWidth: Math.max(0.6, size / 160), width: size, height: size }),
    Path({ d: MAJOR, stroke: WHITE, lineWidth: Math.max(1.4, size / 50), lineCap: "round", width: size, height: size }),
    Path({ d: [["M", 0.5, 0.5], tip(ha, 0.27), ["M", 0.5, 0.5], tip(ma, 0.39)], stroke: WHITE, lineWidth: Math.max(1.8, size / 40), lineCap: "round", width: size, height: size }),
    Circle({ fill: WHITE, width: size / 16, height: size / 16 }));
};

// Seven days, today always third, today in a thin ring (1 Circle laid over slot 3).
const strip = (ctx, width, ring, font) => {
  const today = dayOf(ctx.now, ctx.timeZone), slot = width / 7;
  return ZStack({ align: "leading", width, height: ring },
    HStack({ spacing: 0, width, height: ring },
      daysFrom(today - 2, 7).map(day => Text(String(partsOf(day).n), { font, weight: "regular", color: day === today ? WHITE : SOFT, monospacedDigit: true, lineLimit: 1, width: slot }))),
    Circle({ stroke: WHITE, lineWidth: 1.3, width: ring, height: ring, offset: { x: slot * 2 + (slot - ring) / 2, y: 0 }, label: "Today, " + partsOf(today).n }));
};

const time = (ctx, font) => Text(clockOf(ctx).text, { ...SCRIPT, font, minScale: 0.8, accentable: true });
const weekday = (ctx, font) => Text(weekdayOf(ctx), { ...SCRIPT, font, minScale: 0.7, accentable: true });

widget = {
  layout: 2,
  initialState: {},
  refreshMinutes: 15,
  // The dial moves each minute: 1 picture per full minute, 60 minutes ahead. The weekday strip turns over with the minute that starts a new day.
  timeline(ctx) {
    const first = Math.floor(ctx.now / 60000) * 60000 + 60000;
    return Array.from({ length: 60 }, (_, i) => ({ at: first + i * 60000, state: {} }));
  },
  render(ctx) {
    const W = ctx.width, H = ctx.height, f = ctx.family;
    const root = { containerBackground: GROUND, tint: WHITE, color: WHITE, fullBleed: true, padding: 0, ...FULL };
    if (f === "small") {
      return VStack({ ...root, spacing: 0, padding: { top: 20 } }, time(ctx, 28), dial(ctx, 100), Spacer({ minLength: 0 }));
    }
    if (f === "medium")
      return VStack({ ...root, spacing: 14, padding: { horizontal: 20 } }, weekday(ctx, 48), strip(ctx, W - 40, 40, 20));
    if (f === "extraWide") {
      return HStack({ ...root, spacing: 32, padding: 20 },
        dial(ctx, H - 40),
        VStack({ spacing: 8, ...FULL }, weekday(ctx, 48), time(ctx, 34)));
    }
    // large and extraLarge redraw every minute, so they hold few parts: weekday, dial (and the time in extraLarge)
    if (f === "large") return VStack({ ...root, spacing: 6, padding: 20 }, weekday(ctx, 48),
      Text(formatOf("en-GB", { timeZone: ctx.timeZone, day: "numeric", month: "long" }).format(new Date(ctx.now)) + " · " + clockOf(ctx).text, { font: 17, color: SOFT, lineLimit: 1 }), dial(ctx, H - 124));
    return VStack({ ...root, spacing: 12, padding: 20 }, weekday(ctx, 48), dial(ctx, Math.min(W - 40, H - 170)), time(ctx, 34));
  },
  extraWide: ctx => widget.render(ctx),
};
