from lib import ic, kbd, wrapname, cluster_name, window, page, caption
from screens.common import lrow, meta, listcol, dhead, tooltip


def cm_list():
    data = [
        ("checkout-config", "5", "9d", True),
        ("checkout-feature-flags", "2", "1h", False),
        ("coredns-custom", "1", "120d", False),
        ("kube-root-ca.crt", "1", "1y", False),
        ("ledger-api-config", "8", "31d", False),
        ("nginx-snippets.payments.internal", "3", "60d", False),
        ("payments-worker-config", "6", "3d", False),
        ("refunds-api-config", "4", "22d", False),
    ]
    rows = [lrow(n, meta('<span class="mono">payments</span>', f"{k} keys" if k != "1" else "1 key", a), "",
                 "ring", sel=(n == "checkout-config"), star=s) for n, k, a, s in data]
    return listcol("ConfigMaps", "42 in payments", rows, filter_ph="Filter config maps", foot="<span>42 config maps</span>",
                   head_actions=f'<button class="btn btn-icon btn-sm" aria-label="New config map">{ic("plus", "s14")}</button>')


def key_card(key, size, value_html, lines=None, hover=False):
    acts = (f'<button class="btn btn-icon btn-sm" aria-label="Copy">{ic("copy", "s14")}</button>'
            f'<button class="btn btn-icon btn-sm" aria-label="Edit">{ic("pencil", "s14")}</button>'
            f'<button class="btn btn-icon btn-sm" aria-label="Delete key" style="color:var(--bad)">{ic("trash", "s14")}</button>')
    body = value_html
    if lines:
        gutter = "".join(f"<div>{i+1}</div>" for i in range(lines))
        body = f'<div class="code" style="border:0;border-radius:0;border-top:1px solid var(--line-subtle)"><div class="gutter">{gutter}</div><div class="src">{value_html}</div></div>'
    else:
        body = f'<div class="mono" style="padding:10px 14px;border-top:1px solid var(--line-subtle);font-size:12px;background:var(--bg-inset)">{value_html}</div>'
    return f"""
<div class="panel" style="margin-bottom:10px">
  <div style="display:flex;align-items:center;gap:10px;height:38px;padding:0 8px 0 14px">
    <span class="mono" style="font-size:12px;font-weight:500">{key}</span><span class="t3" style="font-size:11.5px">{size}</span>
    <span class="grow"></span><span style="display:flex;gap:2px;{"" if hover else "opacity:.0"}">{acts}</span>
  </div>{body}
</div>"""


def detail():
    actions = (f'<button class="btn btn-ghost">{ic("download", "s14")}Export .env</button>'
               f'<button class="btn btn-secondary">{ic("plus", "s14")}Add Key{kbd("⌥", "⌘", "N")}</button>')
    m = ('<span class="num">5 keys</span><span class="sep-dot">2.1 KB</span><span class="sep-dot">updated 9 days ago</span>'
         '<span class="sep-dot">mounted by <span style="color:var(--accent)">checkout-api</span></span>')
    head = dhead("ConfigMaps", "checkout-config", m, actions, ["Overview", "YAML"], "Overview")
    yaml_val = (
        '<span class="k">server</span><span class="p">:</span>\n'
        '  <span class="k">port</span><span class="p">:</span> <span class="n">8080</span>\n'
        '  <span class="k">readTimeout</span><span class="p">:</span> <span class="s">5s</span>\n'
        '  <span class="k">writeTimeout</span><span class="p">:</span> <span class="s">10s</span>\n'
        '<span class="k">upstreams</span><span class="p">:</span>\n'
        '  <span class="k">ledger</span><span class="p">:</span> <span class="s">http://ledger-api.payments.svc:8080</span>\n'
        '  <span class="k">paymentMethods</span><span class="p">:</span> <span class="s">http://payment-methods-service:8080</span>\n'
        '  <span class="k">budgetMs</span><span class="p">:</span> <span class="n">500</span>\n'
        '<span class="k">retries</span><span class="p">:</span> { <span class="k">max</span><span class="p">:</span> <span class="n">2</span>, <span class="k">backoff</span><span class="p">:</span> <span class="s">250ms</span> }')
    cards = (key_card("config.yaml", "9 lines", yaml_val, lines=9, hover=True)
             + key_card("LOG_LEVEL", "4 B", "info")
             + key_card("OTEL_EXPORTER_OTLP_ENDPOINT", "37 B", "http://otel-collector.observability:4317")
             + key_card("CURRENCY_DEFAULT", "3 B", "EUR")
             + key_card("RATE_LIMIT_RPS", "3 B", '<span class="n">250</span>'))
    search = f'<div class="input" style="max-width:340px;margin-bottom:12px">{ic("search", "s14")}<span class="ph">Search keys and values</span></div>'
    return f'<section class="detail">{head}<div class="dbody">{search}{cards}</div></section>'


def toast():
    return f"""
<div class="toast">
  <span class="ic-wrap" style="color:var(--ok)">{ic("check")}</span>
  <div style="flex:1"><div class="ttl">LOG_LEVEL saved</div><div class="msg">payments / checkout-config on {cluster_name()}. Pods that read it at start-up need a restart.</div>
  <div class="acts"><button class="chip">{ic("restart")}Restart checkout-api…</button></div></div>
  <button class="btn btn-icon btn-sm" aria-label="Dismiss">{ic("x", "s14")}</button>
</div>"""


def build():
    body = caption("ConfigMaps", "Values are not secret, so they show in full. Multi-line values get a code well with line numbers; single values sit in a slim well. A success toast says where the write landed.")
    body += window("configmaps", cm_list() + detail(), overlays=toast())
    return page("05-configmaps.html", body)
