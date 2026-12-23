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
    "own_voice_set_up": None,
    "lifeline_used": frozenset({"phrasebook", "device", "server"}),
    "siri_used": frozenset({"how_do_i_say", "what_does_it_mean", "talk_now", "capture", "review", "lifeline"}),
}

MCP_PLATFORM = "mcp"  # `platform` of connector events

# Recorded by the server itself for the connector (platform "mcp", no install id): which tool ran, and clicks on
# the card's link to Intuye. Never accepted from POST /v1/events.
CONNECTOR_EVENTS: dict[str, frozenset[str] | None] = {
    "connector_used": frozenset({"list_languages", "show_translation", "grammar_lesson", "find_scenes", "get_scene", "show_scene"}),
    "connector_link": None,
}

# The funnel the summary reports, in order.
FUNNEL = ("onboarding_done", "say_used", "scene_created", "rehearsal_finished")


def allowed(name: str, detail: str | None) -> bool:
    if name not in EVENTS:
        return False
    details = EVENTS[name]
    return detail is None if details is None else (detail is None or detail in details)
