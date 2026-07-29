"""Lookup service for the Spam Call Blocker.

Exposes POST /classify, which the iOS side queries for unknown callers.
Decisions are cached per number so repeat callers don't re-query the model.

Run locally:
    uvicorn main:app --reload
"""

import time
from typing import Literal, Optional

from fastapi import FastAPI
from pydantic import BaseModel, Field

from classifier import ALLOW_FALLBACK, classify

app = FastAPI(title="Spam Call Blocker — Lookup Service")

CACHE_TTL_SECONDS = 6 * 60 * 60
_cache: dict[str, tuple[float, dict]] = {}


class CallMetadata(BaseModel):
    caller_number: str = Field(pattern=r"^\+\d{7,15}$", description="E.164 number")
    cnam: Optional[str] = None
    in_contacts: bool = False
    on_allow_list: bool = False
    on_block_list: bool = False
    spam_db_flag: Literal["none", "reported", "confirmed"] = "none"
    prior_calls_from_number: int = 0
    prior_calls_to_number: int = 0
    call_time_local: Optional[str] = None
    area_code_matches_business_region: bool = True


class DecisionResponse(BaseModel):
    decision: Literal["allow", "label", "block"]
    confidence: float
    reason: str
    cached: bool = False


@app.post("/classify", response_model=DecisionResponse)
def classify_call(metadata: CallMetadata) -> DecisionResponse:
    now = time.monotonic()

    # Hard-rule inputs (contacts / owner lists) bypass the cache so a fresh
    # correction takes effect immediately.
    cacheable = not (metadata.in_contacts or metadata.on_allow_list or metadata.on_block_list)

    if cacheable:
        entry = _cache.get(metadata.caller_number)
        if entry and now - entry[0] < CACHE_TTL_SECONDS:
            return DecisionResponse(**entry[1], cached=True)

    decision = classify(metadata.model_dump())

    # Never cache a fail-open decision — a brief outage must not whitelist a
    # spam number for the whole TTL.
    if cacheable and decision != ALLOW_FALLBACK:
        _cache[metadata.caller_number] = (now, decision)
    return DecisionResponse(**decision)


@app.delete("/cache/{number}")
def evict(number: str) -> dict:
    """Called by the app after an owner correction so the next lookup re-runs."""
    _cache.pop(number, None)
    return {"evicted": number}


@app.get("/healthz")
def healthz() -> dict:
    return {"ok": True}
