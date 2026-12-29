"use strict";
// Draws the report from the run (run.json, embedded), the run before and the pictures.
const read = id => JSON.parse(document.getElementById(id).textContent);
const run = read("run"), pictures = read("pictures");
let before = read("before"), changes = {}, chosen = null;
const GOAL = 1000 / 60;
const PARTS = [["Drawing", "drawing", ["Drawing"]], ["Entities", "entities", ["Entities"]], ["Terrain", "terrain", ["Terrain"]],
  ["Sky and light", "light", ["Sky and light"]], ["Sen and requests", "sen", ["Sen", "Requests"]], ["Interface", "interface", ["Interface"]],
  ["Cameras", "cameras", ["Cameras"]], ["Sensors and water", "sensors", ["Sensors", "Water"]], ["Engine", "engine", ["Engine"]],
  ["Everything else", "rest", ["Other"]], ["The profiler", "rest", ["Test"]]];
const GROUPS = { world: "Views", conditions: "Weather, night and cameras", sen: "Sen" };
const colour = name => { const p = name.split(":")[0]; return `var(--${(PARTS.find(x => x[2].includes(p)) ?? PARTS.at(-1))[1]})`; };
const hasGpu = run.scenarios.some(s => gpuOf(s) > 0);
function gpuOf(s) { return s.profile.gpu_ms || s.counters.gpu_ms || 0; }

function el(tag, attributes = {}, ...children) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attributes)) {
    if (v === undefined || v === null || v === false) continue;
    if (k === "tip") e.tip = v;
    else if (k.startsWith("on")) e[k] = v;
    else if (k === "style") e.style.cssText = v;
    else e.setAttribute(k, v === true ? "" : v);
  }
  e.append(...children.flat(Infinity).filter(c => c !== null && c !== undefined && c !== false));
  return e;
}
function svg(tag, attributes = {}, ...children) {
  const e = document.createElementNS("http://www.w3.org/2000/svg", tag);
  for (const [k, v] of Object.entries(attributes)) e.setAttribute(k, v);
  e.append(...children);
  return e;
}
const num = (v, digits) => v === undefined || v === null || !isFinite(v) ? "–" : v.toLocaleString("en-US", { maximumFractionDigits: digits ?? (Math.abs(v) >= 100 ? 0 : Math.abs(v) >= 10 ? 1 : 2) });
const ms = v => num(v) + " ms";
const quantity = (value, unit) => [num(value), el("small", {}, unit)];
const panel = (title, note, ...body) => el("div", { class: "glass" }, el("div", { class: "head" }, el("div", {}, el("h2", {}, title), note && el("p", {}, note))), el("div", { class: "body" }, body));
const short = path => path.split("/").at(-1);
const plain = path => { const s = short(path); return s.includes(": ") ? s.slice(s.indexOf(": ") + 2) : s; };

// ------------------------------------------------------------------ comparing: the rule of IrisPerformanceReport.compare

function compare(now, then) {
  const out = {};
  for (const [key, b] of Object.entries(now.metrics)) {
    const a = then?.metrics?.[key];
    if (!a) continue;
    const difference = b.value - a.value, noise = 3 * Math.hypot(a.error ?? 0, b.error ?? 0);
    if (Math.abs(difference) < Math.max(0.1, 0.03 * Math.abs(a.value), noise)) continue;
    out[key] = { before: a.value, now: b.value, unit: b.unit, change: a.value ? 100 * difference / Math.abs(a.value) : Infinity, worse: (difference > 0) === (b.better === "lower") };
  }
  return out;
}
function changed(key) {
  const c = changes[key];
  if (!c) return null;
  return el("span", { class: "change " + (c.worse ? "worse" : "better"), tip: [["Before", num(c.before) + " " + c.unit], ["Now", num(c.now) + " " + c.unit]] },
    `${c.now > c.before ? "▲" : "▼"} ${isFinite(c.change) ? num(Math.abs(c.change), 0) + " %" : "new"} ${c.worse ? "worse" : "better"}`);
}

// ------------------------------------------------------------------ the top

const mean = list => list.reduce((a, b) => a + b, 0) / list.length;
const world = run.scenarios.filter(s => s.group === "world");
const usual = world.length ? world : run.scenarios;
const slowest = usual.reduce((a, b) => b.frame.mean_ms > a.frame.mean_ms ? b : a, usual[0]);
const scripts = s => Object.entries(s.profile.parts).reduce((a, [k, v]) => a + (["Drawing", "Test", "Engine"].includes(k) ? 0 : v * (s.profile.scale ?? 1)), 0);

