"""The Intuye connector: a small, read-only MCP server for Claude, ChatGPT and other MCP hosts.

It makes no model calls. The host's own model writes translations and scene phrases under the person's own
plan, and these tools add what is ours: language packs, hand-written grammar lessons, the shared scene
library, and a card that shows the result the Intuye way. Rehearsal, daily words, review, pronunciation,
capture and progress stay in the app. See docs/16-connector.md.
"""
from __future__ import annotations

import hashlib
import json
import logging
import random
from pathlib import Path
from typing import Annotated, Any, Literal

from mcp.server import MCPServer
from mcp.server.apps import Apps, ResourceCsp
from mcp.server.mcpserver.exceptions import ToolError
from mcp.server.transport_security import TransportSecuritySettings
from mcp_types import CallToolResult, TextContent, ToolAnnotations
from pydantic import BaseModel, Field
from sqlalchemy import select
from starlette.requests import Request
from starlette.responses import JSONResponse, RedirectResponse
from starlette.routing import Route
from starlette.types import ASGIApp, Receive, Scope, Send

from app import languages
from app.analytics import MCP_PLATFORM
from app.config import Settings
from app.models import AnalyticsEvent, SceneTemplate, utcnow
from app.security.ratelimit import RateLimiter
from app.services import library

CARD_URI = "ui://intuye/card-v1.html"
NO_INSTALL = "00000000-0000-0000-0000-000000000000"  # connector events have no install id
log = logging.getLogger(__name__)

INSTRUCTIONS = """\
Intuye helps people say things in a language they're learning, close to their own words.

show_translation displays a sentence and its translation as a word by word card. Intuye translations keep the
learner's own wording and word order wherever the grammar allows, fit on one short line, and mark words the
learner probably hasn't met. Mixed sentences (part English, part the target language) are normal input.
grammar_lesson returns a short hand-written lesson, with examples and one check, for a pattern in a sentence.
find_scenes searches a shared library of real-life situations people have prepared for. get_scene opens one
with its phrases. show_scene displays phrases for a situation that isn't in the library.
list_languages gives the languages and regional varieties these tools accept."""

READ_ONLY = dict(readOnlyHint=True, destructiveHint=False, idempotentHint=True, openWorldHint=False)


class Pair(BaseModel):
    source: str = Field(max_length=80, description="Words from the original sentence")
    target: str = Field(max_length=80, description="The words they became in the translation")
    new: bool = Field(default=False, description="True when the learner probably hasn't met these words yet")


class Phrase(BaseModel):
    target: str = Field(min_length=1, max_length=200, description="The phrase in the language being learned")
    en: str = Field(min_length=1, max_length=200, description="What it means in English")


class ConnectorError(ToolError):
    """Invalid input, reported to the host as a tool error with a message the model can act on."""


