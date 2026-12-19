"""Shared chrome for the K8Secret design mockups.

build.py imports this and writes one self-contained HTML file per screen
(no external assets: the stylesheet, icons and script are inlined).
"""
from pathlib import Path

HERE = Path(__file__).resolve().parent
CSS = (HERE / "mockup.css").read_text()

# --------------------------------------------------------------------------
# Icons: 24-unit stroked glyphs (SF Symbols stand-ins; see design-system.md
# "Iconography" for the SF Symbol each maps to in the app).
# --------------------------------------------------------------------------
ICONS = {
    "overview": '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
    "deployments": '<path d="M12 2 2 7l10 5 10-5-10-5Z"/><path d="m2 17 10 5 10-5"/><path d="m2 12 10 5 10-5"/>',
    "pods": '<path d="M21 8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16Z"/><path d="m3.3 7 8.7 5 8.7-5"/><path d="M12 22V12"/>',
    "cronjobs": '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    "services": '<path d="m8 3-4 4 4 4"/><path d="M4 7h16"/><path d="m16 21 4-4-4-4"/><path d="M20 17H4"/>',
    "ingresses": '<circle cx="12" cy="12" r="9"/><path d="M3 12h18"/><path d="M12 3a14 14 0 0 1 3.6 9A14 14 0 0 1 12 21a14 14 0 0 1-3.6-9A14 14 0 0 1 12 3Z"/>',
    "secrets": '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
    "configmaps": '<path d="M20 5h-7"/><path d="M9 5H4"/><path d="M20 12h-9"/><path d="M7 12H4"/><path d="M20 19h-5"/><path d="M11 19H4"/><path d="M13 3v4"/><path d="M7 10v4"/><path d="M15 17v4"/>',
    "events": '<path d="M22 12h-4l-3 9L9 3l-3 9H2"/>',
    "search": '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
    "chev-down": '<path d="m6 9 6 6 6-6"/>',
    "chev-right": '<path d="m9 18 6-6-6-6"/>',
    "chev-updown": '<path d="m7 15 5 5 5-5"/><path d="m7 9 5-5 5 5"/>',
    "settings": '<path d="M20 7h-9"/><path d="M14 17H5"/><circle cx="17" cy="17" r="3"/><circle cx="7" cy="7" r="3"/>',
    "refresh": '<path d="M21 12a9 9 0 0 0-9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/><path d="M3 12a9 9 0 0 0 9 9 9.75 9.75 0 0 0 6.74-2.74L21 16"/><path d="M16 16h5v5"/>',
    "sidebar": '<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M9 4v16"/>',
    "plus": '<path d="M5 12h14"/><path d="M12 5v14"/>',
    "minus": '<path d="M5 12h14"/>',
    "eye": '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12Z"/><circle cx="12" cy="12" r="3"/>',
    "eye-off": '<path d="M9.9 4.24A9 9 0 0 1 12 4c6.5 0 10 8 10 8a18 18 0 0 1-2.16 3.19"/><path d="M14.12 14.12a3 3 0 1 1-4.24-4.24"/><path d="M17.48 17.48A10 10 0 0 1 12 20c-6.5 0-10-8-10-8a18 18 0 0 1 4.52-5.48"/><path d="m2 2 20 20"/>',
    "copy": '<rect x="8" y="8" width="13" height="13" rx="2"/><path d="M4 16a2 2 0 0 1-1-1.7V5a2 2 0 0 1 2-2h9.3A2 2 0 0 1 16 4"/>',
    "pencil": '<path d="M17 3a2.85 2.85 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5Z"/>',
    "trash": '<path d="M3 6h18"/><path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6"/><path d="M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/>',
    "x": '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>',
    "play": '<path d="M7 4v16l13-8Z"/>',
    "pause": '<path d="M8 5v14"/><path d="M16 5v14"/>',
    "terminal": '<path d="m4 17 6-6-6-6"/><path d="M12 19h8"/>',
    "tail": '<path d="M4 6h16"/><path d="M4 10h10"/><path d="M4 14h16"/><path d="M4 18h7"/><circle cx="18.5" cy="18.5" r="2" fill="currentColor" stroke="none"/>',
    "external": '<path d="M15 3h6v6"/><path d="M10 14 21 3"/><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/>',
    "star": '<path d="m12 2.5 2.95 5.98 6.6.96-4.78 4.65 1.13 6.57L12 17.56 6.1 20.66l1.13-6.57L2.45 9.44l6.6-.96Z"/>',
    "check": '<path d="M20 6 9 17l-5-5"/>',
    "alert": '<path d="m21.7 18-8-14a2 2 0 0 0-3.4 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.7-3Z"/><path d="M12 9v4"/><path d="M12 17h.01"/>',
    "info": '<circle cx="12" cy="12" r="9"/><path d="M12 16v-4"/><path d="M12 8h.01"/>',
    "to-bottom": '<path d="M12 17V3"/><path d="m6 11 6 6 6-6"/><path d="M19 21H5"/>',
    "wrap": '<path d="M3 6h18"/><path d="M3 12h15a3 3 0 1 1 0 6h-4"/><path d="m16 16-2 2 2 2"/><path d="M3 18h7"/>',
    "more": '<circle cx="5" cy="12" r="1.2" fill="currentColor"/><circle cx="12" cy="12" r="1.2" fill="currentColor"/><circle cx="19" cy="12" r="1.2" fill="currentColor"/>',
    "restart": '<path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/>',
    "stop": '<rect x="6" y="6" width="12" height="12" rx="2"/>',
    "download": '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m7 10 5 5 5-5"/><path d="M12 15V3"/>',
    "upload": '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m17 8-5-5-5 5"/><path d="M12 3v12"/>',
    "yaml": '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8Z"/><path d="M14 2v6h6"/><path d="m10 13-2 2 2 2"/><path d="m14 17 2-2-2-2"/>',
    "folder": '<path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.7-.9l-.8-1.2A2 2 0 0 0 7.9 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"/>',
    "server": '<rect x="3" y="3" width="18" height="7" rx="2"/><rect x="3" y="14" width="18" height="7" rx="2"/><path d="M7 6.5h.01"/><path d="M7 17.5h.01"/>',
    "key": '<circle cx="7.5" cy="15.5" r="4.5"/><path d="m21 2-9.6 9.6"/><path d="m15.5 7.5 3 3L22 7l-3-3"/>',
    "filter": '<path d="M22 3H2l8 9.46V19l4 2v-8.54Z"/>',
    "arrow-right": '<path d="M5 12h14"/><path d="m12 5 7 7-7 7"/>',
    "command": '<path d="M15 6v12a3 3 0 1 0 3-3H6a3 3 0 1 0 3 3V6a3 3 0 1 0-3 3h12a3 3 0 1 0-3-3"/>',
    "sun": '<circle cx="12" cy="12" r="4"/><path d="M12 2v2"/><path d="M12 20v2"/><path d="m4.93 4.93 1.41 1.41"/><path d="m17.66 17.66 1.41 1.41"/><path d="M2 12h2"/><path d="M20 12h2"/><path d="m6.34 17.66-1.41 1.41"/><path d="m19.07 4.93-1.41 1.41"/>',
    "message": '<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z"/>',
    "compass": '<circle cx="12" cy="12" r="9"/><path d="m16.24 7.76-2.12 6.36-6.36 2.12 2.12-6.36Z"/>',
    "plug": '<path d="M12 22v-5"/><path d="M9 8V2"/><path d="M15 8V2"/><path d="M18 8v5a4 4 0 0 1-4 4h-4a4 4 0 0 1-4-4V8Z"/>',
    "shield": '<path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1Z"/><path d="M12 8v4"/><path d="M12 16h.01"/>',
    "cpu": '<rect x="5" y="5" width="14" height="14" rx="2"/><rect x="9" y="9" width="6" height="6" rx="1"/><path d="M9 2v3"/><path d="M15 2v3"/><path d="M9 19v3"/><path d="M15 19v3"/><path d="M2 9h3"/><path d="M2 15h3"/><path d="M19 9h3"/><path d="M19 15h3"/>',
    "link": '<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>',
    "window": '<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M3 9h18"/>',
    "keyboard": '<rect x="2" y="5" width="20" height="14" rx="2.5"/><path d="M6 9h.01"/><path d="M10 9h.01"/><path d="M14 9h.01"/><path d="M18 9h.01"/><path d="M7 15h10"/>',
    "box": '<rect x="3" y="3" width="18" height="18" rx="3"/>',
    "clock": '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    "undo": '<path d="M9 14 4 9l5-5"/><path d="M4 9h11a5 5 0 0 1 0 10h-3"/>',
    "scale": '<path d="M12 3v18"/><path d="m8 7 4-4 4 4"/><path d="m8 17 4 4 4-4"/>',
}