const heldBack = s => s.limit === "mixed" ? "several things at once" : /^a /.test(s.limit) ? s.limit : "the " + s.limit;

function top_() {
  const tiles = [];
  const tile = (name, value, unit, key, tip) => tiles.length < 9 && tiles.push(el("div", { class: "tile", tip }, el("span", {}, name), el("b", {}, quantity(value, unit)), changed(key) ?? el("span", {}, tip ?? "")));
  if (!slowest) return el("section", { id: "top" });
  tile("Slowest view", slowest.frame.fps, "fps", slowest.id + "/frame", slowest.name);
  tile("Slowest 1 % of its frames", slowest.frame.low_1_fps, "fps", slowest.id + "/frame p99", `99 % are done in ${ms(slowest.frame.p99_ms)}`);
  if (hasGpu) tile("Graphics card, there", gpuOf(slowest), "ms", slowest.id + "/graphics card", "per frame");
  tile("Iris' scripts, there", scripts(slowest), "ms", "", "per frame, on the main thread");
  if (slowest.counters.draws) {
    tile("Draws, there", slowest.counters.draws, "", slowest.id + "/draws", `${num(slowest.counters.triangles_m)} million triangles`);
    tile("Video memory, there", slowest.counters.video_memory_mb, "MB", slowest.id + "/video memory", `textures ${num(slowest.counters.textures_mb)} MB`);
  }
  const crowd = run.sen.crowds?.at(-1);
  if (crowd) {
    tile(`With ${crowd.aircraft} aircraft`, 1000 / crowd.frame_ms, "fps", crowd.scenario + "/frame", `${ms(crowd.entities_ms)} for the entities`);
    if (crowd.update_age_ms) tile("Age of an update", crowd.update_age_ms.median, "ms", `sen/${crowd.aircraft} aircraft/age of an update`, "from the host until Iris has it");
  }
  const call = run.sen.calls?.find(c => c.together === 1 && c.ms.median);
  if (call) tile("Answer to a request", call.ms.median, "ms", `sen/${call.what}, 1 at a time/answer`, call.what);
  tile("Start, until the scene is ready", run.start.milestones["Scene ready"] / 1000, "s", "start/Scene ready", `then the terrain in ${num(run.start.terrain_s)} s`);
  while (tiles.length % 3) tiles.push(el("div", { class: "tile" }));
  const fps = 1000 / mean(usual.map(s => s.frame.mean_ms)), fast = usual.filter(s => s.frame.mean_ms <= GOAL).length;
  const c = run.computer;
  return el("section", { id: "top" },
    el("div", { class: "glass hero" },
      el("div", { class: "verdict" }, el("p", {}, world.length ? "All views together" : "All scenarios together"), el("div", { class: "big" }, num(fps, fps < 10 ? 1 : 0), el("small", {}, "frames per second")),
        el("p", {}, `${fast} of ${usual.length} reach 60 frames per second. The slowest, ${slowest.name}, is held back by ${heldBack(slowest)}.`)),
      el("div", { class: "tiles" }, tiles)),
    el("div", { class: "readout facts" }, [c.graphics_card, c.processor, c.system, c.window + (c.scale_3d !== 1 ? `, 3D at ${num(c.scale_3d * 100, 0)} %` : ""), "tileset " + c.tileset, "Iris " + (run.run.iris || "?"), run.run.when, run.run.label].filter(Boolean).map(t => el("span", {}, t))),
    run.problems.length > 0 && el("ol", { class: "events" }, run.problems.map(p => el("li", { "data-level": "notice" }, el("span", {}, p)))));
}

// ------------------------------------------------------------------ what stands out

