# Skills, perks and XP

Intuye keeps score the way a role-playing game does, not the way a streak app does. You get better
at what you use, like Skyrim, and every level you gain buys a new way to practise from a skill tree,
like the perk trees in Cyberpunk 2077. Nothing you earn is ever taken away.

The code lives in `backend/app/skills` (rules, levels, perks), `backend/app/routers/skills.py`
(API), `web/js/skills.js` and `ios/Intuye/Features/Skills/Skills.swift` (character sheet,
the quiet XP note and the tree).

## What it is not

The vision's non-goals still hold ([01-product-vision.md](01-product-vision.md#non-goals)):

- **No streaks, hearts or decay.** A week off costs nothing. XP and levels only go up.
- **No leaderboards or leagues.** Your character sheet is yours alone.
- **Nothing basic is locked.** Say, Ask, scenes, rehearsals, reviews, lessons and pronunciation all
  work from the first minute. Perks add optional modes on top and can be switched off at any time.
- **No paying for progress.** Perk points come from using the app, never from a purchase.

## Five skills

Each action earns XP for the skill it belongs to. Skill levels go from 1 to 30.

| Skill | Tint | Grows when you | Actions (XP) |
|---|---|---|---|
| Say | sea | translate and ask | `say` 10, `ask` 5 |
| Scenes | plum | build, prep and rehearse scenes | `scene_created` 15, `readiness` 5, `rehearsal_turn` 4, `rehearsal_finished` 20 |
| Words | sand | get batches and review | `batch` 5, `review` 3 |
| Sounds | rose | say words and phrases back | `pronounce` 4, `pronounce_right` 8, `pronounce_strict` 12, `drill` 3, `drill_right` 6 |
| Grammar | sage | open lessons and answer their checks | `lesson_opened` 5, `check_right` 15, `check_wrong` 5 |

Rules that keep it fair:

- **Daily cap.** At most 400 XP per skill per day, so repeating one action doesn't pay. Past the cap
  the response says `capped: true` and the toast doesn't show.
- **Once a day.** Readiness ratings count once per scene and phase per day; opening a lesson counts
  once per lesson per day.
- **Trying counts.** A wrong check still earns 5 XP. Being right earns more, but having a go is
  what matters.

### Levels

- Skill level *L* needs `40 + 20 × (L − 1)` XP to reach the next (40, 60, 80, …).
- Your character level is worked out from all XP together and needs `100 + 50 × (L − 1)` per level.
- Every character level after the first gives one **perk point**.

Every response that earns XP carries an `xp` object, so clients can show the one line note (and
mention a new level in it) without asking again:

```json
"xp": { "skill": "say", "gained": 10, "level": 3, "into": 25, "needed": 80, "level_up": false,
        "character_level": 2, "character_up": true, "capped": false }
```

## The skill tree

Each skill has three perks in a small tree: one at skill level 2, then two that branch off it at
levels 4 and 7. A perk is **locked** until its skill level is reached and its parent is unlocked,
**available** when it can be bought, and **unlocked** once a perk point is spent on it. Unlocked perks
are modes, on by default, with a switch to turn them off.

| Skill | Level 2 | Level 4 | Level 7 |
|---|---|---|---|
| Say | **Try it first**: the answer in the language you're learning starts hidden. Say it yourself, then reveal and compare | **Echo**: say each reply back and get a score | **Less English**: a meter shows how much of what you said was already in your language |
| Scenes | **Curveball**: your rehearsal partner throws in one surprise per scene | **No subtitles**: your partner's lines are spoken, not shown. Tap a line to read it | **Role swap**: you play the other side of the scene |
| Words | **Bigger batch**: up to 15 words a batch instead of 10 | **Fill the gap**: your own sentence with the word blanked is the cue | **Speed round**: as many cards as you can in 60 seconds |
| Sounds | **Strict ear**: pronunciation needs 90% to count, and earns more | **Minimal pairs**: tell apart and say pairs like *pero* and *perro* | **Tongue twisters**: traditional twisters to say at speed |
| Grammar | **Pattern spotter**: grammar patterns in what you say show as chips that open the lesson | **Pop quiz**: one check a day on Today from a lesson you've opened | **No choices**: lesson checks are said or typed, not picked |

Minimal pairs and tongue twisters come from the language pack (`minimal_pairs` and `twisters` in
`backend/app/languages`), so a new language brings its own.

## Usage

The character sheet also counts sentences said, questions asked, scenes built, rehearsals finished,
reviews, drills, lessons opened and checks answered right. All of it comes from the same XP log, so
nothing extra is tracked.

## API

| Method | Path | What it does |
|---|---|---|
| GET | `/v1/skills` | `{character: {level, xp, into, needed, perk_points, xp_this_week}, skills: [{id, name, tint, about, level, xp, into, needed, max}], perks: [{id, skill, name, about, level, requires, state, enabled}], modes: {perk_id: bool}, usage: {…}}` |
| POST | `/v1/skills/perks/{id}` | Spends a point and returns the new state. `404 not_found`, `409 locked` or `409 no_points` when it can't |
| PATCH | `/v1/skills/perks/{id}` | `{enabled}` switches an unlocked perk's mode on or off. `409 not_unlocked` before it's bought |
| POST | `/v1/lessons/{id}/check` | `{correct}` records a lesson check and awards Grammar XP |
| GET | `/v1/practice/pairs` | Minimal pairs for your language. `403 perk_needed` without the perk |
| GET | `/v1/practice/twisters` | Tongue twisters for your language. `403 perk_needed` without the perk |

## Data

Two tables, both deleted with the account and included in the export:

- `xp_events`: `user_id`, `action`, `skill`, `xp`, `detail` (a lesson or scene id, never what you
  said), `at`.
- `perk_unlocks`: `user_id`, `perk`, `enabled`, `at`; unique per user and perk.

## Look and feel

Progress is information, not a reward ([UI and UX study](research/ux/README.md)). XP shows as a one
line note at the top for about two seconds, with no sound and nothing to dismiss. Levels, the five
skill bars and the skill tree live on Progress, and nowhere else. Each skill's tint appears only as
its dot, its thin bar and its filled nodes in the tree. The tree is a plain diagram on a card:
filled for unlocked perks, outlined in the skill's tint when one is ready, grey with a lock when it
isn't. See [04-design-system.md](04-design-system.md#progress-and-voice).
