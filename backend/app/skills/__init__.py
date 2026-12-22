"""Skills, XP and perks: progress you earn by using Intuye, laid out as skill trees.

Five skills level up as you use them, the way skills do in Skyrim. Every character level gives a perk point,
and perks, like Cyberpunk 2077's, sit in a small tree per skill behind a skill level and a parent perk. A perk
adds an optional new way to practise and can be switched off again. Nothing the app already does is ever behind
a perk, and nothing is ever lost: no streaks, no hearts, no decay. See docs/17-skills.md.

XP is a log (`XpEvent`), so levels, daily caps and usage counts are all read from one table.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import timedelta

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import PerkUnlock, XpEvent, utcnow


@dataclass(frozen=True)
class Skill:
    id: str
    name: str
    tint: str      # design token tint: sea, plum, sand, rose, sage
    about: str


@dataclass(frozen=True)
class Perk:
    id: str
    skill: str
    name: str
    about: str
    level: int                 # skill level needed
    requires: str | None = None  # parent perk


SKILLS: tuple[Skill, ...] = (
    Skill("say", "Say", "sea", "Saying what you mean, your own way"),
    Skill("scenes", "Scenes", "plum", "Getting ready for real moments"),
    Skill("words", "Words", "sand", "Keeping the words that matter to you"),
    Skill("sounds", "Sounds", "rose", "Sounding the way you mean to"),
    Skill("grammar", "Grammar", "sage", "Patterns that make it click"),
)
SKILL_IDS = tuple(s.id for s in SKILLS)

PERKS: tuple[Perk, ...] = (
    Perk("try_first", "say", "Try it first", "Answers start hidden. Say it yourself first, then reveal it and compare.", 2),
    Perk("echo", "say", "Echo", "After each answer, say it back and get scored sound by sound.", 4, "try_first"),
    Perk("less_english", "say", "Less English", "See how much of each sentence you already said in the language you're learning.", 7, "try_first"),
    Perk("curveball", "scenes", "Curveball", "Your rehearsal partner throws in one surprise, like a late appointment or a sold-out item.", 2),
    Perk("no_subtitles", "scenes", "No subtitles", "Your partner's lines are spoken, not shown. Tap a line to read it.", 4, "curveball"),
    Perk("role_swap", "scenes", "Role swap", "Play the other side of the scene: the dentist, the teacher, the shopkeeper.", 7, "curveball"),
    Perk("bigger_batch", "words", "Bigger batch", "Daily batches can go up to 15 words.", 2),
    Perk("cloze", "words", "Fill the gap", "Review cards show your own sentence with the word missing.", 4, "bigger_batch"),
    Perk("speed_round", "words", "Speed round", "A 60 second review sprint. Every card counts.", 7, "bigger_batch"),
    Perk("strict_ear", "sounds", "Strict ear", "Pronunciation only counts as right at 90 percent, and earns more XP.", 2),
    Perk("minimal_pairs", "sounds", "Minimal pairs", "Drill pairs of words that differ by a single sound.", 4, "strict_ear"),
    Perk("twisters", "sounds", "Tongue twisters", "Classic tongue twisters, scored sound by sound.", 7, "strict_ear"),
    Perk("pattern_spotter", "grammar", "Pattern spotter", "Say marks the grammar patterns in your sentence and links their lessons.", 2),
    Perk("pop_quiz", "grammar", "Pop quiz", "A check from a lesson you've opened turns up on Today.", 4, "pattern_spotter"),
    Perk("no_choices", "grammar", "No choices", "Lesson checks ask you to say or type the answer instead of picking it.", 7, "pattern_spotter"),
)
PERK_BY_ID = {p.id: p for p in PERKS}

# action -> (skill, xp). Every award goes through `award`, which applies the daily cap.
ACTIONS: dict[str, tuple[str, int]] = {
    "say": ("say", 10), "ask": ("say", 5),
    "scene_created": ("scenes", 15), "readiness": ("scenes", 5), "rehearsal_turn": ("scenes", 4), "rehearsal_finished": ("scenes", 20),
    "batch": ("words", 5), "review": ("words", 3),
    "pronounce": ("sounds", 4), "pronounce_right": ("sounds", 8), "pronounce_strict": ("sounds", 12),
    "drill": ("sounds", 3), "drill_right": ("sounds", 6),
    "lesson_opened": ("grammar", 5), "check_right": ("grammar", 15), "check_wrong": ("grammar", 5),
}
DAILY_CAP = 400            # XP per skill per day, so tapping the same button all night doesn't count
MAX_SKILL_LEVEL = 30

USAGE = {  # what the character sheet counts, from the same log
    "sentences": ("say",), "questions": ("ask",), "scenes": ("scene_created",), "rehearsals": ("rehearsal_finished",),
    "reviews": ("review",), "drills": ("drill", "drill_right", "pronounce", "pronounce_right", "pronounce_strict"),
    "lessons": ("lesson_opened",), "checks_right": ("check_right",),
}


def skill_step(level: int) -> int:
    """XP to go from `level` to the next: 40, 60, 80, ..."""
    return 40 + 20 * (level - 1)


def character_step(level: int) -> int:
    """Total XP to go from character `level` to the next: 100, 150, 200, ..."""
    return 100 + 50 * (level - 1)


def level_from(xp: int, step, cap: int | None = None) -> dict:
    level, left = 1, xp
    while (cap is None or level < cap) and left >= step(level):
        left -= step(level)
        level += 1
    needed = 0 if cap is not None and level >= cap else step(level)
    return {"level": level, "xp": xp, "into": left if needed else 0, "needed": needed}


async def _totals(db: AsyncSession, user_id: str) -> dict[str, int]:
    rows = await db.execute(select(XpEvent.skill, func.coalesce(func.sum(XpEvent.xp), 0))
                            .where(XpEvent.user_id == user_id).group_by(XpEvent.skill))
    out = {s: 0 for s in SKILL_IDS}
    out.update({k: int(v) for k, v in rows.all()})
    return out


async def _unlocks(db: AsyncSession, user_id: str) -> dict[str, PerkUnlock]:
    return {u.perk_id: u for u in (await db.execute(select(PerkUnlock).where(PerkUnlock.user_id == user_id))).scalars()}


async def mode(db: AsyncSession, user_id: str, perk_id: str) -> bool:
    """Whether a perk's practice mode is on for this learner."""
    u = (await db.execute(select(PerkUnlock).where(PerkUnlock.user_id == user_id, PerkUnlock.perk_id == perk_id))).scalar_one_or_none()
    return bool(u and u.enabled)


