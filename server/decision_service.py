"""Shared decision layer: cache + classifier.

Used by both the JSON API (/classify) and the Twilio voice webhooks so the
two paths can never disagree on policy.
"""

import time

from classifier import ALLOW_FALLBACK, classify

CACHE_TTL_SECONDS = 6 * 60 * 60
_cache: dict[str, tuple[float, dict]] = {}


def decide(metadata: dict) -> tuple[dict, bool]:
    """Return (decision, was_cached). Never raises.

    Hard-rule inputs (contacts / owner lists) bypass the cache so a fresh
    correction takes effect immediately, and fail-open decisions are never
    cached — a brief outage must not whitelist a spam number for the TTL.
    """
    number = metadata["caller_number"]
    cacheable = not (
        metadata.get("in_contacts")
        or metadata.get("on_allow_list")
        or metadata.get("on_block_list")
    )

    if cacheable:
        entry = _cache.get(number)
        if entry and time.monotonic() - entry[0] < CACHE_TTL_SECONDS:
            return entry[1], True

    decision = classify(metadata)

    if cacheable and decision != ALLOW_FALLBACK:
        _cache[number] = (time.monotonic(), decision)
    return decision, False


def evict(number: str) -> None:
    _cache.pop(number, None)
