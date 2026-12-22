"""Skills, XP and perks (app/skills)."""
from __future__ import annotations

import json

import pytest
from sqlalchemy import select

from app import skills
from app.agents.rehearse import partner_prompt
from app.agents.runtime import AgentContext
from app.llm import prompts
from app.models import User, XpEvent
from app.routers.coach import partial_fields

pytestmark = pytest.mark.anyio


def test_levels_grow_and_cap():
    assert skills.level_from(0, skills.skill_step, 30) == {"level": 1, "xp": 0, "into": 0, "needed": 40}
    assert skills.level_from(40, skills.skill_step, 30)["level"] == 2
    assert skills.level_from(99, skills.skill_step, 30) == {"level": 2, "xp": 99, "into": 59, "needed": 60}
    top = skills.level_from(10**7, skills.skill_step, 30)
    assert top["level"] == 30 and top["needed"] == 0
    assert skills.level_from(250, skills.character_step)["level"] == 3


def test_every_perk_has_a_real_parent_in_its_own_tree():
    ids = {p.id for p in skills.PERKS}
    for p in skills.PERKS:
        assert p.skill in skills.SKILL_IDS
        if p.requires:
            assert p.requires in ids and skills.PERK_BY_ID[p.requires].skill == p.skill
            assert skills.PERK_BY_ID[p.requires].level < p.level


async def _user_id(app) -> str:
    async with app.state.db.sessionmaker() as s:
        return (await s.execute(select(User.id))).scalar_one()


async def _grant(app, skill: str, xp: int) -> None:
    async with app.state.db.sessionmaker() as s:
        s.add(XpEvent(user_id=await _user_id(app), action="test", skill=skill, xp=xp))
        await s.commit()


async def test_saying_something_earns_say_xp(client, auth):
    body = (await client.post("/v1/coach", json={"text": "I want you to come early"}, headers=auth)).json()
    assert body["xp"]["skill"] == "say" and body["xp"]["gained"] == 10
    assert [l["id"] for l in body["lessons"]] == ["subjunctive_want"]
    assert 0 <= body["target_share"] <= 1
    state = (await client.get("/v1/skills", headers=auth)).json()
    say = next(s for s in state["skills"] if s["id"] == "say")
    assert say["xp"] == 10 and say["tint"] == "sea"
    assert state["usage"]["sentences"] == 1 and state["character"]["perk_points"] == 0


async def test_perks_need_the_skill_level_and_a_point(app, client, auth):
    r = await client.post("/v1/skills/perks/bigger_batch", headers=auth)
    assert r.status_code == 409 and r.json()["error"]["code"] == "locked"
    await _grant(app, "words", 300)  # Words level 4 and character level 3: two points
    state = (await client.post("/v1/skills/perks/bigger_batch", headers=auth)).json()
    perk = next(p for p in state["perks"] if p["id"] == "bigger_batch")
    assert perk["state"] == "unlocked" and perk["enabled"] and state["modes"]["bigger_batch"] is True
    assert state["character"]["perk_points"] == 1
    assert next(p for p in state["perks"] if p["id"] == "cloze")["state"] == "available"
    assert next(p for p in state["perks"] if p["id"] == "speed_round")["state"] == "locked"  # needs Words 7

    big = (await client.post("/v1/batches/next", json={"size": 15}, headers=auth)).json()
    assert len(big["items"]) > 10 and big["xp"]["skill"] == "words"
    off = (await client.patch("/v1/skills/perks/bigger_batch", json={"enabled": False}, headers=auth)).json()
    assert off["modes"]["bigger_batch"] is False


async def test_no_points_left(app, client, auth):
    await _grant(app, "words", 140)  # Words level 3, character level 2: one point
    assert (await client.post("/v1/skills/perks/bigger_batch", headers=auth)).status_code == 200
    await _grant(app, "sounds", 40)
    r = await client.post("/v1/skills/perks/strict_ear", headers=auth)
    assert r.status_code == 409 and r.json()["error"]["code"] == "no_points"


async def test_daily_cap(app, client, auth):
    uid = await _user_id(app)
    async with app.state.db.sessionmaker() as s:
        results = [await skills.award(s, uid, "check_right") for _ in range(30)]
        await s.commit()
    assert sum(r["gained"] for r in results) == skills.DAILY_CAP
    assert results[-1] == {"skill": "grammar", "gained": 0, "capped": True}


async def test_sound_perks_open_their_practice(app, client, auth):
    assert (await client.get("/v1/practice/pairs", headers=auth)).status_code == 403
    await _grant(app, "sounds", 300)
    await client.post("/v1/skills/perks/strict_ear", headers=auth)
    await client.post("/v1/skills/perks/minimal_pairs", headers=auth)
    pairs = (await client.get("/v1/practice/pairs", headers=auth)).json()
    assert pairs["pairs"] and pairs["voice"]
    drill = (await client.post("/v1/practice/compare", json={"expected": "perro", "heard": "perro"}, headers=auth)).json()
    assert drill["xp"]["skill"] == "sounds"


async def test_lessons_and_the_pop_quiz(app, client, auth):
    opened = (await client.get("/v1/lessons/hay", headers=auth)).json()
    assert opened["xp"]["skill"] == "grammar"
    again = (await client.get("/v1/lessons/hay", headers=auth)).json()
    assert again["xp"] is None  # opening the same lesson twice in a day counts once
    checked = (await client.post("/v1/lessons/hay/check", json={"correct": True}, headers=auth)).json()
    assert checked["xp"]["gained"] == 15
    assert (await client.get("/v1/today", headers=auth)).json()["quiz"] is None
    await _grant(app, "grammar", 300)
    await client.post("/v1/skills/perks/pattern_spotter", headers=auth)
    await client.post("/v1/skills/perks/pop_quiz", headers=auth)
    quiz = (await client.get("/v1/today", headers=auth)).json()["quiz"]
    assert quiz["lesson_id"] == "hay" and quiz["check"]["options"]


def test_rehearsal_perks_change_the_partner():
    plain = partner_prompt(AgentContext(title="At the dentist"))
    twisted = partner_prompt(AgentContext(title="At the dentist", twist=prompts.CURVEBALL))
    assert prompts.CURVEBALL not in plain and prompts.CURVEBALL in twisted


def test_partial_fields_reads_half_written_json():
    assert partial_fields('{"close": "Quiero que ven') == {"close": "Quiero que ven"}
    assert partial_fields('{"answer": "Usa \\"usted\\" con descon') == {"answer": 'Usa "usted" con descon'}
    assert partial_fields('{"close": "a\\') == {"close": "a"}
    assert partial_fields('{"natural": "x"}') == {}


async def test_coach_stream_ends_with_the_full_answer(client, auth):
    r = await client.post("/v1/coach/stream", json={"text": "me gusta escuchar este en mi mind"}, headers=auth)
    assert r.status_code == 200 and r.headers["content-type"].startswith("text/event-stream")
    events = [(b.split("\n")[0][7:], json.loads(b.split("\n")[1][6:])) for b in r.text.strip().split("\n\n")]
    name, done = events[-1]
    assert name == "done" and "mente" in done["close"].lower() and done["xp"]["skill"] == "say"
    assert all(n in ("intent", "partial") for n, _ in events[:-1])
    assert ("intent", {"intent": "to_target"}) in events


async def test_export_includes_progress(client, auth):
    await client.post("/v1/coach", json={"text": "como te va"}, headers=auth)
    data = (await client.get("/v1/account/export", headers=auth)).json()
    assert data["xp_events"] and "perk_unlocks" in data
