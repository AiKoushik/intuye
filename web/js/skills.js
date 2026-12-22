// Skills, XP and perks: the character sheet, celebrations and the constellation skill tree.
// Mirrors ios/Intuye/Features/Skills. Server side: backend/app/skills.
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
const CONFETTI = ["sea", "plum", "sand", "rose", "sage"];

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

/** "+10 Say XP", then the level-up moment when a skill or the character levels up. */
export function celebrate(app, xp) {
  const name = app.skills.skill(xp.skill).name;
  const t = h("div", { class: `xp-toast k-${xp.skill}`, role: "status" }, icon("star-fill"), `+${xp.gained} ${name} XP`);
  app.root.querySelectorAll(".xp-toast").forEach((n) => n.remove());
  app.root.append(t);
  setTimeout(() => t.remove(), 2400);
  app.skills.load().then(() => { if (xp.level_up || xp.character_up) levelUp(app, xp); });
}

export function levelUp(app, xp) {
  const skill = app.skills.skill(xp.skill);
  const c = app.skills.state?.character;
  const char = Boolean(xp.character_up);
  const next = app.skills.perks(xp.skill).find((p) => p.state === "locked" && p.level > skill.level - 1);
  const layer = h("div", { class: `levelup k-${xp.skill}`, role: "dialog", "aria-modal": "true", "aria-label": "Level up" },
    h("div", { class: "burst", "aria-hidden": "true" }),
    h("div", { class: "medal", "aria-hidden": "true" }, String(char ? xp.character_level : xp.level)),
    h("h2", {}, char ? `Level ${xp.character_level}!` : `${skill.name} level ${xp.level}`),
    h("p", {}, char
      ? `You earned a perk point${c?.perk_points > 1 ? ` (${c.perk_points} to spend)` : ""}. Spend it on a new way to practise.`
      : next ? `${next.name} opens at ${skill.name} level ${next.level}.` : `Your ${skill.name} keeps growing.`),
    char || app.skills.perks(xp.skill).some((p) => p.state === "available")
      ? h("button", { class: "btn k", type: "button", onclick: () => { layer.remove(); app.openSkillTree(xp.skill); } }, "Open the skill tree") : null,
    h("button", { class: "btn subtle", type: "button", onclick: () => layer.remove() }, "Keep going"));
  for (let i = 0; i < 36; i++) {
    const k = CONFETTI[i % CONFETTI.length];
    layer.append(h("i", { class: "confetti", "aria-hidden": "true",
      style: `left:${(i * 37) % 100}%;background:var(--lc-${k}-vivid);animation-delay:${(i % 9) * 0.08}s;transform:rotate(${i * 23}deg)` }));
  }
  app.root.append(layer);
  layer.querySelector(".btn")?.focus();
}

/** Level and perk points, for Today's title row. */
export function xpBadge(app) {
  const c = app.skills.state?.character;
  if (!c) return null;
  return h("button", { class: "xp-badge", type: "button", onclick: () => app.openSkillTree(),
    "aria-label": `Level ${c.level}${c.perk_points ? `, ${c.perk_points} perk ${c.perk_points === 1 ? "point" : "points"} to spend` : ""}. Open the skill tree` },
    h("span", { class: "lv" }, String(c.level)), `${c.xp} XP`, c.perk_points ? h("span", { class: "pts" }, `+${c.perk_points}`) : null);
}

function ring(fraction, tint = "xp") {
  const r = 31, len = 2 * Math.PI * r;
  return svg("svg", { viewBox: "0 0 72 72", "aria-hidden": "true" },
    svg("circle", { cx: 36, cy: 36, r, fill: "none", stroke: "var(--lc-sunken)", "stroke-width": 8 }),
    svg("circle", { cx: 36, cy: 36, r, fill: "none", stroke: `var(--lc-${tint})`, "stroke-width": 8, "stroke-linecap": "round",
      "stroke-dasharray": `${Math.max(0.02, fraction) * len} ${len}` }));
}

export function bar(into, needed, tint = null) {
  const w = needed ? Math.min(100, (into / needed) * 100) : 100;
  return h("div", { class: `xpbar${tint ? ` k-${tint}` : ""}`, role: "progressbar", "aria-valuemin": "0", "aria-valuemax": String(needed || into), "aria-valuenow": String(into) },
    h("i", { style: `width:${w}%` }));
}

