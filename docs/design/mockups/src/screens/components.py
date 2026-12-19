from lib import ic, kbd, wrapname, page, caption
from screens.common import lrow, meta, spark, tooltip


def grid(label, cells, cols=6):
    head = "".join(f'<div class="t3" style="font-size:11px">{c}</div>' for c in ["", "Rest", "Hover", "Focus", "Pressed", "Disabled"][:cols])
    return f'<div class="t3" style="font-size:11.5px;font-weight:500;margin:18px 0 8px">{label}</div>' + \
        f'<div style="display:grid;grid-template-columns:88px repeat({cols-1}, auto);gap:10px 14px;align-items:center;justify-items:start">{head}{cells}</div>'


def btn_row(name, cls, text, icon=None, k=None):
    i = ic(icon, "s14") if icon else ""
    kk = kbd(*k) if k else ""
    label = f"{i}{text}{kk}" if text else i
    cells = [f'<div class="t2" style="font-size:12px">{name}</div>']
    for st in ["", " is-hover", " is-focus", " is-hover is-pressed", " is-disabled"]:
        cells.append(f'<button class="btn {cls}{st}">{label}</button>')
    return "".join(cells)


def section(title, html):
    return f'<div style="margin-top:28px"><div style="font-size:13px;font-weight:600;margin-bottom:4px">{title}</div>{html}</div>'


