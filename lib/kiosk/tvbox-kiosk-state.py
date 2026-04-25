#!/usr/bin/env python3
import argparse
import asyncio
import json
import os
import sys
import time
import urllib.error
import urllib.request

import websockets


def _http_json(url: str, timeout_s: float = 2.0):
    req = urllib.request.Request(url, headers={"Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout_s) as r:
        return json.loads(r.read().decode("utf-8", errors="replace"))


def _load_state(path: str) -> dict:
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return {}
    except Exception:
        return {}


def _atomic_write_json(path: str, data: dict):
    d = os.path.dirname(path) or "."
    os.makedirs(d, exist_ok=True)
    tmp = f"{path}.tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=None, separators=(",", ":"))
        f.write("\n")
    os.replace(tmp, path)


def _match_target(pages: list[dict], url_prefix: str | None) -> dict | None:
    best = None
    for p in pages:
        if p.get("type") != "page":
            continue
        ws = p.get("webSocketDebuggerUrl")
        if not ws:
            continue
        u = p.get("url") or ""
        if url_prefix:
            if not u.startswith(url_prefix):
                continue
        if best is None:
            best = p
            continue
        # Prefer non-empty, non-devtools URLs
        if best.get("url") in ("", "about:blank") and u not in ("", "about:blank"):
            best = p
    return best


async def _ws_cmd(ws, method: str, params: dict | None = None, *, cmd_id: int):
    msg = {"id": cmd_id, "method": method}
    if params:
        msg["params"] = params
    await ws.send(json.dumps(msg))
    while True:
        raw = await ws.recv()
        data = json.loads(raw)
        if data.get("id") == cmd_id:
            if "error" in data:
                raise RuntimeError(data["error"])
            return data.get("result")


async def _capture_once(ws_url: str) -> dict:
    async with websockets.connect(ws_url, ping_interval=10, ping_timeout=10) as ws:
        cmd_id = 1
        res = await _ws_cmd(
            ws,
            "Runtime.evaluate",
            {
                "expression": "JSON.stringify({href: location.href, scrollX: window.scrollX||0, scrollY: window.scrollY||0})",
                "returnByValue": True,
            },
            cmd_id=cmd_id,
        )
        v = res.get("result", {}).get("value", "")
        try:
            d = json.loads(v)
        except Exception:
            d = {}
        return d


async def _restore_once(ws_url: str, scroll_x: int, scroll_y: int, zoom_factor: float | None):
    async with websockets.connect(ws_url, ping_interval=10, ping_timeout=10) as ws:
        cmd_id = 1
        if zoom_factor and zoom_factor > 0:
            await _ws_cmd(ws, "Page.setZoomFactor", {"zoomFactor": zoom_factor}, cmd_id=cmd_id)
            cmd_id += 1
        await _ws_cmd(
            ws,
            "Runtime.evaluate",
            {
                "expression": f"window.scrollTo({int(scroll_x)},{int(scroll_y)}); true;",
                "awaitPromise": False,
                "returnByValue": True,
            },
            cmd_id=cmd_id,
        )


def _parse_zoom(z: str | None) -> float | None:
    if not z:
        return None
    try:
        v = float(z)
        if v <= 0:
            return None
        return v
    except Exception:
        return None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=int(os.environ.get("TVBOX_DEVTOOLS_PORT", "9222")))
    ap.add_argument("--state-file", default=os.environ.get("TVBOX_KIOSK_STATE_FILE", os.path.expanduser("~/.tvbox-kiosk-state.json")))
    ap.add_argument("--url-prefix", default=os.environ.get("TVBOX_KIOSK_URL_PREFIX", ""))
    ap.add_argument("--interval-sec", type=float, default=float(os.environ.get("TVBOX_KIOSK_STATE_INTERVAL_SEC", "5")))
    ap.add_argument("--zoom-factor", default=os.environ.get("TVBOX_ZOOM_FACTOR", ""))
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("save-loop")
    sub.add_parser("restore-once")
    args = ap.parse_args()

    url_prefix = (args.url_prefix or "").strip() or None
    state_path = args.state_file
    zoom_factor = _parse_zoom(args.zoom_factor)
    devtools_list = f"http://127.0.0.1:{args.port}/json/list"

    if args.cmd == "save-loop":
        while True:
            try:
                pages = _http_json(devtools_list, timeout_s=1.5)
                tgt = _match_target(pages, url_prefix)
                if tgt:
                    cap = asyncio.run(_capture_once(tgt["webSocketDebuggerUrl"]))
                    href = cap.get("href") or tgt.get("url") or ""
                    if href:
                        st = _load_state(state_path)
                        st[href] = {
                            "scrollX": int(cap.get("scrollX") or 0),
                            "scrollY": int(cap.get("scrollY") or 0),
                            "ts": int(time.time()),
                        }
                        _atomic_write_json(state_path, st)
            except (urllib.error.URLError, TimeoutError):
                pass
            except Exception:
                pass
            time.sleep(max(1.0, float(args.interval_sec)))

    if args.cmd == "restore-once":
        # Wait up to ~60s for the page target to appear.
        deadline = time.time() + 60
        chosen = None
        while time.time() < deadline:
            try:
                pages = _http_json(devtools_list, timeout_s=1.5)
                chosen = _match_target(pages, url_prefix)
                if chosen and chosen.get("url") not in ("", "about:blank"):
                    break
            except Exception:
                pass
            time.sleep(1.0)

        if not chosen:
            return 0

        # Pick best matching saved state: exact URL first, then any prefix match.
        st = _load_state(state_path)
        url_now = chosen.get("url") or ""
        saved = st.get(url_now)
        if not saved and url_prefix:
            for k, v in st.items():
                if k.startswith(url_prefix):
                    saved = v
                    break
        if not saved:
            return 0

        sx = int(saved.get("scrollX") or 0)
        sy = int(saved.get("scrollY") or 0)
        try:
            asyncio.run(_restore_once(chosen["webSocketDebuggerUrl"], sx, sy, zoom_factor))
        except Exception:
            return 0
        return 0

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