async def award(db: AsyncSession, user_id: str, action: str, detail: str | None = None, once_per_day: bool = False) -> dict | None:
    """Log XP for an action and say what changed. The caller commits. Returns None when nothing was earned."""
    skill, xp = ACTIONS[action]
    now = utcnow()
    start = now.replace(hour=0, minute=0, second=0, microsecond=0)
    if once_per_day:
        seen = (await db.execute(select(func.count()).select_from(XpEvent).where(
            XpEvent.user_id == user_id, XpEvent.action == action, XpEvent.detail == detail, XpEvent.at >= start))).scalar_one()
        if seen:
            return None
    today = (await db.execute(select(func.coalesce(func.sum(XpEvent.xp), 0)).where(
        XpEvent.user_id == user_id, XpEvent.skill == skill, XpEvent.at >= start))).scalar_one()
    gained = max(0, min(xp, DAILY_CAP - int(today)))
    before = await _totals(db, user_id)
    db.add(XpEvent(user_id=user_id, action=action, skill=skill, xp=gained, detail=detail, at=now))
    if not gained:
        return {"skill": skill, "gained": 0, "capped": True}
    after = dict(before)
    after[skill] += gained
    s_before, s_after = level_from(before[skill], skill_step, MAX_SKILL_LEVEL), level_from(after[skill], skill_step, MAX_SKILL_LEVEL)
    c_before, c_after = level_from(sum(before.values()), character_step), level_from(sum(after.values()), character_step)
    return {"skill": skill, "gained": gained, "level": s_after["level"], "into": s_after["into"], "needed": s_after["needed"],
            "level_up": s_after["level"] > s_before["level"], "character_level": c_after["level"],
            "character_up": c_after["level"] > c_before["level"]}


async def state(db: AsyncSession, user_id: str) -> dict:
    """Everything the skill tree and character sheet show."""
    totals = await _totals(db, user_id)
    unlocks = await _unlocks(db, user_id)
    character = level_from(sum(totals.values()), character_step)
    points = character["level"] - 1 - len(unlocks)
    levels = {s: level_from(x, skill_step, MAX_SKILL_LEVEL) for s, x in totals.items()}
    perks = []
    for p in PERKS:
        if p.id in unlocks:
            st = "unlocked"
        elif levels[p.skill]["level"] >= p.level and (p.requires is None or p.requires in unlocks):
            st = "available"
        else:
            st = "locked"
        perks.append({"id": p.id, "skill": p.skill, "name": p.name, "about": p.about, "level": p.level, "requires": p.requires,
                      "state": st, "enabled": bool(p.id in unlocks and unlocks[p.id].enabled)})
    counts = dict((await db.execute(select(XpEvent.action, func.count()).where(XpEvent.user_id == user_id)
                                    .group_by(XpEvent.action))).all())
    week = utcnow() - timedelta(days=7)
    week_xp = (await db.execute(select(func.coalesce(func.sum(XpEvent.xp), 0)).where(
        XpEvent.user_id == user_id, XpEvent.at >= week))).scalar_one()
    return {
        "character": {**character, "perk_points": max(0, points), "xp_this_week": int(week_xp)},
        "skills": [{"id": s.id, "name": s.name, "tint": s.tint, "about": s.about, **levels[s.id], "max": MAX_SKILL_LEVEL}
                   for s in SKILLS],
        "perks": perks,
        "modes": {p["id"]: p["enabled"] for p in perks if p["state"] == "unlocked"},
        "usage": {k: int(sum(counts.get(a, 0) for a in actions)) for k, actions in USAGE.items()},
    }


class PerkError(ValueError):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code


async def unlock(db: AsyncSession, user_id: str, perk_id: str) -> None:
    p = PERK_BY_ID.get(perk_id)
    if p is None:
        raise PerkError("not_found", "There's no perk with that name.")
    st = next(x for x in (await state(db, user_id))["perks"] if x["id"] == perk_id)
    if st["state"] == "unlocked":
        return
    if st["state"] == "locked":
        need = f"{next(s.name for s in SKILLS if s.id == p.skill)} level {p.level}"
        if p.requires:
            need += f" and {PERK_BY_ID[p.requires].name}"
        raise PerkError("locked", f"Needs {need}.")
    if (await state(db, user_id))["character"]["perk_points"] < 1:
        raise PerkError("no_points", "No perk points left. You get one every character level.")
    db.add(PerkUnlock(user_id=user_id, perk_id=perk_id, enabled=True))


async def set_enabled(db: AsyncSession, user_id: str, perk_id: str, enabled: bool) -> None:
    u = (await db.execute(select(PerkUnlock).where(PerkUnlock.user_id == user_id, PerkUnlock.perk_id == perk_id))).scalar_one_or_none()
    if u is None:
        raise PerkError("not_unlocked", "Unlock that perk first.")
    u.enabled = enabled