/** The character sheet at the top of Progress: level, XP to the next, perk points, five skills, and what you've done. */
export function characterCard(app) {
  const s = app.skills.state;
  if (!s) return null;
  const c = s.character, u = s.usage;
  return h("div", { class: "card" },
    h("div", { class: "hero" },
      h("div", { class: "lvl-ring" }, ring(c.needed ? c.into / c.needed : 1), h("b", {}, String(c.level))),
      h("div", { style: "flex:1;min-width:0" },
        h("h3", {}, `Level ${c.level}`),
        h("p", { class: "meta" }, `${c.needed - c.into} XP to level ${c.level + 1} · ${c.xp_this_week} XP this week`),
        c.perk_points ? h("span", { class: "points glow" }, icon("star-fill"), `${c.perk_points} perk ${c.perk_points === 1 ? "point" : "points"} to spend`) : null)),
    h("div", { class: "skill-rows" }, s.skills.map((k) => h("div", { class: `skill-row k-${k.id}` },
      h("span", { class: "gem", "aria-hidden": "true" }, String(k.level)),
      h("div", {}, h("div", { class: "name" }, k.name, h("span", {}, k.needed ? `${k.into} / ${k.needed}` : "Max")), bar(k.into, k.needed, k.id))))),
    h("div", { class: "usage" },
      [[u.sentences, "said"], [u.scenes, "scenes"], [u.reviews, "reviews"], [u.drills, "drills"]].map(([n, l]) => h("div", {}, h("b", {}, String(n)), h("span", {}, l)))),
    h("button", { class: "btn", type: "button", onclick: () => app.openSkillTree() }, icon("tree"), "Open the skill tree"));
}

// ---------- the skill tree

/** Seeded so each skill's sky keeps its stars. */
function rand(seed) { let x = seed; return () => { x = (x * 16807) % 2147483647; return (x - 1) / 2147483646; }; }

export class SkillTree extends Screen {
  constructor(app, skill = null) { super(app); this.title = "Skill tree"; this.large = false; this.skill = skill || "say"; }
  ambient() { return null; }
  async load() { await this.app.skills.load(); }
  navRight() { return [navButton("", () => this.app.present(new HowSkillsWork(this.app), "medium"), { iconName: "quiz", aria: "How skills work" })]; }

  content() {
    const s = this.app.skills.state;
    if (!s) return this.loaded ? [] : [spinner()];
    const c = s.character;
    return [
      h("div", { class: "split", style: "margin:2px 2px 12px" },
        h("div", {}, h("h1", { class: "title1" }, "Skill tree"),
          h("p", { class: "meta" }, `Level ${c.level} · ${c.perk_points ? `${c.perk_points} perk ${c.perk_points === 1 ? "point" : "points"} to spend` : "No perk points right now"}`)),
        xpBadge(this.app)),
      h("div", { class: "skill-pick", role: "tablist" }, s.skills.map((k) => h("button", {
        class: `k-${k.id}${k.id === this.skill ? " on" : ""}`, type: "button", role: "tab", "aria-selected": String(k.id === this.skill),
        onclick: () => { this.skill = k.id; this.update(); } }, h("i", {}, String(k.level)), k.name))),
      this.sky(),
      ...this.app.skills.perks(this.skill).map((p) => this.perkRow(p)),
    ];
  }

  sky() {
    const k = this.app.skills.skill(this.skill);
    const perks = this.app.skills.perks(this.skill);
    const root = perks.find((p) => !p.requires);
    const kids = perks.filter((p) => p.requires === root?.id);
    const W = 340, H = 357;
    const pos = { [root?.id]: [170, 196] };
    kids.forEach((p, i) => { pos[p.id] = [i === 0 ? 80 : 260, 104]; });
    const R = rand(97 + SKILL_ORDER.indexOf(this.skill) * 131);
    const stars = Array.from({ length: 46 }, (_, i) => svg("circle", { cx: (R() * W).toFixed(1), cy: (R() * H * 0.8).toFixed(1),
      r: (0.6 + R() * 1.3).toFixed(2), class: `star-bg${i % 4 === 0 ? " twinkle" : ""}`, style: `animation-delay:${(R() * 3).toFixed(2)}s` }));
    const link = (a, b, lit) => svg("line", { x1: a[0], y1: a[1], x2: b[0], y2: b[1], class: `link${lit ? " lit" : ""}` });
    const g = svg("svg", { viewBox: `0 0 ${W} ${H}`, role: "img", "aria-label": `${k.name} constellation: level ${k.level}` }, ...stars);
    const rootPos = [170, 300];
    if (root) g.append(link(rootPos, pos[root.id], root.state === "unlocked"));
    for (const p of kids) g.append(link(pos[root.id], pos[p.id], p.state === "unlocked"));
    g.append(this.node({ id: "root", state: "root" }, rootPos, 34, String(k.level), null));
    for (const p of perks) if (pos[p.id]) g.append(this.node(p, pos[p.id], 26, null, PERK_ICON[p.id]));
    return h("div", { class: `sky k-${this.skill}` }, g,
      h("div", { class: "sky-caption" }, h("div", {}, h("b", {}, k.name), h("span", {}, k.about)),
        h("div", { style: "text-align:right" }, h("b", {}, `Lv ${k.level}`), h("span", {}, k.needed ? `${k.into} / ${k.needed} XP` : "Max level"))));
  }

