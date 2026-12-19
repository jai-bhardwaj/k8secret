from lib import ic, kbd, wrapname, cluster_name, window, page, caption
from screens.common import lrow, meta, listcol, dhead, tooltip

POD_HUES = {"x2kqp": "#6FA8F7", "r8m4n": "#B38BFA", "w5c2j": "#4CC38A", "9fz1d": "#E3A64B"}


def pods_list():
    data = [
        ("checkout-api-7d9f8c6b5-x2kqp", "ok", "1/1", "ip-10-0-3-21", "0", "2d", True),
        ("checkout-api-7d9f8c6b5-r8m4n", "ok", "1/1", "ip-10-0-1-88", "0", "2d", False),
        ("checkout-api-7d9f8c6b5-w5c2j", "ok", "1/1", "ip-10-0-2-14", "1", "2d", False),
        ("ledger-reconciler-7b9d6f-hh2mz", "bad", "ImagePullBackOff", "ip-10-0-1-88", "0", "14m", False),
        ("payments-worker-6b8c7d9f4-9fz1d", "warn", "ContainerCreating", "ip-10-0-2-14", "0", "40s", False),
        ("payments-worker-6b8c7d9f4-k2l8p", "ok", "1/1", "ip-10-0-3-21", "0", "2m", False),
        ("refunds-api-5c9d8f7b6-pq4rs", "ok", "2/2", "ip-10-0-3-21", "0", "22d", False),
        ("settlement-batch-coordinator-v2-28871440-zt6vb", "info", "Completed", "ip-10-0-1-88", "0", "3h", False),
        ("stripe-webhook-relay-79d8c6b5f-mn3kq", "ok", "1/1", "ip-10-0-2-14", "3", "6d", False),
    ]
    rows = []
    for name, dot, state, node, rs, age, star in data:
        if dot == "bad":
            side = f'<span class="tag bad"><span class="d"></span>{state}</span>'
        elif dot == "warn":
            side = f'<span class="tag warn pulse"><span class="d"></span>{state}</span>'
        elif dot == "info":
            side = f'<span class="tag info">{state}</span>'
        else:
            side = f'<span class="num t2" style="font-size:12.5px">{state}</span>'
        restarts = f'{rs} restarts' if rs != "1" else "1 restart"
        if rs == "3":
            restarts = '<span class="warn">3 restarts</span>'
        rows.append(lrow(name, meta('<span class="mono">payments</span>', restarts, age), side, dot,
                         sel=(name.endswith("x2kqp")), star=star))
    filt = f'<button class="btn btn-secondary btn-sm" style="height:28px">{ic("filter", "s14")}All</button>'
    return listcol("Pods", "66 in payments", rows, filter_ph="Filter pods", foot='<span>66 pods · 2 unhealthy</span>', filter_extra=filt)


LOGS = [
    ("12:04:31.208", "INFO", "x2kqp", 'POST /v1/checkout 200 41ms cart=8f2c1 user=u_19a2'),
    ("12:04:31.377", "INFO", "x2kqp", 'GET /healthz 200 1ms'),
    ("12:04:31.902", "WARN", "x2kqp", 'payment-methods-service slow: 812ms (budget 500ms) attempt=1'),
    ("12:04:32.114", "INFO", "x2kqp", 'POST /v1/checkout 200 38ms cart=1c77d user=u_7f31'),
    ("12:04:32.880", "ERROR", "x2kqp", 'ledger-api: context deadline exceeded after 2s (POST /entries) retrying in 250ms'),
    ("12:04:33.131", "INFO", "x2kqp", 'POST /entries retry=1 ok 63ms'),
    ("12:04:33.540", "DEBUG", "x2kqp", 'cache hit ratio=0.94 size=12_204 evictions=3'),
    ("12:04:34.002", "INFO", "x2kqp", 'POST /v1/checkout 201 57ms cart=a91e0 user=u_0c4d'),
    ("12:04:34.617", "INFO", "x2kqp", 'GET /v1/orders/ord_7Hq2 200 12ms'),
    ("12:04:35.020", "INFO", "x2kqp", 'POST /v1/checkout 200 44ms cart=7be33 user=u_e1f0'),
    ("12:04:35.488", "WARN", "x2kqp", 'stripe: idempotency key reused (key=chk_a91e0) — returning stored response'),
    ("12:04:36.010", "INFO", "x2kqp", 'GET /healthz 200 1ms'),
]