def sheet():
    buttons = grid("28 pt tall · radius 6 · 13 pt medium", "".join([
        btn_row("Primary", "btn-primary", "Apply…", k=["↵"]),
        btn_row("Secondary", "btn-secondary", "Live Tail", "tail"),
        btn_row("Danger", "btn-danger", "Delete Pod"),
        btn_row("Danger soft", "btn-danger-soft", "Delete…", "trash"),
        btn_row("Ghost", "btn-ghost", "Export .env", "download"),
        btn_row("Icon", "btn-icon", "", "refresh"),
        btn_row("Small", "btn-secondary btn-sm", "last 200 lines"),
    ]))
    chips = ('<div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">'
             f'<button class="chip">{ic("tail")}Live Tail</button><button class="chip is-hover">{ic("restart")}Restart…</button>'
             f'<button class="chip mono">{ic("plug")}:8080</button><button class="chip">{ic("external")}Open</button>'
             f'<button class="chip" style="opacity:.42">{ic("restart")}Retry</button>'
             f'<span class="t3" style="font-size:11.5px;margin-left:6px">22 pt · radius 5 · for actions inside rows</span></div>')
    tags = ('<div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">'
            '<span class="tag ok"><span class="d"></span>Running</span><span class="tag warn pulse"><span class="d"></span>Rolling 3/5</span>'
            '<span class="tag bad"><span class="d"></span>CrashLoopBackOff</span><span class="tag info">Completed</span>'
            '<span class="tag">Scaled to 0</span><span class="tag accent">Modified</span><span class="tag outline">Opaque</span>'
            '<span class="tag mono">app=checkout</span><span class="prod-tag" style="display:inline-flex">PROD</span></div>'
            '<div style="display:flex;gap:14px;align-items:center;margin-top:10px">'
            '<span class="row-flex t2" style="font-size:12px"><span class="sdot ok"></span>ok</span>'
            '<span class="row-flex t2" style="font-size:12px"><span class="sdot warn"></span>warn</span>'
            '<span class="row-flex t2" style="font-size:12px"><span class="sdot bad"></span>bad</span>'
            '<span class="row-flex t2" style="font-size:12px"><span class="sdot info"></span>info</span>'
            '<span class="row-flex t2" style="font-size:12px"><span class="sdot ring"></span>no state</span>'
            f'<span class="row-flex t2" style="font-size:12px">{kbd("⌘", "K")} {kbd("⌃", "⌘", "K")} {kbd("esc")} {kbd("↵")}</span></div>')
    inputs = ('<div style="display:grid;grid-template-columns:repeat(2,1fr);gap:10px">'
              f'<div class="input">{ic("search", "s14")}<span class="ph">Filter pods</span><span class="grow"></span>{kbd("⌘", "F")}</div>'
              f'<div class="input focus">{ic("search", "s14")}<span>api<span class="caret"></span></span></div>'
              '<div><div class="input invalid mono" style="font-size:12.5px">DATABASE_URL</div><div class="field-help bad">This key exists. Edit it from its row.</div></div>'
              '<div class="input" style="opacity:.42"><span class="ph">Disabled</span></div></div>'
              '<div style="display:flex;gap:16px;align-items:center;margin-top:12px">'
              '<div class="segmented"><button class="on">System</button><button>Light</button><button>Dark</button></div>'
              '<span class="switch on"></span><span class="switch"></span><span class="switch danger on"></span></div>')
    rows = ('<div class="list focused" style="padding:0;width:360px;border:1px solid var(--line-subtle);border-radius:10px;padding:4px">'
            + lrow("checkout-api", meta('<span class="mono">payments</span>', '<span class="mono">v2.14.1</span>', "14d"), '<span class="num t2">3/3</span>', "ok")
            + lrow("checkout-web", meta('<span class="mono">payments</span>', '<span class="mono">v2.14.0</span>', "14d"), '<span class="num t2">4/4</span>', "ok").replace('class="lrow"', 'class="lrow" style="background:var(--fill-hover)"').replace('class="star"', 'class="star" style="display:inline-flex"')
            + lrow("settlement-batch-coordinator-v2", meta('<span class="mono">payments</span>', '<span class="mono">v2.0.3</span>', "45d"), '<span class="num t2">1/1</span>', "ok", sel=True)
            + lrow("payments-worker", meta('<span class="mono">payments</span>', '<span class="mono">v4.2.0</span>', "2m"), '<span class="tag warn pulse"><span class="d"></span>Rolling 3/5</span>', "warn", progress=60)
            + '</div><div class="t3" style="font-size:11.5px;margin-top:6px">Rest · hover (star appears) · selected with keyboard focus (accent) · rolling (bar on the edge; height never changes). Selected without focus uses the neutral fill.</div>')
    tabs = ('<div class="tabs" style="padding:0;margin:0"><span class="tab on">Overview</span><span class="tab">Pods<span class="n">3</span></span><span class="tab">Events<span class="n">2</span></span><span class="tab">YAML</span></div>')
    stats = ('<div class="stats" style="grid-template-columns:repeat(3,1fr)">'
             '<div class="stat"><div class="l">Ready</div><div class="v">3<small> / 3</small></div><div class="sub">all on v2.14.1</div></div>'
             f'<div class="stat"><div class="l">CPU</div><div class="v mono" style="color:var(--cpu)">182<small>m</small></div><div class="sub">38% of requests</div>{spark([12,15,14,18,22,19,17,21,18,18])}</div>'
             f'<div class="stat link"><div class="l">Pods{ic("arrow-right", "go")}</div><div class="v">64<small> / 66</small></div><div class="sub">2 crash-looping</div></div></div>')
    overlays = (f'<div style="display:flex;gap:16px;align-items:flex-start;flex-wrap:wrap">'
                f'<div style="position:relative;height:30px;width:220px">{tooltip("Refresh", ["⌘", "R"], "position:relative")}</div>'
                f'<div class="toast" style="position:relative;right:auto;bottom:auto;width:340px"><span style="color:var(--bad)">{ic("alert")}</span>'
                f'<div style="flex:1"><div class="ttl">Couldn’t restart checkout-api</div><div class="msg">forbidden: user “dev” cannot patch deployments in “payments”.</div>'
                f'<div class="acts"><button class="chip">{ic("copy")}Copy error</button></div></div>'
                f'<button class="btn btn-icon btn-sm" aria-label="Dismiss">{ic("x", "s14")}</button></div></div>')
    states = f"""
<div style="display:grid;grid-template-columns:repeat(3,1fr);gap:10px">
  <div class="panel" style="height:200px"><div class="empty"><div class="glyph">{ic("secrets")}</div><div class="t">No secrets in payments</div><div class="d">Secrets you create here, or with kubectl, show up at once.</div><div class="btns"><button class="btn btn-secondary btn-sm">All namespaces</button></div></div></div>
  <div class="panel" style="height:200px;padding:14px;display:flex;flex-direction:column;gap:16px">
    <div style="display:flex;gap:10px;align-items:center"><span class="skel" style="width:8px;height:8px;border-radius:50%"></span><span class="skel" style="width:60%"></span></div>
    <div style="display:flex;gap:10px;align-items:center"><span class="skel" style="width:8px;height:8px;border-radius:50%"></span><span class="skel" style="width:45%"></span></div>
    <div style="display:flex;gap:10px;align-items:center"><span class="skel" style="width:8px;height:8px;border-radius:50%"></span><span class="skel" style="width:70%"></span></div>
    <div class="row-flex t3" style="font-size:12px;margin-top:auto"><span class="spinner"></span>Reading pods…</div></div>
  <div class="panel" style="height:200px"><div class="empty"><div class="glyph" style="background:var(--bad-soft);color:var(--bad)">{ic("alert")}</div><div class="t">Can’t reach the cluster</div><div class="d">dial tcp 10.0.0.12:443: i/o timeout. Your VPN may be off.</div><div class="btns"><button class="btn btn-primary btn-sm">Retry{kbd("↵")}</button></div></div></div>
</div>"""
    return (section("Buttons", buttons) + section("Chips", chips) + section("Tags, dots and key caps", tags)
            + section("Inputs and toggles", inputs) + section("List rows", rows) + section("Tabs", tabs)
            + section("Stat cards", stats) + section("Tooltip and toast", overlays) + section("Empty, loading, error", states))


def build():
    body = caption("Components", "Every control in every state, dark on the left and light on the right. Hover, focus and pressed are drawn statically so they can be compared.")
    body += ('<div style="display:grid;grid-template-columns:1fr 1fr;gap:16px;max-width:1500px;margin:0 auto">'
             f'<div class="theme-scope" data-theme="dark" style="border-radius:12px;padding:8px 22px 28px;box-shadow:var(--window-shadow)">{sheet()}</div>'
             f'<div class="theme-scope" data-theme="light" style="border-radius:12px;padding:8px 22px 28px;box-shadow:var(--window-shadow)">{sheet()}</div></div>')
    return page("09-components.html", body)
