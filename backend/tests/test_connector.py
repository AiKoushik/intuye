"""The connector: a read-only MCP server at /mcp. It makes no model calls."""
from __future__ import annotations

import pytest

from app.config import Settings
from app.connector import CARD_URI
from app.library.index import card_text
from app.models import SceneTemplate

pytestmark = pytest.mark.anyio

HEADERS = {"accept": "application/json, text/event-stream", "content-type": "application/json"}


@pytest.fixture
async def mcp(app):
    async with app.state.connector.session_manager.run():
        yield app


async def rpc(client, method: str, params: dict | None = None, rid: int = 1) -> dict:
    r = await client.post("/mcp", json={"jsonrpc": "2.0", "id": rid, "method": method, "params": params or {}}, headers=HEADERS)
    assert r.status_code == 200, r.text
    body = r.json()
    assert "error" not in body, body
    return body["result"]


async def call(client, name: str, args: dict) -> dict:
    return await rpc(client, "tools/call", {"name": name, "arguments": args})


async def test_lists_read_only_tools_with_the_card(mcp, client):
    tools = {t["name"]: t for t in (await rpc(client, "tools/list"))["tools"]}
    assert set(tools) == {"list_languages", "show_translation", "grammar_lesson", "find_scenes", "get_scene", "show_scene"}
    for t in tools.values():
        assert t["annotations"]["readOnlyHint"] is True and t["annotations"]["destructiveHint"] is False
        assert t["annotations"]["title"]
    for name in ("show_translation", "grammar_lesson", "get_scene", "show_scene"):
        assert tools[name]["_meta"]["ui"]["resourceUri"] == CARD_URI
    assert "ui" not in (tools["find_scenes"].get("_meta") or {})


async def test_card_is_an_mcp_app_with_the_design_tokens(mcp, client):
    contents = (await rpc(client, "resources/read", {"uri": CARD_URI}))["contents"][0]
    assert contents["mimeType"] == "text/html;profile=mcp-app"
    assert "--lc-highlight" in contents["text"] and "/*TOKENS*/" not in contents["text"]
    assert contents["_meta"]["ui"]["prefersBorder"] is True


async def test_languages_come_from_the_packs(mcp, client):
    data = (await call(client, "list_languages", {}))["structuredContent"]
    lang = data["languages"][0]
    assert lang["code"] == "es" and lang["varieties"] and lang["lessons"]


async def test_translation_card_marks_new_words_and_finds_a_lesson(mcp, client):
    out = await call(client, "show_translation", {
        "language": "es", "direction": "to_target", "original": "I want you to come early",
        "translation": "Quiero que vengas temprano",
        "pairs": [{"source": "I want", "target": "Quiero"}, {"source": "you to come", "target": "que vengas", "new": True},
                  {"source": "early", "target": "temprano"}]})
    assert out["isError"] is False
    d = out["structuredContent"]
    assert d["kind"] == "translation" and d["new_words"] == ["que vengas"]
    assert [l["id"] for l in d["lessons"]] == ["subjunctive_want"]
    assert d["voice"] and d["more_url"]
    assert "Quiero que vengas temprano" in out["content"][0]["text"]


async def test_unknown_language_is_an_error_the_model_can_act_on(mcp, client):
    out = await call(client, "show_translation", {"language": "xx", "direction": "to_target", "original": "hi",
                                                 "translation": "hola", "pairs": [{"source": "hi", "target": "hola"}]})
    assert out["isError"] is True and "es" in out["content"][0]["text"]


async def test_grammar_lesson_from_a_sentence_and_by_id(mcp, client):
    d = (await call(client, "grammar_lesson", {"language": "es", "sentence": "There are two cats"}))["structuredContent"]
    assert d["kind"] == "lesson" and d["id"] == "hay" and len(d["examples"]) == 3
    assert 0 <= d["check"]["answer"] < len(d["check"]["options"])
    same = (await call(client, "grammar_lesson", {"language": "es", "lesson_id": "hay"}))["structuredContent"]
    assert same["check"] == d["check"]  # the shuffle is stable
    none = (await call(client, "grammar_lesson", {"language": "es", "sentence": "Good morning"}))["structuredContent"]
    assert none["kind"] == "none" and none["lessons"]


