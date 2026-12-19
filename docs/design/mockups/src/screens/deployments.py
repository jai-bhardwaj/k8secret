from lib import ic, kbd, wrapname, cluster_name, window, page, caption
from screens.common import spark, lrow, meta, listcol, dhead, tooltip


def deployment_rows(sel="checkout-api"):
    data = [
        ("checkout-api", "ok", "3/3", "v2.14.1", "14d", True, None),
        ("checkout-web", "ok", "4/4", "v2.14.0", "14d", False, None),
        ("ledger-api", "ok", "2/2", "v1.9.3", "31d", False, None),
        ("ledger-reconciler", "bad", "0/1", "2.3.0-rc1", "14m", False, None),
        ("payments-worker", "warn", "3/5", "v4.2.0", "2m", False, 60),
        ("payment-methods-service", "ok", "2/2", "v0.18.7", "9d", True, None),
        ("refunds-api", "ok", "2/2", "v1.4.0", "22d", False, None),
        ("settlement-batch-coordinator-v2", "ok", "1/1", "v2.0.3", "45d", False, None),
        ("stripe-webhook-relay", "ok", "2/2", "v3.1.1", "6d", False, None),
        ("tax-calculator", "neutral", "0/0", "v1.2.0", "60d", False, None),
    ]
    rows = []
    for name, dot, ready, img, age, star, prog in data:
        if dot == "bad":
            side = f'<span class="tag bad"><span class="d"></span>{ready}</span>'
        elif dot == "warn":
            side = f'<span class="tag warn pulse"><span class="d"></span>Rolling {ready}</span>'
        elif dot == "neutral":
            side = '<span class="tag">Scaled to 0</span>'
        else:
            side = f'<span class="num t2" style="font-size:12.5px">{ready}</span>'
        d = {"neutral": ""}.get(dot, dot)
        rows.append(lrow(name, meta('<span class="mono">payments</span>', f'<span class="mono">{img}</span>', age),
                         side, d, sel=(name == sel), star=star, progress=prog))
    return rows


def deployments_list(sel="checkout-api", focused=True):
    return listcol("Deployments", "19 in payments", deployment_rows(sel), filter_ph="Filter deployments",
                   focused=focused, foot=f'<span>19 deployments</span><span class="grow"></span><span>{kbd("↑")}{kbd("↓")} move</span>')


def pod_row(name, node, restarts, age, dot="ok"):
    return f"""
<div class="trow"><span class="sdot {dot}"></span><span style="font-weight:500;min-width:0">{wrapname(name)}</span>
  <span class="tag ok" style="margin-left:6px"><span class="d"></span>Running</span>
  <span class="acts"><span class="mono t3" style="font-size:11.5px">{node}</span>
  <span class="t3 num" style="width:70px;text-align:right">{restarts}</span><span class="t3 num" style="width:34px;text-align:right">{age}</span>
  <button class="chip hov">{ic("tail")}Live Tail</button></span></div>"""