TAIL = [
    ("12:04:35.020", "INFO", "x2kqp", 'POST /v1/checkout 200 44ms cart=7be33 user=u_e1f0'),
    ("12:04:35.101", "INFO", "r8m4n", 'POST /v1/checkout 200 39ms cart=33d0a user=u_51bc'),
    ("12:04:35.244", "INFO", "w5c2j", 'GET /v1/orders/ord_Pz81 200 9ms'),
    ("12:04:35.488", "WARN", "x2kqp", 'stripe: idempotency key reused (key=chk_a91e0) — returning stored response'),
    ("12:04:35.612", "ERROR", "r8m4n", 'ledger-api: context deadline exceeded after 2s (POST /entries) retrying in 250ms'),
    ("12:04:35.870", "INFO", "r8m4n", 'POST /entries retry=1 ok 71ms'),
    ("12:04:36.010", "INFO", "x2kqp", 'GET /healthz 200 1ms'),
    ("12:04:36.133", "INFO", "w5c2j", 'POST /v1/checkout 201 52ms cart=e0f19 user=u_92aa'),
    ("12:04:36.402", "WARN", "w5c2j", 'payment-methods-service slow: 640ms (budget 500ms) attempt=1'),
    ("12:04:36.588", "INFO", "9fz1d", 'starting checkout-api v2.14.1 (go1.23.4, GOMAXPROCS=2)'),
    ("12:04:36.590", "INFO", "9fz1d", 'listening on :8080'),
    ("12:04:37.003", "ERROR", "w5c2j", 'upstream ledger-api returned 503 Service Unavailable (POST /entries)'),
    ("12:04:37.205", "INFO", "x2kqp", 'POST /v1/checkout 200 47ms cart=0d2c4 user=u_aa31'),
    ("12:04:37.441", "INFO", "9fz1d", 'readiness probe passing'),
    ("12:04:37.690", "INFO", "r8m4n", 'GET /v1/orders/ord_Lm02 200 11ms'),
    ("12:04:37.912", "INFO", "w5c2j", 'POST /v1/checkout 200 36ms cart=91aa0 user=u_77c0'),
    ("12:04:38.150", "INFO", "x2kqp", 'GET /healthz 200 1ms'),
]

LEVEL_CLS = {"ERROR": "bad", "WARN": "warn", "INFO": "t3", "DEBUG": "t3"}


def logline(t, lvl, pod, msg, show_pod=False, hl=None):
    lc = LEVEL_CLS[lvl]
    bg = ""
    if lvl == "ERROR":
        bg = "background:var(--bad-soft);"
    elif lvl == "WARN":
        bg = "background:color-mix(in srgb, var(--warn-soft) 60%, transparent);"
    if hl and hl in msg:
        msg = msg.replace(hl, f'<mark style="background:var(--warn-soft);color:var(--t1);border-radius:2px;box-shadow:0 0 0 1px color-mix(in srgb,var(--warn) 50%,transparent)">{hl}</mark>')
    pod_html = ""
    if show_pod:
        pod_html = f'<span style="color:{POD_HUES[pod]};width:48px;flex:none">{pod}</span>'
    return (f'<div style="display:flex;gap:12px;padding:1px 14px;{bg}">'
            f'<span class="t3 num" style="flex:none">{t}</span>{pod_html}'
            f'<span class="{lc}" style="width:40px;flex:none;font-weight:600;font-size:10.5px;padding-top:1px">{lvl}</span>'
            f'<span style="color:var(--t1);white-space:pre-wrap;min-width:0">{msg}</span></div>')


def pod_detail():
    actions = (f'<button class="btn btn-secondary">{ic("terminal")}Shell</button>'
               f'<button class="btn btn-secondary">{ic("tail")}Live Tail</button>'
               f'<button class="btn btn-danger-soft">{ic("trash")}Delete…</button>')
    m = ('<span class="tag ok"><span class="d"></span>Running</span><span class="num">1 / 1 ready</span>'
         '<span class="sep-dot">0 restarts</span><span class="sep-dot mono" style="font-size:11.5px">ip-10-0-3-21</span>'
         '<span class="sep-dot">owned by <span style="color:var(--accent)">checkout-api</span></span>')
    head = dhead("Pods", "checkout-api-7d9f8c6b5-x2kqp", m, actions, ["Overview", "Logs", "Events", "YAML"], "Logs", {"Events": "0"})
    toolbar = f"""
<div style="display:flex;align-items:center;gap:6px;padding:10px 24px;border-bottom:1px solid var(--line-subtle)">
  <button class="btn btn-secondary btn-sm">{ic("box", "s12")}app{ic("chev-down", "s12")}</button>
  <button class="btn btn-secondary btn-sm">last 200 lines{ic("chev-down", "s12")}</button>
  <div class="input" style="height:24px;width:220px;margin-left:4px">{ic("search", "s12")}<span class="ph" style="font-size:12px">Filter lines</span></div>
  <span class="grow"></span>
  <label class="row-flex t2" style="font-size:12px;gap:6px">Follow<span class="switch on"></span></label>
  <span style="width:1px;height:16px;background:var(--line);margin:0 4px"></span>
  <button class="btn btn-icon btn-sm" aria-label="Copy logs">{ic("copy", "s14")}</button>
  <button class="btn btn-secondary btn-sm">{ic("external", "s12")}Open in Live Tail</button>
</div>"""
    logs = "".join(logline(*l) for l in LOGS)
    body = f'<div class="mono" style="flex:1;overflow:auto;padding:8px 0;font-size:12px;line-height:20px;background:var(--bg-inset)">{logs}</div>'
    return f'<section class="detail">{head}{toolbar}{body}</section>'


