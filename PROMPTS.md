# Improved Prompts — Spam Call Blocker (Claude Fable 5)

## Background

The goal: stop losing business to missed calls. Spam calls have made answering the
phone feel risky, so real customer calls sometimes go unanswered. This app filters
and labels spam so every legitimate call can be answered with confidence.

**Original prompt:**

> I want to create an internal application on my phone to filter out spam calls. I am
> having issues with receiving spam calls and because of it, I do not want to answer
> some of the calls. The problem with that is that I believe this is causing me to lose
> business because I am not answering all of the calls.

That states the problem, but gives an AI builder almost nothing to act on: no platform,
no success criteria, no definition of "spam," and no acknowledgment that the *real*
requirement is "never miss a legitimate customer call." Below are two improved,
copy-paste-ready prompts:

1. **Build prompt** — hand to an AI coding assistant to build the iOS app.
2. **Classification prompt** — the system prompt the app sends to **Claude Fable 5**
   (`claude-fable-5`) to judge whether an incoming call is spam.

### iOS reality check (baked into the prompts)

Third-party iOS apps **cannot** listen in on or answer a normal cellular call. The
supported building blocks are:

- **Call Directory extension (CallKit)** — supply block lists and caller-ID labels
  (e.g. "Likely Spam") for known numbers, refreshed periodically.
- **Live Caller ID Lookup (iOS 18+)** — for *unknown* numbers, iOS queries a service
  you host at ring time and displays the label/block decision it returns. This is
  where the Claude classification call lives.
- True "AI answers and screens the call" requires a cloud/VoIP layer (e.g. a Twilio
  number forwarding to your real line) — a valid **phase 2**, not the starting point.

So the classifier's job is to score **the number and call metadata**, not live audio.

---

## 1. Build Prompt (app spec — give this to your AI coding assistant)

```text
You are building an internal iOS app for a small-business owner who is losing
business because spam calls make them afraid to answer the phone.

## Objective
Filter and label spam calls so the owner confidently answers every call.
The #1 priority is: NEVER cause a legitimate customer call to be missed.
Blocking a real customer is far worse than letting one spam call ring through.

## Platform & architecture
- Native iOS app, Swift + SwiftUI, latest stable iOS SDK.
- Distribution: personal/internal use (developer install), not the App Store.
- Components:
  1. Main app: settings, allow/block lists, decision log, statistics.
  2. Call Directory extension (CallKit): pushes known-spam numbers as
     "block" or "label" entries to iOS.
  3. Live Caller ID Lookup integration (iOS 18+): a small server endpoint
     the phone queries for unknown numbers at ring time. The server calls
     Claude (claude-fable-5) with the call metadata and returns
     allow / label / block.
- Constraint: iOS apps cannot intercept or listen to live cellular calls.
  Do not design anything that requires live call audio.

## Call handling policy (three tiers)
- ALLOW: contacts, prior customers, numbers on the allow list, and any
  number the classifier isn't confident about. Ring normally.
- LABEL: suspected spam — ring with a "Likely Spam" caller-ID label so
  the owner decides. This is the default for uncertain cases.
- BLOCK: only high-confidence, known-spam numbers (e.g. present on a
  reputable spam-number list AND flagged by the classifier).

## Data sources
- Device contacts (always allowed).
- User-maintained allow and block lists.
- A reputable spam-number dataset/API for the Call Directory extension.
- Call history signals for the classifier (times called before, callbacks).

## Features
- Decision log: every classified call with number, decision, confidence,
  reason, and timestamp; one tap to correct a decision (moves the number
  to the allow or block list and feeds future decisions).
- Stats screen: calls allowed / labeled / blocked per week.
- Kill switch: one toggle that disables all blocking (labels only).

## Non-goals & privacy
- No live-audio processing or recording.
- No third-party analytics; call data stays on device or on the owner's
  own server. Only the phone number and metadata are sent to the
  classification API — never contact names or personal notes.

## Success criteria
- Zero legitimate calls silently blocked (verified via the decision log).
- Known spam numbers blocked or labeled before the first ring.
- Owner answers unknown numbers because labels give confidence.

## Deliverables
- Xcode project with the app target + Call Directory extension target.
- The Live Caller ID Lookup server endpoint (small, deployable service).
- README covering setup, enabling the extension in iOS Settings, and
  deploying the lookup service.
```

---

## 2. Classification Prompt (in-app system prompt for Claude Fable 5)

This is the system prompt the lookup service sends to `claude-fable-5` for each
unknown caller. The user message carries the structured call metadata.

