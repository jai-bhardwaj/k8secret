from lib import ic, kbd, wrapname, cluster_name, window, page, caption
from screens.common import spark, tooltip


def stat(label, value, sub="", extra="", link=False, icon=None):
    go = ic("arrow-right", "go") if link else ""
    return (f'<div class="stat{" link" if link else ""}"><div class="l">{label}{go}</div>'
            f'<div class="v">{value}</div><div class="sub">{sub}</div>{extra}</div>')


def attention_row(dot, name, tag, ns, why, acts):
    return f"""
<div class="trow"><span class="sdot {dot}"></span>
  <span style="min-width:0;display:flex;flex-direction:column;gap:2px">
    <span style="font-weight:500">{wrapname(name)}</span>
    <span class="t3" style="font-size:12px"><span class="ns">{ns}</span><span class="sep-dot">{why}</span></span>
  </span>
  {tag}
  <span class="acts">{acts}</span>
</div>"""


def cpu_row(name, ns, val, pct, color="var(--cpu)"):
    return f"""
<div class="trow"><span style="flex:1;min-width:0"><span style="font-weight:500">{wrapname(name)}</span> <span class="ns">{ns}</span>
  <div class="meter" style="margin-top:6px"><i style="width:{pct}%;background:{color}"></i></div></span>
  <span class="mono num t2" style="width:56px;text-align:right;font-size:12px">{val}</span></div>"""


def event_row(t, kind, obj, msg, level="warn"):
    return f"""
<div class="trow"><span class="mono t3 num" style="width:34px;font-size:11.5px">{t}</span>
  <span class="tag {level}" style="width:auto">{kind}</span>
  <span style="min-width:0;flex:1"><span style="font-weight:500">{obj}</span> <span class="t3">{msg}</span></span></div>"""


def content():
    health_bar = ('<div style="display:flex;gap:2px;height:6px;border-radius:3px;overflow:hidden;margin-top:12px">'
                  '<i style="flex:64;background:var(--ok)"></i><i style="flex:1;background:var(--warn)"></i>'
                  '<i style="flex:2;background:var(--bad)"></i></div>')
    stats = "".join([
        stat("Deployments", '18<small> / 19 ready</small>', "1 failed rollout", link=True),
        stat("Pods", '64<small> / 66 running</small>', "2 crash-looping", link=True),
        stat("Cluster CPU", '41<small>%</small>', "of 48 cores requested", spark([30, 34, 33, 38, 36, 41, 39, 44, 40, 41], "var(--cpu)")),
        stat("Cluster memory", '58<small>%</small>', "of 192 GiB requested", spark([50, 51, 53, 52, 55, 56, 58, 57, 58, 58], "var(--mem)")),
        stat("Namespaces", "9", "payments has 31 pods", link=True),
        stat("CronJobs", '4', "1 suspended · next in 6 min"),
        stat("Port forwards", "1", ":8080 → checkout-api"),
        stat("Kubernetes", '<span class="mono" style="font-size:18px">1.31.4</span>', "3 nodes · eks"),
    ])
    live = f'<button class="chip">{ic("tail")}Live Tail</button>'
    restart = f'<button class="chip">{ic("restart")}Restart…</button>'
    attention = "".join([
        attention_row("bad", "ledger-reconciler", '<span class="tag bad"><span class="d"></span>0 / 1 ready</span>',
                      "payments", "rollout stuck for 14 min — ImagePullBackOff", live + restart),
        attention_row("bad", "fraud-scorer-6c8d4b7f9-qz7mw", '<span class="tag bad"><span class="d"></span>CrashLoopBackOff</span>',
                      "risk", "9 restarts in the last hour", live),
        attention_row("warn", "notifications-worker-5f7b9c-lm2xd", '<span class="tag warn"><span class="d"></span>4 restarts</span>',
                      "messaging", "OOMKilled at 512Mi limit", live),
    ])
    cpu = "".join([
        cpu_row("checkout-api-7d9f8c6b5-x2kqp", "payments", "612m", 76),
        cpu_row("search-indexer-0", "catalog", "540m", 67),
        cpu_row("fraud-scorer-6c8d4b7f9-k1j2v", "risk", "498m", 62),
        cpu_row("ledger-api-85f6d9c7b-2wq9t", "payments", "301m", 38),
        cpu_row("gateway-5d4c8b-7hn2p", "edge", "188m", 24),
    ])
    events = "".join([
        event_row("1m", "BackOff", "fraud-scorer-6c8d4b7f9-qz7mw", "Back-off restarting failed container scorer", "bad"),
        event_row("4m", "Failed", "ledger-reconciler-7b9d", "Failed to pull image “ledger:2.3.0-rc1”: not found", "bad"),
        event_row("9m", "OOMKilled", "notifications-worker-5f7b9c-lm2xd", "Container worker exceeded 512Mi", "warn"),
        event_row("12m", "Unhealthy", "gateway-5d4c8b-7hn2p", "Readiness probe failed: HTTP 503", "warn"),
    ])
    return f"""
<section class="detail">
  <div class="dhead" style="padding-bottom:14px;border-bottom:1px solid var(--line-subtle)">
    <div class="crumbs"><span>{cluster_name()}</span>{ic("chev-right")}<span>All namespaces</span></div>
    <div class="dtitle"><h1>Overview</h1>
      <div class="actions"><span class="t3" style="font-size:12px;margin-right:4px">Updated 8s ago</span>
        <button class="btn btn-icon is-hover" aria-label="Refresh">{ic("refresh")}</button></div></div>
  </div>
  {tooltip("Refresh", ["⌘", "R"], "right:14px;top:94px")}
  <div class="dbody">
    <div class="panel" style="padding:16px 18px 16px">
      <div style="display:flex;align-items:baseline;gap:12px">
        <span style="font-size:16px;font-weight:600;letter-spacing:-.01em">3 things need attention</span>
        <span class="t3">18 of 19 deployments and 64 of 66 pods are where they should be.</span>
        <span class="grow"></span>
        <span class="t3 num" style="font-size:12px">97% healthy</span>
      </div>
      {health_bar}
    </div>
    <div class="stats" style="margin-top:12px">{stats}</div>
    <div style="display:grid;grid-template-columns:1.35fr 1fr;gap:12px;margin-top:22px">
      <div>
        <div class="sec-h"><h3>Needs attention</h3><span class="count">3</span><span class="act t3" style="font-size:12px">Restarts in the last hour only</span></div>
        <div class="panel">{attention}</div>
        <div class="sec-h" style="margin-top:22px"><h3>Recent warnings</h3><span class="count">12 in 1h</span><span class="act"><button class="btn btn-ghost btn-sm">Open Events{kbd("⌘", "9")}</button></span></div>
        <div class="panel">{events}</div>
      </div>
      <div>
        <div class="sec-h"><h3>Top CPU</h3><span class="count">pods, now</span></div>
        <div class="panel">{cpu}</div>
      </div>
    </div>
  </div>
</section>"""


def build():
    body = caption("Overview", "The cluster at a glance. One sentence says how it is; the numbers back it up; the list says what to do next.")
    body += window("overview", content())
    return page("01-overview.html", body)
