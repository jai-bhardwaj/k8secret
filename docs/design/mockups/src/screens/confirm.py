from lib import ic, kbd, wrapname, cluster_name, window, page, caption
from screens.pods import pods_list, pod_detail
from screens.deployments import deployments_list, detail as dep_detail
from screens.secrets import secrets_list, secret_detail


def target_box(rows):
    inner = "".join(f'<div class="k">{k}</div><div class="v">{v}</div>' for k, v in rows)
    return f'<div class="panel kv" style="grid-template-columns:110px 1fr;margin-top:14px;background:var(--bg-base)">{inner}</div>'


def cluster_cell():
    return (f'<span class="row-flex" style="gap:7px"><span class="cdot sm"></span><span class="mono" style="font-size:12px">{cluster_name()}</span>'
            '<span class="prod-tag prod-only">PROD</span></span>')


def dialog(icon, tone, title, msg, rows, buttons, extra=""):
    return f"""
<div class="scrim"></div>
<div class="modal" style="top:180px;width:460px" role="alertdialog">
  <div style="padding:20px 20px 18px">
    <div style="display:flex;gap:14px;align-items:flex-start">
      <span style="width:32px;height:32px;border-radius:8px;display:grid;place-items:center;flex:none;background:var(--{tone}-soft);color:var(--{tone})">{ic(icon)}</span>
      <div style="min-width:0"><div style="font-size:14px;font-weight:600;line-height:1.35;overflow-wrap:normal">{title}</div>
        <div class="t2" style="font-size:12.5px;margin-top:5px">{msg}</div></div>
    </div>
    {target_box(rows)}
    {extra}
  </div>
  <div class="modal-f">{buttons}</div>
</div>"""


def destructive():
    rows = [("Pod", '<span class="mono" style="font-size:12px">checkout-api-7d9f8c6b5-<wbr>x2kqp</span>'),
            ("Namespace", '<span class="mono" style="font-size:12px">payments</span>'),
            ("Cluster", cluster_cell())]
    prod_note = (f'<div class="prod-only" style="margin-top:12px;gap:8px;align-items:center;font-size:12px;color:var(--bad)">'
                 f'{ic("shield", "s14")}This is a production cluster.</div>')
    btns = (f'<span class="left">{kbd("↵")} cancels · {kbd("esc")} cancels</span>'
            f'<button class="btn btn-danger-soft">Delete Pod</button>'
            f'<button class="btn btn-primary is-focus">Cancel{kbd("↵")}</button>')
    return dialog("trash", "bad", "Delete pod checkout-api-7d9f8c6b5-<wbr>x2kqp?",
                  "Its deployment, checkout-api, starts a replacement. Logs from this pod are lost.", rows, btns, prod_note)


def safe():
    rows = [("Deployment", '<span class="mono" style="font-size:12px">checkout-api</span> <span class="t3">· 3 pods</span>'),
            ("Namespace", '<span class="mono" style="font-size:12px">payments</span>'),
            ("Cluster", cluster_cell())]
    btns = (f'<span class="left">Pods restart one at a time.</span>'
            f'<button class="btn btn-secondary">Cancel{kbd("esc")}</button>'
            f'<button class="btn btn-primary">Restart{kbd("↵")}</button>')
    return dialog("restart", "info", "Restart checkout-api?",
                  "A rolling restart: new pods start before old ones stop, so traffic keeps flowing.", rows, btns)


def apply_changes():
    rows = [("Secret", '<span class="mono" style="font-size:12px">checkout-api-env</span>'),
            ("Namespace", '<span class="mono" style="font-size:12px">payments</span>'),
            ("Cluster", cluster_cell())]
    diff = f"""
<div class="panel mono" style="margin-top:10px;font-size:12px;background:var(--bg-inset)">
  <div class="trow" style="min-height:30px"><span class="ok" style="width:14px">+</span>FEATURE_FLAGS<span class="acts t3" style="font-family:-apple-system,system-ui">added</span></div>
  <div class="trow" style="min-height:30px"><span style="color:var(--accent);width:14px">~</span>STRIPE_SECRET_KEY<span class="acts t3" style="font-family:-apple-system,system-ui">changed</span></div>
  <div class="trow" style="min-height:30px"><span class="bad" style="width:14px">−</span><span style="text-decoration:line-through">LEGACY_API_TOKEN</span><span class="acts bad" style="font-family:-apple-system,system-ui">deleted</span></div>
</div>"""
    btns = (f'<span class="left">{kbd("↵")} cancels</span>'
            f'<button class="btn btn-danger-soft">Apply 3 Changes</button>'
            f'<button class="btn btn-primary is-focus">Cancel{kbd("↵")}</button>')
    return dialog("alert", "warn", "Apply 3 changes to checkout-api-env?",
                  "One key is deleted. Pods read secrets at start-up, so running pods keep the old values until they restart.",
                  rows, btns, diff)


def build():
    body = caption("Destructive confirm", "The filled button is the one Return presses — here that is Cancel. The action itself is an outlined red button that has to be clicked. The dialog names the object, the namespace and the cluster; on production it says so in red.")
    body += window("pods", pods_list() + pod_detail(), overlays=destructive())
    body += '<div style="height:56px"></div>'
    body += caption("Safe confirm", "When the action can be undone, Return confirms it and Esc cancels.")
    body += window("deployments", deployments_list(focused=False) + dep_detail(), overlays=safe())
    body += '<div style="height:56px"></div>'
    body += caption("Destructive confirm with a change list", "Applying staged secret edits that delete a key. The list is the whole write; nothing else changes.")
    body += window("secrets", secrets_list() + secret_detail("staged"), overlays=apply_changes())
    return page("08-confirm-dialog.html", body, force_cluster="prod")
