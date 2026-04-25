#!/usr/bin/env python3
import argparse
import asyncio
import json
import os
import time
import urllib.request
from pathlib import Path

import websockets


def _http_json(url: str, timeout_s: float = 2.0):
    req = urllib.request.Request(url, headers={"Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout_s) as r:
        return json.loads(r.read().decode("utf-8", errors="replace"))


def _match_target(pages: list[dict], url_prefix: str | None) -> dict | None:
    best = None
    for p in pages:
        if p.get("type") != "page":
            continue
        ws = p.get("webSocketDebuggerUrl")
        if not ws:
            continue
        u = p.get("url") or ""
        if url_prefix and not u.startswith(url_prefix):
            continue
        if best is None:
            best = p
            continue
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


def _js_escape(s: str) -> str:
    return json.dumps(s)


async def _inject_css(ws_url: str, css_text: str) -> None:
    await _inject_css_any(ws_url, css_text, shadow_host_selector="")


async def _inject_css_any(ws_url: str, css_text: str, shadow_host_selector: str) -> None:
    async with websockets.connect(ws_url, ping_interval=10, ping_timeout=10) as ws:
        cmd_id = 1
        host_sel = (shadow_host_selector or "").strip()
        expr = f"""
(() => {{
  const id = "tvbox-domstrip-style";
  const css = { _js_escape(css_text) };
  const hostSel = { _js_escape(host_sel) };
  const root = hostSel ? (document.querySelector(hostSel)?.shadowRoot || null) : document;
  if (!root) return false;
  let st = root.querySelector ? root.querySelector("#" + id) : null;
  if (!st) {{
    st = document.createElement("style");
    st.id = id;
    (root.head || root.documentElement || root).appendChild(st);
  }}
  st.textContent = css;
  return true;
}})()
""".strip()
        await _ws_cmd(
            ws,
            "Runtime.evaluate",
            {"expression": expr, "returnByValue": True, "awaitPromise": False},
            cmd_id=cmd_id,
        )


async def _inject_css_both(ws_url: str, css_text: str, shadow_host_selector: str) -> None:
    # Always inject in the main document; optionally also in the shadow root.
    await _inject_css_any(ws_url, css_text, shadow_host_selector="")
    if (shadow_host_selector or "").strip():
        await _inject_css_any(ws_url, css_text, shadow_host_selector=shadow_host_selector)


async def _mark_fixed_any(ws_url: str, *, shadow_host_selector: str) -> None:
    """
    Marks elements with computedStyle.position === 'fixed' by adding a data attribute.
    Works for document and (optionally) for a single shadow root.
    """
    async with websockets.connect(ws_url, ping_interval=10, ping_timeout=10) as ws:
        host_sel = (shadow_host_selector or "").strip()
        expr = f"""
(() => {{
  const hostSel = { _js_escape(host_sel) };
  const root = hostSel ? (document.querySelector(hostSel)?.shadowRoot || null) : document;
  if (!root || !root.querySelectorAll) return {{ ok: false, hostSel }};
  const attr = "data-tvbox-hide-fixed";
  let marked = 0;
  const els = root.querySelectorAll("*");
  for (let i = 0; i < els.length; i++) {{
    const el = els[i];
    try {{
      if (el.hasAttribute && el.hasAttribute(attr)) continue;
      const st = getComputedStyle(el);
      if (st && st.position === "fixed") {{
        el.setAttribute(attr, "1");
        marked++;
      }}
    }} catch(e) {{}}
  }}
  return {{ ok: true, hostSel, marked }};
}})()
""".strip()
        await _ws_cmd(
            ws,
            "Runtime.evaluate",
            {"expression": expr, "returnByValue": True, "awaitPromise": False},
            cmd_id=1,
        )


async def _mark_fixed_both(ws_url: str, shadow_host_selector: str) -> None:
    await _mark_fixed_any(ws_url, shadow_host_selector="")
    if (shadow_host_selector or "").strip():
        await _mark_fixed_any(ws_url, shadow_host_selector=shadow_host_selector)


async def _schedule_scroll(ws_url: str, dx: int, dy: int, delay_ms: int) -> None:
    async with websockets.connect(ws_url, ping_interval=10, ping_timeout=10) as ws:
        expr = f"""
(() => {{
  const key = "__tvboxScrollScheduled";
  if (window[key]) return true;
  window[key] = true;
  const dx = {int(dx)};
  const dy = {int(dy)};
  const delay = {int(delay_ms)};
  setTimeout(() => {{
    try {{ window.scrollBy(dx, dy); }} catch(e) {{}}
  }}, delay);
  return true;
}})()
""".strip()
        await _ws_cmd(
            ws,
            "Runtime.evaluate",
            {"expression": expr, "returnByValue": True, "awaitPromise": False},
            cmd_id=1,
        )


async def _ensure_scroll_loop(
    ws_url: str,
    *,
    dx: int,
    dy: int,
    delay_ms: int,
    interval_ms: int,
    reset: bool,
    target_selector_x: str,
    shadow_host_selector_x: str,
    target_selector_y: str,
    shadow_host_selector_y: str,
) -> None:
    """
    Ensures a single interval-based scroll controller exists in the page.
    Re-running this updates parameters without stacking multiple timers.
    """
    async with websockets.connect(ws_url, ping_interval=10, ping_timeout=10) as ws:
        expr = f"""
(() => {{
  const ctlKey = "__tvboxScrollCtl";
  const dx = {int(dx)};
  const dy = {int(dy)};
  const delay = {int(delay_ms)};
  const interval = {int(interval_ms)};
  const reset = {str(bool(reset)).lower()};
  const targetSelX = { _js_escape((target_selector_x or "").strip()) };
  const hostSelX = { _js_escape((shadow_host_selector_x or "").strip()) };
  const targetSelY = { _js_escape((target_selector_y or "").strip()) };
  const hostSelY = { _js_escape((shadow_host_selector_y or "").strip()) };

  const same =
    window[ctlKey] &&
    window[ctlKey].dx === dx &&
    window[ctlKey].dy === dy &&
    window[ctlKey].delay === delay &&
    window[ctlKey].interval === interval &&
    window[ctlKey].reset === reset &&
    window[ctlKey].targetSelX === targetSelX &&
    window[ctlKey].hostSelX === hostSelX &&
    window[ctlKey].targetSelY === targetSelY &&
    window[ctlKey].hostSelY === hostSelY;

  if (same) return true;

  // stop previous timers (if any)
  try {{
    if (window[ctlKey]?.intervalId) clearInterval(window[ctlKey].intervalId);
    if (window[ctlKey]?.timeoutId) clearTimeout(window[ctlKey].timeoutId);
  }} catch(e) {{}}

  const pickEl = (root, sel) => {{
    if (!sel || !root) return null;
    let el = null;
    if (root.querySelectorAll) {{
      const els = root.querySelectorAll(sel);
      for (let i = 0; i < els.length; i++) {{
        const cur = els[i];
        const area = (cur.clientWidth || 0) * (cur.clientHeight || 0);
        if (!el) {{ el = cur; continue; }}
        const bestArea = (el.clientWidth || 0) * (el.clientHeight || 0);
        if (area > bestArea) el = cur;
      }}
      return el;
    }}
    return root.querySelector ? root.querySelector(sel) : null;
  }};

  const apply = () => {{
    try {{
      const rootX = hostSelX ? (document.querySelector(hostSelX)?.shadowRoot || null) : document;
      const rootY = hostSelY ? (document.querySelector(hostSelY)?.shadowRoot || null) : document;

      const elX = pickEl(rootX, targetSelX);
      const elY = pickEl(rootY, targetSelY || targetSelX);

      if (reset) {{
        try {{ if (elX) {{ elX.scrollLeft = 0; }} }} catch(e) {{}}
        try {{ if (elY) {{ elY.scrollTop = 0; }} }} catch(e) {{}}
        try {{ if (!elX && !elY) window.scrollTo(0, 0); }} catch(e) {{}}
      }}

      // Apply horizontal
      try {{
        if (elX) elX.scrollLeft = dx;
      }} catch(e) {{}}

      // Apply vertical
      try {{
        if (elY) elY.scrollTop = dy;
      }} catch(e) {{}}

      // Fallback: if neither element exists, scroll window
      if (!elX && !elY) {{
        try {{ window.scrollTo(dx, dy); }} catch(e) {{}}
      }}
    }} catch(e) {{}}
  }};

  const timeoutId = setTimeout(() => {{
    apply();
    const intervalId = setInterval(apply, interval);
    window[ctlKey] = {{ dx, dy, delay, interval, reset, targetSelX, hostSelX, targetSelY, hostSelY, timeoutId, intervalId }};
  }}, delay);

  window[ctlKey] = {{ dx, dy, delay, interval, reset, targetSelX, hostSelX, targetSelY, hostSelY, timeoutId, intervalId: null }};
  return true;
}})()
""".strip()
        await _ws_cmd(
            ws,
            "Runtime.evaluate",
            {"expression": expr, "returnByValue": True, "awaitPromise": False},
            cmd_id=1,
        )


def _selectors_to_css(selectors: list[str]) -> str:
    sels = [s.strip() for s in selectors if s.strip()]
    if not sels:
        return ""
    body = ",\n".join(sels)
    return f"{body} {{ display: none !important; }}\n"


def _whitelist_css(keep_selector: str) -> str:
    ks = (keep_selector or "").strip()
    if not ks:
        return ""
    return (
        "html, body { overflow: hidden !important; }\n"
        "body * { display: none !important; visibility: hidden !important; }\n"
        f"{ks}, {ks} * {{ display: initial !important; visibility: visible !important; }}\n"
        f"{ks} {{ position: fixed !important; inset: 0 !important; width: 100vw !important; height: 100vh !important; margin: 0 !important; padding: 0 !important; }}\n"
    )


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=int(os.environ.get("TVBOX_DEVTOOLS_PORT", "9222")))
    ap.add_argument("--url-prefix", default=os.environ.get("TVBOX_DOMSTRIP_URL_PREFIX", "https://www.soliscloud.com/"))
    ap.add_argument("--interval-sec", type=float, default=float(os.environ.get("TVBOX_DOMSTRIP_INTERVAL_SEC", "3")))
    ap.add_argument("--start-delay-sec", type=float, default=float(os.environ.get("TVBOX_DOMSTRIP_START_DELAY_SEC", "0")))
    ap.add_argument("--mode", default=os.environ.get("TVBOX_DOMSTRIP_MODE", "hide"), choices=["hide", "whitelist"])
    ap.add_argument("--keep-selector", default=os.environ.get("TVBOX_DOMSTRIP_KEEP_SELECTOR", ""))
    ap.add_argument("--shadow-host-selector", default=os.environ.get("TVBOX_DOMSTRIP_SHADOW_HOST_SELECTOR", ""))
    ap.add_argument("--hide-fixed", default=os.environ.get("TVBOX_DOMSTRIP_HIDE_FIXED", "0"))
    ap.add_argument("--scroll-enable", default=os.environ.get("TVBOX_SCROLL_ENABLE", "0"))
    ap.add_argument("--scroll-dx", type=int, default=int(os.environ.get("TVBOX_SCROLL_DX", "0")))
    ap.add_argument("--scroll-dy", type=int, default=int(os.environ.get("TVBOX_SCROLL_DY", "0")))
    ap.add_argument("--scroll-delay-sec", type=float, default=float(os.environ.get("TVBOX_SCROLL_DELAY_SEC", "60")))
    ap.add_argument("--scroll-aggressive", default=os.environ.get("TVBOX_SCROLL_AGGRESSIVE", "0"))
    ap.add_argument("--scroll-interval-sec", type=float, default=float(os.environ.get("TVBOX_SCROLL_INTERVAL_SEC", "10")))
    ap.add_argument("--scroll-reset", default=os.environ.get("TVBOX_SCROLL_RESET", "1"))
    ap.add_argument("--scroll-target-selector-x", default=os.environ.get("TVBOX_SCROLL_TARGET_SELECTOR_X", os.environ.get("TVBOX_SCROLL_TARGET_SELECTOR", "")))
    ap.add_argument("--scroll-target-shadow-host-x", default=os.environ.get("TVBOX_SCROLL_TARGET_SHADOW_HOST_SELECTOR_X", ""))
    ap.add_argument("--scroll-target-selector-y", default=os.environ.get("TVBOX_SCROLL_TARGET_SELECTOR_Y", ""))
    ap.add_argument(
        "--scroll-target-shadow-host-y",
        default=os.environ.get("TVBOX_SCROLL_TARGET_SHADOW_HOST_SELECTOR_Y", os.environ.get("TVBOX_DOMSTRIP_SHADOW_HOST_SELECTOR", "")),
    )
    ap.add_argument(
        "--scroll-config-path",
        default=os.environ.get("TVBOX_SCROLL_CONFIG_PATH", ""),
        help="Optional JSON file to live-update scroll parameters without restarts.",
    )
    ap.add_argument(
        "--selectors",
        default=os.environ.get(
            "TVBOX_DOMSTRIP_SELECTORS",
            "#app > div > div.header,#general-situation > div > div.left-menu.nav",
        ),
    )
    args = ap.parse_args()

    url_prefix = (args.url_prefix or "").strip() or None
    if float(args.start_delay_sec) > 0:
        time.sleep(max(0.0, float(args.start_delay_sec)))

    selectors = [x for x in (args.selectors or "").split(",") if x.strip()]
    if args.mode == "whitelist":
        base_css = _whitelist_css(args.keep_selector)
    else:
        base_css = _selectors_to_css(selectors)

    # Base CSS is static (env/args at start); we will optionally append dynamic selectors from config file.
    base_hide_fixed = str(args.hide_fixed) == "1"
    if base_hide_fixed:
        base_css = (
            'html [data-tvbox-hide-fixed="1"], body [data-tvbox-hide-fixed="1"] { display: none !important; }\n'
            + base_css
        )
    if not base_css:
        return 0

    devtools_list = f"http://127.0.0.1:{args.port}/json/list"

    last_inject_ts = 0.0
    while True:
        try:
            # Live override from optional JSON file (read each loop).
            cfg = {}
            cfg_path = (args.scroll_config_path or "").strip()
            if cfg_path:
                try:
                    cfg = json.loads(Path(cfg_path).read_text(encoding="utf-8"))
                except Exception:
                    cfg = {}

            pages = _http_json(devtools_list, timeout_s=1.5)
            tgt = _match_target(pages, url_prefix)
            if tgt:
                ws_url = tgt.get("webSocketDebuggerUrl") or ""
                now = time.time()
                # Re-inject frequently (SPA re-renders often).
                if ws_url and (now - last_inject_ts > max(1.0, float(args.interval_sec))):
                    # Dynamic CSS selectors from config (live-update without restarts).
                    dyn_selectors = cfg.get("hide_selectors") if isinstance(cfg.get("hide_selectors"), list) else []
                    dyn_css = _selectors_to_css([str(s) for s in dyn_selectors if str(s).strip()])
                    css = base_css + (("\n" + dyn_css) if dyn_css else "")

                    hide_fixed = str(cfg.get("hide_fixed", "1" if base_hide_fixed else "0")) == "1"
                    if hide_fixed:
                        asyncio.run(_mark_fixed_both(ws_url, args.shadow_host_selector))
                    asyncio.run(_inject_css_both(ws_url, css, args.shadow_host_selector))
                    scroll_enable = str(cfg.get("enable", args.scroll_enable))
                    dx = int(cfg.get("dx", args.scroll_dx or 0))
                    dy = int(cfg.get("dy", args.scroll_dy or 0))
                    delay_sec = float(cfg.get("delay_sec", args.scroll_delay_sec))
                    aggressive = str(cfg.get("aggressive", args.scroll_aggressive))
                    interval_sec = float(cfg.get("interval_sec", args.scroll_interval_sec))
                    reset = str(cfg.get("reset", args.scroll_reset))
                    target_x = str(cfg.get("target_selector_x", args.scroll_target_selector_x or ""))
                    host_x = str(cfg.get("target_shadow_host_x", args.scroll_target_shadow_host_x or ""))
                    target_y = str(cfg.get("target_selector_y", args.scroll_target_selector_y or ""))
                    host_y = str(cfg.get("target_shadow_host_y", args.scroll_target_shadow_host_y or ""))

                    if scroll_enable == "1" and (dx or dy):
                        if aggressive == "1":
                            asyncio.run(
                                _ensure_scroll_loop(
                                    ws_url,
                                    dx=dx,
                                    dy=dy,
                                    delay_ms=int(delay_sec * 1000),
                                    interval_ms=int(max(1.0, interval_sec) * 1000),
                                    reset=(reset == "1"),
                                    target_selector_x=target_x,
                                    shadow_host_selector_x=host_x,
                                    target_selector_y=target_y,
                                    shadow_host_selector_y=host_y,
                                )
                            )
                        else:
                            asyncio.run(
                                _schedule_scroll(
                                    ws_url,
                                    dx,
                                    dy,
                                    int(delay_sec * 1000),
                                )
                            )
                    last_inject_ts = now
        except Exception:
            pass
        time.sleep(max(1.0, float(args.interval_sec)))


if __name__ == "__main__":
    raise SystemExit(main())

