from lib import ic, kbd, wrapname, cluster_name, window, page, caption
from screens.common import lrow, meta, listcol, dhead, tooltip


def secrets_list():
    data = [
        ("checkout-api-env", "Opaque", "6", "21d", True),
        ("checkout-api-tls", "kubernetes.io/tls", "2", "88d", False),
        ("ledger-db-credentials", "Opaque", "4", "120d", False),
        ("payments-worker-env", "Opaque", "9", "3d", False),
        ("registry-pull-secret", "dockerconfigjson", "1", "1y", False),
        ("sh.helm.release.v1.payments.v42", "helm.sh/release.v1", "1", "14d", False),
        ("stripe-api-keys", "Opaque", "3", "41d", True),
        ("webhook-signing-secret", "Opaque", "1", "6d", False),
    ]
    rows = [lrow(n, meta('<span class="mono">payments</span>', t, a), f'<span class="num t2" style="font-size:12.5px">{k} keys</span>' if k != "1" else '<span class="num t2" style="font-size:12.5px">1 key</span>',
                 "ring", sel=(n == "checkout-api-env"), star=s) for n, t, k, a, s in data]
    return listcol("Secrets", "31 in payments", rows, filter_ph="Filter secrets", foot="<span>31 secrets</span>")


MASK = "••••••••••••••••"


def key_row(key, value, *, state="", revealed=False, hover=False, tip=None):
    cls = "trow force-hover" if hover else "trow"
    tags = ""
    val_html = f'<span class="mono t3" style="letter-spacing:.06em">{MASK}</span>'
    acts = (f'<button class="btn btn-icon btn-sm hov" aria-label="Reveal">{ic("eye", "s14")}</button>'
            f'<button class="btn btn-icon btn-sm hov{" is-hover" if tip else ""}" aria-label="Copy value">{ic("copy", "s14")}</button>'
            f'<button class="btn btn-icon btn-sm hov" aria-label="Edit value">{ic("pencil", "s14")}</button>'
            f'<button class="btn btn-icon btn-sm hov" aria-label="Delete key" style="color:var(--bad)">{ic("trash", "s14")}</button>')
    key_html = f'<span class="mono" style="width:220px;flex:none;font-size:12px;font-weight:500">{key}</span>'
    if revealed:
        val_html = f'<span class="mono" style="font-size:12px;color:var(--t1);user-select:text;min-width:0;overflow-wrap:anywhere">{value}</span>'
        tags = (f'<span class="tag" style="margin-left:8px;flex:none"><svg viewBox="0 0 16 16" width="12" height="12" style="flex:none">'
                f'<circle cx="8" cy="8" r="6" fill="none" stroke="var(--line-strong)" stroke-width="2"/>'
                f'<circle cx="8" cy="8" r="6" fill="none" stroke="var(--t2)" stroke-width="2" stroke-dasharray="37.7" stroke-dashoffset="8" transform="rotate(-90 8 8)"/></svg>Hides in 24s</span>')
        acts = (f'<button class="btn btn-icon btn-sm on" aria-label="Hide">{ic("eye-off", "s14")}</button>'
                f'<button class="btn btn-icon btn-sm" aria-label="Copy value">{ic("copy", "s14")}</button>'
                f'<button class="btn btn-icon btn-sm" aria-label="Edit value">{ic("pencil", "s14")}</button>'
                f'<button class="btn btn-icon btn-sm" aria-label="Delete key" style="color:var(--bad)">{ic("trash", "s14")}</button>')
        cls = "trow force-hover"
    if state == "modified":
        tags = '<span class="tag accent" style="margin-left:8px">Modified</span>'
        key_html = key_html.replace('font-weight:500', 'font-weight:500;color:var(--accent)')
        acts = f'<button class="chip">{ic("undo")}Undo</button>'
        cls = "trow"
    if state == "new":
        tags = '<span class="tag ok" style="margin-left:8px">New</span>'
        key_html = key_html.replace('font-weight:500', 'font-weight:500;color:var(--ok)')
        acts = f'<button class="chip">{ic("undo")}Undo</button>'
    if state == "deleted":
        tags = '<span class="tag bad" style="margin-left:8px">Will be deleted</span>'
        key_html = key_html.replace('font-weight:500', 'font-weight:500;text-decoration:line-through;color:var(--t3)')
        val_html = val_html.replace('class="mono t3"', 'class="mono t3" style="text-decoration:line-through"')
        acts = f'<button class="chip">{ic("undo")}Undo</button>'
    t = ""
    if tip:
        t = tooltip(tip[0], tip[1], "position:absolute;right:52px;top:38px")
    return f'<div class="{cls}" style="position:relative">{key_html}<span class="flex1" style="display:flex;align-items:center;min-width:0">{val_html}{tags}</span><span class="acts">{acts}</span>{t}</div>'