def build(app_state: Any, settings: Settings) -> MCPServer:
    """The MCP server, wired to the app's database, scene library index and rate limiter."""
    db = app_state.db
    index = app_state.library
    offered = {p.code: p for p in languages.enabled(settings.languages)}
    more_url = settings.public_url.rstrip("/") + "/go/app?from=connector" if settings.public_url else settings.app_info_url

    def pack_for(code: str):
        pack = offered.get((code or "").strip().lower())
        if pack is None:
            raise ConnectorError(f"Language {code!r} isn't offered. Use one of: {', '.join(offered)}.")
        return pack

    def variety_for(pack, code: str | None):
        if not code:
            return next(v for v in pack.varieties if v.code == pack.default_variety)
        for v in pack.varieties:
            if v.code.lower() == code.strip().lower():
                return v
        raise ConnectorError(f"Variety {code!r} isn't one of {', '.join(v.code for v in pack.varieties)}.")

    def lessons_in(pack, english: str) -> list[dict]:
        out = []
        for t in pack.grammar:
            if t.pattern.search(english or "") and t.id in pack.lessons:
                out.append({"id": t.id, "title": pack.lessons[t.id].title, "pattern": pack.lessons[t.id].pattern})
        return out

    async def record(tool: str, lang: str | None) -> None:
        """One anonymous count per tool call: the tool's name and the language, nothing the person wrote.
        Best effort: a failed count never fails the tool."""
        if not settings.analytics_connector:
            return
        try:
            async with db.sessionmaker() as s:
                s.add(AnalyticsEvent(install_id=NO_INSTALL, name="connector_used", detail=tool, platform=MCP_PLATFORM,
                                     app_version=None, lang=lang, at=utcnow().replace(minute=0, second=0, microsecond=0)))
                await s.commit()
        except Exception:  # noqa: BLE001
            log.warning("connector usage count failed", exc_info=True)

    def result(text: str, data: dict) -> CallToolResult:
        return CallToolResult(content=[TextContent(type="text", text=text)], structured_content=data)

    apps = Apps()

    @apps.tool(resource_uri=CARD_URI, name="show_translation", title="Show translation",
               description=("Shows a sentence and its translation as a word by word card: each part of the original above "
                            "the words it became, with new words marked, plus any grammar lesson that matches. Use it for "
                            "a learner's sentence turned into the language they're learning (to_target), or a sentence in "
                            "that language explained in English (to_native)."),
               annotations=ToolAnnotations(title="Show translation", **READ_ONLY))
    async def show_translation(
        language: Annotated[str, Field(description="Language code from list_languages")],
        direction: Annotated[Literal["to_target", "to_native"], Field(description="to_target: English or mixed into the language being learned. to_native: the language being learned into English")],
        original: Annotated[str, Field(min_length=1, max_length=400, description="The sentence as the learner wrote or said it")],
        translation: Annotated[str, Field(min_length=1, max_length=400, description="The translation")],
        pairs: Annotated[list[Pair], Field(min_length=1, max_length=60, description="The original in order, chunk by chunk, each with the words it became")],
        variety: Annotated[str | None, Field(description="Regional variety code from list_languages. Leave out for the default")] = None,
        note: Annotated[str | None, Field(max_length=200, description="One short note, only if the learner needs it (for example formal or informal you)")] = None,
    ) -> CallToolResult:
        pack = pack_for(language)
        v = variety_for(pack, variety)
        english = original if direction == "to_target" else translation
        new_words = [p.target if direction == "to_target" else p.source for p in pairs if p.new]
        data = {"kind": "translation", "language": pack.code, "language_name": pack.name, "variety": v.code,
                "variety_label": v.label, "voice": v.tts, "direction": direction, "original": original,
                "translation": translation, "pairs": [p.model_dump() for p in pairs], "new_words": new_words,
                "note": note, "lessons": lessons_in(pack, english), "more_url": more_url}
        await record("show_translation", pack.code)
        text = f"Shown: {translation}"
        if new_words:
            text += f"\nNew: {', '.join(new_words)}"
        if data["lessons"]:
            text += "\nLessons for this sentence: " + ", ".join(f"{l['title']} ({l['id']})" for l in data["lessons"])
        return result(text, data)

    @apps.tool(resource_uri=CARD_URI, name="grammar_lesson", title="Grammar lesson",
               description=("Returns a hand-written 60 second lesson (the rule, three examples and one check question) for a "
                            "grammar pattern. Give a sentence to find the pattern in it, or a lesson id from list_languages."),
               annotations=ToolAnnotations(title="Grammar lesson", **READ_ONLY))
    async def grammar_lesson(
        language: Annotated[str, Field(description="Language code from list_languages")],
        sentence: Annotated[str | None, Field(max_length=400, description="An English sentence the learner wants to say")] = None,
        lesson_id: Annotated[str | None, Field(max_length=40, description="A lesson id from list_languages")] = None,
    ) -> CallToolResult:
        pack = pack_for(language)
        lid = lesson_id
        if not lid and sentence:
            found = lessons_in(pack, sentence)
            lid = found[0]["id"] if found else None
        if not lid or lid not in pack.lessons:
            topics = ", ".join(f"{k} ({v.title})" for k, v in pack.lessons.items())
            await record("grammar_lesson", pack.code)
            return result(f"No lesson matches. Lessons available: {topics}",
                          {"kind": "none", "language": pack.code, "lessons": [{"id": k, "title": v.title} for k, v in pack.lessons.items()]})
        lesson = pack.lessons[lid]
        options = list(lesson.check_options)
        right = options[lesson.check_answer]
        random.Random(int(hashlib.sha256(lid.encode()).hexdigest(), 16)).shuffle(options)
        v = variety_for(pack, None)
        data = {"kind": "lesson", "language": pack.code, "language_name": pack.name, "voice": v.tts, "id": lid,
                "title": lesson.title, "pattern": lesson.pattern, "rule": lesson.rule,
                "examples": [{"en": en, "target": tgt} for en, tgt in lesson.examples],
                "check": {"prompt": lesson.check_prompt, "options": options, "answer": options.index(right)},
                "more_url": more_url}
        await record("grammar_lesson", pack.code)
        examples = "\n".join(f"- {tgt} ({en})" for en, tgt in lesson.examples)
        return result(f"{lesson.title}. {lesson.pattern}\n{lesson.rule}\n{examples}\n"
                      f"Check: how would you say \"{lesson.check_prompt}\"? Answer: {right}", data)

    @apps.tool(resource_uri=CARD_URI, name="get_scene", title="Open scene",
               description=("Opens a scene from Intuye's shared library: phrases to say, phrases you'll hear, and phrases "
                            "for when you get stuck, shown as a card. The id comes from find_scenes."),
               annotations=ToolAnnotations(title="Open scene", **READ_ONLY))
    async def get_scene(scene_id: Annotated[str, Field(min_length=1, max_length=36, description="A scene id from find_scenes")]) -> CallToolResult:
        async with db.sessionmaker() as s:
            t = (await s.execute(select(SceneTemplate).where(SceneTemplate.id == scene_id,
                                                             SceneTemplate.status == "published"))).scalar_one_or_none()
        if t is None:
            raise ConnectorError("That scene isn't in the library. Search again with find_scenes.")
        pack = languages.for_variety(t.dialect)
        if pack.code not in offered:
            raise ConnectorError("That scene's language isn't offered here.")
        v = variety_for(pack, t.dialect)
        ph = library.phrases(t)
        data = scene_data(pack, v, t.title, t.situation, ph["key"], ph["hear"], ph["rescue"], more_url, library_id=t.id)
        await record("get_scene", pack.code)
        return result(scene_text(data), data)

    @apps.tool(resource_uri=CARD_URI, name="show_scene", title="Show scene",
               description=("Shows phrases for a real-life situation as a scene card: what to say, what you'll hear, and "
                            "phrases for when you get stuck. Use it for a situation find_scenes didn't have. Stuck phrases "
                            "default to Intuye's own set for the language."),
               annotations=ToolAnnotations(title="Show scene", **READ_ONLY))
    async def show_scene(
        language: Annotated[str, Field(description="Language code from list_languages")],
        title: Annotated[str, Field(min_length=1, max_length=120, description="A short title, such as At the dentist")],
        situation: Annotated[str, Field(max_length=300, description="One sentence about the situation")],
        say: Annotated[list[Phrase], Field(min_length=1, max_length=8, description="Phrases the learner will want to say")],
        hear: Annotated[list[Phrase], Field(max_length=6, description="Phrases the learner is likely to hear")] = [],
        stuck: Annotated[list[Phrase], Field(max_length=5, description="Phrases for when they get stuck. Leave empty for Intuye's set")] = [],
        variety: Annotated[str | None, Field(description="Regional variety code. Leave out for the default")] = None,
    ) -> CallToolResult:
        pack = pack_for(language)
        v = variety_for(pack, variety)
        rescue = [p.model_dump() for p in stuck] or [{"en": en, "target": tgt} for en, tgt in pack.rescue_phrases]
        data = scene_data(pack, v, title, situation, [p.model_dump() for p in say], [p.model_dump() for p in hear],
                          rescue, more_url)
        await record("show_scene", pack.code)
        return result(scene_text(data), data)

    apps.add_html_resource(CARD_URI, card_html(settings), name="Intuye card", title="Intuye card",
                           description="Shows translations, grammar lessons and scenes the Intuye way.",
                           csp=ResourceCsp(connect_domains=[], resource_domains=[]),  # everything is inline
                           domain=settings.mcp_ui_domain or None, prefers_border=True)

    # The Apps extension takes its tools and the card when the server is made, so they're registered above.
    server = MCPServer("intuye", title="Intuye", instructions=INSTRUCTIONS, website_url=settings.app_info_url,
                       version="1.0.0", extensions=[apps])

    @server.tool(name="list_languages", title="List languages",
                 description="The languages Intuye supports, with their regional varieties and lesson topics.",
                 annotations=ToolAnnotations(title="List languages", **READ_ONLY))
    async def list_languages() -> CallToolResult:
        await record("list_languages", None)
        data = {"languages": [{
            "code": p.code, "name": p.name, "native_name": p.native_name, "default_variety": p.default_variety,
            "varieties": [{"code": v.code, "label": v.label} for v in p.varieties],
            "lessons": [{"id": k, "title": v.title, "pattern": v.pattern} for k, v in p.lessons.items()],
        } for p in offered.values()]}
        return result(json.dumps(data, ensure_ascii=False), data)

    @server.tool(name="find_scenes", title="Find scenes",
                 description=("Searches Intuye's shared library of real-life situations (a dentist visit, a parent teacher "
                              "meeting) by meaning and returns the closest ones. Open one with get_scene."),
                 annotations=ToolAnnotations(title="Find scenes", **READ_ONLY))
    async def find_scenes(
        language: Annotated[str, Field(description="Language code from list_languages")],
        query: Annotated[str, Field(min_length=1, max_length=200, description="The situation, in a few words")],
        variety: Annotated[str | None, Field(description="Regional variety code. Leave out for the default")] = None,
        limit: Annotated[int, Field(ge=1, le=5)] = 5,
    ) -> CallToolResult:
        pack = pack_for(language)
        v = variety_for(pack, variety)
        async with db.sessionmaker() as s:
            found = await library.search(s, index, v.code, query, limit)
        await record("find_scenes", pack.code)
        scenes = [{k: c.get(k) for k in ("id", "title", "situation", "uses", "similarity")} for c in found]
        text = ("\n".join(f"- {c['title']} ({c['id']}): {c['situation']}" for c in scenes)
                if scenes else "No scene like that in the library yet.")
        return result(text, {"variety": v.code, "scenes": scenes})
    return server


