// Skills, XP and perks: a quiet note when XP comes in, the card on Progress and the skill tree.
// Progress is information, not a reward (docs/research/ux). Mirrors ios/Intuye/Features/Skills. Server: backend/app/skills.
import { h, icon, svg } from "./dom.js";
import { holdToTalk, spinner, tintChip } from "./components.js";
import { Screen, navButton } from "./screens/base.js";
import { Voice } from "./voice.js";

export const SKILL_ICON = { say: "say", scenes: "scenes", words: "cards", sounds: "ear", grammar: "book" };
export const PERK_ICON = {
  try_first: "eye", echo: "repeat", less_english: "globe",
  curveball: "shuffle", no_subtitles: "eye-off", role_swap: "swap",
  bigger_batch: "cards", cloze: "gap", speed_round: "timer",
  strict_ear: "target", minimal_pairs: "pair", twisters: "spiral",
  pattern_spotter: "sparkles", pop_quiz: "quiz", no_choices: "pen",
};
const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;

/** The learner's skills, loaded from GET /v1/skills and refreshed whenever XP comes in. */
export class SkillStore {
  constructor(app) { this.app = app; this.state = null; this.listeners = new Set(); }
  on(fn) { this.listeners.add(fn); return () => this.listeners.delete(fn); }
  set(state) { this.state = state; for (const fn of this.listeners) fn(state); }
  async load() { try { this.set(await this.app.api.skills()); } catch { /* shown where it matters */ } return this.state; }
  mode(id) { return Boolean(this.state?.modes?.[id]); }
  skill(id) { return this.state?.skills?.find((s) => s.id === id) ?? { id, name: id, level: 1, xp: 0, into: 0, needed: 40 }; }
  perks(skill) { return (this.state?.perks || []).filter((p) => p.skill === skill); }
}

/** What a piece of XP says in one line: "+10 Say", "Say level 3", or "Level 4 · new perk point". */
export function xpLine(xp, name) {
  if (xp.character_up) return `Level ${xp.character_level}, new perk point`;
  if (xp.level_up) return `${name} level ${xp.level}`;
  return `+${xp.gained} ${name}`;
}

/** A small note at the top of the screen when XP comes in. Nothing to dismiss, nothing in the way. */
export function noteXp(app, xp) {
  if (!xp?.gained) return;
  const name = app.skills.skill(xp.skill).name;
  const n = h("div", { class: `xp-note glass k-${xp.skill}`, role: "status" }, h("span", { class: "kdot", "aria-hidden": "true" }), xpLine(xp, name));
  app.root.querySelectorAll(".xp-note").forEach((x) => x.remove());
  app.root.append(n);
  setTimeout(() => n.remove(), 2300);
  app.skills.load();
}

function ring(fraction) {
  const r = 26, len = 2 * Math.PI * r;
  return svg("svg", { viewBox: "0 0 60 60", "aria-hidden": "true" },
    svg("circle", { cx: 30, cy: 30, r, fill: "none", stroke: "var(--lc-sunken)", "stroke-width": 5 }),
    svg("circle", { cx: 30, cy: 30, r, fill: "none", stroke: "var(--lc-accent)", "stroke-width": 5, "stroke-linecap": "round",
      "stroke-dasharray": `${Math.max(0.02, fraction) * len} ${len}` }));
}

export function bar(into, needed, tint = null, label = "Progress") {
  const w = needed ? Math.min(100, (into / needed) * 100) : 100;
  return h("div", { class: `xpbar${tint ? ` k-${tint}` : ""}`, role: "progressbar", "aria-label": label,
    "aria-valuemin": "0", "aria-valuemax": String(needed || into), "aria-valuenow": String(into) },
    h("i", { style: `width:${w}%` }));
}

