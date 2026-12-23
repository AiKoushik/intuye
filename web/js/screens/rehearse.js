import { h, icon } from "../dom.js";
import { micButton, readyDots, topicTint } from "../components.js";
import { speak } from "../speech.js";
import { Voice } from "../voice.js";
import { Screen, navButton } from "./base.js";

/** Voice role-play: the coach plays the other person in the learner's target language. Tap a coach line for its English. */
export class Rehearse extends Screen {
  constructor(app, scene) {
    super(app);
    this.scene = scene;
    this.title = scene.title;
    this.large = false;
    this.bubbles = [];
    this.difficulty = "gentle";
    this.busy = false;
    this.done = false;
    this.english = false;
    this.hintIndex = 0;
    this.id = null;
  }

  async load() { if (!this.id) await this.start(); }

  navRight() {
    return [navButton(this.difficulty[0].toUpperCase() + this.difficulty.slice(1), () => {
      const order = ["gentle", "real", "fast"];
      this.difficulty = order[(order.indexOf(this.difficulty) + 1) % 3];
      this.app.toast(`${this.difficulty[0].toUpperCase()}${this.difficulty.slice(1)}, restarting`);
      this.renderNav(); this.start();
    }, { aria: `${this.difficulty[0].toUpperCase()}${this.difficulty.slice(1)} difficulty, change` }), navButton("End", () => this.end(), { strong: true })];
  }

  bottomBar() {
    this.text = h("input", { class: "field", placeholder: "Or type your line", style: "min-height:44px;padding:10px 16px",
      onkeydown: (e) => { if (e.key === "Enter" && this.text.value.trim()) { const t = this.text.value; this.text.value = ""; this.say(t); } } });
    this.langBtn = h("button", { class: "vbtn", type: "button", onclick: () => { this.english = !this.english; this.paintBar(); } });
    this.handsBtn = h("button", { class: "vbtn", type: "button", onclick: () => { Voice.set({ handsFree: !Voice.settings.handsFree }); this.paintBar(); } }, icon("headset"), "Hands-free");
    this.status = h("p", { class: "sr-only", role: "status" });
    this.mic = micButton({ onTap: () => this.tap(), onHoldStart: () => this.holdStart(), onHoldEnd: () => this.holdEnd() });
    this.paintBar();
    return h("div", { class: "voicebar" }, this.status, this.text,
      h("div", { class: "controls" },
        h("div", { style: "display:flex;flex-direction:column;gap:6px;align-items:flex-start" }, h("button", { class: "vbtn", type: "button", onclick: () => this.hint() }, icon("sparkles"), "Hint"), this.handsBtn),
        this.mic, this.langBtn));
  }

  paintBar() {
    if (!this.mic) return;
    const st = this.state || "idle";
    this.status.textContent = { idle: "", listening: "Listening", thinking: "Working on it", speaking: "Speaking" }[st];
    this.mic.classList.toggle("rec", st === "listening");
    this.mic.classList.toggle("speaking", st === "speaking");
    this.mic.replaceChildren(icon(st === "listening" ? "wave" : st === "speaking" ? "stop" : "mic"));
    this.mic.setAttribute("aria-label", st === "listening" ? "Stop and send" : st === "speaking" ? "Stop and listen" : "Talk. Tap and pause when done, or hold");
    this.handsBtn.classList.toggle("on", Voice.settings.handsFree);
    this.handsBtn.setAttribute("aria-pressed", String(Voice.settings.handsFree));
    this.langBtn.replaceChildren(icon("globe"), this.english ? "English" : this.app.lang.name);
    this.langBtn.setAttribute("aria-label", `Mic listens for ${this.english ? "English" : this.app.lang.name}. Change`);
  }

  setState(s) { this.state = s; this.paintBar(); }

  async tap() {
    if (this.state === "speaking") { Voice.stop(); return this.listen(); }
    if (this.state === "listening") { const t = await this.app.holdEnd(); this.setState("idle"); if (t) this.say(t); return; }
    if (!this.state || this.state === "idle") return this.listen();
  }

  async listen() {
    try {
      this.setState("listening");
      const heard = await this.app.listenOnce(this.app.stt(!this.english));
      if (this.state !== "listening") return;
      this.setState("idle");
      if (heard) await this.say(heard);
    } catch (e) { this.setState("idle"); this.app.toast(e.message); }
  }

  async holdStart() {
    if (this.state === "speaking") Voice.stop();
    try { this.setState("listening"); await this.app.holdBegin(this.app.stt(!this.english)); } catch (e) { this.setState("idle"); this.app.toast(e.message); }
  }

  async holdEnd() {
    if (this.state !== "listening") return;
    const t = await this.app.holdEnd();
    this.setState("idle");
    if (t) await this.say(t);
  }

