"""Twilio voice webhooks — cloud call screening, no iOS app required.

Flow: business calls come in to a Twilio number. Twilio hits POST
/twilio/voice before anything rings. We classify the caller and answer with
TwiML:

  allow -> forward to the owner's iPhone, original caller ID preserved
  label -> forward, but first whisper "likely spam" to the owner, who can
           hang up without connecting; the caller just hears ringing
  block -> reject; the phone never rings

The same fail-open guarantee applies: classifier trouble means the call is
forwarded normally.

Required env:
  OWNER_PHONE_NUMBER   E.164 number of the iPhone to forward to
Optional env:
  TWILIO_AUTH_TOKEN    enables webhook signature validation (recommended)
  PUBLIC_BASE_URL      external URL of this service, used for signature
                       validation behind a proxy (e.g. https://calls.example.com)
"""

import logging
import os

from fastapi import APIRouter, Form, HTTPException, Request
from fastapi.responses import Response
from twilio.request_validator import RequestValidator
from twilio.twiml.voice_response import VoiceResponse

import decision_service
import store

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/twilio")


def _owner_number() -> str:
    number = os.environ.get("OWNER_PHONE_NUMBER", "")
    if not number.startswith("+"):
        raise HTTPException(500, "OWNER_PHONE_NUMBER is not configured")
    return number


async def _validate_signature(request: Request, form: dict) -> None:
    """Reject requests that don't carry a valid Twilio signature.

    Skipped (with a warning) when TWILIO_AUTH_TOKEN isn't set, so local
    testing works without credentials.
    """
    token = os.environ.get("TWILIO_AUTH_TOKEN")
    if not token:
        logger.warning("TWILIO_AUTH_TOKEN not set — skipping signature validation")
        return
    base = os.environ.get("PUBLIC_BASE_URL")
    url = f"{base}{request.url.path}" if base else str(request.url)
    signature = request.headers.get("X-Twilio-Signature", "")
    if not RequestValidator(token).validate(url, form, signature):
        raise HTTPException(403, "invalid Twilio signature")


def _build_metadata(caller: str) -> dict:
    lists = store.get_lists()
    counts = store.call_counts(caller)
    owner = _owner_number()
    # Cheap region heuristic: same country code + area code as the owner.
    same_region = len(caller) > 5 and len(owner) > 5 and caller[:5] == owner[:5]
    return {
        "caller_number": caller,
        "cnam": None,
        "in_contacts": False,
        "on_allow_list": caller in lists["allow"],
        "on_block_list": caller in lists["block"],
        # An owner-labeled number counts as a spam report for the classifier.
        "spam_db_flag": "reported" if caller in lists["label"] else "none",
        "prior_calls_from_number": counts["from"],
        "prior_calls_to_number": counts["to"],
        "call_time_local": None,
        "area_code_matches_business_region": same_region,
    }


def _twiml(response: VoiceResponse) -> Response:
    return Response(content=str(response), media_type="application/xml")


@router.post("/voice")
async def incoming_call(request: Request, From: str = Form(...), To: str = Form("")):
    form = dict((await request.form()).items())
    await _validate_signature(request, form)

    caller = From
    store.record_incoming_call(caller)

    # Anonymous/withheld caller ID can't be classified — treat as label, not
    # block: legitimate callers (hospitals, some businesses) withhold ID too.
    if not caller.startswith("+"):
        decision = {"decision": "label", "confidence": 0.5,
                    "reason": "Caller ID withheld; ringing with a warning."}
    else:
        decision, _ = decision_service.decide(_build_metadata(caller))

    store.log_decision(caller, decision)

    owner = _owner_number()
    response = VoiceResponse()

    if decision["decision"] == "block":
        response.reject(reason="rejected")
        return _twiml(response)

    # Forwarding an inbound call may use the original caller's number as
    # callerId, so the owner's phone shows who is really calling. Withheld
    # IDs aren't valid callerId values — omit and let Twilio use its number.
    dial_args = {"answer_on_bridge": True, "timeout": 25}
    if caller.startswith("+"):
        dial_args["caller_id"] = caller
    dial = response.dial(**dial_args)
    if decision["decision"] == "label":
        # The whisper plays to the owner before the call connects; hanging up
        # during it sends the caller onward without connecting.
        dial.number(owner, url=f"{router.prefix}/whisper")
    else:
        dial.number(owner)
    return _twiml(response)


@router.post("/whisper")
async def whisper(request: Request):
    form = dict((await request.form()).items())
    await _validate_signature(request, form)
    response = VoiceResponse()
    response.say("Warning: likely spam call. Hang up to decline.", voice="Polly.Matthew")
    return _twiml(response)
