from lib import ic, kbd, wrapname, cluster_name, window, page, caption
from screens.deployments import deployments_list, detail as dep_detail

CLUSTERS = [
    ("staging-eu-west", "#4C8DF6", "eks · eu-west-1 · 1.31", False, "1"),
    ("prod-eu-west", "#E5484D", "eks · eu-west-1 · 1.31", True, "2"),
    ("prod-us-east", "#E5484D", "eks · us-east-1 · 1.30", True, "3"),
    ("dev-local", "#4CC38A", "colima · 127.0.0.1 · 1.31", False, "4"),
    ("ci-ephemeral-2291", "#878A94", "kind · 10.12.4.9 · 1.29", False, "5"),
]


def switcher():
    rows = []
    for i, (name, color, sub, prod, n) in enumerate(CLUSTERS):
        current_mark = ""
        hl = " hl" if i == 1 else ""
        is_current = '<span class="staging-only">{}</span><span class="prod-only">{}</span>'
        cur = ic("check", "s14") if i == 0 else ""
        cur_p = ic("check", "s14") if i == 1 else ""
        mark = is_current.format(cur, cur_p)
        prod_tag = '<span class="prod-tag" style="display:inline-flex">PROD</span>' if prod else ""
        rows.append(f"""
<div class="mitem{hl}" style="height:44px">
  <span class="cdot" style="background:{color};box-shadow:0 0 0 3px color-mix(in srgb,{color} 18%,transparent)"></span>
  <span style="display:flex;flex-direction:column;gap:1px;min-width:0"><span style="display:flex;gap:6px;align-items:center">{name}{prod_tag}</span><span class="sub mono" style="font-size:11px">{sub}</span></span>
  <span class="end"><span style="color:var(--accent);display:inline-flex">{mark}</span>{kbd("⌃", "⌘", n)}</span>
</div>""")
    return f"""
<div class="popover" style="left:258px;top:84px;width:400px">
  <div class="menu-search">{ic("search", "s14")}<span class="ph">Switch cluster…</span><span class="grow"></span>{kbd("⌃", "⌘", "K")}</div>
  <div class="menu-group"><div class="menu-label">Clusters in ~/.kube/config</div>{"".join(rows)}</div>
  <div class="menu-foot"><span>{kbd("↵")}Switch</span><span class="r"><span>{kbd("↑")}{kbd("↓")}</span><span>{kbd("esc")}</span></span></div>
</div>"""


def palette():
    def item(icon, title, sub, end, hl=False):
        return (f'<div class="mitem{" hl" if hl else ""}">{ic(icon)}<span>{title}</span><span class="sub">{sub}</span>'
                f'<span class="end">{end}</span></div>')
    res = "".join([
        item("deployments", "<mark>check</mark>out-api", "payments", '<span class="tag">Deployment</span>' + kbd("↵"), True),
        item("pods", "<mark>check</mark>out-api-7d9f8c6b5-x2kqp", "payments", '<span class="tag">Pod</span>'),
        item("secrets", "<mark>check</mark>out-api-env", "payments", '<span class="tag">Secret</span>'),
        item("configmaps", "<mark>check</mark>out-config", "payments", '<span class="tag">ConfigMap</span>'),
        item("services", "<mark>check</mark>out-web", "storefront", '<span class="tag">Service</span>'),
    ])
    acts = "".join([
        item("tail", "Live Tail <mark>check</mark>out-api", "all 3 pods", ""),
        item("restart", "Restart <mark>check</mark>out-api…", "rolling restart", ""),
    ])
    nav = "".join([
        item("server", "Switch cluster", "→", kbd("⌃", "⌘", "K")),
        item("folder", "Choose namespace", "→", ""),
    ])
    return f"""
<div class="scrim"></div>
<div class="modal palette">
  <div class="menu-search">{ic("search", "s20")}<span class="q">check<span class="caret"></span></span><span class="grow"></span><span class="tag">All namespaces</span></div>
  <div class="menu-group"><div class="menu-label">Resources</div>{res}</div>
  <div class="menu-group"><div class="menu-label">Actions</div>{acts}</div>
  <div class="menu-group"><div class="menu-label">Go to</div>{nav}</div>
  <div class="menu-foot"><span>{kbd("↵")}Open</span><span class="r"><span>{kbd("↑")}{kbd("↓")}Move</span><span>{kbd("esc")}Close</span></span></div>
</div>"""


def ns_menu():
    items = [("All namespaces", "", False), ("payments", "31 pods", True), ("payments-staging", "8 pods", False),
             ("risk", "12 pods", False), ("messaging", "9 pods", False), ("observability", "14 pods", False), ("kube-system", "11 pods", False)]
    rows = []
    for i, (n, sub, cur) in enumerate(items):
        mark = f'<span style="color:var(--accent);display:inline-flex">{ic("check", "s14")}</span>' if cur else ""
        hl = " hl" if i == 2 else ""
        name = f"<mark>pay</mark>{n[3:]}" if n.startswith("pay") else n
        icon = ic("overview") if i == 0 else ic("folder")
        rows.append(f'<div class="mitem{hl}">{icon}<span class="mono" style="font-size:12.5px">{name}</span><span class="end">{sub}{mark}</span></div>')
        if i == 0:
            rows.append('<div style="height:1px;background:var(--line-subtle);margin:4px 2px"></div>')
    return f"""
<div class="popover" style="left:432px;top:84px;width:300px">
  <div class="menu-search">{ic("search", "s14")}<span class="q">pay<span class="caret"></span></span></div>
  <div class="menu-group">{"".join(rows)}</div>
  <div class="menu-foot"><span>{kbd("↵")}Choose</span><span class="r"><span>{kbd("esc")}Close</span></span></div>
</div>"""


def build():
    content = deployments_list(focused=False) + dep_detail()
    body = caption("Cluster switcher — ⌃⌘K", "Hangs from the cluster pill. Each cluster keeps its colour everywhere; production clusters carry the PROD tag. ⌃⌘1–9 jump straight to one.")
    body += window("deployments", content, overlays=switcher(), open_pill="cluster")
    body += '<div style="height:56px"></div>'
    body += caption("Command palette — ⌘K", "One field for resources, actions and places. Matches are ranked, the matched letters are marked, and the footer always says what Return does.")
    body += window("deployments", content, overlays=palette())
    body += '<div style="height:56px"></div>'
    body += caption("Namespace menu", "Hangs from the namespace pill; typing filters, ↑/↓ moves, Return chooses. The pod count helps pick the right one of several look-alikes.")
    body += window("deployments", content, overlays=ns_menu(), open_pill="ns")
    return page("06-switcher-palette.html", body)
