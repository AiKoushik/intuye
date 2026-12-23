# Design system

Native SwiftUI on iOS 26+, following Apple's Human Interface Guidelines and Liquid Glass materials.
The identity comes from three choices: **ink and tile** colour, **two voices** in type, and the
**interlinear line** as the signature component.

## Colour

### Method

1. **Defined in OKLCH.** Every hue family is a tonal ramp with the same lightness steps, so `500` in
   one family looks as light as `500` in any other (Ottosson, *A perceptual color space for image
   processing*, Dec 2020). This is what lets us swap a hue without re-checking every screen by eye.
2. **Chroma follows an envelope** — highest at mid-lightness, tapering towards white and black — so the
   lightest tints never go neon and the darkest shades never go muddy.
3. **Gamut-mapped twice.** Each colour is mapped into Display P3 (what iPhones show) and separately into
   sRGB (fallback and contrast maths) by reducing chroma at constant lightness and hue, the CSS Color 4
   approach.
4. **Contrast-checked automatically** against WCAG 2.2 (W3C, Oct 2023): text 4.5:1, large text and UI
   3:1; in Increase Contrast mode, 7:1 and 4.5:1. `generate.py --check` fails the build if any pair
   drops below. Current result: **344 checks, 0 failing** — see
   [`design/tokens/build/contrast-report.md`](../design/tokens/build/contrast-report.md).
5. **Four appearances per token:** light, dark, light + high contrast, dark + high contrast, shipped as
   Display P3 colour sets in `Assets.xcassets`.

Pipeline: `design/tokens/source.json` → `generate.py` → asset catalog + `ColorTokens.swift` +
`tokens.css` + report.

### Layers, not flat white or black

Every screen is built from lightness layers so cards, sheets and wells separate without heavy borders:

| Layer | Light (L) | Dark (L) |
|---|---|---|
| Well (`sunken`) | 0.93 | 0.19 |
| Page (`canvas`) | 0.95, soft mist | 0.22, deep slate |
| Card (`surface`) | 0.99 | 0.26 |
| Sheet (`surfaceRaised`) | 1.00 | 0.30 |

Text stops short of the extremes: body text is L 0.26 on the light page (13.7:1) and L 0.94 on the
dark page (14.5:1), well past WCAG's 4.5:1 without the glare of black on white or the halo of white
on black. Pages and cards are neutral: no glows at the top of screens and no tinted card backgrounds.
What a card is about shows in its chip or tile (see [the UI and UX study](research/ux/README.md)).

**Rule:** colour is never the only signal. Rating buttons pair colour with a label and an SF Symbol;
new words pair the highlight with VoiceOver "new word".

## Progress and voice

Progress is information, not a reward, and the voice controls show their state in themselves rather
than in text around them. The rules come from [the UI and UX study](research/ux/README.md).

- **Skill colours are markers.** Each skill owns a tint (Say `sea`, Scenes `plum`, Words `sand`,
  Sounds `rose`, Grammar `sage`) used only for its dot, its thin bar on Progress and its filled nodes
  in the skill tree. Anything on a filled tint is `onTint`.
- **A quiet note for XP.** After an action that earns XP, a one line note ("+10 Say", "Say level 3",
  "Level 4, new perk point") shows at the top for about two seconds on a material capsule. It never
  blocks anything, makes no sound, and VoiceOver announces it once.
- **Levels live on Progress.** A 60 pt ring in the accent for the overall level, a 6 pt bar per skill,
  four plain counts, and the way into the skill tree. No badges on other screens.
- **The skill tree** is a plain tree on a card: the skill's level at the bottom, one perk above it,
  two branching off. Unlocked perks are filled with the skill's tint, available ones are outlined in
  it, locked ones are outlined in grey with a lock.
- **The mic** is a 72 pt accent circle. Listening adds a soft ring that follows your voice, and
  speaking turns it into a stop button on the subtle accent. Hands-free and speed sit either side as
  icon plus label chips.

Reduce Motion turns off the listening ring and the note's fade.

## Typography: two voices

| Role | Face | Why |
|---|---|---|
| UI, your words | **SF Pro** (system; the system UI font on the web) | Native, legible at every Dynamic Type size |
| Spanish lines, coach speech | **New York** (system serif, `.serif` design) | Gives Spanish its own voice, a slightly literary one, clearly distinct from the UI |

Both are system faces, so Dynamic Type, optical sizing and localisation come free, with no licensing.

### Scale (maps to Dynamic Type styles; sizes shown at the default "Large" setting)

