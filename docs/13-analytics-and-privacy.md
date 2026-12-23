# Analytics and privacy

The public policy is [PRIVACY.md](../PRIVACY.md). This page is for the team: what the apps send, how to read it,
and what to answer in App Store Connect. Keep all three in step. Change the policy whenever an event,
field or data flow changes.

## Analytics

First-party and anonymous. There's no third-party SDK. Events go to `POST /v1/events` on our own backend and
are stored in `analytics_events` without the account that sent them.

| Field | What it holds |
|---|---|
| `install_id` | Random UUID made by the app on first launch, kept in the app's own storage (iPhone `UserDefaults`, browser `localStorage`). Not the account, not the device id. |
| `name`, `detail` | One event from the list below. Anything not on the list is dropped by the server. |
| `at` | When it happened, rounded down to the hour |
| `platform`, `app_version`, `lang` | `ios` or `web`, the app version, the target language code |

Events (source of truth is `backend/app/analytics/__init__.py`)

| Event | Detail | Sent when |
|---|---|---|
| `app_open` | | The app comes to the foreground (web, on load after sign-in) |
| `onboarding_done` | | Sign-in finishes |
| `say_used` | `to_target`, `to_native`, `ask` | The coach answers on Say |
| `scene_created` | `manual`, `upcoming`, `library` | A scene is made by hand, from the calendar or from the library |
| `library_searched` | | A library search runs |
| `rehearsal_started`, `rehearsal_finished` | | A rehearsal starts or ends with a summary |
| `review_done` | | A review session closes after at least one card |
| `lesson_opened` | | A grammar lesson loads |
| `practice_done` | `drill`, `shadow` | A drill or shadowing set is finished |
| `capture_on` | `windows`, `always` | Capture is turned on |
| `own_voice_set_up` | | The own-voice filter learns a voice (the voice itself never leaves the phone) |
| `lifeline_used` | `phrasebook`, `device`, `server` | The lifeline answers, and which answer came first |
| `siri_used` | `how_do_i_say`, `what_does_it_mean`, `talk_now`, `capture`, `review`, `lifeline` | An App Intent runs |

The server also records two events for the connector ([16-connector.md](16-connector.md)), with platform `mcp` and no install id. They're never accepted from the apps, and the summary reports them apart from installs.

| Event | Detail | Sent when |
|---|---|---|
| `connector_used` | the tool's name | A connector tool runs |
| `connector_link` | | Someone opens the card's link to Intuye through `/go/app` |

Events older than `ANALYTICS_RETENTION_DAYS` (365) are deleted. Learners turn analytics off in Settings
(Your data, Share anonymous usage). Pending events are then discarded.

### Reading it

Set `ANALYTICS_TOKEN` on the server, then

```bash
curl -s -H "X-Analytics-Token: $ANALYTICS_TOKEN" "https://<server>/v1/analytics/summary?days=14"
```

It returns daily active and new installs with event counts, day 1 and day 7 retention by first-seen cohort,
and the funnel `onboarding_done`, `say_used`, `scene_created`, `rehearsal_finished` (distinct installs).
Without a token the endpoint answers 404.

## Sentence retention

Sentences (`utterances`) are deleted once they're older than the learner's `moment_retention_days`
(90 by default). That happens when the learner opens Today and in a daily sweep on the server
(`app/services/retention.py`), so learners who stop using the app are covered too.

## App Store privacy label

Answers for App Store Connect, App Privacy. Recheck them before every submission.

| Data type | Collected | Linked to the user | Used for tracking | Purpose |
|---|---|---|---|---|
| User ID (Sign in with Apple identifier) | Yes | Yes | No | App functionality |
| Name (first name, if shared) | Yes | Yes | No | App functionality |
| Other user content (sentences as text, scenes, rehearsals, calendar titles when imported) | Yes | Yes | No | App functionality |
| Product interaction (anonymous events above) | Yes | No | No | Analytics |
| Audio data | No (stays on the device) | | | |
| Voiceprint for the own-voice filter | No (stays on the device, left out of backups) | | | |
| Precise or coarse location | No (stays on the device) | | | |
| Email address, contacts, health, financial, browsing history, identifiers for advertising | No | | | |

Privacy policy URL for App Store Connect is the server's `/privacy`, which redirects to `PRIVACY_URL`
(the repository copy until the website exists).

## Still to do before launch

* Add a contact address to the Contact section of PRIVACY.md.
* Name the AI model provider in the policy if an outside one is used.
* Decide whether learners in the EU get an analytics choice in onboarding. Today it's on by default with
  a switch in Settings. A first-launch choice is the cautious reading of the EU rules on storing an id on
  the device. This needs a lawyer's view, not ours.
