import { h, icon, pct } from "../dom.js";
import { chipDir, emptyCard, errorBanner, interlinear } from "../components.js";
import { NATIVE_LOCALE, speak, speechSupported } from "../speech.js";
import { RATES, Voice, sentences } from "../voice.js";
import { Screen, navButton } from "./base.js";
import { LessonScreen } from "./lesson.js";

// Phrasebook (H9): kept on device, like the iPhone app. Entries saved before language packs used "spanish".
export const Phrasebook = {
  key: "lc.phrasebook",
  all() {
    try { return (JSON.parse(localStorage.getItem(this.key)) || []).map((e) => ({ ...e, target: e.target ?? e.spanish })); } catch { return []; }
  },
  has(id) { return this.all().some((e) => e.id === id); },
  toggle(r) {
    const all = this.all();
    const i = all.findIndex((e) => e.id === r.id);
    if (i >= 0) all.splice(i, 1);
    else all.unshift({ id: r.id, target: r.intent === "to_target" ? r.close : r.source, english: r.intent === "to_target" ? r.source : r.close });
    localStorage.setItem(this.key, JSON.stringify(all));
  },
};

/** Tap: listen until you pause. Hold: listen until you let go. Tap while it's talking: it stops and listens. */
function micButton({ onTap, onHoldStart, onHoldEnd }) {
  const btn = h("button", { class: "mic big", type: "button", "aria-label": "Talk" }, icon("mic"));
  let timer = null, held = false;
  btn.addEventListener("pointerdown", (e) => {
    btn.setPointerCapture?.(e.pointerId);
    held = false;
    timer = setTimeout(() => { held = true; onHoldStart(); }, 280);
  });
  const up = () => { clearTimeout(timer); if (held) { held = false; onHoldEnd(); } else if (timer) onTap(); timer = null; };
  btn.addEventListener("pointerup", up);
  btn.addEventListener("pointercancel", () => { clearTimeout(timer); timer = null; if (held) { held = false; onHoldEnd(); } });
  btn.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); onTap(); } });
  return btn;
}

export class Say extends Screen {
  ambient() { return ["sea", "plum"]; }
  constructor(app) {
    super(app);
    this.title = "Say";
    this.items = [];
    this.busy = false;
    this.pending = null;   // {text, intent, close, answer} while the reply streams in
    this.listenTarget = false;
    this.err = null;
    this.state = "idle";   // idle | listening | thinking | speaking
  }

  navRight() {
    return [
      navButton("", () => {
        this.listenTarget = !this.listenTarget;
        this.app.toast(this.listenTarget ? `Mic listens for ${this.app.lang.name}` : `Mic listens for English, or English mixed with ${this.app.lang.name}`);
        this.renderNav();
      }, { iconName: "globe", aria: this.listenTarget ? `Speech language: ${this.app.lang.name}` : "Speech language: English" }),
      navButton("", () => this.app.push(new PhrasebookScreen(this.app)), { iconName: "star", aria: "Phrasebook" }),
    ];
  }

  // ---------- the voice bar

