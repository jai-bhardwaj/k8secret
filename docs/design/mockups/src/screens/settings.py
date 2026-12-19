from lib import ic, kbd, wrapname, cluster_name, window, page, caption
from screens.overview import content as overview_content

SWATCHES = [("Graphite", "#878A94"), ("Blue", "#4C8DF6"), ("Violet", "#8E6CF0"), ("Teal", "#2BB3A3"),
            ("Green", "#4CC38A"), ("Amber", "#E3A64B"), ("Orange", "#F0784A")]


def swatches(selected, disabled=False):
    out = []
    for name, c in SWATCHES:
        ring = f"box-shadow:0 0 0 2px var(--bg-overlay),0 0 0 4px {c};" if name == selected else ""
        op = "opacity:.35;" if disabled else ""
        out.append(f'<span title="{name}" style="width:18px;height:18px;border-radius:50%;background:{c};{ring}{op}display:inline-block"></span>')
    red_ring = "box-shadow:0 0 0 2px var(--bg-overlay),0 0 0 4px #E5484D;" if selected == "Red" else ""
    out.append(f'<span title="Red — production only" style="width:18px;height:18px;border-radius:50%;background:#E5484D;{red_ring}display:inline-grid;place-items:center;color:#fff">{ic("shield", "s12") if selected == "Red" else ""}</span>')
    return '<span style="display:inline-flex;gap:10px;align-items:center">' + "".join(out) + "</span>"


def nav(active):
    items = [("General", "settings"), ("Clusters", "server"), ("Keyboard", "keyboard"), ("About", "info")]
    rows = "".join(f'<div class="sb-row{" sel" if n == active else ""}">{ic(i)}<span>{n}</span></div>' for n, i in items)
    return f'<div style="width:180px;padding:12px 8px;border-right:1px solid var(--line-subtle);background:var(--bg-chrome)">{rows}</div>'


def shell(active, pane):
    return f"""
<div class="scrim"></div>
<div class="modal" style="top:70px;width:760px;height:560px;display:flex;flex-direction:column">
  <div class="modal-h"><h4>Settings</h4><span class="grow"></span><span class="t3" style="font-size:12px">{kbd("esc")} close</span></div>
  <div style="display:flex;flex:1;min-height:0">{nav(active)}<div style="flex:1;overflow:auto;padding:18px 22px">{pane}</div></div>
</div>"""


def setting_row(title, desc, control, top=False):
    border = "" if top else "border-top:1px solid var(--line-subtle);"
    return (f'<div style="display:flex;gap:16px;align-items:center;padding:14px 0;{border}">'
            f'<div style="flex:1;min-width:0"><div style="font-weight:500">{title}</div><div class="t3" style="font-size:12px;margin-top:2px">{desc}</div></div>{control}</div>')


def clusters_pane():
    def cl(name, sub, color, sel, prod, expanded=False):
        head = (f'<div style="display:flex;align-items:center;gap:10px;height:44px;padding:0 12px">'
                f'<span class="cdot" style="background:{color};box-shadow:0 0 0 3px color-mix(in srgb,{color} 18%,transparent)"></span>'
                f'<span style="font-weight:500">{name}</span>'
                + ('<span class="prod-tag" style="display:inline-flex">PROD</span>' if prod else "")
                + f'<span class="t3 mono" style="font-size:11.5px">{sub}</span><span class="grow"></span>'
                + ic("chev-down" if expanded else "chev-right", "s14 t3") + "</div>")
        body = ""
        if expanded:
            body = f"""
<div style="padding:4px 14px 6px 32px;border-top:1px solid var(--line-subtle)">
  {setting_row("Colour", "Shown on the window’s top edge, the cluster pill and the switcher.", swatches(sel, disabled=prod), top=True)}
  {setting_row("Production cluster", "Turns the colour red and striped, adds the PROD tag, and names the cluster in every confirm.", '<span class="switch danger on"></span>')}
  {setting_row("Read-only", "Hide every write: edit, apply, delete, restart, scale. <span class='tag' style='height:16px;font-size:10.5px'>Proposed</span>", '<span class="switch"></span>')}
</div>"""
        return f'<div class="panel" style="margin-bottom:8px;background:var(--bg-base)">{head}{body}</div>'
    return f"""
<div style="font-size:15px;font-weight:600">Clusters</div>
<div class="t3" style="font-size:12.5px;margin:4px 0 16px">From ~/.kube/config. Settings are saved per cluster on this Mac.</div>
{cl("prod-eu-west", "eks · eu-west-1", "#E5484D", "Red", True, expanded=True)}
{cl("staging-eu-west", "eks · eu-west-1", "#4C8DF6", "Blue", False)}
{cl("prod-us-east", "eks · us-east-1", "#E5484D", "Red", True)}
{cl("dev-local", "colima · 127.0.0.1", "#4CC38A", "Green", False)}
{cl("ci-ephemeral-2291", "kind · 10.12.4.9", "#878A94", "Graphite", False)}
"""