KEYS = [
    ("DATABASE_URL", "postgres://checkout:•••@ledger-db.payments.svc:5432/checkout?sslmode=require"),
    ("REDIS_URL", "redis://checkout-cache.payments.svc:6379/0"),
    ("STRIPE_SECRET_KEY", "sk_live_51Hx…"),
    ("STRIPE_WEBHOOK_SECRET", "whsec_…"),
    ("JWT_SIGNING_KEY", "…"),
    ("LEGACY_API_TOKEN", "…"),
]


def keys_panel(mode):
    rows = []
    for i, (k, v) in enumerate(KEYS):
        if mode == "revealed" and k == "DATABASE_URL":
            rows.append(key_row(k, "postgres://checkout:Hc7q9-tR2mX@ledger-db.payments.svc:5432/checkout?sslmode=require", revealed=True))
        elif mode == "default" and k == "REDIS_URL":
            rows.append(key_row(k, v, hover=True, tip=("Copy value — hidden from clipboard history, cleared after 45 s", None)))
        elif mode == "staged" and k == "STRIPE_SECRET_KEY":
            rows.append(key_row(k, v, state="modified"))
        elif mode == "staged" and k == "LEGACY_API_TOKEN":
            rows.append(key_row(k, v, state="deleted"))
        else:
            rows.append(key_row(k, v))
    if mode == "staged":
        rows.append(key_row("FEATURE_FLAGS", "", state="new"))
    head = '<div class="thead"><span style="width:220px">Key</span><span>Value</span></div>'
    return f'<div class="panel">{head}{"".join(rows)}</div>'


def secret_detail(mode):
    actions = (f'<button class="btn btn-ghost">{ic("upload", "s14")}Import</button>'
               f'<button class="btn btn-ghost">{ic("download", "s14")}Export .env</button>'
               f'<button class="btn btn-secondary">{ic("plus", "s14")}Add Key{kbd("⌥", "⌘", "N")}</button>')
    m = ('<span class="tag outline">Opaque</span><span class="num">6 keys</span>'
         '<span class="sep-dot">created 21 days ago</span><span class="sep-dot">resource version 16158</span>'
         f'<span class="sep-dot">used by <span style="color:var(--accent)">checkout-api</span></span>')
    head = dhead("Secrets", "checkout-api-env", m, actions, ["Overview", "YAML"], "Overview")
    search = f'<div class="input" style="max-width:340px;margin-bottom:12px">{ic("search", "s14")}<span class="ph">Search keys</span></div>'
    note = (f'<div class="row-flex t3" style="font-size:12px;margin-top:10px">{ic("shield", "s14")}'
            'Values stay masked. Reveal shows one value for 30 s; copies skip clipboard history and clear after 45 s.</div>')
    staged_bar = ""
    if mode == "staged":
        staged_bar = f"""
<div style="position:absolute;left:24px;right:24px;bottom:16px;display:flex;align-items:center;gap:10px;padding:8px 8px 8px 14px;border-radius:10px;background:var(--bg-overlay);box-shadow:var(--shadow-2)">
  <span class="sdot" style="background:var(--accent)"></span>
  <span><b style="font-weight:600">3 changes staged</b> <span class="t3">— not on the cluster until you apply</span></span>
  <span class="grow"></span>
  <button class="btn btn-ghost">Discard…</button>
  <button class="btn btn-primary">Apply…</button>
</div>"""
    body = f'<div class="dbody">{search}{keys_panel(mode)}{note}</div>{staged_bar}'
    return f'<section class="detail">{head}{body}</section>'


def add_key_sheet():
    return f"""
<div class="scrim"></div>
<div class="modal" style="top:150px;width:480px">
  <div class="modal-h">{ic("key", "s14 t3")}<h4>Add Key</h4><span class="t3" style="font-size:12px">to checkout-api-env</span><span class="grow"></span>
    <button class="btn btn-icon btn-sm" aria-label="Close">{ic("x", "s14")}</button></div>
  <div style="padding:16px 18px 18px;display:flex;flex-direction:column;gap:14px">
    <div><label class="field-label">Key</label>
      <div class="input focus mono" style="font-size:12.5px">FEATURE_FLAGS<span class="caret"></span></div>
      <div class="field-help">Letters, digits, <span class="mono">-</span>, <span class="mono">_</span> and <span class="mono">.</span> only.</div></div>
    <div><label class="field-label">Value</label>
      <div class="input textarea">{{"newCheckout": true, "applePay": false}}</div>
      <div class="field-help">Staged until you apply. Stored base64-encoded on the cluster.</div></div>
  </div>
  <div class="modal-f"><span class="left">Keys can’t be renamed once applied.</span>
    <button class="btn btn-secondary">Cancel{kbd("esc")}</button>
    <button class="btn btn-primary">Add{kbd("↵")}</button></div>
</div>"""


