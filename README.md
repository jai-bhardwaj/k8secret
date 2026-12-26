# Lanternhex

**Lanternhex, a Mac app for Kubernetes®**

A native macOS app for Kubernetes — secrets, deployments, pods, services, cronjobs, ingresses, logs and port-forwards — in one window that behaves like a Mac app rather than a terminal wearing a UI.

The app is free and open source. Lanternhex was called K8Secret until version 0.7.2.

```bash
curl -fsSL https://raw.githubusercontent.com/jai-bhardwaj/lanternhex/main/release/install.sh | bash
```

Or grab the `.dmg` manually from the [latest GitHub release](https://github.com/jai-bhardwaj/lanternhex/releases/latest).

[Why does macOS warn about this app?](#why-does-macos-warn-about-this-app)

![Lanternhex — the Overview](docs/screenshots/overview.png)

Lanternhex talks to the Kubernetes API directly using your `~/.kube/config` (it starts `kubectl` only for port-forwards and the pod shell), so it is fast, genuinely multi-cluster, and cmd-tab-able.

**0.6 rebuilt the interface.** Every window is one cluster, painted in a color you choose, so which cluster you are looking at is answerable from across the room — and a window that is showing production can be made unmistakable.

---

## Features

### Overview — the answer before the detail

A health ring and one sentence: how much of the cluster is where it should be. What needs attention is listed under it, so the first screen is a verdict rather than a table you have to read.

### Deployments — scale in place, watch the rollout

Replica counts, images, conditions, labels and events. The stepper counts from the number shown rather than a stale read; adding 5 or more, and any scale to zero, asks first. A rollout is a ring that fills, not a spinner that spins.

![Deployments](docs/screenshots/deployments.png)

### Pods — usage against requests, and live logs

CPU and memory per pod and, where there is room, the ratio against its requests, restart counts, placement, containers and events. Logs stream in their own window with search and severity filters.

![Pods](docs/screenshots/pods.png)

### Secrets — covered until you ask

Opaque secrets decode into plain key/value pairs, **covered completely** — the same twelve dots for every value, whatever its length — and revealed one at a time, so opening a namespace on a shared screen doesn't expose everything in it. Copying a value marks the clipboard item concealed — clipboard managers that respect the mark skip it — and clears it after 45 seconds. A copy made with the button stays on this Mac. Binary values, such as a keystore, are shown as binary and can't be edited or overwritten here.

Edits are staged and applied as a **single atomic merge-patch**, conditional on the `resourceVersion` the secret was read at: either every change lands or none does, and if someone else edited it meanwhile you get a conflict instead of silently clobbering their work. Bulk import from `.env` or JSON, and export the same way; an export leaves binary values out and says so.

![Secrets](docs/screenshots/secrets.png)

### YAML — the live manifest, a tab away

Every resource shows what the API server actually returns, with `managedFields` dropped the way kubectl drops it. Secret values are hidden here, also in the copy that `kubectl apply` leaves in an annotation: base64 is not encryption, and opening a tab is not asking to see them.

![YAML](docs/screenshots/yaml.png)

A secret's manifest is editable in place — applied as one write, on the version you opened, and honest about showing values in full while you do.

![Editing a manifest](docs/screenshots/yaml-editor.png)

### As many clusters as you keep

⌘N opens a chooser rather than a second window onto the same place. Open ten if you like — each window has its own cluster, namespace, scope and selection. Both pickers filter by name and count what they list. With more than eight clusters, they put the ones you actually use on top.

![Cluster switcher](docs/screenshots/clusters.png)

### It introduces itself

A first run that asks which cluster to start with, and a guided tour that spotlights the real controls where they sit — the rail, the namespace menu, ⌘K, secrets, the switcher. It is offered again after a release that adds things worth pointing at, and lives in Settings the rest of the time.

![Guided tour](docs/screenshots/tour.png)

And it opens like an app: the mark assembles, then flies into the rail it becomes.

![Launch](docs/screenshots/launch.png)

### Everywhere else

⌘K jumps to any resource in any namespace by name. Port-forwards live in the rail's foot with a live dot each. Events stream per resource and cluster-wide. Every list is keyboard-navigable, and background polling never moves your selection or your scroll.

---

## Install

One-liner (downloads the latest `.dmg`, checks it, copies `Lanternhex.app` to `/Applications`):

```bash
curl -fsSL https://raw.githubusercontent.com/jai-bhardwaj/lanternhex/main/release/install.sh | bash
```

Homebrew:

```bash
brew install --cask jai-bhardwaj/tap/lanternhex
```

If you have the old Homebrew entry, `k8secret`, move to the new one with `brew update && brew upgrade --cask jai-bhardwaj/tap/lanternhex`. The full name is needed once, because Homebrew asks you to trust the new entry.

Or grab the `.dmg` manually from the [latest GitHub release](https://github.com/jai-bhardwaj/lanternhex/releases/latest), or look up the version + URL via the [release manifest](https://raw.githubusercontent.com/jai-bhardwaj/lanternhex/main/release/latest.json).

The installer verifies the DMG's **SHA-256 against the release manifest** before mounting it, and refuses to install on a mismatch. If you download manually, check it yourself:

```bash
shasum -a 256 Lanternhex-*.dmg
# compare against the "sha256" field in release/latest.json
```

### Why does macOS warn about this app?

Lanternhex ships **ad-hoc signed and not notarized**, which means Apple has not checked it. Notarization requires a paid Apple Developer account, and this project does not have one. The app is free and open source. Both installers above remove the quarantine flag after verifying the download, so you won't see a Gatekeeper prompt — but it means you are trusting the checksum chain above rather than Apple's notarization.

What stands in for notarization here:

- every release publishes its **SHA-256** in a manifest that lives in this repo, versioned with the code that produced it,
- the installer, the Homebrew cask, and the in-app updater **all refuse** an artifact that doesn't match it,
- the entire source is here to read, and you can [build it yourself](#building-from-source).

If you downloaded the `.dmg` by hand and macOS blocks it ("Apple cannot check it for malicious software"), verify the checksum as shown above, then clear the flag yourself:

```bash
xattr -dr com.apple.quarantine /Applications/Lanternhex.app
```

If that tradeoff isn't acceptable for your environment, build from source.

---

## Lanternhex setup and safety kit: US$29, once

**One year of email help included**

Lanternhex is free and open source. Every feature it has today stays free.

The kit is for one person, with email help for one year:

- **At once:** a guide and three access roles.
- **By email:** answers within three working days.

AI tools helped build the app and kit and draft answers. No answer goes out that I have not approved. Apple has not checked the app. Full refund within 30 days. Never send secrets or cluster files.

The kit will be on sale here soon.

---

## Requirements

- macOS **14 (Sonoma) or later** — uses SwiftUI's `@Observable` and Swift concurrency
- A working `~/.kube/config` with at least one context
- No cluster-wide rights: a login that may work in only one namespace connects there, to the namespace of its context. A list it may not read says so
- `kubectl` if you want port-forwarding or a shell in a pod (Lanternhex looks in `/usr/local/bin`, `/opt/homebrew/bin`, `/usr/bin`, `~/.local/bin` and `~/bin`, then in the `PATH` it was started with)

Lanternhex reads kubeconfig directly — token auth, client certificates, and `exec` credential plugins (e.g. AWS IAM Authenticator, `gke-gcloud-auth-plugin`) all work. `KUBECONFIG` is honoured, including a colon-separated list, which is merged the way kubectl merges it — but only if it is set for the app itself. A `KUBECONFIG` set in your shell profile is not seen when you open Lanternhex from the Dock, Finder or Spotlight; it then reads `~/.kube/config`. To use yours, start the app from Terminal: `KUBECONFIG=/path/to/config /Applications/Lanternhex.app/Contents/MacOS/k8secret`. A login helper named without a path is looked for in `/usr/local/bin`, `/opt/homebrew/bin`, `/usr/bin`, `~/.local/bin` and `~/bin`, then in the `PATH` the app was started with. `kubectl`, when the app starts it for a port-forward or a shell, gets the same folders, after those of its own `PATH`. If yours lies elsewhere, such as inside a `google-cloud-sdk` folder, start the app from Terminal or write the full path in your kubeconfig. Certificates and keys are read whether they're inline (`-data`) or file paths, and EC keys are supported as well as RSA — which covers what k3s, colima, kind and kubeadm write.

Two settings for clusters that are not reached directly are used as well:

- **`proxy-url`**, with an `http://` or `https://` proxy. Everything the app asks that cluster goes through it. If the proxy fails, the app shows the error and does not connect directly. The cluster's certificate is checked in full through the proxy, and your token and client certificate go to the cluster only. Not supported: `socks5` proxies, and clusters on this Mac or with a plain `http://` address, because macOS would go past the proxy for those. The app then refuses and says why.
- **`tls-server-name`**: the certificate must be valid for that name instead of the address. One limit: macOS still names the address, not this name, when the connection starts. A server that picks its certificate by that name may show another one, and is then refused, although `kubectl` connects.

Client-certificate clusters need a keychain, because macOS will only present a certificate from a keychain-resident key. Lanternhex never touches your login keychain: it creates a throwaway keychain in the temp directory, with a random name and password, that is never added to your keychain search list and is deleted when the app quits. **You are never asked for a keychain password.**

---

## Building from source

```bash
git clone https://github.com/jai-bhardwaj/lanternhex.git
cd lanternhex/macos
swift build -c release
swift test          # unit tests
```

To make a complete app from it:

```bash
APP="$HOME/Applications/Lanternhex.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/K8Secret" "$APP/Contents/MacOS/k8secret"
sed -e 's/__VERSION__/0.7.4/g' -e 's/__NAME__/Lanternhex/g' release/Info.plist.template > "$APP/Contents/Info.plist"
cp release/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
```

A complete release pipeline (DMG creation, version bump, GitHub release upload via `gh` CLI) is in [`macos/release/publish.sh`](macos/release/publish.sh). The public installer + manifest live at the repo root in [`release/`](release/) so they're shared across future platforms.

---

## Auto-updates

Lanternhex checks `latest.json` on launch and shows an in-app banner when a new version is available. Updates apply with a single click — the app downloads the DMG, verifies it, swaps the app in `/Applications`, and relaunches. A copy that was updated from 0.7.2 or older keeps its old file name, `K8Secret.app`; use that name in the commands on this page.

Before anything is mounted or installed, the updater:

1. requires the download URL to be **HTTPS and a release file of this project** on github.com, `jai-bhardwaj/lanternhex` or its old address `jai-bhardwaj/k8secret` (the manifest is remote data, so its `url` is treated as untrusted input),
2. requires the manifest to publish a **SHA-256**, and refuses the update if it's missing,
3. **verifies the downloaded DMG against that digest** and aborts on any mismatch.

There is no setting to switch update checks off yet. If you build from source, set `updateManifestURL` to `""` in `macos/Sources/K8Secret/AppConstants.swift`; the app then checks nothing and says "Invalid update URL" at each start.

---

## Project layout

```
macos/                          # the macOS app (the current product)
├── Package.swift               # SwiftPM manifest
├── Tests/K8SecretTests/        # unit tests (swift test)
├── Sources/K8Secret/
│   ├── K8SecretApp.swift       # @main entry, scene config
│   ├── Models/
│   │   ├── K8sClient.swift     # direct K8s API client (URLSession + TLS)
│   │   ├── KubeConfig.swift    # kubeconfig parsing
│   │   ├── PortForwardManager.swift
│   │   ├── UpdateChecker.swift
│   │   └── YAMLParser.swift
│   ├── ViewModels/
│   │   ├── AppState.swift      # @Observable root state
│   │   └── LogStreamState.swift
│   └── Views/                  # SwiftUI views per resource type
├── dmg/                        # DMG packaging assets
└── release/
    └── publish.sh              # build + sign + create GitHub release

release/                        # platform-agnostic installer + manifest
├── install.sh                  # public install one-liner
└── latest.json                 # current-version manifest (served via raw.githubusercontent)
```

The repo also contains an older Go/Wails prototype at the root and in `desktop/`, `internal/` — kept around for reference, not actively maintained.

---

## Privacy

Lanternhex runs entirely on your machine. The only outbound network calls are:

1. **Your Kubernetes API servers** (whatever's in your kubeconfig), through the proxy it names, if any
2. **`raw.githubusercontent.com`** — to check for app updates (one small JSON fetch on launch)
3. **`github.com`** — to download new versions when one is available

No telemetry, no analytics, no crash reporting. Lanternhex itself sends secrets only to your own clusters.

What your clusters answer is **not saved to disk** — from 0.7.2 on. Version 0.7.1 and older saved it unencrypted: secrets and login tokens in `~/Library/Caches/com.sujalsharma.k8secret`, and any cookies in `~/Library/HTTPStorages`. 0.7.2 deletes both every time it starts. If you no longer use the app, delete them yourself:

```bash
rm -rf ~/Library/Caches/com.sujalsharma.k8secret \
       ~/Library/HTTPStorages/com.sujalsharma.k8secret \
       ~/Library/HTTPStorages/com.sujalsharma.k8secret.binarycookies
```

A `.env` file you export is plain text on disk, readable by your user account only.

## Security

- **TLS is verified, and fails closed.** The API server's certificate is evaluated against the CA in your kubeconfig, with hostname verification on. If the chain doesn't validate, the connection is refused rather than downgraded. The only way to skip verification is to set `insecure-skip-tls-verify: true` on that cluster yourself.
- **Plain HTTP works on this Mac only.** `http://localhost` and `127.0.0.1` are allowed, so `kubectl proxy` still works. For any other `http://` server the app refuses to connect, and it does not follow a redirect to one. The app does this check itself: Apple's App Transport Security is off, because it rejects the long-lived certificates many clusters use.
- **Client keys stay private.** When a kubeconfig uses client-certificate auth, the key is staged in a `0700` directory with `0600` files and a single-use passphrase passed via the environment, never via `argv`.
- **Credential plugins are cached.** `exec` credentials (EKS, GKE, AKS) are reused until just before they expire instead of being re-fetched on every request.

### Known faults

- Text you select by hand and copy with ⌘C is an ordinary macOS copy: it is not cleared, and it can reach your other Apple devices through Universal Clipboard. Use the copy button for secret values.
- The app is ad-hoc signed and **not notarized**, and the release manifest is not signed: the checksum protects against a damaged or swapped download, not against someone who can change this repo.
- Buttons that your login may not use, such as "Run now", are not greyed out. The cluster refuses, nothing changes, and you see an error.
- Secret values are held in memory as ordinary Swift strings, so they can reach swap.

---

## Trademarks

Kubernetes® is a registered trademark of The Linux Foundation in the United States and other countries. Lanternhex is an independent product. It is not made, endorsed or supported by The Linux Foundation, the CNCF or the Kubernetes project.

---

## License

MIT — see [LICENSE](LICENSE).