function findings() {
  if (!slowest) return null;
  const out = [], add = (level, title, text) => out.push(el("li", { "data-level": level }, el("b", {}, title), el("span", {}, text)));
  const worse = Object.entries(changes).filter(([, c]) => c.worse), slower = worse.filter(([k]) => k.endsWith("/frame"));
  if (slower.length) add("alarm", `${slower.length} scenario${slower.length > 1 ? "s are" : " is"} slower than before`, slower.slice(0, 3).map(([k, c]) => `${k.replace(/\/frame$/, "")} +${num(c.change, 0)} %`).join(", "));
  // the heaviest pieces of work of Iris' own, over the views
  const sums = {};
  for (const s of usual) for (const r of s.profile.cpu) if (!/^(Engine|Drawing|Test)/.test(short(r.path))) sums[short(r.path)] = (sums[short(r.path)] ?? 0) + r.self_ms / usual.length;
  const [work, cost] = Object.entries(sums).sort((a, b) => b[1] - a[1])[0] ?? [];
  if (work && cost > 0.05) add("", `${plain(work)} is the heaviest script`, `${ms(cost)} of a frame in the views (${work.split(":")[0]}).`);
  const effect = [...run.effects].filter(e => e.ms > 3 * e.error_ms).sort((a, b) => b.ms - a.ms)[0];
  if (effect) add(effect.ms > GOAL / 4 ? "notice" : "", effect.name.startsWith("half") ? `Half the resolution would save ${ms(effect.ms)}` : `Most expensive effect: ${effect.name}, ${ms(effect.ms)}`, `Measured in ${effect.view}, by switching it off.`);
  const gpu = hasGpu && steps(slowest)[0];
  if (gpu) add("", `${gpu.name} is the longest step of the graphics card`, `${ms(gpu.ms)}, ${num(100 * gpu.ms / gpuOf(slowest), 0)} % of its time in ${slowest.name} (${gpu.of}).`);
  const c = slowest.counters;
  if (c.draws > 500 && c.draws_shadows > 0.5 * c.draws) add("", `Shadows are ${num(100 * c.draws_shadows / c.draws, 0)} % of the draws`, `${num(c.draws_shadows)} of ${num(c.draws)} in ${slowest.name}, with ${num(c.triangles_shadows_m)} of ${num(c.triangles_m)} million triangles.`);
  const hitch = [...run.scenarios].sort((a, b) => b.frame.hitches - a.frame.hitches)[0];
  if (hitch?.frame.hitches) add("notice", `${hitch.name} stutters`, `${hitch.frame.hitches} of ${hitch.frame.frames} frames took more than twice as long as usual, the longest ${ms(hitch.frame.worst_ms)}.`);
  const crowds = run.sen.crowds ?? [];
  if (crowds.length > 1) {
    const [a, b] = crowds.slice(-2), each = c => (c.entities_ms + c.sen_ms) / c.aircraft * 1000;
    add(each(b) > 1.5 * each(a) ? "notice" : "", `An aircraft costs ${num(each(b))} µs per frame`, `With ${b.aircraft} of them; with ${a.aircraft} it was ${num(each(a))} µs.` + (each(b) > 1.5 * each(a) ? " The more there are, the more each one costs." : ""));
    if (b.come_worst_ms > 100) add("notice", `${b.came} aircraft at once stop the picture for ${ms(b.come_worst_ms)}`, "The longest frame while they appear.");
  }
  if (run.sen.standing?.requests_ms > 1) add("notice", `50 standing requests cost ${ms(run.sen.standing.requests_ms)}`, "Heights and lines of sight that a host wants with every frame.");
  return out.length ? panel("What stands out", null, el("ul", { class: "findings" }, out)) : null;
}

// ------------------------------------------------------------------ charts

const legend = items => el("div", { class: "legend" }, items.map(([name, c]) => el("span", {}, el("i", { style: `--c:${c}` }), name)));
const nice = v => { const p = 10 ** Math.floor(Math.log10(v)); return [1, 2, 2.5, 5, 10].map(x => x * p).find(x => x >= v); };
function axis(max, unit, ticks) {
  const step = nice(max / ticks), out = [];
  for (let v = 0; v <= max * 0.999; v += step) out.push(el("span", { style: `left:${100 * v / max}%` + (v ? "" : ";transform:none") }, num(v) + (v ? "" : " " + unit)));
  return el("div", { class: "row-axis" }, el("span"), el("div", { class: "axis" }, out), el("span"));
}
// rows: {name, note, value, group, stacks: [[{ms, c, tip}]], error, pick}
function bars(rows, { max, goals = [], unit = "ms", ticks = 5 } = {}) {
  max ??= Math.max(...rows.map(r => Math.max(...r.stacks.map(s => s.reduce((a, b) => a + b.ms, 0)), (r.error ?? 0) + (r.at ?? 0))), 1e-3) * 1.02;
  let group;
  const out = [];
  for (const r of rows) {
    if (r.group && r.group !== group) out.push(el("span", { class: "group" }, group = r.group));
    out.push(el("div", { class: r.pick && "pick", onclick: r.pick }, el("span", { class: "name" }, r.name, r.note && el("small", {}, r.note)),
      el("div", { class: "track" }, r.stacks.map((s, i) => el("div", { class: "stack" + (i || r.thin ? " thin" : "") }, s.filter(b => b.ms > 0.002 * max).map(b => el("i", { style: `--c:${b.c};width:${Math.min(100, 100 * b.ms / max)}%`, tip: b.tip })))),
        r.error > 0 && el("i", { class: "whisker", style: `left:${100 * Math.max(0, r.at - r.error) / max}%;width:${100 * (Math.min(max, r.at + r.error) - Math.max(0, r.at - r.error)) / max}%` }),
        goals.filter(g => g < max).map(g => el("span", { class: "goal", style: `left:${100 * g / max}%` }))),
      el("span", { class: "value" }, r.value)));
  }
  return el("div", { class: "bars" }, out, axis(max, unit, ticks));
}
const partsOf = s => PARTS.map(([name, c, of]) => ({ name, c: `var(--${c})`, ms: of.reduce((a, p) => a + scaled(s, p), 0) }));
function scaled(s, part) { return (s.profile.scale ?? 1) * (s.profile.parts[part] ?? 0); }
const stack = s => partsOf(s).slice(0, -1).map(p => ({ ...p, tip: [["Main thread: " + p.name, ms(p.ms)], ["Whole frame", ms(s.frame.mean_ms)]] }));