  node(p, [x, y], r, text, iconName) {
    const cls = p.state === "root" ? "root" : `${p.state}${p.state === "unlocked" && !p.enabled ? " off" : ""}`;
    const n = svg("g", { class: `node ${cls}`, tabindex: p.state === "root" ? "-1" : "0", role: p.state === "root" ? "presentation" : "button",
      "aria-label": p.state === "root" ? "" : `${p.name}, ${p.state === "unlocked" ? (p.enabled ? "on" : "off") : p.state === "available" ? "ready to unlock" : `needs level ${p.level}`}` });
    if (p.state === "available") n.append(svg("circle", { cx: x, cy: y, r, class: "halo" }));
    n.append(svg("circle", { cx: x, cy: y, r, class: "body" }));
    if (text) { const t = svg("text", { x, y, class: "glyph" }); t.textContent = text; n.append(t); }
    if (iconName) {
      const color = p.state === "unlocked" ? "var(--lc-on-vivid)" : p.state === "available" ? "var(--k-fg)" : "var(--lc-text-tertiary)";
      const u = svg("use", { href: `#i-${p.state === "locked" ? "lock" : iconName}`, x: x - 12, y: y - 12, width: 24, height: 24, style: `color:${color}` });
      n.append(u);
    }
    if (p.name) {
      const label = svg("text", { x, y: y + r + 16, class: "label" }); label.textContent = p.name; n.append(label);
      if (p.state === "locked") { const lv = svg("text", { x, y: y + r + 31, style: "font-size:11px" }); lv.textContent = `Level ${p.level}`; n.append(lv); }
    }
    if (p.state !== "root") {
      const open = () => this.app.present(new PerkSheet(this.app, p.id, () => this.update()), "medium");
      n.addEventListener("click", open);
      n.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); open(); } });
    }
    return n;
  }

  perkRow(p) {
    const state = p.state === "unlocked" ? (p.enabled ? "On" : "Off") : p.state === "available" ? "Ready to unlock" : `Needs level ${p.level}`;
    return h("button", { class: `card tap k-${p.skill}`, type: "button", onclick: () => this.app.present(new PerkSheet(this.app, p.id, () => this.update()), "medium") },
      h("div", { class: "lead" }, h("span", { class: "tile", style: `background:${p.state === "locked" ? "var(--lc-sunken)" : "var(--k-bg)"};color:${p.state === "locked" ? "var(--lc-text-tertiary)" : "var(--k-fg)"}` },
        icon(p.state === "locked" ? "lock" : PERK_ICON[p.id])),
        h("div", { style: "flex:1;min-width:0" }, h("h3", {}, p.name), h("p", { class: "meta" }, p.about)),
        h("span", { class: "perk-chip" }, state)));
  }
}
const SKILL_ORDER = ["say", "scenes", "words", "sounds", "grammar"];