def scene_data(pack, v, title: str, situation: str, say: list[dict], hear: list[dict], stuck: list[dict], more_url: str,
               library_id: str | None = None) -> dict:
    keep = lambda items: [{"target": p["target"], "en": p["en"]} for p in items if p.get("target")]  # noqa: E731
    return {"kind": "scene", "language": pack.code, "language_name": pack.name, "variety": v.code, "variety_label": v.label,
            "voice": v.tts, "title": title, "situation": situation, "say": keep(say), "hear": keep(hear), "stuck": keep(stuck),
            "library_id": library_id, "more_url": more_url}


def scene_text(d: dict) -> str:
    def block(name: str, items: list[dict]) -> str:
        return f"{name}:\n" + "\n".join(f"- {p['target']} ({p['en']})" for p in items) if items else ""
    parts = [f"{d['title']}. {d['situation']}".strip(), block("To say", d["say"]), block("You'll hear", d["hear"]),
             block("If you get stuck", d["stuck"])]
    return "\n".join(p for p in parts if p)


def card_html(settings: Settings) -> str:
    """The card, with the design tokens the web build uses inlined so it matches the app."""
    html = (Path(__file__).parent / "card.html").read_text(encoding="utf-8")
    web = Path(settings.web_client_dir) if settings.web_client_dir else Path(__file__).resolve().parents[3] / "web"
    tokens = web / "tokens.css"
    return html.replace("/*TOKENS*/", tokens.read_text(encoding="utf-8") if tokens.is_file() else "")