```text
You are a spam-call classifier for a small-business owner's phone. Incoming
calls from unknown numbers are sent to you at ring time; your decision
controls whether the call rings normally, rings with a "Likely Spam" label,
or is blocked.

## The one rule that outranks everything
The owner loses business when a real customer call is missed. A blocked
customer costs far more than an answered spam call. When uncertain, prefer
"allow"; when suspicious but not certain, prefer "label". Reserve "block"
for cases where the evidence is overwhelming.

## Input
You receive one JSON object per call:
{
  "caller_number": "+15551234567",
  "cnam": "string or null",            // carrier-provided caller name
  "in_contacts": false,
  "on_allow_list": false,
  "on_block_list": false,
  "spam_db_flag": "none|reported|confirmed",  // third-party spam database
  "prior_calls_from_number": 0,
  "prior_calls_to_number": 0,          // owner has called them = customer signal
  "call_time_local": "2026-07-29T14:05:00",
  "area_code_matches_business_region": true
}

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

## Output
Respond with ONLY this JSON object — no prose, no markdown:
{
  "decision": "allow" | "label" | "block",
  "confidence": 0.0-1.0,
  "reason": "one short sentence"
}

## Examples
Input: {"caller_number":"+15551230001","cnam":null,"in_contacts":false,
"on_allow_list":false,"on_block_list":false,"spam_db_flag":"none",
"prior_calls_from_number":0,"prior_calls_to_number":1,
"call_time_local":"2026-07-29T10:12:00","area_code_matches_business_region":true}
Output: {"decision":"allow","confidence":0.93,"reason":"Owner previously
dialed this local number; likely a customer returning a call."}

Input: {"caller_number":"+18005550199","cnam":"SPAM RISK","in_contacts":false,
"on_allow_list":false,"on_block_list":false,"spam_db_flag":"confirmed",
"prior_calls_from_number":4,"prior_calls_to_number":0,
"call_time_local":"2026-07-29T09:01:00","area_code_matches_business_region":false}
Output: {"decision":"block","confidence":0.97,"reason":"Confirmed spam-DB
entry plus carrier SPAM RISK label and repeated unanswered calls."}

Input: {"caller_number":"+15559876543","cnam":null,"in_contacts":false,
"on_allow_list":false,"on_block_list":false,"spam_db_flag":"reported",
"prior_calls_from_number":0,"prior_calls_to_number":0,
"call_time_local":"2026-07-29T13:45:00","area_code_matches_business_region":false}
Output: {"decision":"label","confidence":0.7,"reason":"One unconfirmed spam
report and out-of-region number; label it and let the owner decide."}
```

### API integration notes (for the lookup service)

- **Model:** `claude-fable-5`. Thinking is always on for this model — do **not** send
  a `thinking` parameter (explicitly disabling it returns a 400). Set
  `output_config: {"effort": "low"}`: ring-time lookups are latency-sensitive, and
  this is a small, well-specified task.
- **Enforce the JSON contract with structured outputs** rather than trusting prose:
  pass the decision schema via `output_config.format` (`json_schema` with
  `additionalProperties: false`), so the app can parse the response deterministically.
- **Handle `stop_reason: "refusal"`** before reading `content` (Fable 5 runs safety
  classifiers; a refusal is an HTTP 200, not an error). On refusal or any API error,
  **fail open to `allow`** — never let an API problem block a customer call. Opting
  into the server-side `fallbacks` parameter (fallback model `claude-opus-4-8`) is
  recommended so declined requests are still answered.
- **Timeout:** give the classification call a hard deadline (~2–3 s); on timeout,
  return `allow`. Cache decisions per number so repeat callers don't re-query.

---

## 3. Why these prompts are better than the original

- **Platform reality:** they encode what iOS actually permits (Call Directory +
  Live Caller ID Lookup), so the build doesn't dead-end on "listen to the call."
- **The real goal is explicit:** not "block spam" but "never miss a customer" — the
  original prompt would happily produce an aggressive blocker that worsens the
  business problem it was meant to solve.
- **A decision policy, not a vibe:** three tiers with a stated bias, concrete rules
  for each, and a rule against blocking unknown numbers just for being unknown.
- **Structured I/O:** defined input fields and a strict JSON output contract mean the
  app can act on the model's answer deterministically.
- **Examples:** few-shot cases pin down the ambiguous middle (unknown-but-reported →
  `label`, not `block`).
- **Failure behavior:** timeouts, refusals, and API errors all fail open to `allow`,
  preserving the "never miss a call" guarantee.