def ic(name, cls=""):
    return f'<svg class="ic {cls}"><use href="#i-{name}"/></svg>'


def sprite():
    syms = "".join(f'<symbol id="i-{k}" viewBox="0 0 24 24">{v}</symbol>' for k, v in ICONS.items())
    return f'<svg width="0" height="0" style="position:absolute" aria-hidden="true">{syms}</svg>'


def kbd(*keys):
    return '<span class="kbds">' + "".join(f'<span class="kbd">{k}</span>' for k in keys) + "</span>"


def wrapname(s):
    """Break opportunities after separators: names wrap at hyphens and dots."""
    return s.replace("-", "-<wbr>").replace(".", ".<wbr>").replace("/", "/<wbr>")


def cluster_name():
    return '<span class="staging-only">staging-eu-west</span><span class="prod-only">prod-eu-west</span>'


# --------------------------------------------------------------------------
# Window chrome
# --------------------------------------------------------------------------
NAV = [
    ("", [("overview", "Overview", None)]),
    ("Workloads", [("deployments", "Deployments", "19"), ("pods", "Pods", "66"), ("cronjobs", "CronJobs", "4")]),
    ("Network", [("services", "Services", "23"), ("ingresses", "Ingresses", "6")]),
    ("Config", [("secrets", "Secrets", "31"), ("configmaps", "ConfigMaps", "42")]),
    ("Cluster", [("events", "Events", "12")]),
]


