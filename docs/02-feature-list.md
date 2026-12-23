# Feature list

Each feature has an ID, the loop stage it belongs to, a phase, a MoSCoW priority, and a happy-path
acceptance test. ★ marks features no app in our competitor scan (Langua, Fully Fluent, LexiCard,
Langotalk, ensemble, Omi, Google Translate Practice) offers.

**Phases:** P1 = daily-driver MVP (8–10 weeks) · P2 = ambient + rehearsal (10–14 weeks) ·
P3 = polish + App Store (8–12 weeks). See [10-roadmap.md](10-roadmap.md).

**Highlights.** Every feature ships, but the App Store page, onboarding and posts lead with five:
Say it your way (H1 to H3), Scenes (A1 to A4), Rehearse (R1, R2), Words that matter to you (T1 to T3)
and Progress (G4 to G6). Scenes is the one to show first. No paywall in v1.

**Status key:** ✅ built (happy path) · 🟡 partial · ⬜ planned. Backend items are tested; iOS items build in CI on a Mac runner but haven't been run on a device yet.

## Hear — capture what you want to say

| ID | Feature | Phase | Priority | Happy-path acceptance | Status |
|---|---|---|---|---|---|
| H1 | ★ **Say it my way (text, both directions)** — English/Spanglish → Spanish and Spanish → English, kept as close to your sentence as grammar allows; one line, no explanation. A natural variant only when the close one sounds wrong, collapsed | P1 | Must | "me gusta escuchar este en mi mind" → "Me gusta escuchar esto en mi mente" (`mind → mente` new); "como te va" → "How's it going?" | ✅ |
| H11 | ★ **Ask** — explicit language questions ("tú or usted with my landlord?", "what do I say at a pharmacy?") get a short answer covering only what was asked | P1 | Must | "when do I use usted?" → ≤ 3 sentences, no unrequested extras; plain translations never include explanations | ✅ |
| H2 | **Say it my way (voice)** — voice first: tap to talk until you pause or hold to talk, on-device transcription, same result | P1 | Must | Holding the mic, speaking, releasing shows the result in < 2 s after release | ✅ |
| H12 | ★ **Spoken replies** — replies stream and are spoken a sentence at a time with on-device voices; tap the mic to cut in; hands-free listens again after each reply; speed 0.75×, 1× or 1.25×, beginners start at 0.75×; all three also in Settings | P1 | Must | The first sentence starts speaking before the whole reply has arrived; tapping while it speaks stops it and starts listening | ✅ web and iPhone (`POST /v1/coach/stream`) |
| H3 | ★ **Word alignment** — tap any word to see its pair; new-to-you words highlighted | P1 | Must | Each source token maps to zero or more target tokens; unknown words flagged `is_new` | ✅ |
| H4 | ★ **Ambient capture** — always-on or scheduled windows; transcribes your sentences in the background | P2 | Must | With capture on and phone locked, sentences spoken over 10 min appear in Moments | 🟡 own-voice filter in (H6); long-run background checks on a device still to do |
| H5 | **Quick capture** — Action Button, Lock Screen and Control Center controls, Siri "How do I say…" App Intent | P2 | Should | Pressing the Action Button starts hold-to-talk without opening the app | ✅ App Intents + Siri phrases (How do I say, What does it mean, Talk now, Capture, Review). Talk and Review buttons plus a Capture toggle for Control Center, the Lock Screen and the Action Button (ios/Widgets) |
| H6 | ★ **Own-voice filter** — 30-second enrolment; only your voice is kept | P2 | Must | Background TV speech isn't stored | ✅ iPhone. On-device voiceprint (mel cepstrum and pitch statistics) plus a loudness check for far sources; Relaxed, Balanced or Strict; skipped sentences kept on the phone until midnight with "That was me", which also adapts the profile. Method and limits in research/own-voice. A neural speaker embedding is the next step |
| H7 | **Privacy controls** — pause, "forget last 10 minutes", auto-delete after N days, never-record places | P2 | Must | "Forget last 10 min" removes those utterances locally and on the server | ✅ pause, forget last 10 min, auto-delete, never-record places (iPhone, on-device geofences) |
| H8 | **Moments** — day timeline of captured sentences; swipe to save or delete | P2 | Should | Today's moments render grouped by hour | ✅ web and iPhone: by hour, day by day, swipe to delete, forget last 10 min |
| H9 | **Phrasebook** — saved sentences with audio, searchable | P1 | Should | Saving a translation adds it to the Phrasebook | ✅ on device |
| H10 | Pendant / Bluetooth mic input (e.g. Omi) | P3 | Could | Pendant audio flows into the same pipeline | ✅ iPhone (21-pendant.md). Omi protocol over Bluetooth LE, PCM, mu-law and Opus, auto reconnect, background streaming. Not yet tried with a device |

## Anticipate — know what's coming