/** Top of Progress: overall level, the five skills, and what you've done. */
export function characterCard(app) {
  const s = app.skills.state;
  if (!s) return null;
  const c = s.character, u = s.usage;
  return h("div", { class: "card" },
    h("div", { class: "hero" },
      h("div", { class: "lvl-ring" }, ring(c.needed ? c.into / c.needed : 1), h("b", {}, String(c.level))),
      h("div", { style: "flex:1;min-width:0" },
        h("h3", {}, `Level ${c.level}`),
        h("p", { class: "meta" }, c.perk_points ? `${plural(c.perk_points, "perk point", "perk points")} to spend` : `${c.needed - c.into} XP to level ${c.level + 1}`))),
    h("div", { class: "skill-rows" }, s.skills.map((k) => h("div", { class: `skill-row k-${k.id}` },
      h("div", { class: "name" }, h("span", { class: "kdot", "aria-hidden": "true" }), k.name, h("span", { class: "lv" }, k.needed ? `Level ${k.level}` : "Max")),
      bar(k.into, k.needed, k.id, `${k.name} XP`)))),
    h("div", { class: "usage" },
      [[u.sentences, "said"], [u.scenes, "scenes"], [u.reviews, "reviews"], [u.drills, "drills"]].map(([n, l]) => h("div", {}, h("b", {}, String(n)), h("span", {}, l)))),
    h("button", { class: "btn subtle", type: "button", onclick: () => app.openSkillTree() }, "Skill tree"));
}

// ---------- the skill tree

const SKILL_ORDER = ["say", "scenes", "words", "sounds", "grammar"];

export class SkillTree extends Screen {
  constructor(app, skill = null) { super(app); this.title = "Skill tree"; this.large = false; this.skill = skill || "say"; }
  async load() { await this.app.skills.load(); }
  navRight() { return [navButton("", () => this.app.present(new HowSkillsWork(this.app), "medium"), { iconName: "info", aria: "How skills work" })]; }

  content() {
    const s = this.app.skills.state;
    if (!s) return this.loaded ? [] : [spinner()];
    const c = s.character;
    return [
      h("p", { class: "meta", style: "margin:2px 4px 10px" }, `Level ${c.level}, ${c.perk_points ? `${plural(c.perk_points, "perk point", "perk points")} to spend` : "no perk points"}`),
      h("div", { class: "segmented skills", role: "tablist" }, SKILL_ORDER.map((id) => s.skills.find((k) => k.id === id)).filter(Boolean).map((k) => h("button", {
        class: k.id === this.skill ? "on" : "", type: "button", role: "tab", "aria-selected": String(k.id === this.skill),
        onclick: () => { this.skill = k.id; this.update(); } }, k.name))),
      this.tree(),
      h("div", { class: "group" }, this.app.skills.perks(this.skill).map((p) => this.perkRow(p))),
    ];
  }

  tree() {
    const k = this.app.skills.skill(this.skill);
    const perks = this.app.skills.perks(this.skill);
    const root = perks.find((p) => !p.requires);
    const kids = perks.filter((p) => root && p.requires === root.id);
    const W = 320, H = 236, base = [160, 196];
    const pos = root ? { [root.id]: [160, 120] } : {};
    kids.forEach((p, i) => { pos[p.id] = [i === 0 ? 76 : 244, 44]; });
    const link = (a, b, lit) => svg("line", { x1: a[0], y1: a[1], x2: b[0], y2: b[1], class: `link${lit ? " lit" : ""}` });
    const g = svg("svg", { viewBox: `0 0 ${W} ${H}`, role: "group", "aria-label": `${k.name} skill tree, level ${k.level}` });
    if (root) g.append(link(base, pos[root.id], root.state === "unlocked"));
    for (const p of kids) g.append(link(pos[root.id], pos[p.id], p.state === "unlocked"));
    g.append(this.node({ id: "root", state: "root" }, base, 20, String(k.level)));
    for (const p of perks) if (pos[p.id]) g.append(this.node(p, pos[p.id], 18, null));
    return h("div", { class: `card tree k-${this.skill}` }, g);
  }

  node(p, [x, y], r, text) {
    const cls = p.state === "root" ? "root" : `${p.state}${p.state === "unlocked" && !p.enabled ? " off" : ""}`;
    const n = svg("g", { class: `node ${cls}`, tabindex: p.state === "root" ? "-1" : "0", role: p.state === "root" ? "presentation" : "button",
      "aria-label": p.state === "root" ? "" : `${p.name}, ${stateLabel(p)}` });
    n.append(svg("circle", { cx: x, cy: y, r }));
    if (text) { const t = svg("text", { x, y, class: "glyph" }); t.textContent = text; n.append(t); }
    else {
      const color = p.state === "unlocked" && p.enabled ? "var(--lc-on-tint)" : p.state === "locked" ? "var(--lc-text-tertiary)" : "var(--k)";
      n.append(svg("use", { href: `#i-${p.state === "locked" ? "lock" : PERK_ICON[p.id]}`, x: x - 9, y: y - 9, width: 18, height: 18, style: `color:${color}` }));
      const label = svg("text", { x, y: y + r + 14, class: "label" }); label.textContent = p.name; n.append(label);
      const open = () => this.app.present(new PerkSheet(this.app, p.id, () => this.update()), "medium");
      n.addEventListener("click", open);
      n.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); open(); } });
    }
    return n;
  }

  perkRow(p) {
    return h("button", { class: `row perk-row k-${p.skill}`, type: "button", onclick: () => this.app.present(new PerkSheet(this.app, p.id, () => this.update()), "medium") },
      h("span", { class: "grow" }, p.name),
      h("span", { class: `perk-state${p.state === "unlocked" && p.enabled ? " on" : ""}` }, stateLabel(p)),
      icon("chevron", "chev"));
  }
}