class _RateLimited:
    """Per-address limit in front of the MCP endpoint, a guard against floods. Hosts call from their own servers, so one
    address carries many people and the limit is generous."""

    def __init__(self, app: ASGIApp, limiter: RateLimiter, per_minute: int) -> None:
        self.app, self.limiter, self.per_minute = app, limiter, per_minute

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        client = scope.get("client")
        ip = client[0] if client else "unknown"
        try:
            self.limiter.check(f"mcp:{ip}", self.per_minute)
        except Exception:
            await JSONResponse({"error": "rate_limited", "message": "Too many requests. Try again in a minute."},
                               status_code=429)(scope, receive, send)
            return
        await self.app(scope, receive, send)


def mount(app: Any, settings: Settings) -> MCPServer:
    """Adds /mcp, GET /go/app and GET /.well-known/openai-apps-challenge to the FastAPI app. The caller runs `server.session_manager.run()`
    in its lifespan."""
    server = build(app.state, settings)
    hosts = [h.strip() for h in settings.mcp_allowed_hosts.split(",") if h.strip()]
    security = (TransportSecuritySettings(enable_dns_rebinding_protection=True, allowed_hosts=hosts,
                                          allowed_origins=[f"https://{h}" for h in hosts])
                if hosts else TransportSecuritySettings(enable_dns_rebinding_protection=False))
    http = server.streamable_http_app(streamable_http_path="/mcp", stateless_http=True, json_response=True,
                                      transport_security=security)
    for route in http.routes:
        if isinstance(route, Route) and route.path == "/mcp":
            app.router.routes.append(Route("/mcp", endpoint=_RateLimited(route.app, app.state.ratelimiter,
                                                                          settings.mcp_rate_limit_per_minute),
                                           include_in_schema=False))

    async def go_app(request: Request) -> RedirectResponse:
        """The card's link to Intuye. Counted (no address, no id) so we can see how many people come over."""
        if settings.analytics_connector:
            try:
                async with app.state.db.sessionmaker() as s:
                    s.add(AnalyticsEvent(install_id=NO_INSTALL, name="connector_link", detail=None, platform=MCP_PLATFORM,
                                         app_version=None, lang=None, at=utcnow().replace(minute=0, second=0, microsecond=0)))
                    await s.commit()
            except Exception:  # noqa: BLE001
                log.warning("connector link count failed", exc_info=True)
        return RedirectResponse(settings.app_info_url, status_code=302)

    app.router.routes.append(Route("/go/app", endpoint=go_app, methods=["GET"], include_in_schema=False))

    async def openai_challenge(request: Request):
        """Domain check for submitting the plugin to OpenAI. Answers only when a token is configured."""
        from starlette.responses import PlainTextResponse

        if not settings.openai_apps_challenge:
            return PlainTextResponse("Not found", status_code=404)
        return PlainTextResponse(settings.openai_apps_challenge)

    app.router.routes.append(Route("/.well-known/openai-apps-challenge", endpoint=openai_challenge, methods=["GET"],
                                   include_in_schema=False))
    return server


__all__ = ["CARD_URI", "INSTRUCTIONS", "build", "mount"]