| ID | Feature | Phase | Priority | Happy-path acceptance | Status |
|---|---|---|---|---|---|
| A1 | ★ **Recurring scenarios** — topics you keep talking about become scenarios (e.g. "neuroscience", "cooking") | P2 | Must | 3+ utterances on a topic within 7 days creates a suggested scenario | ✅ |
| A2 | ★ **Upcoming scenarios from Calendar** — opt-in; titles read on device, only title, time and a category sent | P2 | Must | "Dentist Thu 10:00" creates a "At the dentist" scenario due Wed evening | ✅ |
| A3 | **"I have this coming up"** — create a scenario by typing or saying it, with optional details; the scene builder agent drafts the pack | P1 | Must | "Parent-teacher meeting next week" creates a scenario with a prep pack | ✅ |
| A4 | ★ **Prep pack** — 8–12 key phrases, likely questions you'll hear, rescue phrases | P1 | Must | Every scenario has a pack with at least 8 phrases and 3 rescue phrases | ✅ |
| A5 | **Prep timing** — reminder the evening before or 2 h before | P2 | Should | A calendar scenario schedules one reminder within the notification budget | ✅ server plan: evening before and 2 h before, moved out of quiet hours |

## Library — scenes other learners have built

| ID | Feature | Phase | Priority | Happy-path acceptance | Status |
|---|---|---|---|---|---|
| L1 | ★ **Scene library search** — find a scene by typing or saying it; matching is by meaning (vector search), not keywords, and only shows scenes in your Spanish variety | P1 | Must | "going to the dentist's" finds "At the dentist" | ✅ |
| L2 | **Use a library scene** — add a ready-made scene with its prep pack at once, no waiting for generation | P1 | Must | Using "At the dentist" creates your scene with ≥ 8 key phrases and counts one more use | ✅ |
| L3 | ★ **Share new scenes** — a scene you build is generalised (names, places and other personal details removed) and added to the library only if nothing the same or similar is there; anonymous by default, your name only if you choose | P1 | Must | Building "At the dentist's" when "At the dentist" exists adds nothing and links yours to it; an anonymous share stores no link to you | ✅ |
| L4 | **Report a scene** — any learner can report a library scene; three reports hide it until reviewed (App Store guideline 1.2) | P1 | Must | The third report hides the scene from search | ✅ |

## Rehearse — practise the exact moment

| ID | Feature | Phase | Priority | Happy-path acceptance | Status |
|---|---|---|---|---|---|
| R1 | **Voice role-play** — the coach plays the other person; difficulty dial (gentle / real / fast) | P2 | Must | A 6-turn dentist role-play completes with a summary | ✅ |
| R2 | **Hints and escape hatch** — "say it in English" any time, get the Spanish back | P2 | Must | Saying an English line mid-role-play returns its Spanish and continues | ✅ |
| R3 | ★ **Rescue-phrase drill** — "¿Puede repetir?", "Más despacio, por favor", "¿Cómo se dice…?" | P2 | Should | Drill covers the pack's rescue phrases with speak-to-answer | ✅ |
| R4 | ★ **Live lifeline** — whisper "¿cómo se dice…?" in a real conversation, hear the word in AirPods | P3 | Could | Whispered English word returns Spanish audio in < 1.5 s | ✅ iPhone (19-lifeline.md). Phrasebook first, then Apple's on-device model and the coach in a race, and each lookup is saved for review. Latency still to be measured on a device |
| R5 | **Shadowing** — listen, repeat, compare | P2 | Should | Word-level match shown after each attempt | ✅ |

## Retain — keep what you learn

| ID | Feature | Phase | Priority | Happy-path acceptance | Status |
|---|---|---|---|---|---|
| T1 | ★ **Word batches with reasons** — 5–10 items, each with a why ("you said *mind* 9× this week") | P1 | Must | Batch returns 5–10 items, each with a non-empty reason and source | ✅ |
| T2 | **FSRS scheduling** — every item reviewed at its optimal moment | P1 | Must | Rating "Good" on a new item schedules the next review days later; "Again" schedules it sooner | ✅ |
| T3 | **Review session** — see English → recall → reveal → rate; or speak the answer | P1 | Must | A 10-card session completes and updates every card's schedule | ✅ |
| T4 | **Pronunciation feedback** — per-word score; misses feed the next batch | P2 | Must | A mispronounced word gets a lower score and reappears in the next batch | ✅ phoneme-level from transcripts (rule-based Spanish G2P); acoustic GOP ⬜ |
| T5 | **Notification budget** — max 3/day, quiet hours 22:00–08:00 by default | P2 | Must | A 4th notification in a day is suppressed | ✅ one planner for scenes, reviews and the Monday card; one an hour; each says why |

## Grow — raise the level, not just the niche