function stateLabel(p) {
  if (p.state === "unlocked") return p.enabled ? "On" : "Off";
  if (p.state === "available") return "Ready";
  return `Level ${p.level}`;
}

class HowSkillsWork extends Screen {
  constructor(app) { super(app); this.title = "Skills"; this.large = false; }
  navRight() { return [navButton("Done", () => this.app.dismiss(this), { strong: true })]; }
  content() {
    return [h("div", { class: "group" },
      h("div", { class: "row" }, h("span", { class: "grow" }, "Skills grow as you use them.")),
      h("div", { class: "row" }, h("span", { class: "grow" }, "Each new level gives a perk point.")),
      h("div", { class: "row" }, h("span", { class: "grow" }, "Perks are practice modes you can switch off.")),
      h("div", { class: "row" }, h("span", { class: "grow" }, "Nothing is ever lost.")))];
  }
}

/** One perk: what it does, what it needs, unlock it or switch it on and off. */
export class PerkSheet extends Screen {
  constructor(app, perkId, onChange) { super(app); this.perkId = perkId; this.onChange = onChange; this.large = false; this.title = ""; this.busy = false; }
  get perk() { return this.app.skills.state?.perks.find((p) => p.id === this.perkId); }
  navRight() { return [navButton("Done", () => this.app.dismiss(this), { strong: true })]; }

  content() {
    const p = this.perk;
    if (!p) return [];
    const skill = this.app.skills.skill(p.skill);
    const points = this.app.skills.state.character.perk_points;
    const parent = p.requires ? this.app.skills.state.perks.find((x) => x.id === p.requires) : null;
    const out = [h("div", { class: `perk-head k-${p.skill}` }, h("span", { class: `tile${p.state === "locked" ? " locked" : ""}` }, icon(p.state === "locked" ? "lock" : PERK_ICON[p.id])),
      h("div", {}, h("h1", { class: "title1" }, p.name), h("p", { class: "meta" }, `${skill.name}, level ${p.level}`))),
      h("p", { class: "body" }, p.about)];
    if (p.state === "locked") {
      const needs = [skill.level < p.level ? `${skill.name} level ${p.level}` : null, parent && parent.state !== "unlocked" ? parent.name : null].filter(Boolean);
      out.push(h("p", { class: "meta", style: "margin-top:12px" }, `Needs ${needs.join(" and ")}`));
    } else if (p.state === "available") {
      out.push(h("button", { class: "btn", type: "button", disabled: this.busy || points < 1, onclick: () => this.unlock() },
        points < 1 ? "No perk points yet" : "Unlock"));
      out.push(h("p", { class: "meta", style: "margin-top:8px;text-align:center" }, points < 1 ? "One comes with each new level." : `Uses 1 of ${plural(points, "point", "points")}`));
    } else {
      const sw = h("input", { type: "checkbox", class: "switch", checked: p.enabled, "aria-label": `${p.name} on` });
      sw.addEventListener("change", () => this.toggle(sw.checked));
      out.push(h("div", { class: "group", style: "margin-top:14px" }, h("label", { class: "row" }, h("span", { class: "grow" }, "On"), sw)));
      const go = this.app.perkPlace(p.id);
      if (go) out.push(h("button", { class: "btn subtle", type: "button", onclick: () => { this.app.dismiss(this); go(); } }, "Try it"));
    }
    return out;
  }