function frames() {
  const used = PARTS.slice(0, -1).filter(p => run.scenarios.some(s => p[2].some(k => s.profile.parts[k] > 0))).map(p => [p[0], `var(--${p[1]})`]);
  const rows = run.scenarios.map(s => ({ name: s.name, group: GROUPS[s.group], pick: () => { choose(s); document.getElementById("scenarios").scrollIntoView(); },
    value: [num(s.frame.fps), el("small", {}, " fps  "), changed(s.id + "/frame")],
    stacks: [stack(s), ...(hasGpu ? [[{ ms: gpuOf(s), c: "rgb(255 255 255 / .75)", tip: [["Graphics card", ms(gpuOf(s))]] }]] : [])] }));
  return panel("Where a frame goes", "The time of one frame on the main thread" + (hasGpu ? ", and below it that of the graphics card, which works at the same time (if it takes longer, the drawing waits for it)" : "") + ". Dashed: 60 and 30 frames per second. Click a line to look inside.",
    legend(hasGpu ? [...used, ["Graphics card", "rgb(255 255 255 / .75)"]] : used), bars(rows, { goals: [GOAL, 2 * GOAL] }));
}

// Steps of the graphics card, without those that contain others; and what each picture (or computation) takes in all.
function steps(s) {
  const out = [];
  for (const r of s.profile.gpu) {
    const inside = s.profile.gpu.filter(o => o.path.startsWith(r.path + "/") && !o.path.slice(r.path.length + 1).includes("/")).reduce((a, o) => a + o.ms, 0);
    const picture = r.path.split("/").find(p => p.startsWith("Picture: "));
    if (r.ms - inside > 0.0005) out.push({ name: plain(r.path) + (inside ? ", the rest" : ""), of: picture ? (picture === "Picture: Window" ? "the picture" : picture.slice(9)) : "computed for all pictures", ms: r.ms - inside, path: r.path });
  }
  return out.sort((a, b) => b.ms - a.ms);
}
function pictureSums(list) {
  const sums = {};
  for (const g of list) sums[g.of] = (sums[g.of] ?? 0) + g.ms;
  return Object.entries(sums).sort((a, b) => b[1] - a[1]);
}

function samples(s) {
  const W = 980, H = 200, L = 38, B = 20, v = s.frame.samples, max = Math.max(...v, s.frame.mean_ms * 1.4, 1), x = i => L + (W - L) * (v.length > 1 ? i / (v.length - 1) : .5), y = t => H - B - (H - B - 8) * t / max;
  const out = svg("svg", { class: "plot", viewBox: `0 0 ${W} ${H}`, role: "img", "aria-label": "Length of every frame" }), step = nice(max / 4);
  for (let t = 0; t < max; t += step) { const label = svg("text", { x: L - 6, y: y(t) + 4, "text-anchor": "end" }); label.textContent = num(t); out.append(svg("line", { class: "grid", x1: L, x2: W, y1: y(t), y2: y(t) }), label); }
  if (GOAL < max) out.append(svg("line", { class: "goal-line", x1: L, x2: W, y1: y(GOAL), y2: y(GOAL) }));
  const caption = svg("text", { x: L, y: H - 3 }); caption.textContent = `${v.length} frames, one after the other; ms`; out.append(caption);
  out.append(svg("path", { d: `M${x(0)} ${y(0)}` + v.map((t, i) => `L${x(i).toFixed(1)} ${y(t).toFixed(1)}`).join("") + `L${x(v.length - 1)} ${y(0)}Z`, fill: "var(--cyan)", opacity: .14 }),
    svg("path", { d: "M" + v.map((t, i) => `${x(i).toFixed(1)} ${y(t).toFixed(1)}`).join("L"), fill: "none", stroke: "var(--cyan)", "stroke-width": 2, "stroke-linejoin": "round" }));
  if (v.length === 1) out.append(svg("circle", { cx: x(0), cy: y(v[0]), r: 4, fill: "var(--cyan)" }));
  const dot = svg("circle", { r: 4, fill: "var(--cyan)", stroke: "var(--panel)", "stroke-width": 2, visibility: "hidden" }); out.append(dot);
  out.onpointermove = e => { const b = out.getBoundingClientRect(), i = Math.max(0, Math.min(v.length - 1, Math.round(((e.clientX - b.left) / b.width * W - L) / (W - L) * (v.length - 1))));
    dot.setAttribute("cx", x(i)); dot.setAttribute("cy", y(v[i])); dot.setAttribute("visibility", "visible"); out.tip = [["Frame " + (i + 1), ms(v[i])]]; };
  out.onpointerleave = () => dot.setAttribute("visibility", "hidden");
  return out;
}