def sidebar(active, rail=False, hover=None):
    out = []
    n = 0
    for label, items in NAV:
        if rail:
            if label:
                out.append('<div class="sb-gap"></div>')
        else:
            out.append('<div class="sb-sec">' + (f'<div class="sb-label">{label}</div>' if label else ""))
        for key, title, count in items:
            n += 1
            sel = " sel" if key == active else ""
            cnt = f'<span class="count{" bad" if key == "events" else ""}">{count}</span>' if count else ""
            extra = ""
            if rail and key == "events":
                extra += '<span class="rail-badge"></span>'
            if rail and hover == key:
                extra += f'<span class="hovercard">{title}<span class="count">{count or ""}</span>{kbd("⌘", str(n))}</span>'
            out.append(
                f'<div class="sb-row{sel}" title="">{ic(key)}<span class="l">{title}</span>{cnt}'
                f'<span class="hint">{kbd("⌘", str(n))}</span>{extra}</div>'
            )
        if not rail:
            out.append("</div>")
    if not rail:
        out.append(
            '<div class="sb-foot"><div class="sb-label">Port forwards</div>'
            f'<div class="pf"><span class="live-dot"></span><span class="mono" style="overflow:hidden;text-overflow:ellipsis">:8080 → checkout-api</span>'
            f'<span class="x">{ic("x", "s12")}</span></div></div>'
        )
    cls = "sidebar rail" if rail else "sidebar"
    return f'<nav class="{cls}">{"".join(out)}</nav>'


def titlebar(open_pill=None, title=None):
    if title is not None:
        return f'<div class="titlebar"><div class="lights"><i></i><i></i><i></i></div>{title}</div>'
    cl_open = " open" if open_pill == "cluster" else ""
    ns_open = " open" if open_pill == "ns" else ""
    sr_open = " open" if open_pill == "search" else ""
    return f"""
<div class="titlebar">
  <div class="lights"><i></i><i></i><i></i></div>
  <button class="btn btn-icon" aria-label="Toggle sidebar">{ic("sidebar")}</button>
  <div style="width:96px"></div>
  <div class="tpill{cl_open}"><span class="cdot"></span>{cluster_name()}<span class="prod-tag prod-only">PROD</span>{ic("chev-updown", "s12 chev")}</div>
  <span class="tb-slash">/</span>
  <div class="tpill{ns_open}">{ic("folder", "s14 chev")}payments{ic("chev-down", "s12 chev")}</div>
  <div class="grow"></div>
  <div class="search-pill{sr_open}">{ic("search", "s14")}<span class="grow">Jump to…</span>{kbd("⌘", "K")}</div>
  <button class="btn btn-icon" aria-label="Refresh">{ic("refresh")}</button>
  <button class="btn btn-icon" aria-label="Settings">{ic("settings")}</button>
</div>"""


def statusbar(extra=""):
    return f"""
<div class="statusbar">
  <span class="seg"><span class="live-dot"></span>Connected<span class="t3">·</span>{cluster_name()}</span>
  <span class="seg">Watching</span>
  <span class="seg">Refreshed 2s ago</span>
  <span class="seg">Kubernetes 1.31.4</span>
  {extra}
  <span class="right"><span class="seg">CPU 41%</span><span class="seg">Mem 58%</span><span class="seg">v0.8.0</span></span>
</div>"""


