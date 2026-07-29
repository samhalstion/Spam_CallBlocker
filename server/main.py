"""Lookup + screening service for the Spam Call Blocker.

Endpoints:
  POST /twilio/voice     Twilio webhook — screens calls before the phone rings
  POST /classify         JSON classification API (used for testing, Shortcuts
                         automations, or a future iOS client)
  GET  /decisions        Decision log (newest first)
  GET  /lists            Owner allow/block/label lists
  PUT  /lists/{kind}/{number}    Move a number onto a list (corrections)
  DELETE /lists/{number}         Remove a number from all lists

Run locally:
    uvicorn main:app --reload
"""

from typing import Literal, Optional

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

import decision_service
import store
from twilio_voice import router as twilio_router

app = FastAPI(title="Spam Call Blocker — Screening Service")
app.include_router(twilio_router)

NUMBER_PATTERN = r"^\+\d{7,15}$"


class CallMetadata(BaseModel):
    caller_number: str = Field(pattern=NUMBER_PATTERN, description="E.164 number")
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
    # Server-side lists override whatever flags the client sent.
    lists = store.get_lists()
    payload = metadata.model_dump()
    payload["on_allow_list"] = payload["on_allow_list"] or metadata.caller_number in lists["allow"]
    payload["on_block_list"] = payload["on_block_list"] or metadata.caller_number in lists["block"]

    decision, cached = decision_service.decide(payload)
    return DecisionResponse(**decision, cached=cached)


@app.get("/decisions")
def decisions(limit: int = 200) -> list:
    return store.get_decisions(limit)


@app.get("/lists")
def lists() -> dict:
    return store.get_lists()


@app.put("/lists/{kind}/{number}")
def set_list(kind: Literal["allow", "block", "label"], number: str, note: Optional[str] = None) -> dict:
    if not number.startswith("+") or not number[1:].isdigit():
        raise HTTPException(422, "number must be E.164, e.g. +15551234567")
    updated = store.set_list_entry(kind, number, note)
    decision_service.evict(number)  # correction takes effect on the next call
    return updated


@app.delete("/lists/{number}")
def remove_from_lists(number: str) -> dict:
    updated = store.remove_number(number)
    decision_service.evict(number)
    return updated


@app.get("/healthz")
def healthz() -> dict:
    return {"ok": True}
