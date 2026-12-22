// API client mirroring ios/Packages/IntuyeKit/APIClient.swift: bearer auth, single-flight refresh
// rotation, sign-out on revoked sessions. Web test build only: tokens live in localStorage.
const KEY = "lc.session";
const SIGN_OUT_CODES = new Set(["invalid_refresh", "session_revoked", "refresh_reuse", "refresh_expired", "invalid_token"]);

export class APIError extends Error {
  constructor(status, code, message) { super(message); this.status = status; this.code = code; }
}

export class API {
  constructor(base = "") {
    this.base = base;
    this.refreshing = null;
    this.onSignedOut = () => {};
    this.onXp = () => {};  // every response that earned XP passes it here (app/skills on the server)
  }

  get session() { try { return JSON.parse(localStorage.getItem(KEY)); } catch { return null; } }
  set session(s) { s ? localStorage.setItem(KEY, JSON.stringify(s)) : localStorage.removeItem(KEY); }

  async send(method, path, body, { auth = true, raw = false } = {}) {
    try {
      return await this.#perform(method, path, body, auth, raw);
    } catch (e) {
      if (auth && e.status === 401 && e.code === "token_expired") {
        await this.#refreshed(true);
        return this.#perform(method, path, body, auth, raw);
      }
      throw e;
    }
  }

  async #perform(method, path, body, auth, raw) {
    const headers = { Accept: "application/json" };
    if (body !== undefined) headers["Content-Type"] = "application/json";
    if (auth) headers.Authorization = `Bearer ${(await this.#refreshed(false)).access_token}`;
    let res;
    try {
      res = await fetch(this.base + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    } catch {
      throw new APIError(0, "offline", "Couldn't reach your coach. Is the backend running?");
    }
    if (!res.ok) {
      let env = null;
      try { env = await res.json(); } catch {}
      const err = new APIError(res.status, env?.error?.code ?? `http_${res.status}`, env?.error?.message ?? `Something went wrong (${res.status}).`);
      if (res.status === 401 && SIGN_OUT_CODES.has(err.code)) { this.session = null; this.onSignedOut(); }
      throw err;
    }
    if (raw) return res.blob();
    if (res.status === 204) return null;
    const text = await res.text();
    const out = text ? JSON.parse(text) : null;
    if (out?.xp?.gained) { try { this.onXp(out.xp); } catch {} }
    return out;
  }