def general_pane():
    appearance = '<div class="segmented"><button class="on">System</button><button>Light</button><button>Dark</button></div>'
    return f"""
<div style="font-size:15px;font-weight:600;margin-bottom:6px">General</div>
{setting_row("Appearance", "Follows macOS unless you choose.", appearance, top=True)}
{setting_row("Secret reveal time", "How long a revealed value stays visible. <span class='tag' style='height:16px;font-size:10.5px'>Proposed</span>", '<button class="btn btn-secondary btn-sm">30 seconds' + ic("chev-down", "s12") + '</button>')}
{setting_row("Clear copied secrets after", "Copies are always hidden from clipboard history. <span class='tag' style='height:16px;font-size:10.5px'>Proposed</span>", '<button class="btn btn-secondary btn-sm">45 seconds' + ic("chev-down", "s12") + '</button>')}
{setting_row("Check for updates automatically", "Looks once a day. Nothing is sent but the app version. <span class='tag' style='height:16px;font-size:10.5px'>Proposed</span>", '<span class="switch on"></span>')}
{setting_row("Take the tour", "Five stops over this window: sidebar, scope, search, secrets, clusters.", '<button class="btn btn-secondary btn-sm">' + ic("compass", "s14") + 'Start tour</button>')}
{setting_row("Send feedback", "Opens a prefilled GitHub issue. Never includes secret values or cluster names.", '<button class="btn btn-secondary btn-sm">' + ic("message", "s14") + 'Send feedback…</button>')}
"""


def keyboard_pane():
    groups = [
        ("Go", [("Overview … Events", ["⌘", "1–9"]), ("Jump to resource", ["⌘", "K"]), ("Toggle sidebar", ["⌘", "\\"]), ("Next / previous tab", ["⌃", "Tab"])]),
        ("Cluster", [("Switch cluster", ["⌃", "⌘", "K"]), ("Go to cluster 1–9", ["⌃", "⌘", "1–9"]), ("Refresh", ["⌘", "R"]), ("New window", ["⌘", "N"]), ("New window, this cluster", ["⇧", "⌘", "N"])]),
        ("Lists and panels", [("Filter the list", ["⌘", "F"]), ("Move selection", ["↑", "↓"]), ("Add key", ["⌥", "⌘", "N"]), ("Default button", ["↵"]), ("Close, cancel, clear", ["esc"]), ("Settings", ["⌘", ","])]),
    ]
    out = ['<div style="font-size:15px;font-weight:600;margin-bottom:12px">Keyboard</div>']
    for g, rows in groups:
        out.append(f'<div class="menu-label" style="padding-left:0;margin-top:8px">{g}</div><div class="panel" style="background:var(--bg-base)">')
        for i, (t, keys) in enumerate(rows):
            out.append(f'<div class="trow" style="min-height:34px"><span>{t}</span><span class="acts">{kbd(*keys)}</span></div>')
        out.append("</div>")
    return "".join(out)


def build():
    states = [("clusters", "Clusters"), ("general", "General"), ("keyboard", "Keyboard")]
    body = caption("Settings — ⌘,", "A sheet over the window with a sidebar of its own. Esc closes. Cluster colour and production are set per cluster; red is reserved for production.")
    for st, pane, active in [("clusters", clusters_pane(), "Clusters"), ("general", general_pane(), "General"), ("keyboard", keyboard_pane(), "Keyboard")]:
        body += f'<div data-when="{st}">' + window("overview", overview_content(), overlays=shell(active, pane)) + "</div>"
    return page("07-settings.html", body, states=states)
