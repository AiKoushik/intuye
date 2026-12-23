from __future__ import annotations

from collections import defaultdict
from datetime import timedelta

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.curation import fsrs, level
from app.curation.pronunciation import compare
from app import skills
from app.db import get_session
from app.curation.lessons import lesson
from app.errors import APIError
from app.models import (XpEvent, Card, Lexeme, LexemeEvent, PronunciationAttempt, Rehearsal, Review, Scenario, User, UserSettings, Utterance,
                        utcnow)
from app.security.deps import current_user
from app.services.lexicon import learner_language
from app.services.retention import purge_user
from app.services.scenarios import serialise
from app.languages import default_variety

router = APIRouter(prefix="/v1", tags=["progress"])
MISPRONOUNCED_BELOW = 0.7
STRICT_ABOVE = 0.9  # the Strict ear perk's bar for 'right'


class PronunciationIn(BaseModel):
    lexeme_id: str = Field(min_length=36, max_length=36)
    expected: str = Field(min_length=1, max_length=300)
    heard: str = Field(min_length=0, max_length=300)


@router.post("/pronunciation")
async def pronounce(body: PronunciationIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_session)) -> dict:
    lx = (await db.execute(select(Lexeme).where(Lexeme.id == body.lexeme_id, Lexeme.user_id == user.id))).scalar_one_or_none()
    if lx is None:
        raise APIError(404, "not_found", "That word isn't in your list.")
    settings = await db.get(UserSettings, user.id)
    result = compare(body.expected, body.heard, settings.dialect if settings else default_variety())
    s = result["score"]
    strict = await skills.mode(db, user.id, "strict_ear")
    threshold = STRICT_ABOVE if strict else MISPRONOUNCED_BELOW
    db.add(PronunciationAttempt(user_id=user.id, lexeme_id=lx.id, expected=body.expected, heard=body.heard, score=s))
    if s < MISPRONOUNCED_BELOW:
        db.add(LexemeEvent(user_id=user.id, lexeme_id=lx.id, kind="mispronounced"))
    ok = s >= threshold
    xp = await skills.award(db, user.id, ("pronounce_strict" if strict else "pronounce_right") if ok else "pronounce")
    await db.commit()
    return {**result, "ok": ok, "threshold": threshold, "xp": xp}


@router.get("/progress")
async def progress(user: User = Depends(current_user), db: AsyncSession = Depends(get_session)) -> dict:
    now = utcnow()
    pack, _ = await learner_language(db, user.id)
    # English share of sentences where the learner attempted the target language, by ISO week.
    weekly: dict[str, list[float]] = defaultdict(list)
    for u in (await db.execute(select(Utterance).where(Utterance.user_id == user.id, Utterance.lang == pack.code,
                                                       Utterance.spoken_at >= now - timedelta(weeks=8)))).scalars():
        if u.lang_mix < 0.9:
            y, w, _ = u.spoken_at.isocalendar()
            weekly[f"{y}-W{w:02d}"].append(u.lang_mix)
    ratio = [{"week": k, "ratio": round(sum(v) / len(v), 3), "sentences": len(v)} for k, v in sorted(weekly.items())]

    confidence = []
    for s in (await db.execute(select(Scenario).where(Scenario.user_id == user.id, Scenario.lang == pack.code))).scalars():
        r = (await serialise(db, s))["readiness"]
        if r["before"] or r["after"]:
            confidence.append({"scenario_id": s.id, "title": s.title, "before": r["before"], "after": r["after"]})

    cards = list((await db.execute(select(Card).join(Lexeme, Lexeme.id == Card.lexeme_id).where(
        Card.user_id == user.id, Lexeme.lang == pack.code))).scalars())
    kept = sum(1 for c in cards if c.reps > 0 and c.last_review_at and
               fsrs.retrievability((now - c.last_review_at).total_seconds() / 86400, c.stability) >= 0.9)
    met = (await db.execute(select(func.count()).select_from(Lexeme).where(Lexeme.user_id == user.id, Lexeme.lang == pack.code))).scalar_one()
    due = sum(1 for c in cards if c.due_at <= now)

    # Level estimate from the last 30 days of target-language attempts plus words kept.
    attempts = [u for u in (await db.execute(select(Utterance).where(
        Utterance.user_id == user.id, Utterance.lang == pack.code,
        Utterance.spoken_at >= now - timedelta(days=30)))).scalars() if u.lang_mix < 0.9]
    share = round(1 - sum(u.lang_mix for u in attempts) / len(attempts), 3) if attempts else None
    avg_words = round(sum(len((u.close_target or u.text).split()) for u in attempts) / len(attempts), 1) if attempts else None
    settings = await db.get(UserSettings, user.id)
    est = level.estimate(kept, share, avg_words)
    est["current_setting"] = settings.level if settings else 0
    return {"spanglish_ratio": ratio, "confidence": confidence, "words": {"met": met, "kept": kept, "due": due},
            "level_estimate": est, "reflection": await _reflection(db, user.id, now, pack)}