function flame(t) {
  const deep = Math.max(...t.spans.map(s => s[1]), 0) + 1;
  return el("div", { class: "flame", style: `height:${deep * 21 + 3}px` }, t.spans.map(([name, depth, at, length]) => {
    const width = 100 * length / t.ms;
    return el("i", { class: width < 5 && "small", style: `--c:${colour(name)};left:${100 * at / t.ms}%;width:calc(${width}% - 1px);top:${depth * 21 + 3}px`, tip: [[name, ms(length)], ["Begins after", ms(at)]] }, width >= 5 ? plain(name) : "");
  }));
}

function table(heads, rows) {
  return el("div", { class: "scroll scrolls" }, el("table", {}, el("thead", {}, el("tr", {}, heads.map((h, i) => el("th", { class: i && "n" }, h)))),
    el("tbody", {}, rows.map(r => el("tr", {}, r.map((c, i) => el("td", { class: i && "n" }, c)))))));
}

// ------------------------------------------------------------------ one scenario

let which = "usual";
function choose(s) {
  chosen = s;
  for (const b of document.querySelectorAll(".explorer .list button")) b.setAttribute("aria-pressed", b.dataset.id === s.id);
  document.querySelector(".explorer .one").replaceChildren(...one(s));
}
function one(s) {
  const f = s.frame, c = s.counters, facts = [["Mean", ms(f.mean_ms)], ["Usual (median)", ms(f.median_ms)], ["99 % are below", ms(f.p99_ms)], ["Longest", ms(f.worst_ms)], ["Stutters", num(f.hitches)], ["Held back by", heldBack(s)]];
  if (c.draws) facts.push(["Draws", `${num(c.draws)} (${num(c.draws_shadows)} for shadows)`], ["Triangles", `${num(c.triangles_m)} million`], ["Video memory", `${num(c.video_memory_mb)} MB`]);
  if (s.profile.scale < 0.9) facts.push(["While taken apart", ms(s.profile.frame_ms)]);
  facts.push(["Tiles", num(c.tiles)], ["Nodes", num(c.nodes)]);
  const picture = pictures[s.id], timeline = s.profile.timeline ?? {}, t = timeline[which] ?? Object.values(timeline)[0];
  const work = s.profile.cpu.filter(r => r.self_ms >= 0.0005 && !short(r.path).startsWith("Test")).sort((a, b) => b.self_ms - a.self_ms), most = work.slice(0, 12), gpu = steps(s);
  return [
    el("div", { class: "top" + (picture ? "" : " bare") }, picture && el("img", { src: picture, alt: s.name }), el("dl", { class: "numbers" }, facts.map(([a, b]) => [el("dt", {}, a), el("dd", {}, b)]))),
    el("div", {}, el("h3", {}, "Every frame"), samples(s)),
    t && el("div", {}, el("div", { class: "filter" }, el("h3", { style: "margin:0 auto 0 0" }, `Inside a frame of the main thread, ${ms(t.ms)}`),
      el("div", { class: "segments" }, ["usual", "slowest"].filter(k => timeline[k]).map(k => el("button", { "aria-pressed": String(k === which), onclick: () => { which = k; choose(s); } }, k === "usual" ? "A usual one" : "The slowest")))), flame(t)),
    el("div", { class: gpu.length ? "two" : "" },
      el("div", {}, el("h3", {}, "Main thread, by piece of work"), bars(most.map(r => ({ name: plain(r.path), note: short(r.path).split(":")[0], value: num(r.self_ms) + " ms", thin: true,
        stacks: [[{ ms: r.self_ms, c: colour(short(r.path)), tip: [[short(r.path), ms(r.self_ms)], ["With what it calls", ms(r.ms)], ["Longest", ms(r.worst_ms)], ["Calls per frame", num(r.calls)]] }]] })), { ticks: 2 })),
      gpu.length > 0 && el("div", {}, el("h3", {}, "Graphics card, by step"), pictureSums(gpu).length > 1 && el("p", { class: "note" }, pictureSums(gpu).map(([n, v]) => `${n}: ${ms(v)}`).join("; ") + "."), bars(gpu.slice(0, 12).map(g => ({ name: g.name, note: g.of, value: num(g.ms) + " ms", thin: true, stacks: [[{ ms: g.ms, c: "rgb(255 255 255 / .75)", tip: [[g.name, ms(g.ms)], ["Share", num(100 * g.ms / gpuOf(s), 0) + " %"]] }]] })), { ticks: 2 }))),
    el("details", {}, el("summary", {}, "As tables"), table(["Main thread", "own ms", "with calls ms", "95 % below", "longest", "calls"], s.profile.cpu.map(r => [[el("span", { class: "depth" }, "· ".repeat(r.path.split("/").length - 1)), short(r.path)], num(r.self_ms, 3), num(r.ms, 3), num(r.p95_ms, 3), num(r.worst_ms, 3), num(r.calls)])),
      s.profile.gpu.length > 0 && table(["Graphics card", "ms", "ms to prepare"], s.profile.gpu.map(r => [[el("span", { class: "depth" }, "· ".repeat(r.path.split("/").length - 1)), short(r.path)], num(r.ms, 3), num(r.cpu_ms, 3)]))),
  ].filter(Boolean);
}
function scenarios() {
  const list = el("div", { class: "list scrolls" });
  for (const [group, title] of Object.entries(GROUPS)) {
    const of = run.scenarios.filter(s => s.group === group);
    if (of.length) list.append(el("h3", {}, title), el("ul", { class: "rows" }, of.map(s => el("li", { style: s.frame.mean_ms > GOAL ? "--team:var(--amber)" : null },
      el("button", { "data-id": s.id, "aria-pressed": "false", onclick: () => choose(s) }, el("b", {}, s.name), el("span", { class: "num" }, num(s.frame.mean_ms) + " ms"), el("small", {}, changed(s.id + "/frame") ?? "Held back by " + heldBack(s)))))));
  }
  return el("div", { class: "glass" }, el("div", { class: "head" }, el("div", {}, el("h2", {}, "Every scenario"), el("p", {}, "An amber mark: longer than a sixtieth of a second."))), el("div", { class: "explorer" }, list, el("div", { class: "one" })));
}

