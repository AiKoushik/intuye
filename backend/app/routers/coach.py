from __future__ import annotations

import json
import logging
import re
from typing import Literal

from fastapi import APIRouter, Depends, Request
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app import skills
from app.curation import grammar
from app.curation.text import english_share
from app.db import get_session
from app.models import User, Utterance
from app.security.deps import current_user, limit
from app.services.lexicon import candidates_from_alignment, known_target, learner_language, record_event, upsert_lexeme

router = APIRouter(prefix="/v1", tags=["coach"])
log = logging.getLogger(__name__)


class CoachIn(BaseModel):
    text: str = Field(min_length=1, max_length=1000)
    direction: Literal["auto", "to_target", "to_native"] = "auto"
    # "lifeline" marks a phrase the learner asked for in a real conversation (R4), so it can be reviewed later.
    source: Literal["say", "lifeline"] = "say"


class Pair(BaseModel):
    src: str
    tgt: str
    new: bool


class LessonRef(BaseModel):
    id: str
    title: str
    pattern: str


class CoachOut(BaseModel):
    intent: Literal["to_target", "to_native", "ask"]
    source: str
    close: str
    natural: str | None
    alignment: list[Pair]
    answer: str | None
    utterance_id: str | None
    lessons: list[LessonRef] = []          # grammar patterns in the learner's English (the Pattern spotter perk shows them)
    target_share: float | None = None      # how much of what they said was already the target language (Less English perk)
    xp: dict | None = None                 # what this earned, see app/skills


async def _finish(state: dict, body: CoachIn, user: User, db: AsyncSession, pack) -> CoachOut:
    """Store the sentence and its words, award XP, and shape the reply. Shared by the plain and streaming routes."""
    utterance_id = None
    lessons: list[LessonRef] = []
    share = None
    if state["intent"] != "ask":
        to_target = state["intent"] == "to_target"
        mix = english_share(state["payload"], pack)
        u = Utterance(user_id=user.id, lang=pack.code, text=body.text, source=body.source, lang_mix=mix,
                      close_target=state["close"] if to_target else state["payload"])
        db.add(u)
        await db.flush()
        utterance_id = u.id
        for target, en in candidates_from_alignment(state["alignment"], to_target, pack):
            lex = await upsert_lexeme(db, user.id, target, en, origin="spoken", pack=pack,
                                      context=state["close"] if to_target else state["payload"])
            await record_event(db, user.id, lex.id, "looked_up", u.id)
        if to_target:
            share = round(1 - mix, 3)
            lessons = [LessonRef(id=t.id, title=pack.lessons[t.id].title, pattern=pack.lessons[t.id].pattern)
                       for t in grammar.matches(state["payload"], pack) if t.id in pack.lessons]
    xp = await skills.award(db, user.id, "ask" if state["intent"] == "ask" else "say")
    await db.commit()
    return CoachOut(intent=state["intent"], source=state["payload"], close=state.get("close") or "",
                    natural=state.get("natural"), alignment=state.get("alignment") or [], answer=state.get("answer"),
                    utterance_id=utterance_id, lessons=lessons, target_share=share, xp=xp)


@router.post("/coach", response_model=CoachOut, dependencies=[limit("coach", "coach_rate_limit_per_minute")])
async def coach(body: CoachIn, request: Request, user: User = Depends(current_user),
                db: AsyncSession = Depends(get_session)) -> CoachOut:
    pack, variety = await learner_language(db, user.id)
    known = await known_target(db, user.id, pack)
    state = await request.app.state.agents.coach.ainvoke(
        {"text": body.text, "direction": body.direction, "dialect": variety, "known": known})
    return await _finish(state, body, user, db, pack)


_FIELD = re.compile(r'"(close|answer)"\s*:\s*"((?:[^"\\]|\\.)*)')


def partial_fields(buffer: str) -> dict[str, str]:
    """The `close` and `answer` strings so far in a model's half-written JSON, for speaking before it finishes."""
    out = {}
    for name, raw in _FIELD.findall(buffer):
        raw = re.sub(r"\\u[0-9a-fA-F]{0,3}$|\\$", "", raw)  # drop an escape cut off mid-way
        try:
            out[name] = json.loads(f'"{raw}"')
        except ValueError:
            continue
    return out


def _chunk_text(chunk) -> str:
    text = ""
    content = getattr(chunk, "content", "")
    if isinstance(content, str):
        text += content
    elif isinstance(content, list):
        text += "".join(p.get("text", "") for p in content if isinstance(p, dict))
    for tc in getattr(chunk, "tool_call_chunks", None) or []:
        text += tc.get("args") or ""
    return text


def _sse(event: str, data: dict) -> str:
    return f"event: {event}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n"


@router.post("/coach/stream", dependencies=[limit("coach", "coach_rate_limit_per_minute")])
async def coach_stream(body: CoachIn, request: Request, user: User = Depends(current_user),
                       db: AsyncSession = Depends(get_session)) -> StreamingResponse:
    """The coach as server-sent events, for voice. `intent` says early whether this is a translation either way or
    a question, `partial` events carry the translation or answer as the model writes it, so the app can start
    speaking at the first full sentence, and `done` carries the same body as POST /coach."""
    pack, variety = await learner_language(db, user.id)
    known = await known_target(db, user.id, pack)
    graph = request.app.state.agents.coach
    inputs = {"text": body.text, "direction": body.direction, "dialect": variety, "known": known}

    async def events():
        buffers: dict[str, str] = {}
        sent: dict[str, str] = {}
        final = None
        root = None
        try:
            async for ev in graph.astream_events(inputs, version="v2"):
                if root is None:
                    root = ev.get("run_id")
                if ev["event"] == "on_chat_model_stream":
                    run = ev.get("run_id", "")
                    buffers[run] = buffers.get(run, "") + _chunk_text(ev["data"].get("chunk"))
                    for name, text in partial_fields(buffers[run]).items():
                        if text and text != sent.get(name):
                            sent[name] = text
                            yield _sse("partial", {"field": name, "text": text})
                elif ev["event"] == "on_chain_end" and ev.get("name") == "route" and isinstance(ev["data"].get("output"), dict):
                    yield _sse("intent", {"intent": ev["data"]["output"].get("intent")})  # so the app picks the voice early
                elif ev["event"] == "on_chain_end" and ev.get("run_id") == root:
                    final = ev["data"].get("output")
            if not isinstance(final, dict) or "intent" not in final:
                final = await graph.ainvoke(inputs)  # a graph that didn't report its end state: run it plainly
            out = await _finish(final, body, user, db, pack)
            yield _sse("done", out.model_dump())
        except Exception:  # noqa: BLE001
            log.exception("coach stream failed")
            yield _sse("error", {"message": "Something went wrong. Try again."})

    return StreamingResponse(events(), media_type="text/event-stream",
                             headers={"cache-control": "no-cache", "x-accel-buffering": "no"})
