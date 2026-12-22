"""Practice: rescue-phrase drill and shadowing both compare what you were asked to say with what was heard."""
from __future__ import annotations

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.curation.pronunciation import compare
from app import skills
from app.db import get_session
from app.errors import APIError
from app.services.lexicon import learner_language
from app.models import User, UserSettings
from app.security.deps import current_user
from app.languages import default_variety

router = APIRouter(prefix="/v1/practice", tags=["practice"])
DRILL_RIGHT = 0.8


class CompareIn(BaseModel):
    expected: str = Field(min_length=1, max_length=300)
    heard: str = Field(default="", max_length=300)


@router.post("/compare")
async def compare_attempt(body: CompareIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_session)) -> dict:
    s = await db.get(UserSettings, user.id)
    result = compare(body.expected, body.heard, s.dialect if s else default_variety())
    xp = await skills.award(db, user.id, "drill_right" if result["score"] >= DRILL_RIGHT else "drill")
    await db.commit()
    return result | {"xp": xp}


async def _need(db: AsyncSession, user_id: str, perk: str) -> None:
    if not await skills.mode(db, user_id, perk):
        name = skills.PERK_BY_ID[perk].name
        raise APIError(403, "perk_needed", f"Unlock {name} in your skill tree to practise this.")


@router.get("/pairs")
async def pairs(user: User = Depends(current_user), db: AsyncSession = Depends(get_session)) -> dict:
    """Minimal pairs from the language pack (Minimal pairs perk)."""
    await _need(db, user.id, "minimal_pairs")
    pack, variety = await learner_language(db, user.id)
    return {"voice": pack.variety(variety).tts, "pairs": [{"a": a, "b": b, "differs": d} for a, b, d in pack.minimal_pairs]}


@router.get("/twisters")
async def twisters(user: User = Depends(current_user), db: AsyncSession = Depends(get_session)) -> dict:
    """Tongue twisters from the language pack (Tongue twisters perk)."""
    await _need(db, user.id, "twisters")
    pack, variety = await learner_language(db, user.id)
    return {"voice": pack.variety(variety).tts, "twisters": [{"target": t, "en": en} for t, en in pack.twisters]}