def window(active, content, *, rail=False, hover=None, overlays="", open_pill=None, cls="", style=""):
    main_cls = "main collapsed" if rail else "main"
    return f"""
<div class="window {cls}" style="{style}">
  <div class="cluster-strip"></div>
  {titlebar(open_pill)}
  <div class="{main_cls}">
    {sidebar(active, rail, hover)}
    <main class="content">{content}</main>
  </div>
  {statusbar()}
  {overlays}
</div>"""


# --------------------------------------------------------------------------
# Page
# --------------------------------------------------------------------------
PAGES = [
    ("index.html", "All mockups"),
    ("01-overview.html", "Overview"),
    ("02-deployments.html", "Deployments"),
    ("03-pods-live-tail.html", "Pods + Live Tail"),
    ("04-secrets.html", "Secrets"),
    ("05-configmaps.html", "ConfigMaps"),
    ("06-switcher-palette.html", "Switcher + ⌘K"),
    ("07-settings.html", "Settings"),
    ("08-confirm-dialog.html", "Confirm dialog"),
    ("09-components.html", "Components"),
]

SCRIPT = """
(function(){
  var root = document.documentElement;
  var q = function(s){ return Array.prototype.slice.call(document.querySelectorAll(s)); };
  function setTheme(t){ root.dataset.theme = t; try{localStorage.setItem('k8s-theme', t);}catch(e){}
    q('[data-set-theme]').forEach(function(b){ b.classList.toggle('on', b.dataset.setTheme === t); }); }
  function setCluster(c){ root.dataset.cluster = c; try{localStorage.setItem('k8s-cluster', c);}catch(e){}
    q('[data-set-cluster]').forEach(function(b){ b.classList.toggle('on', b.dataset.setCluster === c); }); }
  function setState(s){ root.dataset.state = s;
    q('[data-set-state]').forEach(function(b){ b.classList.toggle('on', b.dataset.setState === s); });
    q('[data-when]').forEach(function(el){ el.hidden = el.dataset.when.split(' ').indexOf(s) < 0; }); }
  var saved = null; try{ saved = localStorage.getItem('k8s-theme'); }catch(e){}
  setTheme(saved || (matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark'));
  var forced = root.dataset.forceCluster; var sc = null; try{ sc = localStorage.getItem('k8s-cluster'); }catch(e){}
  setCluster(forced || sc || 'staging');
  var first = document.querySelector('[data-set-state]'); if (first) setState(first.dataset.setState);
  document.addEventListener('click', function(e){
    var b = e.target.closest('[data-set-theme],[data-set-cluster],[data-set-state]'); if(!b) return;
    if (b.dataset.setTheme) setTheme(b.dataset.setTheme);
    if (b.dataset.setCluster) setCluster(b.dataset.setCluster);
    if (b.dataset.setState) setState(b.dataset.setState);
  });
  document.addEventListener('keydown', function(e){
    if (e.target.closest && e.target.closest('input,textarea')) return;
    if (e.key === 't') setTheme(root.dataset.theme === 'dark' ? 'light' : 'dark');
    if (e.key === 'p') setCluster(root.dataset.cluster === 'prod' ? 'staging' : 'prod');
  });
})();
"""


def review_bar(fname, states=None):
    idx = [p[0] for p in PAGES].index(fname)
    title = PAGES[idx][1]
    prev_link = f'<a href="{PAGES[idx-1][0]}">←</a>' if idx > 0 else ""
    next_link = f'<a href="{PAGES[idx+1][0]}">→</a>' if idx < len(PAGES) - 1 else ""
    state_html = ""
    if states:
        state_html = '<div class="segmented">' + "".join(
            f'<button data-set-state="{k}">{v}</button>' for k, v in states) + "</div>"
    return f"""
<div class="review">
  <a href="index.html">K8Secret design</a><b>{title}</b>{prev_link}{next_link}
  {state_html}
  <div class="segmented"><button data-set-theme="dark">Dark</button><button data-set-theme="light">Light</button></div>
  <div class="segmented"><button data-set-cluster="staging">Staging</button><button data-set-cluster="prod">Production</button></div>
</div>"""


def page(fname, body, *, states=None, force_cluster=None, title=None):
    t = title or dict(PAGES)[fname]
    fc = f' data-force-cluster="{force_cluster}"' if force_cluster else ""
    return f"""<!DOCTYPE html>
<html lang="en" data-theme="dark"{fc}>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>K8Secret — {t} (design mockup)</title>
<style>{CSS}</style>
</head>
<body>
{sprite()}
{review_bar(fname, states)}
{body}
<script>{SCRIPT}</script>
</body>
</html>
"""


def caption(title, text):
    return f'<div class="caption"><b>{title}</b><span>{text}</span></div>'