def detail():
    actions = f"""
<div class="segmented" style="padding:0;gap:0;height:28px;align-items:stretch" title="Replicas">
  <button class="btn btn-icon btn-sm" style="height:26px;width:26px" aria-label="Fewer replicas">{ic("minus", "s12")}</button>
  <span class="num" style="width:26px;display:grid;place-items:center;font-weight:600">3</span>
  <button class="btn btn-icon btn-sm" style="height:26px;width:26px" aria-label="More replicas">{ic("plus", "s12")}</button>
</div>
<button class="btn btn-secondary is-disabled">Apply</button>
<span style="width:1px;height:18px;background:var(--line);margin:0 4px"></span>
<button class="btn btn-secondary">{ic("tail")}Live Tail</button>
<button class="btn btn-secondary">{ic("restart")}Restart…</button>
<button class="btn btn-icon" aria-label="More">{ic("more")}</button>"""
    m = ('<span class="tag ok"><span class="d"></span>Running</span>'
         '<span class="num">3 / 3 ready</span><span class="sep-dot">RollingUpdate</span>'
         '<span class="sep-dot">revision 42</span><span class="sep-dot">created 14 days ago</span>')
    head = dhead("Deployments", "checkout-api", m, actions, ["Overview", "Pods", "Events", "YAML"], "Overview",
                 {"Pods": "3", "Events": "2"}, tabs_right=f'<span class="t3" style="font-size:11.5px">{kbd("⌃", "Tab")} next tab</span>')
    stats = f"""
<div class="stats">
  <div class="stat"><div class="l">Ready</div><div class="v">3<small> / 3</small></div><div class="sub">all pods on v2.14.1</div></div>
  <div class="stat"><div class="l">CPU</div><div class="v mono" style="color:var(--cpu)">182<small>m</small></div><div class="sub">38% of requests</div>{spark([12,15,14,18,22,19,17,21,18,18])}</div>
  <div class="stat"><div class="l">Memory</div><div class="v mono" style="color:var(--mem)">412<small>Mi</small></div><div class="sub">54% of requests</div>{spark([40,41,41,42,41,43,42,41,41,41], "var(--mem)")}</div>
  <div class="stat"><div class="l">Age</div><div class="v">14<small> days</small></div><div class="sub">last restart 2 days ago</div></div>
</div>"""
    pods = "".join([
        pod_row("checkout-api-7d9f8c6b5-x2kqp", "ip-10-0-3-21", "0 restarts", "2d"),
        pod_row("checkout-api-7d9f8c6b5-r8m4n", "ip-10-0-1-88", "0 restarts", "2d"),
        pod_row("checkout-api-7d9f8c6b5-w5c2j", "ip-10-0-2-14", "1 restart", "2d"),
    ])
    spec = """
<div class="kv">
  <div class="k">Image</div><div class="v mono">registry.internal/payments/checkout-api:v2.14.1</div>
  <div class="k">Strategy</div><div class="v">RollingUpdate · max surge 25% · max unavailable 0</div>
  <div class="k">Selector</div><div class="v"><span class="tag mono">app=checkout-api</span> <span class="tag mono">tier=backend</span></div>
  <div class="k">Requests / limits</div><div class="v mono">cpu 500m / 1 · memory 768Mi / 1Gi</div>
  <div class="k">Service account</div><div class="v mono">checkout-api</div>
</div>"""
    conds = f"""
<div class="trow"><span style="color:var(--ok)">{ic("check", "s14")}</span><span style="width:110px">Available</span><span class="t3">MinimumReplicasAvailable · Deployment has minimum availability.</span><span class="acts t3">2d</span></div>
<div class="trow"><span style="color:var(--ok)">{ic("check", "s14")}</span><span style="width:110px">Progressing</span><span class="t3">NewReplicaSetAvailable · ReplicaSet “checkout-api-7d9f8c6b5” has successfully progressed.</span><span class="acts t3">2d</span></div>"""
    body = f"""
<div class="dbody">
  {stats}
  <div class="section"><div class="sec-h"><h3>Pods</h3><span class="count">3</span></div>
    <div class="panel">{pods}</div></div>
  <div class="section"><div class="sec-h"><h3>Spec</h3><span class="act"><button class="btn btn-ghost btn-sm">{ic("yaml", "s14")}Edit YAML</button></span></div>
    <div class="panel">{spec}</div></div>
  <div class="section"><div class="sec-h"><h3>Conditions</h3></div><div class="panel">{conds}</div></div>
</div>"""
    return f'<section class="detail">{head}{body}</section>'


def build():
    body = caption("Deployments — list and detail", "Keyboard focus is in the list (accent selection). Hover a row for its star; ⌘F filters; ↑/↓ moves; the detail never jumps.")
    body += window("deployments", deployments_list() + detail())
    body += '<div style="height:56px"></div>'
    body += caption("Collapsed sidebar", "⌘\\ collapses to a 52 pt rail. Hovering an icon shows a card with the name, count and shortcut; the red dot means Events has warnings.")
    body += window("deployments", deployments_list(focused=False) + detail(), rail=True, hover="pods")
    return page("02-deployments.html", body)
