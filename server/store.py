"""Server-side persistence for the no-Mac deployment.

When call screening runs entirely in the cloud (Twilio path), the owner's
allow/block/label lists, the decision log, and per-number call history live
here instead of on the phone. Everything is small JSON files under data/ —
plenty for a single-owner internal tool.
"""

import json
import threading
import time
from pathlib import Path

DATA_DIR = Path(__file__).parent / "data"
DATA_DIR.mkdir(exist_ok=True)

_lock = threading.Lock()


def _load(name: str, default):
    path = DATA_DIR / f"{name}.json"
    try:
        return json.loads(path.read_text())
    except (FileNotFoundError, json.JSONDecodeError):
        return default


def _save(name: str, value) -> None:
    path = DATA_DIR / f"{name}.json"
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(value, indent=2))
    tmp.replace(path)


# MARK: Lists  {"allow": [numbers], "block": {number: reason}, "label": {number: label}}

def get_lists() -> dict:
    with _lock:
        return _load("lists", {"allow": [], "block": {}, "label": {}})


def set_list_entry(kind: str, number: str, note: str | None = None) -> dict:
    """Add a number to one list and remove it from the others — the newest
    owner decision always wins."""
    with _lock:
        lists = _load("lists", {"allow": [], "block": {}, "label": {}})
        lists["allow"] = [n for n in lists["allow"] if n != number]
        lists["block"].pop(number, None)
        lists["label"].pop(number, None)
        if kind == "allow":
            lists["allow"].append(number)
        elif kind == "block":
            lists["block"][number] = note or "Blocked by owner"
        elif kind == "label":
            lists["label"][number] = note or "Likely Spam"
        _save("lists", lists)
        return lists


def remove_number(number: str) -> dict:
    with _lock:
        lists = _load("lists", {"allow": [], "block": {}, "label": {}})
        lists["allow"] = [n for n in lists["allow"] if n != number]
        lists["block"].pop(number, None)
        lists["label"].pop(number, None)
        _save("lists", lists)
        return lists


# MARK: Call history  {number: {"from": n, "to": n}}

def record_incoming_call(number: str) -> None:
    with _lock:
        history = _load("call_history", {})
        entry = history.setdefault(number, {"from": 0, "to": 0})
        entry["from"] += 1
        _save("call_history", history)


def call_counts(number: str) -> dict:
    with _lock:
        return _load("call_history", {}).get(number, {"from": 0, "to": 0})


# MARK: Decision log  [{number, decision, confidence, reason, timestamp}]

def log_decision(number: str, decision: dict) -> None:
    with _lock:
        log = _load("decisions", [])
        log.insert(0, {
            "number": number,
            "decision": decision["decision"],
            "confidence": decision["confidence"],
            "reason": decision["reason"],
            "timestamp": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        })
        _save("decisions", log[:2000])


def get_decisions(limit: int = 200) -> list:
    with _lock:
        return _load("decisions", [])[:limit]
