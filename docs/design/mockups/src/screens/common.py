"""Pieces several screens share: list rows, detail headers, sparklines."""
from lib import ic, kbd, wrapname, cluster_name


def spark(points, color="var(--cpu)", w=84, h=26, fill=True):
    mx, mn = max(points), min(points)
    rng = (mx - mn) or 1
    step = w / (len(points) - 1)
    pts = [(i * step, h - 2 - (p - mn) / rng * (h - 4)) for i, p in enumerate(points)]
    d = "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in pts)
    area = d + f" L{w},{h} L0,{h} Z"
    f = f'<path d="{area}" fill="{color}" opacity=".12"/>' if fill else ""
    return (f'<svg class="spark" viewBox="0 0 {w} {h}" preserveAspectRatio="none">{f}'
            f'<path d="{d}" fill="none" stroke="{color}" stroke-width="1.5" stroke-linejoin="round" stroke-linecap="round"/></svg>')


def lrow(name, meta, side="", dot="ok", sel=False, star=False, progress=None):
    cls = "lrow sel" if sel else "lrow"
    prog = f'<span class="progress"><i style="width:{progress}%"></i></span>' if progress is not None else ""
    st = f'<span class="star{" on" if star else ""}">{ic("star", "s12")}</span>'
    return (f'<div class="{cls}"><span class="sdot {dot}"></span><span class="name">{wrapname(name)}</span>'
            f'<span class="side">{side}</span><span class="meta">{meta}</span>{st}{prog}</div>')


def meta(*parts):
    out = []
    for i, p in enumerate(parts):
        out.append(f'<span class="{"sep-dot" if i else ""}">{p}</span>')
    return "".join(out)


def listcol(title, count_text, rows, *, filter_ph, focused=True, cols=None, foot=None, head_actions="", filter_extra=""):
    colhead = ""
    if cols:
        right = "".join(f"<span>{c}</span>" for c in cols[1:])
        colhead = f'<div class="colhead"><span>{cols[0]}</span><span class="c-r">{right}</span></div>'
    foot_html = f'<div class="list-foot">{foot}</div>' if foot else ""
    return f"""
<section class="listcol">
  <div class="listhead"><h2>{title}</h2><span class="scope">{count_text}{ic("chev-down", "s12")}</span><span class="grow"></span>{head_actions}</div>
  <div class="filterbar"><div class="input">{ic("search", "s14")}<span class="ph">{filter_ph}</span><span class="grow"></span>{kbd("⌘", "F")}</div>{filter_extra}</div>
  {colhead}
  <div class="list{" focused" if focused else ""}">{"".join(rows)}</div>
  {foot_html}
</section>"""


def dhead(kind, name, meta_html, actions, tabs, tab_on, tab_counts=None, tabs_right=""):
    tab_counts = tab_counts or {}
    tabs_html = "".join(
        f'<span class="tab{" on" if t == tab_on else ""}">{t}'
        + (f'<span class="n">{tab_counts[t]}</span>' if t in tab_counts else "") + "</span>"
        for t in tabs)
    return f"""
<div class="dhead">
  <div class="crumbs"><span>{cluster_name()}</span>{ic("chev-right")}<span>payments</span>{ic("chev-right")}<span>{kind}</span></div>
  <div class="dtitle"><h1>{wrapname(name)}</h1><div class="actions">{actions}</div></div>
  <div class="dmeta">{meta_html}</div>
</div>
<div class="tabs">{tabs_html}<span class="spacer">{tabs_right}</span></div>"""


def tooltip(text, keys=None, style=""):
    k = kbd(*keys) if keys else ""
    return f'<div class="tooltip" style="{style}">{text}{k}</div>'