  async unlock() {
    this.busy = true; this.update();
    try {
      this.app.skills.set(await this.api.unlockPerk(this.perkId));
      this.app.toast(`${this.perk.name} unlocked`);
    } catch (e) { this.error = e.message; }
    this.busy = false; this.update(); this.onChange?.();
  }

  async toggle(on) {
    try { this.app.skills.set(await this.api.setPerk(this.perkId, on)); } catch (e) { this.error = e.message; }
    this.update(); this.onChange?.();
  }
}

// ---------- Sound gym (Minimal pairs and Tongue twisters perks)

export class SoundGym extends Screen {
  constructor(app, mode = "pairs") { super(app); this.mode = mode; this.title = "Sound gym"; this.large = false; this.i = 0; this.result = null; this.target = null; }
  async load() {
    this.pairs = this.app.skills.mode("minimal_pairs") ? (await this.api.pairs()).pairs : [];
    this.twisters = this.app.skills.mode("twisters") ? (await this.api.twisters()).twisters : [];
    if (this.mode === "pairs" && !this.pairs.length) this.mode = "twisters";
  }

  content() {
    if (!this.loaded) return [spinner()];
    const tabs = h("div", { class: "segmented", style: "margin:4px 0 14px" },
      [["pairs", "Minimal pairs", this.pairs?.length], ["twisters", "Tongue twisters", this.twisters?.length]].map(([id, label, n]) =>
        h("button", { type: "button", class: this.mode === id ? "on" : "", disabled: !n, onclick: () => { this.mode = id; this.i = 0; this.result = null; this.update(); } }, label)));
    const list = this.mode === "pairs" ? this.pairs : this.twisters;
    if (!list?.length) return [tabs, h("p", { class: "empty" }, "Unlock this in the Sounds tree.")];
    const item = list[this.i % list.length];
    if (this.mode === "pairs") this.target ??= Math.random() < 0.5 ? item.a : item.b;
    const say = this.mode === "pairs" ? this.target : item.target;
    const card = this.mode === "pairs"
      ? h("div", { class: "card practice-card" }, tintChip("rose", item.differs),
        h("div", { style: "display:flex;gap:10px;justify-content:center;margin:14px 0" }, [item.a, item.b].map((w) =>
          h("button", { class: "btn inline subtle tgt", type: "button", style: "font-size:24px;min-height:56px;padding:0 20px", onclick: () => Voice.say(w, this.app.tts) }, w))),
        h("p", { class: "meta" }, "Say"), h("p", { class: "tgt practice-tgt" }, say))
      : h("div", { class: "card practice-card" }, h("p", { class: "tgt practice-tgt" }, item.target), h("p", { class: "meta" }, item.en),
        h("div", { style: "display:flex;gap:8px;justify-content:center;margin-top:8px" },
          h("button", { class: "btn inline subtle", type: "button", onclick: () => Voice.say(item.target, this.app.tts) }, icon("speaker"), "Listen"),
          h("button", { class: "btn inline subtle", type: "button", onclick: () => Voice.say(item.target, this.app.tts, { slow: true }) }, icon("tilde"), "Slow")));
    const out = [tabs, card];
    if (this.result) {
      out.push(h("div", { class: "card k-sounds" }, h("div", { class: "split" }, h("h3", {}, this.result.ok ? "Sounded right" : "Close"),
        h("span", { class: "score" }, `${Math.round(this.result.score * 100)}%`)),
        h("div", { class: "practice-words", style: "margin-top:10px" }, this.result.words.map((w) => h("span", { class: `pw${w.ok ? " ok" : " miss"}` }, w.word,
          h("small", {}, w.phonemes.map((p) => (p.ok ? p.p : `[${p.p}]`)).join(""))))),
        ...this.result.tips.map((t) => h("p", { class: "meta", style: "margin-top:6px" }, t))));
    }
    out.push(h("div", { class: "practice-mic" }, holdToTalk({ label: "Hold to say it",
      onBegin: () => this.app.holdBegin(this.app.stt(true)).catch(() => {}),
      onEnd: async () => { const t = await this.app.holdEnd(); if (t) this.check(say, t); } })));
    out.push(h("button", { class: "btn subtle", type: "button", onclick: () => { this.i += 1; this.result = null; this.target = null; this.update(); } }, "Next"));
    return out;
  }

  async check(expected, heard) {
    try { this.result = await this.api.practiceCompare(expected, heard); } catch (e) { this.error = e.message; }
    this.update();
  }
}