async def test_scene_card_uses_the_packs_stuck_phrases_by_default(mcp, client):
    d = (await call(client, "show_scene", {"language": "es", "title": "At the dentist", "situation": "A check-up",
                                          "say": [{"target": "Me duele una muela", "en": "A tooth hurts"}]}))["structuredContent"]
    assert d["kind"] == "scene" and d["say"][0]["target"] == "Me duele una muela"
    assert d["stuck"] and all(p["target"] for p in d["stuck"])


async def test_finds_and_opens_a_library_scene(mcp, client):
    app = mcp
    async with app.state.db.sessionmaker() as s:
        vec = await app.state.library.embed(card_text("At the dentist", "A check-up with a sore tooth"))
        t = SceneTemplate(title="At the dentist", situation="A check-up with a sore tooth", dialect="es-419",
                          pack={"key": [{"en": "A tooth hurts", "target": "Me duele una muela"}],
                                "hear": [{"en": "Open wide", "target": "Abra bien la boca"}], "rescue": []},
                          embedding=vec.tolist(), embed_model=app.state.library.embedder.model_id)
        s.add(t)
        await s.commit()
        tid = t.id
    found = (await call(client, "find_scenes", {"language": "es", "query": "dentist check-up sore tooth"}))["structuredContent"]
    assert found["scenes"] and found["scenes"][0]["id"] == tid
    d = (await call(client, "get_scene", {"scene_id": tid}))["structuredContent"]
    assert d["library_id"] == tid and d["hear"][0]["target"] == "Abra bien la boca"
    missing = await call(client, "get_scene", {"scene_id": "nope"})
    assert missing["isError"] is True


async def test_usage_is_counted_apart_from_app_installs(mcp, client, settings):
    await call(client, "list_languages", {})
    r = await client.get("/go/app", follow_redirects=False)
    assert r.status_code == 302 and r.headers["location"] == settings.app_info_url
    mcp.state.settings.analytics_token = "t"
    summary = (await client.get("/v1/analytics/summary", headers={"x-analytics-token": "t"})).json()
    assert summary["days"] == [] and summary["funnel"]["onboarding_done"] == 0
    day = summary["connector"][0]
    assert day["list_languages"] == 1 and day["link_clicks"] == 1


async def test_rate_limited_per_address():
    from httpx import ASGITransport, AsyncClient

    from app.main import create_app

    s = Settings(_env_file=None, env="test", database_url="sqlite+aiosqlite:///:memory:", app_attest_mode="off",
                 llm_provider="fake", web_client_dir="", mcp_rate_limit_per_minute=2)
    application = create_app(s)
    await application.state.db.create_all()
    async with application.state.connector.session_manager.run():
        async with AsyncClient(transport=ASGITransport(app=application), base_url="http://test") as c:
            codes = [(await c.post("/mcp", json={"jsonrpc": "2.0", "id": i, "method": "tools/list"}, headers=HEADERS)).status_code
                     for i in range(3)]
    await application.state.db.dispose()
    assert codes == [200, 200, 429]


async def test_openai_domain_check_only_answers_when_configured(mcp, client):
    assert (await client.get("/.well-known/openai-apps-challenge")).status_code == 404
    mcp.state.settings.openai_apps_challenge = "token-123"
    r = await client.get("/.well-known/openai-apps-challenge")
    assert r.status_code == 200 and r.text == "token-123"


async def test_plugin_package_matches_the_server(mcp, client):
    import json
    import re
    from pathlib import Path

    root = Path(__file__).resolve().parents[2] / "integrations" / "plugin"
    claude = json.loads((root / ".claude-plugin" / "plugin.json").read_text())
    portable = json.loads((root / "plugin.json").read_text())
    assert claude["name"] == portable["name"] == "intuye" and claude["version"] == portable["version"]
    urls = {json.loads((root / ".mcp.json").read_text())["mcpServers"]["intuye"]["url"],
            json.loads((root / "mcp.json").read_text())["mcpServers"]["intuye"]["url"]}
    assert len(urls) == 1 and next(iter(urls)).endswith("/mcp")
    tools = {t["name"] for t in (await rpc(client, "tools/list"))["tools"]}
    named = set(re.findall(r"`([a-z_]+)`", (root / "skills" / "intuye" / "SKILL.md").read_text()))
    assert named & tools and not ({n for n in named if "_" in n and n not in {"to_native"}} - tools)
