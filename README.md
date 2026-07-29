# Spam Call Blocker

An internal iOS app + lookup service that filters and labels spam calls so a
small-business owner can confidently answer every call. The guiding rule
throughout: **never cause a legitimate customer call to be missed** — blocking
a real customer is worse than one spam ring-through.

The prompts that specify this system (the build spec and the Claude
classification prompt) live in [`PROMPTS.md`](PROMPTS.md).

## Architecture

```
┌─────────────── iPhone ───────────────┐      ┌───────── your server ─────────┐
│ SpamCallBlocker app (SwiftUI)        │      │ FastAPI lookup service        │
│   lists · decision log · stats ·     │      │   POST /classify              │
│   kill switch                        │      │   per-number decision cache   │
│        │ app group storage           │      │        │                      │
│ CallDirectoryExtension (CallKit)     │      │ Claude Fable 5                │
│   block + "Likely Spam" labels for   │      │   (claude-fable-5, effort=low,│
│   known numbers                      │      │    structured JSON output,    │
└──────────────────────────────────────┘      │    fail-open on any error)    │
                                              └───────────────────────────────┘
```

- **Known numbers** are handled entirely on-device by the Call Directory
  extension: the app pushes block/label entries to iOS from the shared lists
  and an imported spam dataset.
- **Unknown numbers** are scored by the lookup service, which calls Claude
  Fable 5 with call metadata (never audio, never contact names) and returns
  `allow` / `label` / `block` with a confidence and reason.
- **Three-tier policy:** `allow` rings normally, `label` rings with a
  "Likely Spam" caller-ID label, `block` is reserved for high-confidence
  known spam. The kill switch in Settings downgrades all blocking to labels.
- **Fail open:** any classifier timeout, error, or refusal returns `allow`.

## Repository layout

```
PROMPTS.md                  Build spec + classification prompt
ios/
  project.yml               XcodeGen spec (generates SpamCallBlocker.xcodeproj)
  SpamCallBlocker/          Main app: views, decision store, list manager
  CallDirectoryExtension/   CallKit Call Directory handler
  Shared/                   App-group storage shared by app and extension
server/
  main.py                   FastAPI lookup service (POST /classify)
  classifier.py             Claude Fable 5 call + decision policy
```

## Setup

### 1. Lookup service

```bash
cd server
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env          # add your ANTHROPIC_API_KEY
uvicorn main:app --host 0.0.0.0 --port 8000
```

Smoke test:

```bash
curl -s localhost:8000/classify -H 'content-type: application/json' -d '{
  "caller_number": "+18005550199",
  "cnam": "SPAM RISK",
  "spam_db_flag": "confirmed",
  "prior_calls_from_number": 4,
  "area_code_matches_business_region": false
}'
```

Deploy anywhere that can hold the API key (a small VPS, Fly.io, etc.).
Only the phone number and call metadata are ever sent to the API.

### 2. iOS app

Requires Xcode 15+, an Apple Developer account, and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
cd ios
xcodegen generate            # creates SpamCallBlocker.xcodeproj
open SpamCallBlocker.xcodeproj
```

1. Set your development team on both targets (`project.yml` → `DEVELOPMENT_TEAM`,
   or in Xcode signing settings).
2. Register the app group `group.com.samhalstion.spamcallblocker` for both
   bundle IDs in your developer account (Xcode's automatic signing can do this).
3. Build and run on your iPhone.
4. On the phone: **Settings > Phone > Call Blocking & Identification** and
   enable **Spam Blocker Directory**.
5. In the app's Settings tab, confirm the extension shows **Enabled**, then
   import a spam dataset (one `+E164` number per line, optionally
   `,confirmed` for block-worthy entries).

## Wiring unknown-number lookups (phase 2)

The service is ready today at `POST /classify`, but iOS only consults an
external service at ring time through **Live Caller ID Lookup** (iOS 18+),
which requires serving the dataset behind Apple's privacy-preserving PIR
protocol — a nontrivial gateway on top of this service. Until that gateway is
built, two interim options:

- Rely on the Call Directory lists (imported dataset + corrections) for
  ring-time behavior, and use the service after the fact: a Shortcuts
  automation or manual check posts a missed caller's number to `/classify`
  and logs the decision.
- Route business calls through a VoIP number (e.g. Twilio) that queries
  `/classify` before forwarding to the real line — this also enables true
  pre-answer screening.

## Non-goals

- No live-audio interception or recording (iOS forbids it; the design never
  needs it).
- No third-party analytics. Call data stays on the device and your server.
