/** First-party, anonymous usage events, the web twin of the iPhone's Analytics (docs/13-analytics-and-privacy.md).
 *  A random install id kept in this browser groups events. No account, text or audio is sent, the server drops
 *  anything not on its list, and the learner can turn it off in Settings. */
const KEY_ON = "lc.analytics", KEY_ID = "lc.installId";

export class Analytics {
  constructor(api) {
    this.api = api;
    this.pending = [];
    try { this.on = localStorage.getItem(KEY_ON) !== "off"; } catch { this.on = true; }
    try {
      this.installId = localStorage.getItem(KEY_ID) || crypto.randomUUID();
      localStorage.setItem(KEY_ID, this.installId);
    } catch { this.installId = crypto.randomUUID(); }
    addEventListener("pagehide", () => this.flush());
    setInterval(() => this.flush(), 60_000);
  }

  get enabled() { return this.on; }
  set enabled(v) {
    this.on = !!v;
    try { localStorage.setItem(KEY_ON, v ? "on" : "off"); } catch {}
    if (!v) this.pending = [];
  }

  track(name, detail = null) {
    if (!this.on) return;
    this.pending.push({ name, detail, at: new Date().toISOString() });
    if (this.pending.length >= 20) this.flush();
  }

  async flush() {
    while (this.on && this.pending.length && this.api.session) {
      const events = this.pending.slice(0, 50);
      try {
        await this.api.sendEvents({ install_id: this.installId, platform: "web", app_version: null, events });
        this.pending.splice(0, events.length);
      } catch {
        if (this.pending.length > 200) this.pending.splice(0, this.pending.length - 200);
        return;
      }
    }
  }
}