// ------------------------------------------------------------------ effects, Sen, the start

function effects() {
  const list = [...run.effects].sort((a, b) => b.ms - a.ms);
  return panel("What each effect costs", `The time a frame gets shorter without it, in ${list[0].view}. The line shows how sure that is.`,
    bars(list.map(e => ({ name: e.name === "half the resolution" ? "half of the resolution" : e.name, value: [num(e.ms), el("small", {}, ` ± ${num(e.error_ms)} ms `), changed("effects/" + e.name)], at: Math.max(0, e.ms), error: e.error_ms,
      stacks: [[{ ms: Math.max(0, e.ms), c: "var(--drawing)", tip: [[e.name, `${num(e.ms)} ± ${ms(e.error_ms)}`], ["Graphics card", ms(e.gpu_ms)], ["Drawing commands", ms(e.cpu_ms)]] }]] }))));
}

function sen() {
  const s = run.sen, out = [], parts = r => [["Entities", "var(--entities)", r.entities_ms], ["Sen", "var(--sen)", r.sen_ms], ["Requests", "var(--cameras)", r.requests_ms]].map(([n, c, v]) => ({ ms: v, c, tip: [[n, ms(v)], ["Whole frame", ms(r.frame_ms)]] }));
  const three = [["Entities", "var(--entities)"], ["Sen", "var(--sen)"], ["Requests", "var(--cameras)"]];
  if (s.crowds) {
    const all = [s.idle, ...s.crowds];
    out.push(panel("Aircraft over Sen", `Published by ${s.host}, 20 updates per second each. What they take of a frame on the main thread.`, legend(three),
      bars(all.map(r => ({ name: r.aircraft ? `${r.aircraft} aircraft` : "none", stacks: [parts(r)], value: [num(1000 / r.frame_ms), el("small", {}, " fps "), changed(r.scenario + "/frame")] })), { goals: [GOAL] }),
      table(["Aircraft", "updates sent /s", "received /s", "µs each", "age of an update", "longest frame as they come"], all.map(r => [num(r.aircraft), num(r.updates_sent_per_s, 0), num(r.updates_per_s, 0), num(r.update_us), r.update_age_ms ? `${ms(r.update_age_ms.median)} (95 %: ${num(r.update_age_ms.p95)})` : "–", r.come_worst_ms ? ms(r.come_worst_ms) : "–"]))));
  }
  const right = [];
  if (s.calls) {
    const good = s.calls.filter(c => c.ms.median !== undefined);
    right.push(panel("How long an answer takes", "From the host's question until it has the answer. The bar ends at the median, the line at 95 %.",
      bars(good.map(c => ({ name: c.what, note: c.together === 1 ? "one at a time" : `${c.together} at a time`, stacks: [[{ ms: c.ms.median, c: "var(--sen)", tip: [["Median", ms(c.ms.median)], ["95 %", ms(c.ms.p95)], ["Longest", ms(c.ms.worst)], ["Asked", num(c.count)], ["Failed", num(c.failed)]] }]],
        at: (c.ms.median + c.ms.p95) / 2, error: (c.ms.p95 - c.ms.median) / 2, value: [ms(c.ms.median), el("small", {}, ` ${num(c.per_second, 0)} per s`)] })))));
  }
  const more = [s.standing && ["50 standing requests", s.standing], ...(s.views ?? []).map(v => [`${v.views} view${v.views > 1 ? "s" : ""} of a host`, v]), s.battle && ["Battle with effects", s.battle]].filter(Boolean);
  if (more.length) right.push(panel("Requests, views and a battle", "The whole frame, on the main thread.", legend(three),
    bars(more.map(([name, r]) => ({ name, value: [num(r.frame_ms), el("small", {}, " ms "), changed(r.scenario + "/frame")], stacks: [parts(r)] })))));
  return [...out, right.length > 1 ? el("div", { class: "two" }, right) : right];
}

