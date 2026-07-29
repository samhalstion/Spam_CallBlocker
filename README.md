# Spam Call Blocker

An internal call-screening system that filters and labels spam calls so a
small-business owner can confidently answer every call. The guiding rule
throughout: **never cause a legitimate customer call to be missed** — blocking
a real customer is worse than one spam ring-through.

The prompts that specify this system (the build spec and the Claude
classification prompt) live in [`PROMPTS.md`](PROMPTS.md).

## How it works (no Mac required)

The primary deployment is **cloud call screening**: business calls come in to
a Twilio number, the screening service classifies the caller *before your
iPhone rings*, and then:

| Decision | What happens |
|---|---|
| `allow` | Call forwards to your iPhone, original caller ID shown |
| `label` | Call forwards, but you hear a spoken *"Warning: likely spam call"* whisper first — hang up to decline, and the caller never connects |
| `block` | Call is rejected; your phone never rings |

```
caller ──▶ Twilio number ──▶ POST /twilio/voice ──▶ decision
                                   │                   allow / label ──▶ your iPhone rings
                                   │                   block ──────────▶ rejected, no ring
                                   ▼
                     allow/block lists (hard rules)
                                   │ unknown numbers
                                   ▼
                     Claude Fable 5 (claude-fable-5)
                     effort=low · structured JSON output
                     fail-open: any error ⇒ allow
```

- **Hard rules first:** your allow list always rings through; your block list
  is always rejected. The model is only consulted for unknown numbers, and
  its decisions are cached per number.
- **Fail open:** any classifier timeout, error, or refusal forwards the call
  normally. An API problem can never cost you a customer call. Fail-open
  results are never cached.
- **Corrections:** every call lands in the decision log; one API call moves a
  number to the right list and takes effect on the next call.

## Repository layout

```
PROMPTS.md         Build spec + classification prompt
server/            The screening service (this is the deployable product)
  main.py          FastAPI app: /twilio/*, /classify, /decisions, /lists
  twilio_voice.py  Twilio webhooks: screen, whisper, forward, reject
  classifier.py    Claude Fable 5 call + decision policy
  decision_service.py  Shared cache + policy layer
  store.py         Lists, decision log, call history (JSON files in data/)
ios/               Native-app scaffold (kept for the future — building it
                   requires a Mac with Xcode; see "iOS app" below)
```

## Setup

### 1. Deploy the screening service

Any host that runs Python and can hold secrets works (Fly.io, Railway,
Render, a small VPS). Locally:

```bash
cd server
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env    # set ANTHROPIC_API_KEY, OWNER_PHONE_NUMBER,
                        # TWILIO_AUTH_TOKEN, PUBLIC_BASE_URL
uvicorn main:app --host 0.0.0.0 --port 8000
```

Only the phone number and call metadata are ever sent to the Claude API —
no audio, no contact names.

### 2. Connect a Twilio number

1. Buy a local number in the [Twilio console](https://console.twilio.com)
   (~$1–2/month + per-minute forwarding).
2. On the number's configuration page, set **A call comes in** to
   `Webhook` → `https://<your-deployment>/twilio/voice` (HTTP POST).
3. Copy your **Auth Token** into the service's `TWILIO_AUTH_TOKEN` so webhook
   signatures are verified.
4. Call the Twilio number from another phone — your iPhone should ring with
   the caller's number, and the call should appear in `GET /decisions`.

### 3. Route business calls through it

Two options, in increasing order of commitment:

- **Conditional call forwarding:** keep giving out your existing number, and
  forward unanswered/busy calls to the Twilio number (carrier feature). Only
  the calls you don't pick up get screened.
- **Make the Twilio number the business line** (strongest): publish the
  Twilio number on your website/listings, or port your existing business
  number to Twilio and get a new private SIM number for the iPhone. Every
  business call is then screened before your phone rings.

### 4. Manage lists and review decisions from the iPhone

The API is small enough to drive from Safari or the iOS **Shortcuts** app
(create shortcuts for these and add them to your home screen):

```bash
GET  /decisions                      # review recent calls
PUT  /lists/allow/+15551234567       # never screen this number again
PUT  /lists/block/+18005550199       # always reject
PUT  /lists/label/+15559876543       # ring, but with the spam whisper
DELETE /lists/+15551234567           # remove from all lists
```

## iOS app (`ios/`, optional, needs a Mac)

The repo also contains a native SwiftUI app + CallKit Call Directory
extension that labels/blocks known numbers on-device. It cannot be built
without Xcode on a Mac. If a Mac (or a friend with one, or a CI pipeline
with a paid Apple Developer account and TestFlight) becomes available later,
`ios/README` steps: `xcodegen generate`, set the team ID, build to the phone.
The cloud path above does not depend on it.

## Non-goals

- No live-audio interception on the iPhone (iOS forbids it; the Twilio path
  screens *before* forwarding instead).
- No third-party analytics. Call data stays on your server.
