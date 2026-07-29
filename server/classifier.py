"""Spam-call classification via Claude Fable 5.

Design constraints (see ../PROMPTS.md):
- Fail open: any error, timeout, or refusal returns "allow" — an API problem
  must never cost the owner a customer call.
- Structured outputs enforce the {decision, confidence, reason} contract.
- Fable 5's thinking is always on; no `thinking` parameter is sent, and
  max_tokens leaves room for thinking plus the JSON answer.
"""

import json
import logging

import anthropic

logger = logging.getLogger(__name__)

MODEL = "claude-fable-5"
FALLBACK_MODEL = "claude-opus-4-8"
REQUEST_TIMEOUT_SECONDS = 2.5

DECISION_SCHEMA = {
    "type": "object",
    "properties": {
        "decision": {"type": "string", "enum": ["allow", "label", "block"]},
        "confidence": {"type": "number"},
        "reason": {"type": "string"},
    },
    "required": ["decision", "confidence", "reason"],
    "additionalProperties": False,
}

SYSTEM_PROMPT = """\
You are a spam-call classifier for a small-business owner's phone. Incoming
calls from unknown numbers are sent to you at ring time; your decision
controls whether the call rings normally, rings with a "Likely Spam" label,
or is blocked.

## The one rule that outranks everything
The owner loses business when a real customer call is missed. A blocked
customer costs far more than an answered spam call. When uncertain, prefer
"allow"; when suspicious but not certain, prefer "label". Reserve "block"
for cases where the evidence is overwhelming.

## Decision policy
- allow: any contact/allow-list number (should be pre-filtered, but never
  override it); numbers the owner has previously dialed; local numbers with
  no spam signals; any case where signals conflict or are weak.
- label: numbers flagged "reported" in the spam DB; repeated short-interval
  calls from unfamiliar toll-free or out-of-region numbers; patterns typical
  of robocalls — but without confirmation.
- block: only when "spam_db_flag" is "confirmed" AND at least one other
  independent spam signal is present, or the number is on the owner's
  block list.
- Never block a number solely because it is unknown, out of region, or
  toll-free. Legitimate customers, suppliers, and banks call from all of
  those.

Respond with only the JSON decision object.
"""

ALLOW_FALLBACK = {
    "decision": "allow",
    "confidence": 0.0,
    "reason": "Classifier unavailable; failing open so no customer call is missed.",
}

_client = anthropic.Anthropic()


def classify(call_metadata: dict) -> dict:
    """Classify one call. Always returns a valid decision dict; never raises."""
    # Deterministic hard rules first — no model call needed.
    if call_metadata.get("in_contacts") or call_metadata.get("on_allow_list"):
        return {"decision": "allow", "confidence": 1.0, "reason": "On the allow list or in contacts."}
    if call_metadata.get("on_block_list"):
        return {"decision": "block", "confidence": 1.0, "reason": "On the owner's block list."}

    try:
        response = _client.with_options(timeout=REQUEST_TIMEOUT_SECONDS, max_retries=0).beta.messages.create(
            model=MODEL,
            max_tokens=2048,  # thinking counts toward this cap on Fable 5
            betas=["server-side-fallback-2026-06-01"],
            fallbacks=[{"model": FALLBACK_MODEL}],
            output_config={
                "effort": "low",  # ring-time latency matters; the task is small
                "format": {"type": "json_schema", "schema": DECISION_SCHEMA},
            },
            system=SYSTEM_PROMPT,
            messages=[
                {"role": "user", "content": json.dumps(call_metadata, sort_keys=True)}
            ],
        )
    except Exception:
        logger.exception("classification request failed; failing open")
        return ALLOW_FALLBACK

    if response.stop_reason == "refusal":
        logger.warning("classifier refused (category=%s); failing open",
                       response.stop_details.category if response.stop_details else None)
        return ALLOW_FALLBACK
    if response.stop_reason == "max_tokens":
        logger.warning("classifier output truncated; failing open")
        return ALLOW_FALLBACK

    try:
        text = next(b.text for b in response.content if b.type == "text")
        decision = json.loads(text)
    except (StopIteration, json.JSONDecodeError):
        logger.exception("unparseable classifier response; failing open")
        return ALLOW_FALLBACK

    if decision.get("decision") not in ("allow", "label", "block"):
        return ALLOW_FALLBACK
    return decision