def live_tail_window():
    lines = "".join(logline(*l, show_pod=True, hl="ledger-api") for l in TAIL)
    level = lambda name, n, cls, on: (
        f'<button class="chip{" is-hover" if on else ""}" style="{"background:var(--" + cls + "-soft);border-color:transparent;color:var(--" + cls + ")" if on else ""}">'
        f'<span class="sdot {cls}" style="width:6px;height:6px"></span>{name}<span class="t3 num">{n}</span></button>')
    return f"""
<div class="window" style="height:600px;width:min(1100px, calc(100vw - 48px));grid-template-rows:2px 44px 44px 1fr 26px">
  <div class="cluster-strip"></div>
  <div class="titlebar">
    <div class="lights"><i></i><i></i><i></i></div>
    <span style="font-weight:600">Live Tail</span>
    <span class="t3" style="margin-left:4px"><span class="mono">payments / checkout-api</span></span>
    <span class="tag" style="margin-left:6px">4 pods</span>
    <span class="grow"></span>
    <span class="tpill" style="height:24px"><span class="cdot sm"></span>{cluster_name()}<span class="prod-tag prod-only">PROD</span></span>
  </div>
  <div style="display:flex;align-items:center;gap:6px;padding:0 12px;border-bottom:1px solid var(--line-subtle);background:var(--bg-base);border-top:1px solid var(--line-subtle)">
    <div class="input focus" style="width:260px;height:28px">{ic("search", "s14")}<span>ledger-api<span class="caret"></span></span><span class="grow"></span><span class="t3" style="font-size:11.5px">3 matches</span></div>
    <span style="width:8px"></span>
    {level("Error", "3", "bad", True)}{level("Warn", "12", "warn", True)}{level("Info", "1,184", "info", True)}{level("Debug", "41", "t3", False)}
    <span class="grow"></span>
    <button class="btn btn-icon on" aria-label="Wrap lines">{ic("wrap")}</button>
    <button class="btn btn-icon" aria-label="Copy visible lines">{ic("copy")}</button>
    <button class="btn btn-icon" aria-label="Clear">{ic("trash")}</button>
    <span style="width:1px;height:16px;background:var(--line);margin:0 4px"></span>
    <button class="btn btn-secondary">{ic("play", "s14")}Resume</button>
  </div>
  <div class="mono" style="position:relative;overflow:hidden;background:var(--bg-base);font-size:12px;line-height:20px;padding:6px 0">
    {lines}
    <div style="position:absolute;left:50%;bottom:16px;transform:translateX(-50%);display:flex;align-items:center;gap:10px;padding:5px 6px 5px 12px;border-radius:8px;background:var(--bg-overlay);box-shadow:var(--shadow-2);font:500 12.5px -apple-system,BlinkMacSystemFont,system-ui,sans-serif;color:var(--t1)">
      <span class="sdot warn" style="width:6px;height:6px"></span>Paused · 38 new lines
      <button class="btn btn-primary btn-sm">{ic("to-bottom", "s12")}Jump to bottom</button>
    </div>
  </div>
  <div class="statusbar" style="background:var(--bg-chrome)">
    <span class="seg"><span class="sdot warn" style="width:6px;height:6px"></span>Paused — scroll to the bottom to follow</span>
    <span class="seg">4 pods</span><span class="seg num">1,240 lines</span>
    <span class="seg">12 earlier lines dropped {ic("info", "s12")}</span>
    <span class="right"><span class="seg">Debug hidden</span></span>
  </div>
</div>"""


def build():
    body = caption("Pods — Logs tab", "The pod's own logs, in the detail pane. Errors and warnings carry a tint, not just a word; Follow is a switch; Open in Live Tail takes the stream to its own window.")
    body += window("pods", pods_list() + pod_detail())
    body += '<div style="height:56px"></div>'
    body += caption("Live Tail window", "Every pod of a deployment in one stream, each pod with its own hue. Search highlights; level chips filter; scrolling up pauses and the pill brings you back. ⌘F searches, Esc clears.")
    body += live_tail_window()
    return page("03-pods-live-tail.html", body)
