import { h, icon } from "../dom.js";
import { holdToTalk, spinner, tintChip } from "../components.js";
import { speak } from "../speech.js";
import { Screen, navButton } from "./base.js";

/** A 60-second grammar lesson: the pattern, one plain rule, three examples, one check.
 *  Opened from a review card ("Why it's built this way") or from Progress. */
export class LessonScreen extends Screen {
  constructor(app, lessonId, { youSaid = null, sheet = false } = {}) {
    super(app);
    this.lessonId = lessonId; this.youSaid = youSaid; this.asSheet = sheet;
    this.large = false; this.title = "Lesson"; this.data = null; this.picked = null;
  }
  ambient() { return ["plum", "sand"]; }
  navRight() { return this.asSheet ? [navButton("Done", () => this.app.dismiss(this), { strong: true })] : []; }
  async load() { this.data = await this.api.lesson(this.lessonId); this.app.track("lesson_opened"); }

  content() {
    const d = this.data;
    if (!d) return this.loaded ? [] : [spinner()];
    const out = [
      h("div", { class: "lesson-head" }, h("h1", { class: "title1" }, d.title), h("p", { class: "tgt lesson-pattern" }, d.pattern)),
      h("p", { class: "body" }, d.rule),
    ];
    if (this.youSaid) {
      out.push(h("div", { class: "card wash t-sand" }, h("p", { style: "margin-bottom:4px" }, tintChip("sand", "You said")),
        h("p", { class: "secondary", style: "font-size:16px" }, this.youSaid)));
    }
    out.push(h("div", { class: "card" }, d.examples.map((x, i) =>
      h("button", { class: "lesson-ex", type: "button", style: i ? "border-top:1px solid var(--lc-hairline)" : "",
        "aria-label": `${x.target}. ${x.en}. Play`, onclick: () => speak(x.target, this.app.tts) },
        h("span", { class: "grow" }, h("span", { class: "tgt", style: "font-size:20px;display:block" }, x.target), h("span", { class: "meta" }, x.en)),
        icon("speaker", "chev")))));
    const c = d.check;
    if (this.app.skills.mode("no_choices")) { out.push(h("p", { class: "section-label" }, "Your turn"), this.freeCheck(c)); return out; }
    out.push(h("p", { class: "section-label" }, "Your turn"),
      h("div", { class: "card wash t-plum" }, h("p", { class: "meta" }, "Which is right?"), h("h3", { style: "margin:2px 0 10px" }, c.prompt),
        h("div", { class: "lesson-opts" }, c.options.map((o, i) => {
          const state = this.picked == null ? "" : i === c.answer ? " right" : i === this.picked ? " wrong" : " dim";
          return h("button", { class: `lesson-opt tgt${state}`, type: "button", disabled: this.picked != null && i !== this.picked && i !== c.answer,
            "aria-pressed": String(this.picked === i), onclick: () => { if (this.picked == null) { this.picked = i; this.update(); if (i === c.answer) speak(o, this.app.tts); this.report(i === c.answer); } } },
            o, this.picked != null && i === c.answer ? icon("check") : null);
        })),
        this.picked == null ? null : h("p", { class: "meta", style: "margin-top:10px", role: "status" },
          this.picked === c.answer ? "That's the one." : "Not quite. The green one follows the pattern above.")));
    return out;
  }

  report(correct) { this.api.lessonCheck(this.lessonId, correct).catch(() => {}); }

  /** No choices perk: say or type the answer; it's right when it sounds like the answer. */
  freeCheck(c) {
    const right = c.options[c.answer];
    const typed = h("input", { class: "text-input", placeholder: `Type it in ${this.app.lang.name}`, enterkeyhint: "done",
      onkeydown: (e) => { if (e.key === "Enter" && e.target.value.trim()) this.judge(right, e.target.value.trim()); } });
    return h("div", { class: "card wash t-plum k-grammar" }, h("p", { class: "meta" }, "Say or type it"), h("h3", { style: "margin:2px 0 10px" }, c.prompt),
      this.free ? h("div", { class: "split", style: "justify-content:flex-start;gap:10px;margin-bottom:10px" },
        h("span", { class: "score" }, `${Math.round(this.free.score * 100)}%`),
        h("span", { class: "body" }, this.free.score >= 0.8 ? "That's the one." : `Close. It's “${right}”.`)) : null,
      h("div", { class: "practice-mic" }, holdToTalk({ label: `Hold and say it in ${this.app.lang.name}`,
        onBegin: () => this.app.holdBegin(this.app.stt(true)).catch(() => {}),
        onEnd: async () => { const t = await this.app.holdEnd(); if (t) this.judge(right, t); } }), typed));
  }

  async judge(right, heard) {
    try {
      this.free = await this.api.practiceCompare(right, heard);
      this.report(this.free.score >= 0.8);
      if (this.free.score >= 0.8) speak(right, this.app.tts);
    } catch (e) { this.error = e.message; }
    this.update();
  }
}