  content() {
    const sk = this.app.skills;
    const on = [["curveball", "Curveball", "shuffle"], ["role_swap", "Role swap", "swap"], ["no_subtitles", "No subtitles", "eye-off"]].filter(([id]) => sk.mode(id));
    return [on.length ? h("div", { class: "chips", style: "margin:0 0 10px" }, on.map(([, label, ic]) => h("span", { class: "perk-chip k-scenes" }, icon(ic), label))) : null,
      h("div", { class: "chat" }, this.bubbles.map((b) => this.bubble(b))), this.busy ? h("div", { class: "shimmer", style: "width:120px" }) : null];
  }

  bubble(b) {
    if (b.kind === "hint") return h("div", { class: "bubble hint-b" }, `Try: ${b.text}`);
    if (b.kind === "coach") {
      if (this.app.skills.mode("no_subtitles") && !b.shown) {  // listen only, until tapped
        const el = h("button", { class: "bubble coach", type: "button", style: "display:flex;align-items:center;gap:8px" },
          icon("wave"), h("span", { class: "sr-only" }, "Your partner spoke. "), h("span", { class: "meta", style: "margin:0" }, "Tap to read"));
        el.addEventListener("click", () => { b.shown = true; this.update(); });
        el.addEventListener("dblclick", () => this.speak(b.text));
        return el;
      }
      const el = h("button", { class: "bubble coach", type: "button", "aria-expanded": String(!!b.open), "aria-description": "Shows the English" },
        b.text, b.open ? h("small", {}, b.en) : null);
      el.addEventListener("click", () => { b.open = !b.open; this.update(); });
      return el;
    }
    return h("div", { class: "bubble you" }, b.text,
      b.native ? h("div", { class: "native" }, "A native would say ", h("em", {}, b.native)) : null);
  }

  /** The partner's line is read out; in hands-free mode the mic opens again when it's done. */
  async speak(t) {
    if (!Voice.settings.autoSpeak && !this.app.skills.mode("no_subtitles")) return;
    Voice.say(t, this.app.tts, { slow: this.difficulty === "gentle" });
    this.setState("speaking");
    await Voice.idle();
    if (this.state !== "speaking") return;  // they cut in
    this.setState("idle");
    if (Voice.settings.handsFree && this.el?.isConnected && !this.done && !this.busy) this.listen();
  }

  async start() {
    this.busy = true; this.bubbles = []; this.done = false; this.update();
    try {
      const r = await this.api.startRehearsal(this.scene.id, this.difficulty);
      this.id = r.rehearsal_id;
      this.app.track("rehearsal_started");
      this.bubbles.push({ kind: "coach", text: r.coach.target, en: r.coach.en });
      this.speak(r.coach.target);
    } catch (e) { this.error = e.message; }
    this.busy = false; this.update();
  }

  async say(text) {
    if (!this.id || this.done || !text.trim()) return;
    this.bubbles.push({ kind: "you", text });
    this.busy = true; this.update(); this.scrollToBottom();
    try {
      const r = await this.api.rehearsalTurn(this.id, text);
      this.bubbles[this.bubbles.length - 1].native = r.native;
      this.bubbles.push({ kind: "coach", text: r.coach.target, en: r.coach.en });
      this.speak(r.coach.target);
      this.done = r.done;
    } catch (e) { this.error = e.message; }
    this.busy = false; this.update(); this.scrollToBottom();
    if (this.done) setTimeout(() => this.end(), 1200);
  }

  hint() {
    const keys = this.scene.phrases?.key || [];
    if (!keys.length) return;
    this.bubbles.push({ kind: "hint", text: keys[this.hintIndex++ % keys.length].target });
    this.update(); this.scrollToBottom();
  }

  async end() {
    if (!this.id || this.ending) return;
    this.ending = true;
    try {
      const r = await this.api.endRehearsal(this.id);
      this.app.track("rehearsal_finished");
      this.app.present(new RehearsalSummary(this.app, this.scene, r));
    } catch (e) { this.error = e.message; this.update(); }
    this.ending = false;
  }
}

class RehearsalSummary extends Screen {
  constructor(app, scene, end) { super(app); this.scene = scene; this.end = end; this.title = "Rehearsal done"; this.large = false; this.rated = null; }
  navRight() { return [navButton("Done", () => { this.app.dismiss(this); this.app.pop(); }, { strong: true })]; }
  content() {
    return [
      h("p", { class: "body", style: "margin:8px 4px 0" }, this.end.summary),
      h("p", { class: "group-title" }, "Keep these"),
      h("div", { class: "group" }, this.end.keep_phrases.map((p) => h("button", { class: "row", type: "button", onclick: () => speak(p.target, this.app.tts) },
        h("span", { class: "grow" }, h("span", { class: "tgt", style: "display:block;font-size:19px" }, p.target), h("span", { class: "meta" }, p.en))))),
      h("p", { class: "group-title" }, "How ready do you feel now?"),
      h("div", { class: "group" }, h("div", { class: "row" }, h("span", { class: "grow" }, this.rated ? `Saved: ${this.rated} of 5` : "Tap a dot"),
        readyDots(this.rated, async (v) => { this.rated = v; await this.api.rate(this.scene.id, v, "after"); this.update(); },
          topicTint(this.scene.topic, this.scene.title)))),
    ];
  }
}
