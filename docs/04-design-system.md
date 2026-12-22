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
| Card (`surface`, or a tint `Wash`) | 0.99 | 0.26 |
| Sheet (`surfaceRaised`) | 1.00 | 0.30 |

Text stops short of the extremes: body text is L 0.26 on the light page (13.7:1) and L 0.94 on the
dark page (14.5:1), well past WCAG's 4.5:1 without the glare of black on white or the halo of white
on black. Each screen carries a faint glow at the top, mixed from two tints' `Ambient` strength
(Today: sand + rose; Say: sea + plum; Scenes: sage + sea; Progress: plum + sea; Review: sea + sage;
Rehearse: sage + sand), and cards that hold a particular kind of thing sit on that tint's `Wash`
(the next scene, today's words, rescue phrases, what you'll hear, your Spanglish trend, answers).

### Families

| Family | Hue | Meaning | Why this hue |
|---|---|---|---|
| **Ink** | 262° (blue-black, very low chroma) | Text, surfaces, borders | Writing ink, so your words read like your own handwriting |
| **Azulejo** | 270° ultramarine | The only accent: things you can tap (actions, links, the mic) | The blue of Spanish tilework; deeper and more violet than iOS default blue, so it doesn't read as "untinted" |
| **Azafrán** | 80° saffron | The highlighter on new words; attention | A highlighter pen marks what's new, and saffron is unmistakably Spanish without flag clichés |
| **Olivo** | 135° olive | Success, *Got it* | Calm rather than neon "success green" |
| **Granada** | 24° pomegranate | Errors, *Forgot* | Warm red that sits with saffron instead of fighting it |

### Sober tints

Five quiet families on the same lightness scale, each in six strengths from one recipe: text (L 0.45 / 0.84), subtle for chips and tiles (L 0.92 / 0.34), wash for cards (L 0.97 / 0.28), ambient for the screen glow (L 0.90 / 0.30), vivid for skill fills, bars and icons (L 0.60 / 0.74) and deep for the edge under a chunky button or gem (L 0.52 / 0.55). Text, subtle, wash and ambient say
**what something is about** or **why it's here**, never "tap me", and always sit next to a label. A
tint's text on its own chip is 5.6:1 or better in light mode and 7.1:1 in dark; body text on any wash
is 12:1 or better.

| Tint | Hue | Scenes about | Why a word is here | Also |
|---|---|---|---|---|
| **Salvia** (`sage`) | 150° sage | Health and body | For a scene coming up | Rehearsal partner's bubbles |
| **Mar** (`sea`) | 215° slate sea | Work and study | You said it | English → Spanish label, "words ready" |
| **Arena** (`sand`) | 78° sand | Home and family | Core Spanish for your level | "You asked" label, "Heard at" stamps |
| **Rosa** (`rose`) | 12° dusty rose | Food and friends | You keep missing it | Notifications row |
| **Ciruela** (`plum`) | 320° plum | Travel and errands | A topic you talk about | Spanish → English label, the Spanglish trend line |

A scene's tint comes from its topic, then its title (keyword match), falling back to a stable hash
of the text. Readiness dots take the scene's tint. Code: `Tint` in `DesignSystem/Tint.swift`, `.t-*`
classes in the web build.

### Semantic tokens (use these, never ramps, in code)