| ID | Feature | Phase | Priority | Happy-path acceptance | Status |
|---|---|---|---|---|---|
| G1 | ★ **Base backbone** — high-frequency core blended in by level (beginner ≈ 60% base, advanced ≈ 20%) | P1 | Must | A new user's first batch contains base items; base share falls as level rises | ✅ |
| G2 | ★ **Grammar on demand** — patterns in your own sentences trigger 60-second micro-lessons | P2 | Should | "I want that you come" → subjunctive micro-lesson | ✅ 7 hand-written lessons; from review cards and Progress |
| G3 | **Level estimate** — rough CEFR band from vocabulary known and sentence complexity | P2 | Should | Level updates weekly | ✅ on Progress, with "Use this level" |
| G4 | ★ **Confidence map** — can-do rating per scenario, before and after rehearsal | P2 | Must | Each rehearsed scenario shows before/after ratings | ✅ |
| G5 | ★ **Spanglish ratio** — share of English in your Spanish attempts, trended weekly | P2 | Must | Progress shows this week vs last week | ✅ |
| G6 | **Weekly reflection** — one calm summary card, no guilt | P3 | Should | Monday card summarises the past week | ✅ Today on Mondays, Progress always |
| G7 | ★ **Skills and XP** — five skills level up by use (Say, Scenes, Words, Sounds, Grammar), a character level from all XP, a daily cap per skill; shown quietly (a one line note, levels on Progress only); no streaks, hearts or decay | P1 | Should | Translating earns Say XP; past 400 XP in a day a skill earns nothing more until tomorrow | ✅ web and iPhone (17-skills.md) |
| G8 | ★ **Perk trees** — one perk point per character level, 15 perks that add optional ways to practise, each switchable | P1 | Should | Unlocking Speed round adds a 60 second review; switching it off hides it | ✅ web and iPhone |

## Platform — account, security, quality

| ID | Feature | Phase | Priority | Happy-path acceptance | Status |
|---|---|---|---|---|---|
| P1 | **Sign in with Apple** (+ passkeys in P3) | P1 | Must | Apple identity token → account + session | ✅ SIWA (passkeys P3) |
| P2 | **Session security** — 10-min access tokens, rotating refresh tokens with reuse detection, Keychain storage | P1 | Must | Refresh returns a new pair; reusing an old refresh token revokes the family | ✅ |
| P3 | **App Attest on every call** — only the genuine app can call the API | P1 | Must | Valid assertion passes; tampered signature is rejected | ✅ |
| P4 | **Account deletion and data export** (App Store 5.1.1(v)) | P1 | Must | Delete removes all user rows; export returns JSON of all user data | ✅ |
| P5 | **Dialect choice** — Spain, Mexico, neutral Latin American | P1 | Should | Translations follow the chosen variety (e.g. *ordenador* vs *computadora*) | ✅ |
| P6 | **Offline mode** — queue utterances, run reviews offline, sync later | P2 | Should | Airplane-mode reviews sync on reconnect | ✅ capture queue, offline reviews replayed with their real time |
| P7 | **Widgets + Live Activity** — today's batch widget; capture status in the Dynamic Island | P2 | Should | Widget shows due count | ✅ Today widget (Home small and medium, Lock Screen circular, rectangular and inline) with words due and the next scene. Capture Live Activity on the Lock Screen and in the Dynamic Island with a Stop link (ios/Widgets) |
| P8 | **Accessibility** — Dynamic Type to AX5, VoiceOver labels, Reduce Motion, no colour-only states | P1 | Must | Every screen usable at AX3 with VoiceOver | ✅ audited (research/accessibility). axe-core checks every web screen in CI and an iPhone lint checks labels, tap actions, Reduce Motion and fixed sizes. A VoiceOver walk-through on a device is still to do before release |
| P9 | **Model routing** — every agent runs on LangChain Deep Agents (LangGraph underneath) over a provider-agnostic chat model: self-hosted (OpenAI-compatible, e.g. Hearth) or cloud; on-device Apple model for short offline translations | P1 | Should | Switching `LLM_PROVIDER` changes the backend model with no code change | ✅ backend, and on the iPhone a short offline translation from Apple's on-device model when the coach can't be reached (Settings, Offline) |
| P10 | **Settings and privacy centre** — what's stored, where, and delete controls | P1 | Must | Settings lists data categories with delete actions | ✅ |
| P11 | **First-party analytics** — anonymous listed events on our own server, retention and funnel summary, switch in Settings | P1 | Must | An unlisted event is dropped and no account id is stored | ✅ web and iPhone; see 13-analytics-and-privacy.md |
| P12 | **Privacy policy** — PRIVACY.md, linked from sign-in and Settings through the server's `/privacy` | P1 | Must | `/privacy` redirects to the configured policy URL | ✅ contact address still to add |
| P13 | **Connector for Claude and ChatGPT** — a read-only MCP server with the translation card, grammar lessons and scenes, plus a plugin with a skill. Makes no model calls of its own | P1 | Should | The same server works as a custom connector in Claude and ChatGPT and costs nothing per use | ✅ server and plugin. Hosting is ready to run with `deploy/` (20-self-hosting.md), still to be deployed to a public address; directory submission ⬜ (16-connector.md) |

## What we deliberately left out

Leaderboards, hearts/lives, gems, streaks, ads, and a fixed unit path. Levels and perks never go down and never lock
anything basic (17-skills.md). See
[01-product-vision.md](01-product-vision.md#non-goals).