class HowSkillsWork extends Screen {
  constructor(app) { super(app); this.title = "How skills work"; this.large = false; }
  navRight() { return [navButton("Done", () => this.app.dismiss(this), { strong: true })]; }
  content() {
    return [h("div", { class: "card" },
      h("p", { class: "body" }, "Every skill grows as you use it. Saying things grows Say, preparing and rehearsing grows Scenes, reviews grow Words, drills grow Sounds and lessons grow Grammar."),
      h("p", { class: "body", style: "margin-top:10px" }, "Each time your overall level goes up you get a perk point. Perks add new ways to practise, and you can switch any of them off again."),
      h("p", { class: "body", style: "margin-top:10px" }, "Nothing is ever taken away. There are no streaks to lose and no hearts to run out of."))];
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
    const out = [h("div", { class: `perk-head k-${p.skill}` }, h("span", { class: `gem${p.state === "locked" ? " locked" : ""}` }, icon(p.state === "locked" ? "lock" : PERK_ICON[p.id])),
      h("div", {}, h("h1", { class: "title1" }, p.name), h("p", { class: "meta" }, `${skill.name} perk · level ${p.level}`))),
      h("p", { class: "body" }, p.about)];
    if (p.state === "locked") {
      const needs = [skill.level < p.level ? `${skill.name} level ${p.level} (you're on ${skill.level})` : null,
        parent && parent.state !== "unlocked" ? parent.name : null].filter(Boolean);
      out.push(h("div", { class: "card", style: "margin-top:14px" }, h("h3", {}, "Needs"), h("p", { class: "meta" }, needs.join(" and "))));
    } else if (p.state === "available") {
      out.push(h("button", { class: `btn k k-${p.skill}`, type: "button", disabled: this.busy || points < 1, onclick: () => this.unlock() },
        points < 1 ? "No perk points yet" : `Unlock for 1 point (${points} left)`));
      if (points < 1) out.push(h("p", { class: "fine", style: "margin-top:4px" }, "You get a perk point every time your overall level goes up."));
    } else {
      const sw = h("input", { type: "checkbox", class: "switch", checked: p.enabled, "aria-label": `${p.name} on` });
      sw.addEventListener("change", () => this.toggle(sw.checked));
      out.push(h("div", { class: "group", style: "margin-top:14px" }, h("label", { class: "row" }, h("span", { class: "grow" }, p.enabled ? "On" : "Off"), sw)));
      const go = this.app.perkPlace(p.id);
      if (go) out.push(h("button", { class: `btn k k-${p.skill}`, type: "button", onclick: () => { this.app.dismiss(this); go(); } }, "Try it now"));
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
  ambient() { return ["rose", "sand"]; }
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
    if (!list?.length) return [tabs, h("p", { class: "empty" }, "Unlock Minimal pairs or Tongue twisters in the Sounds tree.")];
    const item = list[this.i % list.length];
    if (this.mode === "pairs") this.target ??= Math.random() < 0.5 ? item.a : item.b;
    const say = this.mode === "pairs" ? this.target : item.target;
    const card = this.mode === "pairs"
      ? h("div", { class: "card wash t-rose practice-card" }, tintChip("rose", item.differs),
        h("div", { style: "display:flex;gap:10px;justify-content:center;margin:14px 0" }, [item.a, item.b].map((w) =>
          h("button", { class: "btn inline subtle tgt", type: "button", style: "font-size:24px;min-height:56px;padding:0 20px", onclick: () => Voice.say(w, this.app.tts) }, w))),
        h("p", { class: "meta" }, "Tap to hear each. Then say:"), h("p", { class: "tgt practice-tgt" }, say))
      : h("div", { class: "card wash t-rose practice-card" }, h("p", { class: "tgt practice-tgt" }, item.target), h("p", { class: "meta" }, item.en),
        h("div", { style: "display:flex;gap:8px;justify-content:center;margin-top:8px" },
          h("button", { class: "btn inline subtle", type: "button", onclick: () => Voice.say(item.target, this.app.tts) }, icon("speaker"), "Listen"),
          h("button", { class: "btn inline subtle", type: "button", onclick: () => Voice.say(item.target, this.app.tts, { slow: true }) }, "Slowly")));
    const out = [tabs, card];
    if (this.result) {
      out.push(h("div", { class: "card k-sounds" }, h("div", { class: "split" }, h("h3", {}, this.result.ok ? "Sounded right" : "Close. Try again"),
        h("span", { class: "score" }, `${Math.round(this.result.score * 100)}%`)),
        h("div", { class: "practice-words", style: "margin-top:10px" }, this.result.words.map((w) => h("span", { class: `pw${w.ok ? " ok" : " miss"}` }, w.word,
          h("small", {}, w.phonemes.map((p) => (p.ok ? p.p : `[${p.p}]`)).join(""))))),
        ...this.result.tips.map((t) => h("p", { class: "meta", style: "margin-top:6px" }, t))));
    }
    out.push(h("div", { class: "practice-mic" }, holdToTalk({ label: `Hold and say it in ${this.app.lang.name}`,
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