| Token | Text style | Face | Size / leading | Weight | Use |
|---|---|---|---|---|---|
| `display` | `.largeTitle` | SF Pro | 34 / 41 | Bold | Tab titles |
| `spanishXL` | `.title` | New York | 28 / 34 | Regular | Review card back, hero Spanish |
| `spanish` | `.title3` | New York | 20 / 25 | Regular | Interlinear Spanish line |
| `headline` | `.headline` | SF Pro | 17 / 22 | Semibold | Card titles |
| `body` | `.body` | SF Pro | 17 / 22 | Regular | Body |
| `source` | `.callout` | SF Pro | 16 / 21 | Regular | Interlinear source line (your words) |
| `caption` | `.footnote` | SF Pro | 13 / 18 | Regular | Reasons, metadata |

Sentence case everywhere. No all-caps labels. Numbers use tabular figures where they change in place.

## Space, shape, depth

- **Spacing:** 4-pt grid — `xs 4 · s 8 · m 12 · l 16 · xl 24 · xxl 32 · xxxl 48`. Screen margins 20 pt.
- **Radii by hierarchy (continuous corners):** sheets 28 · cards 20 · controls 12 · chips capsule.
  Nested radius = outer − padding, so corners stay concentric.
- **Depth:** system materials (Liquid Glass for tab bar and accessory, `.regularMaterial` sheets).
  Cards are flat `surface` on `canvas` with a 1 pt `hairline` stroke; buttons are flat; no drop shadows.

## Motion and haptics

| Moment | Motion | Haptic |
|---|---|---|
| Tap a word (pair lights up) | Highlight grows from the word baseline, 180 ms ease-out | `.selection` |
| Hold-to-talk press | Button scales 0.96, mic ring pulses with input level | `.impact(.soft)` on press and release |
| Result arrives | Spanish line resolves from shimmer; spring (response 0.35, damping 0.85) | none |
| Rating | Card slides away in the direction of the rating | `.success` for Got it / Easy |
| Forget last 10 min | Rows collapse | `.warning` |

**Reduce Motion:** springs and slides become 150 ms cross-fades; the shimmer and mic pulse become static.

## Iconography

SF Symbols only, matched to text weight. Key symbols: `waveform` (capture), `mic.fill` (hold to
talk), `text.bubble` (Say), `theatermasks` (Scenes), `chart.line.uptrend.xyaxis` (Progress),
`star` (save), `lifepreserver` (rescue phrases), `calendar` (upcoming).

## Components

| Component | Anatomy | Notes |
|---|---|---|
| **InterlinearLine** | Source tokens row (SF Pro, secondary) over target tokens row (New York, primary); alignment links | Wraps by alignment group so pairs never split across lines; tap highlights pair with `highlight`; `is_new` tokens carry a persistent underline mark |
| **ResultCard** | InterlinearLine, direction chip, save star, optional "More natural" disclosure | Brief by default: no explanation text unless the user asked |
| **AnswerCard** | Plain text, ≤ 3 sentences | Only for explicit questions |
| **BigMicButton** | 72-pt accent circle, level ring while listening, stop symbol while speaking | Tap to talk until a pause, hold to talk, tap while speaking to cut in; VoiceOver: double-tap acts like a tap, the hint is read instead of shown |
| **HoldToTalkButton** | 64-pt circle, level ring | Smaller mic for drills; VoiceOver: double-tap to start, double-tap to stop |
| **XPNote / CharacterCard / TreeDiagram / PerkSheet** | One line note; level ring with a bar per skill; plain tree; perk detail with unlock, switch and Try it | See 17-skills.md |
| **WordChip** | Capsule, Spanish word, optional new mark | — |
| **ReviewCard** | Cue, context, reveal, reason | Four `RatingButton`s below |
| **RatingButton** | Label + symbol + semantic colour | Forgot (`danger`), Hard (`warning`), Got it (`success`), Easy (`accent`) |
| **ReadinessDots** | 5 dots, filled to rating | Value read by VoiceOver as "3 of 5" |
| **SceneRow** | Title, due label, ReadinessDots | — |
| **CoachBubble / YouBubble** | Serif Spanish / SF Pro | Coach bubble tap reveals English close line |
| **CapturePill** | Bottom accessory: status dot + label + count | Dot is also shape-coded (filled = on, ring = off) |

## Prototype

`design/prototype/index.html` is a clickable, phone-sized prototype of the key screens using the
generated `tokens.css`. Tap words in the interlinear lines; flip the review card; toggle dark mode.