function start() {
  const rows = [];
  let last = 0;
  for (const [name, at] of Object.entries(run.start.milestones).sort((a, b) => a[1] - b[1])) { rows.push([name, last, at]); last = at; }
  const max = last * 1.02;
  return panel("The start", `Milliseconds since Iris was started. The terrain is complete ${num(run.start.terrain_s)} s after the test asked for it.`,
    bars(rows.map(([name, from, to]) => ({ name, value: [num(to, 0), el("small", {}, " ms "), changed("start/" + name)], stacks: [[{ ms: from, c: "transparent" }, { ms: to - from, c: "var(--drawing)", tip: [[name, ms(to)], ["This step", ms(to - from)]] }]] })), { max }));
}

// ------------------------------------------------------------------ comparison, all numbers

function comparison() {
  if (!before) return panel("Compare with another run", "Choose the run.json of another run at the top right, or drop it on this page. The next run on this computer compares itself with this one.");
  const list = Object.entries(changes).sort((a, b) => (b[1].worse - a[1].worse) || Math.abs(b[1].change) - Math.abs(a[1].change)), worse = list.filter(x => x[1].worse).length;
  const other = ["graphics_card", "processor", "window", "scale_3d", "tileset"].filter(k => before.computer[k] !== run.computer[k]);
  const common = Object.keys(run.metrics).filter(k => before.metrics[k]).length;
  const body = [];
  if (other.length) body.push(el("p", { class: "problem", style: "padding-bottom:10px" }, `Not the same conditions: ${other.map(k => `${k.replace("_", " ")} ${before.computer[k]} then, ${run.computer[k]} now`).join("; ")}.`));
  if (run.run.quick) body.push(el("p", { class: "note", style: "padding-bottom:10px" }, "These were quick runs of a few frames: many of these changes are chance."));
  if (list.length) {
    let kind = "all";
    const holder = el("div"), show = () => holder.replaceChildren(table(["", "before", "now", "change"], list.filter(x => kind === "all" || x[1].worse === (kind === "worse")).map(([k, c]) => [k.replaceAll("/", " · "), `${num(c.before)} ${c.unit}`, `${num(c.now)} ${c.unit}`, changed(k)])));
    const buttons = el("div", { class: "segments" }, [["all", `All ${list.length}`], ["worse", `${worse} worse`], ["better", `${list.length - worse} better`]].map(([k, t]) => el("button", { "aria-pressed": String(k === kind), onclick: e => { kind = k; for (const b of buttons.children) b.setAttribute("aria-pressed", b === e.target); show(); } }, t)));
    show();
    body.push(el("div", { class: "filter" }, buttons), holder);
  }
  const line = list.length ? `${list.length} of ${common} numbers changed by more than chance: ${worse} worse, ${list.length - worse} better.` : `None of the ${common} numbers changed by more than chance.`;
  return panel(`Compared with ${before.run.when} ${before.run.label || ""}`, line + (before.run.iris !== run.run.iris ? ` Iris ${before.run.iris} then, ${run.run.iris} now.` : ""), body);
}