YAML = [
    ('<span class="k">apiVersion</span><span class="p">:</span> <span class="s">v1</span>', ""),
    ('<span class="k">kind</span><span class="p">:</span> <span class="s">Secret</span>', ""),
    ('<span class="k">metadata</span><span class="p">:</span>', ""),
    ('  <span class="k">name</span><span class="p">:</span> <span class="s">checkout-api-env</span>', ""),
    ('  <span class="k">namespace</span><span class="p">:</span> <span class="s">payments</span>', ""),
    ('  <span class="k">labels</span><span class="p">:</span>', ""),
    ('    <span class="k">app</span><span class="p">:</span> <span class="s">checkout-api</span>', ""),
    ('    <span class="k">team</span><span class="p">:</span> <span class="s">payments-core</span>', "mod"),
    ('  <span class="k">resourceVersion</span><span class="p">:</span> <span class="s">"16158"</span>', ""),
    ('<span class="k">type</span><span class="p">:</span> <span class="s">Opaque</span>', ""),
    ('<span class="k">data</span><span class="p">:</span>', ""),
    ('  <span class="k">DATABASE_URL</span><span class="p">:</span> <span class="s">cG9zdGdyZXM6Ly9jaGVja291dDpIYzdx…</span>', ""),
    ('  <span class="k">FEATURE_FLAGS</span><span class="p">:</span> <span class="s">eyJuZXdDaGVja291dCI6IHRydWV9</span>', "mod"),
    ('  <span class="k">JWT_SIGNING_KEY</span><span class="p">:</span> <span class="s">LS0tLS1CRUdJTiBQUklWQVRFIEtFWS0t…</span>', ""),
    ('  <span class="k">REDIS_URL</span><span class="p">:</span> <span class="s">cmVkaXM6Ly9jaGVja291dC1jYWNoZS5w…</span>', ""),
    ('  <span class="k">STRIPE_SECRET_KEY</span><span class="p">:</span> <span class="s">c2tfbGl2ZV81MUh4UXo…</span>', ""),
    ('  <span class="k">STRIPE_WEBHOOK_SECRET</span><span class="p">:</span> <span class="s">d2hzZWNfOXJLc3Q…</span><span class="caret"></span>', "mod cur"),
    ('<span class="k">immutable</span><span class="p">:</span> <span class="b">false</span>', ""),
]


def yaml_editor():
    gutter = "".join(f'<div class="{c}">{i+1}</div>' for i, (_, c) in enumerate(YAML))
    src = "".join(f'<div class="{"cur" if "cur" in c else ""}">{l}</div>' for l, c in YAML)
    return f"""
<div class="scrim"></div>
<div class="modal" style="top:64px;bottom:64px;width:min(920px, 86%);display:flex;flex-direction:column">
  <div class="modal-h">{ic("yaml", "s14 t3")}<h4>Edit YAML</h4>
    <span class="mono t3" style="font-size:12px">secret / payments / checkout-api-env</span>
    <span class="grow"></span>
    <span class="t3" style="font-size:12px">Applied as one write, on the version you opened</span>
    <span class="tag accent">Modified · 3 lines</span></div>
  <div style="flex:1;min-height:0;padding:12px 14px;display:flex;flex-direction:column">
    <div class="code" style="flex:1;border-radius:8px"><div class="gutter">{gutter}</div><div class="src">{src}</div></div>
  </div>
  <div class="modal-f"><span class="left">{ic("info", "s14")}Valid YAML · Ln 17, Col 52</span>
    <button class="btn btn-secondary">Close{kbd("esc")}</button>
    <button class="btn btn-primary">Apply…{kbd("⌘", "↵")}</button></div>
</div>"""


def build():
    states = [("default", "Masked"), ("revealed", "Revealed"), ("staged", "Staged"), ("addkey", "Add Key"), ("yaml", "Edit YAML")]
    body = caption("Secrets", "Use the switch in the top bar to step through: masked (hovering a row shows its actions), one value revealed, staged edits, the Add Key sheet and the YAML editor.")
    for mode in ["default", "revealed", "staged"]:
        body += f'<div data-when="{mode}">' + window("secrets", secrets_list() + secret_detail(mode)) + "</div>"
    body += '<div data-when="addkey">' + window("secrets", secrets_list() + secret_detail("plain"), overlays=add_key_sheet()) + "</div>"
    body += '<div data-when="yaml">' + window("secrets", secrets_list() + secret_detail("plain"), overlays=yaml_editor()) + "</div>"
    return page("04-secrets.html", body, states=states)
