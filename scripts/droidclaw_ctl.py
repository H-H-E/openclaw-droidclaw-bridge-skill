#!/usr/bin/env python3
"""Minimal CLI for DroidClaw server control from OpenClaw.

Supports health checks, device listing, goal submission, and session inspection.
Uses DroidClaw internal auth headers by default for control endpoints.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from typing import Any


def _load_json(raw: str) -> Any:
    if not raw:
        return None
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return {"raw": raw}


def _fail(message: str, *, status: int | None = None, compact: bool = False) -> int:
    payload: dict[str, Any] = {"ok": False, "error": message}
    if status is not None:
        payload["status"] = status
    print(json.dumps(payload, indent=None if compact else 2), file=sys.stderr)
    return 1


def _error_detail(data: Any) -> str:
    if isinstance(data, dict):
        if "error" in data and data["error"]:
            return str(data["error"])
        if "message" in data and data["message"]:
            return str(data["message"])
    return ""


def _auth_headers(args: argparse.Namespace) -> dict[str, str]:
    if not args.internal_secret:
        raise ValueError(
            "Missing internal secret. Set --internal-secret or DROIDCLAW_INTERNAL_SECRET."
        )
    if not args.user_id:
        raise ValueError("Missing user id. Set --user-id or DROIDCLAW_USER_ID.")
    return {
        "x-internal-secret": args.internal_secret,
        "x-internal-user-id": args.user_id,
    }


def _request_json(
    args: argparse.Namespace,
    *,
    method: str,
    path: str,
    payload: dict[str, Any] | None,
    needs_auth: bool,
) -> tuple[int, Any]:
    base = args.base_url.rstrip("/")
    url = f"{base}{path}"

    headers = {"Accept": "application/json"}
    if needs_auth:
        headers.update(_auth_headers(args))

    body_bytes: bytes | None = None
    if payload is not None:
        headers["Content-Type"] = "application/json"
        body_bytes = json.dumps(payload).encode("utf-8")

    req = urllib.request.Request(url, method=method, data=body_bytes, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=args.timeout) as resp:
            text = resp.read().decode("utf-8", errors="replace")
            return int(resp.status), _load_json(text)
    except urllib.error.HTTPError as exc:
        text = exc.read().decode("utf-8", errors="replace") if exc.fp else ""
        return int(exc.code), _load_json(text)
    except urllib.error.URLError as exc:
        reason = str(getattr(exc, "reason", exc))
        return 599, {"error": reason}


def _print(data: Any, compact: bool) -> None:
    print(json.dumps(data, indent=None if compact else 2))


def cmd_health(args: argparse.Namespace) -> int:
    status, data = _request_json(
        args, method="GET", path="/health", payload=None, needs_auth=False
    )
    if status >= 400:
        detail = _error_detail(data)
        msg = "Health check failed" if not detail else f"Health check failed: {detail}"
        return _fail(msg, status=status, compact=args.compact)
    _print(data, args.compact)
    return 0


def cmd_list_devices(args: argparse.Namespace) -> int:
    try:
        status, data = _request_json(
            args, method="GET", path="/devices", payload=None, needs_auth=True
        )
    except ValueError as exc:
        return _fail(str(exc), compact=args.compact)
    if status >= 400:
        detail = _error_detail(data)
        msg = "Failed to list devices" if not detail else f"Failed to list devices: {detail}"
        return _fail(msg, status=status, compact=args.compact)
    _print(data, args.compact)
    return 0


def cmd_list_sessions(args: argparse.Namespace) -> int:
    device_id = urllib.parse.quote(args.device_id, safe="")
    path = f"/devices/{device_id}/sessions"
    try:
        status, data = _request_json(
            args, method="GET", path=path, payload=None, needs_auth=True
        )
    except ValueError as exc:
        return _fail(str(exc), compact=args.compact)
    if status >= 400:
        detail = _error_detail(data)
        msg = "Failed to list sessions" if not detail else f"Failed to list sessions: {detail}"
        return _fail(msg, status=status, compact=args.compact)
    _print(data, args.compact)
    return 0


def cmd_list_steps(args: argparse.Namespace) -> int:
    device_id = urllib.parse.quote(args.device_id, safe="")
    session_id = urllib.parse.quote(args.session_id, safe="")
    path = f"/devices/{device_id}/sessions/{session_id}/steps"
    try:
        status, data = _request_json(
            args, method="GET", path=path, payload=None, needs_auth=True
        )
    except ValueError as exc:
        return _fail(str(exc), compact=args.compact)
    if status >= 400:
        detail = _error_detail(data)
        msg = "Failed to list steps" if not detail else f"Failed to list steps: {detail}"
        return _fail(msg, status=status, compact=args.compact)
    _print(data, args.compact)
    return 0


def cmd_run_goal(args: argparse.Namespace) -> int:
    payload: dict[str, Any] = {
        "deviceId": args.device_id,
        "goal": args.goal,
    }
    if args.max_steps is not None:
        payload["maxSteps"] = args.max_steps
    if args.llm_provider:
        payload["llmProvider"] = args.llm_provider
    if args.llm_model:
        payload["llmModel"] = args.llm_model
    if args.llm_api_key:
        payload["llmApiKey"] = args.llm_api_key

    try:
        status, data = _request_json(
            args, method="POST", path="/goals", payload=payload, needs_auth=True
        )
    except ValueError as exc:
        return _fail(str(exc), compact=args.compact)

    if status >= 400:
        detail = _error_detail(data)
        msg = "Failed to start goal" if not detail else f"Failed to start goal: {detail}"
        return _fail(msg, status=status, compact=args.compact)
    _print(data, args.compact)
    return 0


def cmd_stop_goal(args: argparse.Namespace) -> int:
    payload = {"deviceId": args.device_id}
    try:
        status, data = _request_json(
            args,
            method="POST",
            path="/goals/stop",
            payload=payload,
            needs_auth=True,
        )
    except ValueError as exc:
        return _fail(str(exc), compact=args.compact)

    if status >= 400:
        detail = _error_detail(data)
        msg = "Failed to stop goal" if not detail else f"Failed to stop goal: {detail}"
        return _fail(msg, status=status, compact=args.compact)
    _print(data, args.compact)
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Control a DroidClaw server from shell scripts or OpenClaw skills."
    )
    parser.add_argument(
        "--base-url",
        default=os.getenv("DROIDCLAW_BASE_URL", "http://127.0.0.1:8080"),
        help="DroidClaw server base URL (default: env DROIDCLAW_BASE_URL or http://127.0.0.1:8080)",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=float(os.getenv("DROIDCLAW_TIMEOUT", "20")),
        help="HTTP timeout seconds (default: 20)",
    )
    parser.add_argument(
        "--internal-secret",
        default=os.getenv("DROIDCLAW_INTERNAL_SECRET"),
        help="Internal auth secret (env fallback: DROIDCLAW_INTERNAL_SECRET)",
    )
    parser.add_argument(
        "--user-id",
        default=os.getenv("DROIDCLAW_USER_ID"),
        help="DroidClaw user id for internal auth (env fallback: DROIDCLAW_USER_ID)",
    )
    parser.add_argument(
        "--compact",
        action="store_true",
        help="Print compact JSON output",
    )

    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("health", help="Check /health")
    p.set_defaults(func=cmd_health)

    p = sub.add_parser("list-devices", help="List devices for user")
    p.set_defaults(func=cmd_list_devices)

    p = sub.add_parser("list-sessions", help="List sessions for a device")
    p.add_argument("device_id", help="Persistent device id")
    p.set_defaults(func=cmd_list_sessions)

    p = sub.add_parser("list-steps", help="List steps for a device session")
    p.add_argument("device_id", help="Persistent device id")
    p.add_argument("session_id", help="Agent session id")
    p.set_defaults(func=cmd_list_steps)

    p = sub.add_parser("run-goal", help="Start a goal on a connected device")
    p.add_argument("device_id", help="Persistent device id")
    p.add_argument("goal", help="Goal text")
    p.add_argument("--max-steps", type=int, default=None, help="Optional max steps")
    p.add_argument("--llm-provider", default=None, help="Override provider")
    p.add_argument("--llm-model", default=None, help="Override model")
    p.add_argument("--llm-api-key", default=None, help="Override provider API key")
    p.set_defaults(func=cmd_run_goal)

    p = sub.add_parser("stop-goal", help="Stop active goal on a device")
    p.add_argument("device_id", help="Persistent device id")
    p.set_defaults(func=cmd_stop_goal)

    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
