"""Builds the K8Secret design mockups.

    python3 docs/design/mockups/src/build.py

Writes self-contained HTML files to docs/design/mockups/. Each file opens
directly in a browser: no network, no external assets. Press T to flip
light/dark and P to flip staging/production, or use the bar at the top.
"""
from pathlib import Path

from lib import ic, kbd, wrapname, cluster_name, window, page, caption
from screens import overview, deployments, pods, secrets, configmaps, overlays, settings, confirm, components, index

OUT = Path(__file__).resolve().parent.parent

BUILDERS = {
    "index.html": index.build,
    "01-overview.html": overview.build,
    "02-deployments.html": deployments.build,
    "03-pods-live-tail.html": pods.build,
    "04-secrets.html": secrets.build,
    "05-configmaps.html": configmaps.build,
    "06-switcher-palette.html": overlays.build,
    "07-settings.html": settings.build,
    "08-confirm-dialog.html": confirm.build,
    "09-components.html": components.build,
}

if __name__ == "__main__":
    for name, fn in BUILDERS.items():
        (OUT / name).write_text(fn())
        print("wrote", name)