| Token | Light | Dark | Use |
|---|---|---|---|
| `canvas` | `#EBEFF6` (L 0.95) | `#151A21` (L 0.21) | The page, under everything (light: a soft mist, not white; dark: deep slate, not black) |
| `surface` | `#FAFCFE` (L 0.99) | `#1F252D` (L 0.26) | Cards, grouped rows: one layer above the page |
| `surfaceRaised` | `#FDFEFF` (L 1.00) | `#282E38` (L 0.30) | Sheets and popovers: one more layer |
| `sunken` | `#E2E8EF` (L 0.93) | `#0F141A` (L 0.19) | Input wells, segmented controls |
| `textPrimary` | `#1C232E` (L 0.26) | `#E6EAEF` (L 0.94) | Spanish lines, titles, body (never pure black or white) |
| `textSecondary` | `#4F5763` (L 0.46) | `#B0B6C0` (L 0.78) | Your words (source line), captions |
| `textTertiary` | `#69717C` (L 0.55) | `#8E949E` (L 0.67) | Large hints, placeholders only |
| `hairline` | `#D2D8E1` (L 0.88) | `#303741` (L 0.34) | Dividers (decorative) |
| `borderStrong` | `#727B88` (L 0.58) | `#737B86` (L 0.58) | Input borders, control outlines |
| `accent` | `#3655CD` (L 0.50) | `#A2BCFF` (L 0.80) | Links, tappable text and icons |
| `accentFill` | `#3959DA` (L 0.52) | `#90AEFF` (L 0.76) | Primary buttons |
| `accentDeep` | `#2239A1` (L 0.40) | `#5774CD` (L 0.58) | The edge under a primary button (decorative) |
| `onAccent` | `#FAFCFF` (L 0.99) | `#101524` (L 0.20) | Text on primary buttons |
| `accentSubtle` | `#D6E2FE` (L 0.91) | `#283350` (L 0.33) | Secondary buttons, selected rows |
| `highlight` | `#F4D397` (L 0.88) | `#644B18` (L 0.43) | New-word mark, paired-word mark |
| `onHighlight` | `#1C232E` (L 0.26) | `#EFF2F6` (L 0.96) | Text on the highlight |
| `success` | `#345F2A` (L 0.44) | `#A2D098` (L 0.81) | Got it, readiness up |
| `warning` | `#755010` (L 0.46) | `#E6C183` (L 0.83) | Attention |
| `danger` | `#A53332` (L 0.49) | `#F19E97` (L 0.78) | Forgot, errors, destructive |
| `focusRing` | `#4F6DCC` (L 0.56) | `#99B5FE` (L 0.78) | Keyboard / Full Keyboard Access focus |
| `xp` | `#C17A00` (L 0.64) | `#F4BF3F` (L 0.83) | XP badge, level ring, perk points |
| `onVivid` | `#FFFFFF` | `#0D1624` (L 0.20) | Bold labels and numbers on any `*Vivid` fill or `xp`; checked as large text against each |
| `sage` / `Subtle` / `Wash` / `Ambient` / `Vivid` / `Deep` | `#09672E` / `#C4F2CC` / `#E8FCEB` / `#B4EFBF` / `#009A46` / `#007F38` | `#9BDDA8` / `#114320` / `#162E1C` / `#0D371A` / `#5AC576` / `#298646` | Text, chips, cards, screen glow, skill fills, the edge under them |
| `sea` / `Subtle` / `Wash` / `Ambient` / `Vivid` / `Deep` | `#006071` / `#B5F0FF` / `#E6FAFF` / `#A0ECFF` / `#0090A8` / `#00768A` | `#76DBF3` / `#003F4B` / `#052D35` / `#00343E` / `#00BFDE` / `#007F95` | Text, chips, cards, screen glow, skill fills, the edge under them |
| `sand` / `Subtle` / `Wash` / `Ambient` / `Vivid` / `Deep` | `#714D00` / `#FFE0B0` / `#FFF4E4` / `#FFD79A` / `#A97500` / `#8B6000` | `#EFC37E` / `#4C3200` / `#34250B` / `#3F2900` / `#DE9D16` / `#966800` | Text, chips, cards, screen glow, skill fills, the edge under them |
| `rose` / `Subtle` / `Wash` / `Ambient` / `Vivid` / `Deep` | `#8B3343` / `#FFDADD` / `#FFF2F3` / `#FFD0D5` / `#D14A65` / `#AD3A52` | `#FFB3BB` / `#5A242D` / `#3B1E22` / `#4B1D24` / `#FA7F91` / `#B04C5D` | Text, chips, cards, screen glow, skill fills, the edge under them |
| `plum` / `Subtle` / `Wash` / `Ambient` / `Vivid` / `Deep` | `#723C7E` / `#F8D8FF` / `#FDF1FF` / `#F6CEFF` / `#AB58BE` / `#8E479D` | `#E8B6F3` / `#4A2951` / `#312035` / `#3D2143` / `#D489E5` / `#9256A0` | Text, chips, cards, screen glow, skill fills, the edge under them |

**Rule:** colour is never the only signal. Rating buttons pair colour with a label and an SF Symbol;
new words pair the highlight with VoiceOver "new word".

## Play

The friendly layer that sits on the calm one: brighter, chunkier and a little game like, without
turning learning into a slot machine (see [17-skills.md](17-skills.md)).

- **Skill colours.** Each skill owns a tint: Say `sea`, Scenes `plum`, Words `sand`, Sounds `rose`,
  Grammar `sage`. Its vivid shade fills its buttons, bar, gem and tree; its deep shade is the edge
  underneath. Text on a vivid fill is always `onVivid` (white in light mode, near black in dark).
- **Chunky controls.** Buttons and cards stand on a 3 to 6 pt ledge in a darker shade, and pressing a
  button drops it onto its ledge. Code: `ChunkyButtonStyle`, `.lcSkill(tint)` and `LCCard` on iPhone,
  `.btn`, `.btn.k` and `.card` in `web/play.css`.
- **Rounded type for the interface.** SF Pro Rounded on iPhone (`.fontDesign(.rounded)` at the root)
  and Nunito on the web; the target language keeps New York.
- **Celebrations.** An XP toast slides in after an action that earns XP. A level up gets a full
  screen moment with a gem, confetti and one line; a character level adds *Open the skill tree*.
- **The skill tree** is a constellation: a night sky in dark mode, a dawn sky in light mode. Unlocked
  perks glow in the skill's colour, available ones pulse, locked ones are outlined with a lock and
  the level they need.
- **The big mic** is 84 pt with three looks: the skill colour when idle, `rose` while listening (with
  a ring that follows your voice), the deep shade with a stop symbol while the coach speaks.

Reduce Motion turns off confetti, pulses and the mic ring; celebrations become a plain fade.

## Typography: two voices

| Role | Face | Why |
|---|---|---|
| UI, your words | **SF Pro Rounded** (system, `.rounded` design; Nunito on the web) | Native, legible at every Dynamic Type size, and friendlier than the default |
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
  Cards are `surface` on `canvas` with a 2 pt `hairline` stroke and a 3 pt ledge underneath (see Play); no blurred drop shadows.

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
| **BigMicButton** | 84-pt circle on a ledge, level ring | Tap to talk until a pause, hold to talk, tap while speaking to cut in; VoiceOver: double-tap acts like a tap |
| **HoldToTalkButton** | 64-pt circle, level ring | Smaller mic for drills; VoiceOver: double-tap to start, double-tap to stop |
| **XPBadge / CharacterCard / SkillTree / PerkSheet** | Level and XP; level ring with a bar per skill; constellation; perk detail with unlock or switch | See 17-skills.md |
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
