// Voice first: replies are spoken as soon as there's a sentence to say, at the speed the learner picked,
// and hands-free mode listens again when the reply is done. Mirrors ios/Intuye/Services/VoiceLoop.swift.
const KEY = "lc.voice";
const DEFAULTS = { autoSpeak: true, handsFree: false, rate: 1 };
export const RATES = [0.75, 1, 1.25];

export const Voice = {
  get settings() { try { return { ...DEFAULTS, ...JSON.parse(localStorage.getItem(KEY) || "{}") }; } catch { return { ...DEFAULTS }; } },
  set(patch) { try { localStorage.setItem(KEY, JSON.stringify({ ...this.settings, ...patch })); } catch {} },
  get speaking() { return "speechSynthesis" in window && (speechSynthesis.speaking || speechSynthesis.pending); },

  /** Speak now, cutting off anything already playing. */
  say(text, lang, { slow = false } = {}) { this.stop(); return this.queue(text, lang, { slow }); },

  /** Speak after whatever is playing, for a reply arriving sentence by sentence. */
  queue(text, lang, { slow = false } = {}) {
    if (!("speechSynthesis" in window) || !lang || !text?.trim()) return;
    const u = new SpeechSynthesisUtterance(text.trim());
    u.lang = lang;
    const voices = speechSynthesis.getVoices(), base = lang.split("-")[0];
    u.voice = voices.find((v) => v.lang.replace("_", "-") === lang) || voices.find((v) => v.lang.startsWith(base)) || null;
    u.rate = (slow ? 0.75 : 0.95) * this.settings.rate;
    speechSynthesis.speak(u);
  },

  stop() { if ("speechSynthesis" in window) speechSynthesis.cancel(); },

  /** Resolves once nothing is being spoken (or after `max` ms). */
  idle(max = 20000) {
    return new Promise((resolve) => {
      const start = Date.now();
      const tick = () => (!this.speaking || Date.now() - start > max ? resolve() : setTimeout(tick, 120));
      setTimeout(tick, 150);
    });
  },
};

/** Splits streamed text into finished sentences and the part still being written. */
export function sentences(text) {
  const done = [];
  const re = /[^.!?¿¡…]*[.!?…]+["»”)]*\s+/g;
  let m, end = 0;
  while ((m = re.exec(text))) { done.push(m[0].trim()); end = re.lastIndex; }
  return { done, rest: text.slice(end) };
}
