# Changelog

What changed in each release. The feature ids (H4, P7 and so on) are from [docs/02-feature-list.md](docs/02-feature-list.md).

## 0.2.0 (23 December 2026)

### Learning

* **Skills and perks.** Five skills grow as you practise, with a skill tree and perks that unlock new ways to practise (Speed round, Fill the gap, Echo, Sound gym and more). Progress shows them; everywhere else you only see a short note (#20).
* **Voice first Say.** A big mic, tap to talk or hold, cut in while the coach speaks, hands-free and a speed control (#20).
* **Live lifeline (R4).** Whisper "how do I say…" in a real conversation and hear the answer in your earbuds. Your phrasebook answers first, then the phone's own model and your coach race, and every phrase is saved for review (#27).
* **Offline translation (P9).** When the coach can't be reached, Say gives a short translation from Apple's on-device model, marked as made offline (#25).

### Capture

* **Own-voice filter (H6).** After 30 seconds of reading aloud, capture keeps your sentences and skips the TV and people nearby. Skipped sentences stay on the phone until midnight, and That was me keeps one and teaches the filter. The voiceprint never leaves the phone (#28).
* **Pendant microphones (H10).** Capture can listen through an Omi-compatible Bluetooth pendant (#30).
* **Never-record places (H7).** Capture pauses inside places you mark, using on-device geofences (#13).

### iPhone

* **Widgets, controls and a Live Activity (P7, H5).** A Today widget for the Home and Lock Screen, Talk, Review and Capture controls for Control Center and the Action Button, and a capture Live Activity (#24).
* **Install without TestFlight.** An unsigned build for a free Apple ID, a Server setting, and test sign-in against your own computer (#23).
* **TestFlight from GitHub.** The iPhone workflow builds and uploads once the Apple settings are added (#18).

### Look and accessibility

* **A calm, neutral design** with less text, based on the UI and UX study (#21, #22).
* **Accessibility audit (P8)** against WCAG 2.2 AA. axe-core checks every web screen in CI and a lint checks the iPhone code (#26).

### Server and connector

* **Connector for Claude and ChatGPT (P13).** A free, read-only MCP server with the translation card, grammar lessons and scenes (#19).
* **Self-hosting.** A container image and a compose file with Postgres, Caddy or a Cloudflare tunnel, backups, and a CI job that runs the whole web test against it (#29).
* **First-party analytics and a privacy policy (P11, P12)** (#15).

### Research

* Demand check from low star reviews (#16), a UI and UX study (#21), an own voice study (#28) and an accessibility audit (#26), each in its own folder under docs/research.

## 0.1.0

The first public version: Say, scenes and the shared library, reviews, rehearsals, capture, the web test build and the backend.
