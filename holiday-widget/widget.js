// Holiday countdown in the Glass Clock look: days left to 5 yearly events.
// iOS has no script font in widgets: thin italic serif is the nearest.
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
const sayDay = (day, locale, options = { weekday: "short", month: "short", day: "numeric" }) => formatOf(locale, { ...options, timeZone: "UTC" }).format(new Date(day * DAY));
const nextOccurrence = (month, n, now, zone) => { const today = dayOf(now, zone), year = partsOf(today).year; for (let y = year; y <= year + 8; y++) { const day = dayAt(y, +month, +n); if (day >= today && partsOf(day).n === +n) return day; } return undefined; };
const midnights = (now, n = 3) => Array.from({ length: n }, (_, i) => { const d = new Date(now); return { at: new Date(d.getFullYear(), d.getMonth(), d.getDate() + i + 1).getTime() + 1000, state: {} }; });

// Easter Sunday (Gregorian, anonymous algorithm) as a day number.
const easterOf = y => {
  const a = y % 19, b = Math.floor(y / 100), c = y % 100, d = Math.floor(b / 4), e = b % 4, f = Math.floor((b + 8) / 25), g = Math.floor((b - f + 1) / 3);
  const h = (19 * a + b - d - g + 15) % 30, i = Math.floor(c / 4), k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7, m = Math.floor((a + 11 * h + 22 * l) / 451);
  const n = h + l - 7 * m + 114;
  return dayAt(y, Math.floor(n / 31), n % 31 + 1);
};
const nextEaster = (now, zone) => { const today = dayOf(now, zone), y = partsOf(today).year, e = easterOf(y); return e >= today ? e : easterOf(y + 1); };

const WHITE = "#FFFFFF", SOFT = "#FFFFFFC7", LINE = { color: WHITE, opacity: 0.35 };
const GROUND = { linear: [{ light: "#5E5E5E", dark: "#4A4A4A" }, { light: "#3E3E3E", dark: "#2C2C2C" }], from: "topLeading", to: "bottomTrailing" };
const SCRIPT = { design: "serif", italic: true, weight: "light", color: WHITE, lineLimit: 1 };

// A pumpkin (no icon has one): body, 2 ribs and a stem, as 1 Path.
const PUMPKIN = [["M", 0.5, 0.3], ["C", 0.16, 0.24, 0.04, 0.46, 0.1, 0.68], ["C", 0.16, 0.9, 0.4, 0.94, 0.5, 0.88], ["C", 0.6, 0.94, 0.84, 0.9, 0.9, 0.68], ["C", 0.96, 0.46, 0.84, 0.24, 0.5, 0.3], ["Z"],
  ["M", 0.5, 0.3], ["C", 0.34, 0.42, 0.34, 0.78, 0.5, 0.88], ["M", 0.5, 0.3], ["C", 0.66, 0.42, 0.66, 0.78, 0.5, 0.88], ["M", 0.5, 0.3], ["L", 0.53, 0.14], ["L", 0.62, 0.11]];
const icon = (e, font) => e.icon ? Icon(e.icon, { font, color: WHITE, label: e.name }) :
  Path({ d: PUMPKIN, stroke: WHITE, lineWidth: font / 13, lineCap: "round", width: font * 1.2, height: font * 1.2, label: e.name });

// The 5 events, sorted by days left. 0 = today.
const EVENTS = [
  { name: "Birthday", icon: "gift", day: (now, zone) => nextOccurrence(7, 19, now, zone) },
  { name: "Easter", icon: "egg", day: nextEaster },
  { name: "Christmas", icon: "tree-evergreen", day: (now, zone) => nextOccurrence(12, 24, now, zone) },
  { name: "Nikolaus", icon: "boot", day: (now, zone) => nextOccurrence(12, 6, now, zone) },
  { name: "Halloween", icon: null, day: (now, zone) => nextOccurrence(10, 31, now, zone) },
];
const eventsOf = ctx => {
  const today = dayOf(ctx.now, ctx.timeZone);
  return EVENTS.map(e => { const day = e.day(ctx.now, ctx.timeZone); return { ...e, day, left: Math.max(0, day - today) }; });
};
const daysWord = n => (n === 1 ? "day" : "days");

// One column of the medium strip: icon, days, "days", name.
const column = (e, w) => VStack({ spacing: 0, width: w },
  ZStack({ height: 20 }, icon(e, 17)),
  Text(e.left === 0 ? "Today" : String(e.left), { ...SCRIPT, font: 28, minScale: 0.5, height: 34, contentTransition: "numericText", accentable: true }),
  Text(e.left === 0 ? " " : daysWord(e.left), { font: 15, color: SOFT, lineLimit: 1, height: 18 }),
  Text(e.name, { ...SCRIPT, font: 13, weight: "regular", lineLimit: 1, minScale: 0.75, padding: { top: 6 } }));

