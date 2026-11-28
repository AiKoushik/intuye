"""First-party, anonymous product analytics. Only the events listed here are ever stored."""
from __future__ import annotations

# Event name -> allowed detail values (None means the event takes no detail). Anything else is dropped,
# so the privacy policy can say exactly what is collected.
EVENTS: dict[str, frozenset[str] | None] = {
    "app_open": None,
    "onboarding_done": None,
    "say_used": frozenset({"to_target", "to_native", "ask"}),
    "scene_created": frozenset({"manual", "upcoming", "library"}),
    "library_searched": None,
    "rehearsal_started": None,
    "rehearsal_finished": None,
    "review_done": None,
    "lesson_opened": None,
    "practice_done": frozenset({"drill", "shadow"}),
    "capture_on": frozenset({"windows", "always"}),
    "siri_used": frozenset({"how_do_i_say", "what_does_it_mean", "talk_now", "capture", "review"}),
}

# The funnel the summary reports, in order.
FUNNEL = ("onboarding_done", "say_used", "scene_created", "rehearsal_finished")


def allowed(name: str, detail: str | None) -> bool:
    if name not in EVENTS:
        return False
    details = EVENTS[name]
    return detail is None if details is None else (detail is None or detail in details)
