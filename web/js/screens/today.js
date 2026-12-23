import { h, icon, whenLabel } from "../dom.js";
import { dots, emptyCard, reasonTint, spinner, tile, topicTile, topicTint } from "../components.js";
import { Screen, navButton } from "./base.js";
import { SceneDetail } from "./scenes.js";
import { ReviewCover } from "./review.js";
import { Moments } from "./moments.js";
import { SettingsSheet } from "./settings.js";
import { reflectionCard } from "./progress.js";
import { speak } from "../speech.js";

export class Today extends Screen {
  constructor(app) { super(app); this.title = "Today"; this.data = null; }

  /** The weekly reflection shows on Mondays (local time), or any day with ?reflect in the URL. */
  get reflectDay() { return new Date().getDay() === 1 || new URLSearchParams(location.search).has("reflect"); }
  async load() {
    const [today, progress] = await Promise.all([this.api.today(), this.reflectDay ? this.api.progress().catch(() => null) : null]);
    this.data = today; this.reflection = progress?.reflection ?? null;
  }

  navRight() { return [navButton("", () => this.app.present(new SettingsSheet(this.app)), { iconName: "person", aria: "Settings" })]; }

  largeTitle() {
    const hr = new Date().getHours();
    const part = hr < 12 ? "Good morning" : hr < 18 ? "Good afternoon" : "Good evening";
    const name = this.app.firstName;
    return h("div", {},
      h("p", { class: "date" }, new Date().toLocaleDateString([], { weekday: "long", day: "numeric", month: "long" })),
      h("h1", { class: "large-title" }, name ? `${part}, ${name}` : part));
  }

  content() {
    const d = this.data;
    if (!d) return this.loaded ? [] : [spinner()];
    const out = [];
    const s = d.next_scenario;
    if (s) {
      out.push(h("button", { class: "card tap", type: "button", onclick: () => this.app.push(new SceneDetail(this.app, s.id)) },
        h("div", { class: "split", style: "align-items:flex-start" },
          h("div", { class: "lead" }, topicTile(s.topic, s.title), h("div", {}, h("h3", {}, s.title), h("p", { class: "meta" }, whenLabel(s)))),
          dots(s.readiness.current, topicTint(s.topic, s.title))),
        h("span", { class: "btn" }, s.readiness.after ? "Rehearse again" : "Prep")));
    } else {
      out.push(emptyCard("Nothing coming up.", "Add a scene",
        () => this.app.selectTab("scenes")));
    }
    if (d.suggested_scenarios > 0) {
      out.push(h("button", { class: "row action", type: "button", style: "padding-left:4px", onclick: () => this.app.selectTab("scenes") },
        icon("sparkles"), d.suggested_scenarios === 1 ? "1 suggested scene" : `${d.suggested_scenarios} suggested scenes`));
    }
    if (this.reflection) out.push(reflectionCard(this.reflection, this.app.lang.name));
    if (d.quiz) out.push(this.quiz(d.quiz));
    const n = d.words_ready.count;
    out.push(h("div", { class: "card" },
      h("div", { class: "lead" }, tile("sand", "cards"), h("div", {}, h("h3", {}, n > 0 ? `${n} words ready` : "Today's words"))),
      (d.words_ready.preview_items || []).length
        ? h("div", { class: "chips" }, d.words_ready.preview_items.map((w) => h("span", { class: `chip t-${reasonTint(w.origin)}` }, w.target)))
        : null,
      h("button", { class: "btn subtle", type: "button", onclick: () => this.app.presentCover(new ReviewCover(this.app, () => this.refresh())) },
        n > 0 ? "Start review" : "Get today's words"),
      this.app.skills.mode("speed_round") && n > 0
        ? h("button", { class: "btn subtle", type: "button", style: "margin-top:8px", onclick: () => this.app.presentCover(new ReviewCover(this.app, () => this.refresh(), { speed: true })) }, icon("timer"), " Speed round")
        : null));
    if (d.recent.length) {
      out.push(h("div", { class: "section-head" }, h("p", { class: "section-label" }, "Recent sentences"),
        h("button", { class: "link", type: "button", onclick: () => this.app.push(new Moments(this.app)) }, "See all")));
      for (const r of d.recent) {
        const at = r.spoken_at ? new Date(r.spoken_at).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }) : null;
        out.push(h("div", { class: "card" },
          h("p", { class: "secondary", style: "font-size:16px" }, r.text, at ? h("span", { class: "meta", style: "float:right" }, at) : null),
          r.close_target ? h("p", { class: "tgt", style: "font-size:20px;margin-top:2px" }, r.close_target) : null));
      }
    } else {
      out.push(emptyCard("Nothing said yet.", "Open Say", () => this.app.selectTab("say")));
    }
    return out;
  }

  /** Pop quiz perk: one check a day from a lesson you've opened. */
  quiz(q) {
    const c = q.check;
    return h("div", { class: "card k-grammar" },
      h("div", { class: "lead" }, h("span", { class: "tile t-sage" }, icon("quiz")), h("div", {}, h("h3", {}, "Pop quiz"), h("p", { class: "meta tgt" }, q.pattern))),
      h("p", { class: "body", style: "margin-top:10px" }, `How would you say “${c.prompt}”?`),
      c.options.map((o, i) => {
        const state = this.quizPick == null ? "" : i === c.answer ? " right" : i === this.quizPick ? " wrong" : " dim";
        return h("button", { class: `lesson-opt tgt quiz-opt${state}`, type: "button", disabled: this.quizPick != null,
          onclick: async () => { this.quizPick = i; this.update(); if (i === c.answer) speak(o, this.app.tts);
            try { await this.api.lessonCheck(q.lesson_id, i === c.answer); } catch {} } }, o);
      }));
  }
}