// One row of the larger families: icon, name over its date, days at the right.
const row = (ctx, e, h) => HStack({ spacing: 12, height: h },
  ZStack({ width: 28 }, icon(e, 17)),
  VStack({ align: "leading", spacing: 6, maxWidth: "infinity", frameAlign: "leading" },
    Text(e.name, { ...SCRIPT, font: 20, weight: "regular" }),
    Text(sayDay(e.day, ctx.locale, { day: "numeric", month: "short", year: "numeric" }), { font: 15, color: SOFT, lineLimit: 1 })),
  Text(e.left === 0 ? "Today" : e.left + " " + daysWord(e.left), { ...SCRIPT, font: 20, monospacedDigit: true, lineLimit: 1, fixedSize: true, accentable: true }));

const hero = (e, font, sub = 15) => VStack({ align: "leading", spacing: 0 },
  Text(e.left === 0 ? "Today" : String(e.left), { ...SCRIPT, font, contentTransition: "numericText", accentable: true }),
  Text(e.left === 0 ? "is " + e.name : daysWord(e.left) + " to " + e.name, { font: sub, color: SOFT, lineLimit: 1 }));

widget = {
  layout: 2,
  initialState: {},
  refreshMinutes: 720,
  timeline(ctx) { return midnights(ctx.now); },   // the counts go down at midnight
  render(ctx) {
    const W = ctx.width, H = ctx.height, f = ctx.family, list = eventsOf(ctx), next = [...list].sort((a, b) => a.left - b.left)[0];
    const root = { containerBackground: GROUND, tint: WHITE, color: WHITE, lineGap: 3, padding: 4, ...FULL };
    const title = font => Text("Next Holiday:", { ...SCRIPT, font, maxWidth: "infinity", frameAlign: "leading" });
    if (f === "small")
      return VStack({ ...root, align: "leading", spacing: 4 },
        Text(next.name, { ...SCRIPT, font: 20, weight: "regular" }),
        Spacer({ minLength: 0 }),
        HStack({ spacing: 8, align: "center" },
          Text(next.left === 0 ? "Today" : String(next.left), { ...SCRIPT, font: next.left === 0 ? 34 : 48, contentTransition: "numericText", accentable: true, maxWidth: "infinity", frameAlign: "leading" }),
          next.left === 0 ? null : icon(next, 28)),
        Text(next.left === 0 ? "Happy " + next.name : daysWord(next.left) + " left", { font: 15, color: SOFT, lineLimit: 1 }));
    if (f === "medium") {
      // Columns by date, nearest first; each as wide as its name needs, the rest shared evenly.
      const byDate = [...list].sort((a, b) => a.left - b.left), need = e => e.name.length * 13 * 0.54;
      const spare = (W - 40 - 4 - byDate.reduce((t, e) => t + need(e), 0)) / 5, cols = [];
      byDate.forEach((e, i) => { if (i) cols.push(Rectangle({ fill: LINE, width: 1, height: 64 })); cols.push(column(e, need(e) + spare)); });
      return VStack({ ...root, align: "leading", spacing: 4, padding: { vertical: 4, horizontal: 4 } }, title(20), HStack({ spacing: 0, align: "center" }, cols));
    }
    const sorted = [...list].sort((a, b) => a.left - b.left);
    if (f === "extraWide")
      return HStack({ ...root, spacing: 32, align: "top" },
        VStack({ align: "leading", spacing: 12, ...FULL }, title(34), Spacer({ minLength: 0 }), HStack({ spacing: 12 }, icon(next, 34), Text(next.name, { ...SCRIPT, font: 34, weight: "regular" })), hero(next, 48)),
        VStack({ spacing: 0, ...FULL }, sorted.map(e => row(ctx, e, (H - 40) / 5))));
    if (f === "large")
      return VStack({ ...root, spacing: 8 }, title(34), VStack({ spacing: 0, ...FULL }, sorted.map(e => row(ctx, e, (H - 40 - 42 - 8) / 5))));
    // extraLarge: the next event as a hero, then all 5 by date
    return VStack({ ...root, spacing: 12 }, title(34),
      HStack({ spacing: 16, height: 96 }, icon(next, 48), VStack({ align: "leading", spacing: 0, ...FULL, frameAlign: "leading" }, hero(next, 48))),
      VStack({ spacing: 0, ...FULL }, sorted.map(e => row(ctx, e, (H - 40 - 42 - 96 - 24) / 5))));
  },
  extraWide: ctx => widget.render(ctx),
  lockScreen: {
    circular: ctx => { const e = eventsOf(ctx).sort((a, b) => a.left - b.left)[0]; return VStack({ spacing: 0 }, icon(e, 15), Text(e.left === 0 ? "Today" : String(e.left), { font: 20, weight: "semibold", lineLimit: 1, minScale: 0.6 })); },
    rectangular: ctx => { const e = eventsOf(ctx).sort((a, b) => a.left - b.left)[0];
      return VStack({ align: "leading", spacing: 0, maxWidth: "infinity", frameAlign: "leading" }, Text("Next holiday", { font: 15, weight: "semibold" }), Text(e.name, { font: 15, lineLimit: 1 }),
        Text(e.left === 0 ? "Today" : "in " + e.left + " " + daysWord(e.left), { font: 15, color: "secondary", lineLimit: 1, minScale: 0.6 })); },
    inline: ctx => { const e = eventsOf(ctx).sort((a, b) => a.left - b.left)[0]; return Text(e.left === 0 ? e.name + " today" : e.name + " in " + e.left + " " + daysWord(e.left)); },
  },
};