async def _reflection(db: AsyncSession, user_id: str, now, pack) -> dict:
    """The last seven days in one calm card."""
    week_ago, two_weeks = now - timedelta(days=7), now - timedelta(days=14)
    utts = list((await db.execute(select(Utterance).where(Utterance.user_id == user_id, Utterance.lang == pack.code,
                                                          Utterance.spoken_at >= two_weeks))).scalars())
    this = [u for u in utts if u.spoken_at >= week_ago]
    before = [u for u in utts if u.spoken_at < week_ago]
    def share(us):
        tries = [u for u in us if u.lang_mix < 0.9]
        return round(1 - sum(u.lang_mix for u in tries) / len(tries), 3) if tries else None
    rehearsed = (await db.execute(select(func.count()).select_from(Rehearsal).where(
        Rehearsal.user_id == user_id, Rehearsal.ended_at.is_not(None), Rehearsal.ended_at >= week_ago))).scalar_one()
    kept_new = (await db.execute(select(func.count(func.distinct(Review.lexeme_id))).join(Lexeme, Lexeme.id == Review.lexeme_id).where(
        Review.user_id == user_id, Lexeme.lang == pack.code, Review.reviewed_at >= week_ago, Review.rating >= 3))).scalar_one()
    best = next((u.text for u in sorted(this, key=lambda u: (u.lang_mix, -len(u.text))) if u.lang_mix < 0.2 and len(u.text.split()) >= 3), None)
    s_now, s_before = share(this), share(before)
    return {"sentences": len(this), "target_share": s_now, "target_share_before": s_before, "words_kept": kept_new,
            "scenes_rehearsed": rehearsed, "best_target": best,
            "line": level.reflection_line(len(this), s_now, s_before, kept_new, rehearsed, pack.name)}


@router.get("/today")
async def today(user: User = Depends(current_user), db: AsyncSession = Depends(get_session)) -> dict:
    if await purge_user(db, user.id):  # opening the app clears sentences past the learner's retention period
        await db.commit()
    now = utcnow()
    pack, _ = await learner_language(db, user.id)
    upcoming = (await db.execute(select(Scenario).where(Scenario.user_id == user.id, Scenario.lang == pack.code,
                                                        Scenario.status == "active", Scenario.starts_at >= now).order_by(Scenario.starts_at).limit(1))).scalar_one_or_none()
    if upcoming is None:
        upcoming = (await db.execute(select(Scenario).where(Scenario.user_id == user.id, Scenario.lang == pack.code, Scenario.status == "active")
                                     .order_by(Scenario.created_at.desc()).limit(1))).scalar_one_or_none()
    suggested = (await db.execute(select(func.count()).select_from(Scenario).where(
        Scenario.user_id == user.id, Scenario.lang == pack.code, Scenario.status == "suggested"))).scalar_one()
    due_rows = (await db.execute(select(Lexeme.target, Lexeme.origin).join(Card, Card.lexeme_id == Lexeme.id).where(
        Card.user_id == user.id, Lexeme.lang == pack.code, Card.due_at <= now).order_by(Card.due_at).limit(50))).all()
    recent = (await db.execute(select(Utterance).where(Utterance.user_id == user.id, Utterance.lang == pack.code, Utterance.source != "rehearsal")
                               .order_by(Utterance.spoken_at.desc()).limit(3))).scalars()
    quiz = await _pop_quiz(db, user.id, pack, now)
    return {"next_scenario": await serialise(db, upcoming) if upcoming else None, "suggested_scenarios": suggested, "quiz": quiz,
            # preview_items carry where each word came from, so clients can tint it (spoken, scenario, base, grammar)
            "words_ready": {"count": len(due_rows), "preview": [r.target for r in due_rows[:4]],
                            "preview_items": [{"target": r.target, "origin": r.origin} for r in due_rows[:4]]},
            "recent": [{"id": u.id, "text": u.text, "close_target": u.close_target, "spoken_at": u.spoken_at.isoformat()} for u in recent]}


async def _pop_quiz(db: AsyncSession, user_id: str, pack, now) -> dict | None:
    """With the Pop quiz perk, one check a day from a lesson the learner has opened."""
    if not await skills.mode(db, user_id, "pop_quiz"):
        return None
    opened = sorted({d for (d,) in (await db.execute(select(XpEvent.detail).where(
        XpEvent.user_id == user_id, XpEvent.action == "lesson_opened"))).all() if d in pack.lessons})
    if not opened:
        return None
    lesson_id = opened[now.toordinal() % len(opened)]
    data = lesson(lesson_id, pack)
    return {"lesson_id": lesson_id, "title": data["title"], "pattern": data["pattern"], "check": data["check"]} if data else None