  bottomBar() {
    this.field = h("textarea", { class: "field", rows: "1", placeholder: "Or type anything", "aria-label": "Say or type anything", style: "min-height:46px;padding:11px 16px" });
    this.field.addEventListener("input", () => { this.field.style.height = "auto"; this.field.style.height = `${Math.min(this.field.scrollHeight, 110)}px`; });
    this.field.addEventListener("keydown", (e) => { if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); this.send(this.field.value); } });
    this.app.recognizer.on((r) => { if (this.state === "listening") this.field.value = r.text; });
    this.status = h("p", { class: "voice-status", role: "status" });
    this.mic = micButton({ onTap: () => this.tap(), onHoldStart: () => this.holdStart(), onHoldEnd: () => this.holdEnd() });
    this.handsBtn = h("button", { class: "vbtn", type: "button", onclick: () => this.toggleHands() }, icon("headset"), "Hands-free");
    this.speedBtn = h("button", { class: "vbtn", type: "button", onclick: () => this.cycleSpeed() });
    this.paintBar();
    return h("div", { class: "voicebar" }, this.status, this.field, h("div", { class: "controls" }, this.handsBtn, this.mic, this.speedBtn));
  }

  paintBar() {
    const v = Voice.settings;
    const label = { idle: speechSupported ? "Tap to talk, or hold" : "Type below. Speech needs Chrome or Edge.", listening: "Listening…",
      thinking: "Thinking…", speaking: "Speaking. Tap to cut in." }[this.state];
    this.status.textContent = label;
    this.status.classList.toggle("live", this.state === "listening");
    this.mic.classList.toggle("rec", this.state === "listening");
    this.mic.classList.toggle("speaking", this.state === "speaking");
    this.mic.replaceChildren(icon(this.state === "listening" ? "wave" : this.state === "speaking" ? "stop" : "mic"));
    this.mic.setAttribute("aria-label", this.state === "listening" ? "Stop and send" : this.state === "speaking" ? "Stop talking and listen" : "Talk");
    this.handsBtn.classList.toggle("on", v.handsFree);
    this.handsBtn.setAttribute("aria-pressed", String(v.handsFree));
    this.speedBtn.replaceChildren(icon("speaker"), `${v.rate}×`);
    this.speedBtn.setAttribute("aria-label", `Reply speed ${v.rate} times. Change`);
  }

  setState(s) { this.state = s; this.paintBar(); }

  toggleHands() {
    const on = !Voice.settings.handsFree;
    Voice.set({ handsFree: on });
    this.app.toast(on ? "Hands-free: it listens again after every reply" : "Hands-free off");
    this.paintBar();
  }

  cycleSpeed() {
    const r = Voice.settings.rate;
    Voice.set({ rate: RATES[(RATES.indexOf(r) + 1) % RATES.length] });
    this.paintBar();
  }

  get lang() { return this.app.stt(this.listenTarget); }

  async tap() {
    if (this.state === "speaking") { Voice.stop(); return this.listen(); }  // cut in
    if (this.state === "listening") { const t = await this.app.holdEnd(); this.setState("idle"); return this.send(t || this.field.value); }
    if (this.state === "idle") return this.listen();
  }

  async listen() {
    try {
      this.setState("listening");
      const text = await this.app.listenOnce(this.lang);
      if (this.state !== "listening") return;
      this.setState("idle");
      if (text) await this.send(text);
    } catch (e) { this.setState("idle"); this.err = e.message; this.update(); }
  }

  async holdStart() {
    if (this.state === "speaking") Voice.stop();
    try { this.setState("listening"); await this.app.holdBegin(this.lang); } catch (e) { this.setState("idle"); this.err = e.message; this.update(); }
  }

  async holdEnd() {
    if (this.state !== "listening") return;
    const text = await this.app.holdEnd();
    this.setState("idle");
    await this.send(text || this.field.value);
  }

  // ---------- results

  content() {
    const out = [];
    if (!this.items.length && !this.busy) {
      const tries = (this.app.lang.ui?.try_saying || []).map((t) => `“${t}”`).join(" or ");
      out.push(emptyCard(`Say anything in English, ${this.app.lang.name} or a mix${tries ? `, like ${tries}` : ""}. Replies are read out loud.`));
    }
    for (const r of this.items) out.push(r.intent === "ask" ? this.answerCard(r) : this.resultCard(r));
    if (this.busy && this.pending) {
      const p = this.pending;
      const live = p.answer || p.close;
      out.push(h("div", { class: "card", "aria-label": "Your coach is answering" },
        h("p", { class: "secondary", style: "font-size:16px" }, p.text),
        live && !this.skills.mode("try_first") ? h("p", { class: p.intent === "to_target" ? "tgt" : "body", style: "font-size:21px;margin-top:6px" }, live)
          : h("div", { class: "shimmer" })));
    }
    if (this.err) out.push(errorBanner(this.err, () => this.send(this.lastText)));
    return out;
  }

  get skills() { return this.app.skills; }

  resultCard(r) {
    const saved = Phrasebook.has(r.id);
    const target = r.intent === "to_target" ? r.close : r.source;
    const veiled = r.intent === "to_target" && this.skills.mode("try_first") && !r.revealed;
    const line = interlinear(r.alignment, { toNative: r.intent === "to_native", language: this.app.lang.name });
    const card = h("div", { class: "card k-say" },
      h("div", { class: "split", style: "margin-bottom:10px" }, chipDir(r.intent, this.app.lang.name),
        h("span", {},
          h("button", { class: "iconbtn", type: "button", "aria-label": `Play the ${this.app.lang.name}`, onclick: () => Voice.say(target, this.app.tts) }, icon("speaker")),
          h("button", { class: "iconbtn", type: "button", "aria-label": "Play slowly", onclick: () => Voice.say(target, this.app.tts, { slow: true }) }, icon("tilde")),
          h("button", { class: "iconbtn", type: "button", "aria-label": saved ? "Remove from phrasebook" : "Save to phrasebook",
            onclick: () => { Phrasebook.toggle(r); this.update(); } }, icon(saved ? "star-fill" : "star")))),
      veiled
        ? h("div", { class: "veil hidden" }, line, h("div", { class: "reveal" },
          h("button", { class: "btn inline k", type: "button", onclick: () => this.tryFirst(r) }, icon("mic"), " Say it first"),
          h("button", { class: "btn inline subtle", type: "button", onclick: () => this.reveal(r) }, icon("eye"), " Reveal")))
        : line,
      r.attempt ? this.scoreLine(r.attempt, "Your try") : null,
      r.natural && !veiled ? h("details", { class: "natural" }, h("summary", {}, "More natural"), h("p", {}, r.natural)) : null,
      this.skills.mode("less_english") && r.target_share != null ? h("div", { class: "share-meter k-say" },
        h("span", {}, `${pct(r.target_share)} in ${this.app.lang.name}`), h("div", { class: "xpbar" }, h("i", { style: `width:${r.target_share * 100}%` }))) : null,
      this.skills.mode("pattern_spotter") && r.lessons?.length ? h("div", { class: "chips" }, r.lessons.map((l) =>
        h("button", { class: "perk-chip k-grammar", type: "button", onclick: () => this.app.push(new LessonScreen(this.app, l.id, { youSaid: r.source })) },
          icon("sparkles"), l.pattern))) : null,
      this.skills.mode("echo") && r.intent === "to_target" && !veiled ? h("div", { style: "margin-top:12px;display:flex;align-items:center;gap:10px" },
        h("button", { class: "vbtn", type: "button", onclick: () => this.echo(r) }, icon("repeat"), "Say it back"),
        r.echo ? this.scoreLine(r.echo, null) : null) : null);
    return card;
  }

  scoreLine(res, label) {
    return h("div", { class: "split k-sounds", style: "margin-top:10px;justify-content:flex-start;gap:10px" },
      h("span", { class: "score" }, `${Math.round(res.score * 100)}%`),
      h("span", { class: "meta" }, `${label ? `${label}: ` : ""}${res.score >= 0.8 ? "sounded right" : "close, listen and go again"}`));
  }

  answerCard(r) {
    return h("div", { class: "card wash t-sand" }, h("div", { class: "answer-q split" }, h("span", { style: "display:flex;align-items:center;gap:8px" }, chipDir("ask", this.app.lang.name), r.source),
      h("button", { class: "iconbtn", type: "button", "aria-label": "Read the answer aloud", onclick: () => Voice.say(r.answer, NATIVE_LOCALE) }, icon("speaker"))),
      h("p", { class: "body" }, r.answer));
  }

  reveal(r) { r.revealed = true; this.update(); Voice.say(r.close, this.app.tts); }

  async tryFirst(r) {
    try {
      const heard = await this.app.listenOnce(this.app.stt(true));
      if (heard) r.attempt = await this.api.practiceCompare(r.close, heard);
    } catch (e) { this.app.toast(e.message); }
    this.reveal(r);
  }

  async echo(r) {
    try {
      const heard = await this.app.listenOnce(this.app.stt(true));
      if (heard) { r.echo = await this.api.practiceCompare(r.close, heard); this.update(); }
    } catch (e) { this.app.toast(e.message); }
  }

  // ---------- sending, streaming and speaking

  async send(text) {
    const t = (text || "").trim();
    if (!t || this.busy) return;
    this.lastText = t;
    this.busy = true; this.err = null; this.pending = { text: t, intent: null, close: "", answer: "" };
    this.field.value = ""; this.field.style.height = "auto";
    this.setState("thinking");
    this.update(); this.scrollToBottom();
    const spoken = { close: 0, answer: 0 };
    const auto = () => Voice.settings.autoSpeak && !(this.pending?.intent === "to_target" && this.skills.mode("try_first"));
    const voiceFor = (field) => (field === "close" && this.pending.intent === "to_target" ? this.app.tts : NATIVE_LOCALE);
    try {
      const r = await this.api.coachStream(t, (ev) => {
        if (ev.intent) { this.pending.intent = ev.intent; return; }
        this.pending[ev.field] = ev.text;
        if (auto() && this.pending.intent) {   // speak each finished sentence as it arrives
          const { done } = sentences(ev.text);
          for (const s of done.slice(spoken[ev.field])) { Voice.queue(s, voiceFor(ev.field)); this.setState("speaking"); }
          spoken[ev.field] = done.length;
        }
        this.update(); this.scrollToBottom();
      });
      r.id = r.utterance_id || `${Date.now()}`;
      this.items.push(r);
      this.app.track("say_used", r.intent);
      if (auto()) {  // whatever wasn't spoken yet
        this.pending.intent = r.intent;
        const field = r.intent === "ask" ? "answer" : "close";
        const full = (r.intent === "ask" ? r.answer : r.close) || "";
        const split = sentences(`${full} `);
        const all = [...split.done, ...(split.rest.trim() ? [split.rest.trim()] : [])];  // a line without a full stop still gets said
        const rest = all.slice(spoken[field]).join(" ");
        if (rest) { Voice.queue(rest, voiceFor(field)); this.setState("speaking"); }
      }
    } catch (e) {
      this.err = e.code === "offline" ? "Couldn't reach your coach. Your sentence is still here; retry when the backend is up." : e.message;
      this.field.value = t;
    }
    this.busy = false; this.pending = null;
    this.update(); this.scrollToBottom();
    if (this.state === "speaking") await Voice.idle();
    if (this.state === "speaking" || this.state === "thinking") this.setState("idle");
    if (Voice.settings.handsFree && this.state === "idle" && this.el?.isConnected && !this.err) this.listen();
  }
}

class PhrasebookScreen extends Screen {
  constructor(app) { super(app); this.title = "Phrasebook"; this.large = false; this.q = ""; }
  content() {
    const all = Phrasebook.all().filter((e) => !this.q || `${e.target} ${e.english}`.toLowerCase().includes(this.q.toLowerCase()));
    const search = h("input", { class: "text-input", placeholder: "Search", value: this.q, style: "margin:4px 0 12px",
      oninput: (e) => { this.q = e.target.value; clearTimeout(this.t); this.t = setTimeout(() => { this.update(); this.scrollEl.querySelector("input")?.focus(); }, 250); } });
    if (!Phrasebook.all().length) return [h("p", { class: "empty", style: "margin-top:12px" }, "Tap the star on any result to keep it here.")];
    return [search, h("div", { class: "group" }, all.map((e) => h("button", { class: "row", type: "button", onclick: () => speak(e.target, this.app.tts) },
      h("span", { class: "grow" }, h("span", { class: "tgt", style: "display:block;font-size:18px" }, e.target), h("span", { class: "meta" }, e.english)),
      icon("speaker", "chev"))))];
  }
}