  async #refreshed(force) {
    const s = this.session;
    if (!s) throw new APIError(401, "missing_token", "Sign in to continue.");
    if (!force && s.expiry > Date.now() + 30000) return s;
    if (!this.refreshing) {
      this.refreshing = (async () => {
        try {
          const r = await this.#perform("POST", "/v1/auth/refresh", { refresh_token: s.refresh_token }, false, false);
          return this.#store(r);
        } finally { this.refreshing = null; }
      })();
    }
    return this.refreshing;
  }

  #store(r) {
    const s = { access_token: r.access_token, refresh_token: r.refresh_token, expiry: Date.now() + r.expires_in * 1000 };
    this.session = s;
    return s;
  }

  // Auth
  async devSignIn(name) { const r = await this.send("POST", "/v1/auth/dev", { name }, { auth: false }); this.#store(r); return r.user; }
  async signOut() {
    const s = this.session;
    if (s) { try { await this.send("POST", "/v1/auth/logout", { refresh_token: s.refresh_token }, { auth: false }); } catch {} }
    this.session = null;
  }
  me() { return this.send("GET", "/v1/me"); }
  updateSettings(patch) { return this.send("PATCH", "/v1/me/settings", patch); }
  exportAccount() { return this.send("GET", "/v1/account/export", undefined, { raw: true }); }
  async deleteAccount() { await this.send("DELETE", "/v1/account"); this.session = null; }

  // Features
  coach(text, direction = "auto") { return this.send("POST", "/v1/coach", { text, direction }); }
  /** The coach as it writes: onPartial({field, text}) for the translation or answer so far, then the full reply. */
  async coachStream(text, onPartial, direction = "auto") {
    const s = await this.#refreshed(false);
    let res;
    try {
      res = await fetch(`${this.base}/v1/coach/stream`, { method: "POST",
        headers: { "Content-Type": "application/json", Accept: "text/event-stream", Authorization: `Bearer ${s.access_token}` },
        body: JSON.stringify({ text, direction }) });
    } catch { throw new APIError(0, "offline", "Couldn't reach your coach. Is the backend running?"); }
    if (!res.ok || !res.body) return this.coach(text, direction);  // fall back to the plain route (and its error handling)
    const reader = res.body.getReader(), dec = new TextDecoder();
    let buf = "", done = null;
    for (;;) {
      const { value, done: end } = await reader.read();
      if (end) break;
      buf += dec.decode(value, { stream: true });
      let i;
      while ((i = buf.indexOf("\n\n")) >= 0) {
        const block = buf.slice(0, i); buf = buf.slice(i + 2);
        const ev = /^event: (.+)$/m.exec(block)?.[1], data = /^data: (.+)$/m.exec(block)?.[1];
        if (!ev || !data) continue;
        const body = JSON.parse(data);
        if (ev === "partial") onPartial?.(body);
        else if (ev === "done") done = body;
        else if (ev === "error") throw new APIError(500, "stream_error", body.message);
      }
    }
    if (!done) throw new APIError(500, "stream_error", "The reply was cut off. Try again.");
    if (done.xp?.gained) { try { this.onXp(done.xp); } catch {} }
    return done;
  }
  skills() { return this.send("GET", "/v1/skills"); }
  unlockPerk(id) { return this.send("POST", `/v1/skills/perks/${id}`); }
  setPerk(id, enabled) { return this.send("PATCH", `/v1/skills/perks/${id}`, { enabled }); }
  lessonCheck(id, correct) { return this.send("POST", `/v1/lessons/${id}/check`, { correct }); }
  pairs() { return this.send("GET", "/v1/practice/pairs"); }
  twisters() { return this.send("GET", "/v1/practice/twisters"); }
  upload(items) { return this.send("POST", "/v1/utterances", { items }); }
  forget(minutes) { return this.send("POST", "/v1/utterances/forget", { minutes }); }
  moments(day) { return this.send("GET", `/v1/utterances?day=${encodeURIComponent(day)}`); }
  deleteMoment(id) { return this.send("DELETE", `/v1/utterances/${id}`); }
  nextBatch(size = 7) { return this.send("POST", "/v1/batches/next", { size }); }
  /** Due cards. The last list is kept on this device so a review can run offline. */
  async dueCards() {
    try {
      const items = (await this.send("GET", "/v1/reviews/due")).items;
      store("lc.dueCache", items);
      return items;
    } catch (e) {
      if (e.status !== 0) throw e;
      const done = new Set(load("lc.reviewQueue").map((q) => q.lexeme_id));
      const cached = load("lc.dueCache").filter((c) => !done.has(c.lexeme_id));
      if (!cached.length) throw e;
      return cached;
    }
  }
  /** Rate a card. Offline, the rating is queued with the moment it happened and replayed later (P6). */
  async review(lexeme_id, rating) {
    try {
      return await this.send("POST", "/v1/reviews", { lexeme_id, rating });
    } catch (e) {
      if (e.status !== 0) throw e;
      store("lc.reviewQueue", [...load("lc.reviewQueue"), { lexeme_id, rating, reviewed_at: new Date().toISOString() }]);
      return { queued: true, due_at: null, state: "queued" };
    }
  }
  get queuedReviews() { return load("lc.reviewQueue").length; }
  /** Replays offline reviews in the order they happened. Stops at the first network failure. */
  async flushReviews() {
    let q = load("lc.reviewQueue");
    while (q.length && this.session) {
      try { await this.send("POST", "/v1/reviews", q[0]); } catch (e) { if (e.status === 0) break; }
      q = q.slice(1); store("lc.reviewQueue", q);
    }
    return q.length;
  }
  notificationPlan() {
    let tz = "UTC";
    try { tz = Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC"; } catch {}
    return this.send("GET", `/v1/notifications/plan?tz=${encodeURIComponent(tz)}`);
  }
  practiceCompare(expected, heard) { return this.send("POST", "/v1/practice/compare", { expected, heard }); }
  pronunciation(lexeme_id, expected, heard) { return this.send("POST", "/v1/pronunciation", { lexeme_id, expected, heard }); }
  scenarios() { return this.send("GET", "/v1/scenarios"); }
  scenario(id) { return this.send("GET", `/v1/scenarios/${id}`); }
  createScenario(title, starts_at, kind = "manual", { details = null, share = true, credit = "anonymous" } = {}) {
    return this.send("POST", "/v1/scenarios", { title, starts_at, kind, details, share, credit });
  }
  async library(q = "", limit = 8) { return (await this.send("GET", `/v1/library?q=${encodeURIComponent(q)}&limit=${limit}`)).results; }
  libraryScene(id) { return this.send("GET", `/v1/library/${id}`); }
  useLibraryScene(id, starts_at = null, kind = "manual") { return this.send("POST", `/v1/library/${id}/use`, { starts_at, kind }); }
  reportLibraryScene(id, reason) { return this.send("POST", `/v1/library/${id}/report`, { reason }); }
  async importCalendar(events) { return (await this.send("POST", "/v1/scenarios/calendar", { events })).created; }
  setScenarioStatus(id, status) { return this.send("PATCH", `/v1/scenarios/${id}`, { status }); }
  rate(id, value, phase) { return this.send("POST", `/v1/scenarios/${id}/readiness`, { value, phase }); }
  startRehearsal(scenario_id, difficulty) { return this.send("POST", "/v1/rehearsals", { scenario_id, difficulty }); }
  rehearsalTurn(id, text) { return this.send("POST", `/v1/rehearsals/${id}/turns`, { text }); }
  endRehearsal(id) { return this.send("POST", `/v1/rehearsals/${id}/end`); }
  progress() { return this.send("GET", "/v1/progress"); }
  languages() { return this.send("GET", "/v1/languages", undefined, { auth: false }); }
  sendEvents(batch) { return this.send("POST", "/v1/events", batch); }
  async lessons() { return (await this.send("GET", "/v1/lessons")).lessons; }
  lesson(id) { return this.send("GET", `/v1/lessons/${id}`); }
  today() { return this.send("GET", "/v1/today"); }
}

function load(key) { try { return JSON.parse(localStorage.getItem(key) || "[]"); } catch { return []; } }
function store(key, value) { try { localStorage.setItem(key, JSON.stringify(value)); } catch {} }
