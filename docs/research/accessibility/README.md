# Accessibility audit

Can someone use Intuye with VoiceOver, with very large text, with Reduce Motion on, or without telling colours apart? We checked both apps against WCAG 2.2 at level AA, fixed what we found, and added checks to CI so the problems don't come back.

Checked 23 December 2026. Run it again after any redesign, and do the manual checks at the end before a release.

## What we asked

| Question | Why it matters for Intuye |
|---|---|
| Do screen readers hear the same words the screen shows? | Speech recognition users and VoiceOver users both act on the visible label |
| Does every control have a name and a role? | Icon buttons, the skill tree and the interlinear words are custom controls |
| Is anything a control inside another control? | The review card both reveals on tap and holds a mic button |
| Does motion respect Reduce Motion? | Cards slide, lists spring and the transcript scrolls itself |
| Does text grow without breaking the layout? | Fixed widths and fixed font sizes stop Dynamic Type |

## Findings

### Most apps fail basic checks, and automated tools find most of it

Large studies keep finding accessibility problems in nearly every app they test. An analysis of over 1,000 Android apps found almost all of them had issues that hinder disabled users (Alshayban, Ahmed and Malek, ICSE, May 2020). A study of image based buttons across thousands of apps found unlabeled buttons to be one of the commonest barriers (Ross, Zhang, Fogarty and Wobbrock, ACM Transactions on Accessible Computing, April 2020). Automated checks catch a large share of these, which is why we run one on every pull request rather than auditing once.

### WCAG 2.2 is the current bar

WCAG 2.2 became a W3C Recommendation on 5 October 2023 and adds criteria such as target size and focus not obscured to 2.1 (W3C, October 2023). The ones that mattered most here were 2.5.3 Label in Name (the accessible name contains the visible text), 4.1.2 Name, Role, Value, 1.3.1 Info and Relationships, and 2.3.3 Animation from Interactions.

### What the web audit found

axe-core, run on every screen of the end to end test, reported 35 serious or critical problems across 30 screens.

| Problem | Where | Fix |
|---|---|---|
| Accessible name didn't contain the visible words (2.5.3) | Interlinear words, the capture bar, the difficulty button, partner bubbles, grammar rows | Names now come from the visible text, with short screen reader only joins like ", Spanish:" |
| Missing language name in a label | Scene phrases read ", : desde ayer" | Scene phrases pass the language |
| A control inside a control (4.1.2) | The review card, and the skill tree drawn as an image holding buttons | The card is no longer a button and has a real Show answer button, and the tree is a labelled group |
| Progress bars with no name | Skill XP bars | Each bar is named after its skill |
| Form fields with no name | Settings pickers and the scene date | Each has a label |

After the fixes the audit reports none, serious or minor.

### What the iPhone review found

| Problem | Fix |
|---|---|
| Card, list and onboarding springs ignored Reduce Motion | They become short cross fades, and auto scrolling stops animating |
| Rehearsal bubbles reacted to taps but weren't announced as buttons | Button trait, plus a Play again action |
| The review card's reveal had no hint | "Double-tap to show the answer" |
| A fixed 76 point time column in Settings and a fixed width Go button | The column scales with text size, and the button grows to fit |
| Skill tree labels could overlap at the largest sizes | The diagram caps its labels, and the perk list under it scales fully |

Icon only buttons already had labels, and states are never shown by colour alone (the capture dot is filled or hollow, perks say Locked, Available or On).

## Rules for Intuye

| Rule | Because |
|---|---|
| Let the visible text be the name, and add only short screen reader joins | Label in Name, and VoiceOver hears what sighted users see |
| Never nest controls, give the inner action its own button | Screen readers can't reach controls inside a control |
| Every animation checks Reduce Motion | Springs and slides can make people unwell |
| No fixed widths or sizes on text | Dynamic Type has to work up to the accessibility sizes |
| New screens join the end to end test | That is where axe-core checks them |

## What we built

| Part | What it does |
|---|---|
| `web/e2e/flow.js` | Runs axe-core with the WCAG 2.0, 2.1 and 2.2 A and AA rules on every screen it photographs. Serious and critical problems fail the build, others are printed |
| `scripts/a11y_lint.py` | Flags icon only buttons without labels, tap gestures without an accessibility action, animations that ignore Reduce Motion and fixed font sizes in the iPhone code. Runs in the Design tokens job |

## Limits

* Automated checks miss problems that need judgement, such as whether a label makes sense or the reading order is logical.
* The iPhone checks are a code lint, not a run of the app. Xcode's accessibility audit needs a UI test target and a signed in test account, which we don't have in CI yet.
* Nobody who relies on VoiceOver or Switch Control has used Intuye yet.

## Next steps

1. Before each release, walk through onboarding, Say, a scene, a review and Settings with VoiceOver on, at the largest accessibility text size, and with Reduce Motion on.
2. Add a UI test target that signs in with test sign-in and calls `performAccessibilityAudit()` on each tab.
3. Ask two learners who use VoiceOver to try Say and a rehearsal, and fix what they hit first.

## Sources

* Alshayban, Ahmed and Malek, [Accessibility issues in Android apps: state of affairs, sentiments, and ways forward](https://doi.org/10.1145/3377811.3380392), ICSE, May 2020
* Ross, Zhang, Fogarty and Wobbrock, [An epidemiology inspired large scale analysis of Android app accessibility](https://doi.org/10.1145/3348797), ACM Transactions on Accessible Computing, April 2020
* W3C, [Web Content Accessibility Guidelines (WCAG) 2.2](https://www.w3.org/TR/WCAG22/), W3C Recommendation, 5 October 2023
* Deque, [axe-core](https://github.com/dequelabs/axe-core), the rules engine the web audit uses
