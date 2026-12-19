from lib import ic, kbd, page, PAGES

DESC = {
    "01-overview.html": ("overview", "One sentence on health, eight numbers, what needs attention, top CPU and recent warnings."),
    "02-deployments.html": ("deployments", "List and detail with keyboard focus, rolling and failed rows, replicas, and the collapsed sidebar with its hover card."),
    "03-pods-live-tail.html": ("pods", "A pod’s Logs tab, and the Live Tail window: multi-pod stream, search, level chips, paused state."),
    "04-secrets.html": ("secrets", "Masked, revealed with countdown, staged edits, Add Key sheet and the YAML editor."),
    "05-configmaps.html": ("configmaps", "Values in full, multi-line values in a code well, and a success toast."),
    "06-switcher-palette.html": ("command", "Cluster switcher (⌃⌘K), command palette (⌘K) and namespace menu."),
    "07-settings.html": ("settings", "Clusters (colour and production), General and the keyboard reference."),
    "08-confirm-dialog.html": ("alert", "Destructive confirm on production, a safe confirm, and applying staged secret changes."),
    "09-components.html": ("box", "Every component and state, dark and light side by side."),
}


def build():
    cards = []
    for fname, title in PAGES[1:]:
        icon, desc = DESC[fname]
        cards.append(f"""
<a href="{fname}" class="panel" style="display:block;padding:16px 18px;text-decoration:none;color:inherit;background:var(--bg-base)">
  <div class="row-flex" style="gap:10px"><span style="width:28px;height:28px;border-radius:7px;display:grid;place-items:center;background:var(--fill-selected);color:var(--t2)">{ic(icon)}</span>
  <b style="font-weight:600">{title}</b><span class="grow"></span><span class="t3 mono" style="font-size:11px">{fname}</span></div>
  <div class="t2" style="font-size:12.5px;margin-top:10px">{desc}</div>
</a>""")
    body = f"""
<div style="max-width:980px;margin:0 auto">
  <div style="display:flex;align-items:center;gap:12px">
    <span style="width:36px;height:36px;border-radius:9px;display:grid;place-items:center;background:var(--accent-fill);color:#fff">{ic("secrets")}</span>
    <div><div style="font-size:20px;font-weight:600;letter-spacing:-.01em">K8Secret — new design system</div>
    <div class="t2">Dense, fast, keyboard-first, calm. Mockups for review; nothing here is app code yet.</div></div>
  </div>
  <div class="panel" style="margin-top:22px;padding:14px 18px;background:var(--bg-base);font-size:12.5px" >
    <div class="row-flex" style="flex-wrap:wrap;gap:18px">
      <span class="row-flex">{kbd("T")} light / dark</span>
      <span class="row-flex">{kbd("P")} staging / production cluster</span>
      <span class="t3">Every file is self-contained and opens straight from disk. The spec is <span class="mono">docs/design/design-system.md</span>.</span>
    </div>
  </div>
  <div style="display:grid;grid-template-columns:1fr 1fr;gap:12px;margin-top:16px">{"".join(cards)}</div>
</div>"""
    return page("index.html", body)
