# The connector for Claude and ChatGPT

A small version of Intuye that people can add to Claude, ChatGPT or any other MCP host, so they meet Intuye where they already are and come to the app for the rest.

It's one read-only MCP server at `/mcp` on the backend ([`backend/app/connector/`](../backend/app/connector/)), plus a plugin package in [`integrations/plugin/`](../integrations/plugin/) that bundles the connector with a skill.

## What it costs us

Nothing per use. The connector makes no model calls. The person's own assistant writes the translations and scene phrases under their own plan, and our tools add what's ours, the language packs, the hand-written lessons, the shared scene library and the card. The only work on our server is a database read, a library search and some formatting.

Library search embeds the query. With `EMBED_PROVIDER=hash` that costs nothing, and with a local embedding model it's a few milliseconds on our own hardware.

## What's in it

Each feature works fully, so nobody gets stuck halfway. The connector just has fewer features than the app.

| Feature | Tools | What happens |
|---|---|---|
| Say it your way | `show_translation` | The assistant translates close to the person's words, and the tool shows it as Intuye's word by word card with new words marked and a lesson link when a pattern matches |
| Grammar on demand | `grammar_lesson` | A pattern found in the sentence, or a lesson id, returns the hand-written 60 second lesson with three examples and a check the person answers on the card |
| Scenes | `find_scenes`, `get_scene`, `show_scene` | Search the shared library by meaning and open a scene, or show phrases the assistant wrote for a new situation, with Intuye's stuck phrases by default |
| | `list_languages` | Languages, varieties and lesson ids, read from the packs |

Every tool is marked read only and makes no changes. Phrases on the card play with the device's own voice when it has one.

**Only in the app.** Rehearsal with a partner who answers, daily words with spaced review, pronunciation scoring and shadowing, capture, progress, reminders, Siri, and adding scenes to the shared library. Connector scenes are never saved to the library, so the library keeps its curation.

## Store rules we follow

* No upsell, prices or "upgrade" text anywhere, in tool results or on the card. OpenAI's guidelines forbid promoting upgrades and ads, and Anthropic rejects tool descriptions that promote products.
* The card has one small "Made with Intuye" link to `APP_INFO_URL`, an informational page. When `PUBLIC_URL` is set it goes through `/go/app`, which counts the click.
* The skill mentions the app only when the person asks for something the connector doesn't do.
* Tool descriptions say what each tool does and never tell the model how to behave. How to use them well is in the server's `instructions` and in the skill.

## The card

One MCP App, `ui://intuye/card-v1.html` ([`card.html`](../backend/app/connector/card.html)), renders translations, lessons and scenes. It uses the web build's design tokens (inlined from `web/tokens.css` when the server starts), follows the host's light or dark theme, and needs no outside requests. It has the app's look: the device's rounded system font where there is one (the host's font otherwise), chunky option buttons and a tag in the colour of the skill the card belongs to (Say, Grammar or Scenes). Skills, XP and perks stay in the app. Hosts without MCP Apps get the same content as text.

Change the URI to `card-v2.html` when the card changes in a way that would break a cached copy.

## Settings

| Setting | Default | What it does |
|---|---|---|
| `MCP_ENABLED` | `true` | Serve `/mcp` |
| `MCP_RATE_LIMIT_PER_MINUTE` | `600` | Requests per minute per address, a guard against floods. Claude and ChatGPT call from their own servers, so many people share one address, and each call is cheap |
| `MCP_ALLOWED_HOSTS` | empty | Host names to accept, such as `api.intuye.app`. Empty accepts any |
| `APP_INFO_URL` | the repository README | Where the card's link goes. Point it at the website once it exists |
| `PUBLIC_URL` | empty | This server's public address. When set, the card's link is counted through `/go/app` |
| `MCP_UI_DOMAIN` | empty | A dedicated sandbox domain for the card, in one host's own format. Leave it empty unless a store's review asks for it |
| `OPENAI_APPS_CHALLENGE` | empty | The token OpenAI gives you for domain verification, served at `/.well-known/openai-apps-challenge` |
| `ANALYTICS_CONNECTOR` | `true` | Count tool calls and link clicks |

## Try it from your PC today

1. Start the backend as usual, `scripts/run-backend.ps1`. The connector is at `http://localhost:8000/mcp`.
2. Give it a public HTTPS address with a free Cloudflare quick tunnel, `cloudflared tunnel --url http://localhost:8000`. It prints an address like `https://something.trycloudflare.com`.
3. Add `https://something.trycloudflare.com/mcp` as a connector.
   * **Claude.** Plugins, Add, Add custom connector. No authentication.
   * **ChatGPT.** chatgpt.com/plugins, the plus button, Add custom MCP server, no authentication, then Create as a plugin.
4. Ask "How do I say I want you to come early in Spanish?" or "I've got a dentist appointment on Thursday, help me get ready in Spanish."

The tunnel address changes each time, so this is only for trying it. To check the tools without a host, run the [MCP Inspector](https://modelcontextprotocol.io/docs/tools/inspector) against the same address.

To try the plugin with its skill, upload a zip of `integrations/plugin/` in Claude (Plugins, Add, Upload plugin), or add this repository as a marketplace. `.claude-plugin/marketplace.json` serves Claude and Claude Code (`/plugin marketplace add AiKoushik/intuye`), and `.agents/plugins/marketplace.json` serves ChatGPT and Codex.

## Before publishing

1. Host the backend at a stable HTTPS address and put that address in both `integrations/plugin/.mcp.json` (Claude) and `integrations/plugin/mcp.json` (OpenAI). They hold a placeholder until then, and a test checks the two match.
2. Set `MCP_ALLOWED_HOSTS`, `PUBLIC_URL` and `APP_INFO_URL`.
3. Add a contact address to PRIVACY.md. Both directories need a published privacy policy.
4. **Anthropic.** Submit the plugin from the [developer portal](https://claude.ai/directory/manage) after `claude plugin validate integrations/plugin`. Tool titles and read-only hints are already set, and the plugin has a README and a licence. There's no sign-in, so no test account is needed.
5. **OpenAI.** Submit through the plugin portal. It needs identity verification and domain verification (set `OPENAI_APPS_CHALLENGE`). Their guidelines are at [developers.openai.com/plugins/plugin-guidelines](https://developers.openai.com/plugins/plugin-guidelines).

## Measuring it

`GET /v1/analytics/summary` now has a `connector` list with daily counts per tool and `link_clicks`. Connector events use platform `mcp` and have no install id, so they never count as app installs or in the app funnel. Compare connector use, link clicks and new app installs to see whether people come over.