function numbers() {
  const input = el("input", { type: "search", placeholder: "Find a number, such as street 1 or Entities", "aria-label": "Find a number" }), holder = el("div");
  const show = () => { const words = input.value.toLowerCase().split(/\s+/); holder.replaceChildren(table(["Number", "value", ...(before ? ["before", ""] : [])], Object.entries(run.metrics).filter(([k]) => words.every(w => k.toLowerCase().includes(w)))
    .map(([k, m]) => [k.replaceAll("/", " · "), `${num(m.value)} ${m.unit}`, ...(before ? [before.metrics[k] ? num(before.metrics[k].value) : "–", changed(k)] : [])]))); };
  input.oninput = show; show();
  const save = () => { const a = el("a", { href: URL.createObjectURL(new Blob([JSON.stringify(run)], { type: "application/json" })), download: `iris-performance-${run.run.when.replace(/[ :]/g, "-")}.json` }); a.click(); };
  return panel("All numbers", "Everything that runs are compared by.", el("div", { class: "filter" }, input, el("button", { onclick: save }, "Save this run (.json)")), holder);
}

// ------------------------------------------------------------------ the page

function draw() {
  changes = before ? compare(run, before) : {};
  const sections = [["top", "Summary", () => [...top_().childNodes, findings()].filter(Boolean)], ["frames", "Frames", () => [frames()]], ["comparison", "Comparison", () => [comparison()]], ["scenarios", "Scenarios", () => [scenarios()]],
    run.effects.length && ["effects", "Effects", () => [effects()]], run.sen.idle && ["sen", "Sen", () => sen().flat()], ["start", "Start", () => [start()]], ["numbers", "Numbers", () => [numbers()]]].filter(Boolean);
  document.getElementById("page").replaceChildren(...sections.map(([id, , make]) => el("section", { id }, make())));
  document.getElementById("sections").replaceChildren(...sections.map(([id, name]) => el("a", { href: "#" + id }, name)));
  if (run.scenarios.length) choose(chosen ?? slowest);
  const seen = new IntersectionObserver(list => { for (const e of list) if (e.isIntersecting) for (const a of document.querySelectorAll("#sections a")) a.setAttribute("aria-current", a.hash === "#" + e.target.id); }, { rootMargin: "-20% 0px -75%" });
  document.querySelectorAll("main section").forEach(s => seen.observe(s));
}
async function load(file) {
  try {
    const other = JSON.parse(await file.text());
    if (other.schema !== run.schema) throw 0;
    before = other; draw(); document.getElementById("comparison").scrollIntoView();
  } catch { document.querySelector("#comparison .head p").textContent = `${file.name} is not a run of the performance test (run.json).`; document.getElementById("comparison").scrollIntoView(); }
}
document.getElementById("file").onchange = e => { if (e.target.files[0]) load(e.target.files[0]); e.target.value = ""; };
addEventListener("dragover", e => { e.preventDefault(); document.body.classList.add("drop"); });
addEventListener("dragleave", e => { if (!e.relatedTarget) document.body.classList.remove("drop"); });
addEventListener("drop", e => { e.preventDefault(); document.body.classList.remove("drop"); if (e.dataTransfer.files[0]) load(e.dataTransfer.files[0]); });

const tip = document.getElementById("tip");
addEventListener("pointermove", e => {
  let t = e.target;
  while (t && !t.tip) t = t.parentNode;
  tip.hidden = !Array.isArray(t?.tip);
  if (tip.hidden) return;
  tip.replaceChildren(...t.tip.map(([a, b], i) => el(i ? "div" : "b", {}, b ? `${a}: ${b}` : a)));
  tip.style.left = Math.min(e.clientX + 14, innerWidth - tip.offsetWidth - 8) + "px";
  tip.style.top = (e.clientY + 18 + tip.offsetHeight > innerHeight ? e.clientY - tip.offsetHeight - 10 : e.clientY + 18) + "px";
}, { passive: true });
document.title = `Iris performance ${run.run.when} ${run.run.label}`.trim();
const backdrop = Object.values(pictures)[0];
if (backdrop) { const sky = document.getElementById("sky"); sky.classList.add("picture"); sky.style.backgroundImage = `url(${backdrop})`; }
draw();
