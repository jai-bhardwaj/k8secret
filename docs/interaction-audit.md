# K8Secret interaction audit (0.7.1)

This audit covers every interaction in the macOS app. It is built in two steps:

1. **Inventory.** Every `Button`, shortcut, key handler, hover, context menu, sheet, panel, text field, toggle, picker, menu command, clipboard write and window open found in the source.
2. **Checks.** Each finding is checked in the code. The important ones are also tried in the running app against a local cluster.

Each interaction is compared with the app that does it best. Status:

- **Fixed**: changed in this pass.
- **OK**: already right.
- **Later**: noted, not changed.

## The rules the app follows now

| Rule | What it means |
|---|---|
| Names | Names wrap onto a second line, breaking at hyphens. Past two lines they are cut in the middle. The full name shows on hover, and in full (selectable) in the detail header. |
| Rows | Line 1 holds the name and state. Line 2 starts with the namespace, then the data. A row never changes height on its own. |
| Selection and hover | Selected uses the hue pill with the theme ring; hover uses the soft wash. The sidebar (expanded and collapsed) and the lists all use the same look. Nothing jumps on hover. |
| Buttons | Primary pill for the main action. Soft pill for secondary actions. Chip for small inline actions in rows. Icon button (with a tooltip and VoiceOver label) for icon-only actions. Every style dims when disabled. No grey system buttons on the canvas. |
| Panels and sheets | Every panel and sheet wears the window's gradient. Esc closes or cancels. Return does the default action. |
| Dialogs | The filled button is the one Return presses. In destructive dialogs that is Cancel. |
| Return | Return never reaches a control outside the field or panel you are in. |
| Search fields | ⌘F focuses the search. Esc clears it first, then leaves the field. |
| Motion | `stateChange` 0.15 s, `listChange` 0.22 s, `panel` 0.25 s, `progress` 0.5 s. Reduce Motion turns all motion off. |
| Background work | Polls redraw only when the data changed, and show no spinner. A refresh you ask for shows one. |
| Copying | All copies go through `SecretPasteboard`. Secrets are hidden from clipboard history and cleared after 45 s. |
| Words | "Cluster", not "context", in the UI. "Live Tail" for live logs everywhere. "Apply…" for a write that confirms. |

## Inventory and status, by area

### App menus and global shortcuts — best in class: Finder, Mail

| Interaction | Shortcut | Status |
|---|---|---|
| About, Check for Updates | — | OK. The update sheet now opens in one window only (phase 4). |
| New Window… (cluster chooser) | ⌘N | OK |
| New Window with Current Context | ⇧⌘N | **Fixed.** It opened the cluster any window used last. It now opens the front window's cluster. |
| Settings… | ⌘, | OK. **Fixed:** Esc now closes Settings. |
| Toggle Sidebar | ⌘\ | OK |
| Go to Overview … Events | ⌘1–⌘9 | **Fixed.** Pressing it on the screen you are already on cleared the selection and filter. It now does nothing. |
| Jump to Resource… | ⌘K | OK |
| Refresh | ⌘R | OK. Detail headers now use the same icon and say "Refresh (⌘R)". |
| Choose Namespace… | — | Later. Give it a shortcut. |
| Switch Cluster…, jump to cluster 1–9 | ⌃⌘K, ⌃⌘1–9 | OK |

### Toolbar — best in class: Xcode, Arc

| Interaction | Status |
|---|---|
| Sidebar button, cluster pill, namespace pill, search pill, gear | OK. The switcher hangs under the cluster pill. |

### Sidebar — best in class: Finder, Xcode navigator

| Interaction | Status |
|---|---|
| Click a row or chip; ⌘\ | OK |
| Hover a collapsed chip | **Fixed.** A glass card with the name and count appears beside the icon. Before, there was a slow system tooltip, or a card over the toolbar. |
| Selected and hovered chip look | **Fixed.** Now matches the expanded rows. No more scale-and-lift. |
| Flyout (narrow windows) | OK. It opens only with ⌘\, never on hover. |
| Stop a port forward (✕ on the chip) | OK, has a tooltip. Later: an undo toast. |

### Overview — best in class: Vercel and Datadog status pages

| Interaction | Status |
|---|---|
| Refresh button, "Updated X ago" | OK |
| Stat cards | **Fixed.** One height and one grid, with one-line labels ("5 / 6 ready"). Deployments, Pods and Namespaces open their list. |
| Needs attention rows | **Fixed.** Pods restarted weeks ago are no longer listed; only restarts in the last hour count. |
| Row button "Live Tail" | **Fixed.** It was labelled "Logs". Checked live: it streams only the deployment's own pods. |
| Row button "Restart" | OK. Checked live: the confirm names the namespace and `restartedAt` changed on the cluster. |
| Top CPU rows | OK |

### Lists (Deployments, Pods, CronJobs, Services, Ingresses, Secrets, ConfigMaps) — best in class: Finder, Linear

| Interaction | Status |
|---|---|
| Click a row, ↑/↓ | OK |
| ⌘F filter, Esc to clear | **Fixed.** This shortcut is new. It is turned off while a panel is open, so ⌘F inside the YAML editor stays the editor's own find. |
| Long names | **Fixed.** See "Names" above. |
| Namespace badge | **Fixed.** It moved to line 2 (or under the name), so it no longer squeezes the name. |
| Rolling deployment row | **Fixed.** The progress bar overlays the row's edge, so the row no longer grows. |
| Favourite star (hover, right-click) | OK. Later: a shortcut to pin the selected row. |
| Pods "Show all" (unhealthy filter) | OK |
| ConfigMaps "+ New" | OK. **Fixed:** Return now creates. |
| Events "Warnings only" | OK |

### Detail panes — best in class: Lens

| Interaction | Status |
|---|---|
| Tabs | OK. Later: keyboard tab switching (⌃Tab). |
| Deployment: Restart, Stop, Live Tail | **Fixed.** Live Tail matched pods by name prefix, so "api" took "api-gateway"'s pods. It now matches by owner from a fresh read, and uses the same button as Pods. |
| Deployment: replica field, −/+, Apply | **Fixed.** Apply held Return for the whole window, so Return in any filter or search could scale the deployment. Checked live: Return in the filter left replicas at 1. The help text now matches the real confirm rule. |
| Pod: Shell, Delete, logs (container, range, filter, Follow, Live Tail, copy) | OK. **Fixed:** Esc clears the log filter. |
| Service: Port Forward, open, stop, retry, copy IP, endpoints | **Fixed.** The grey mini buttons became chips and icon buttons. The stop and copy buttons got VoiceOver labels and tooltips. |
| Ingress: link to the backing service | **Fixed.** It matched by name only, which could open a same-named service in another namespace. It is now scoped to the ingress's namespace, and says so if the service isn't in view. |
| CronJob: Suspend, Resume, Run now | OK. Run now now dims when disabled. |

### Secrets — best in class: 1Password

| Interaction | Status |
|---|---|
| Reveal (eye only; hides after 30 s) | OK (phase 4). Checked live. |
| Copy (hidden from history; clears after 45 s) | OK |
| Edit, Add (⌥⌘N), stage-delete, undo | OK. **Fixed:** the sheets now use the window's gradient and pill buttons. |
| Discard staged changes | **Fixed.** It threw away every staged edit with no confirm and no undo. It now asks, with Cancel as the default. Checked live. |
| Apply… | OK. It confirms, and is destructive only when keys are deleted. |
| Import / Export .env | OK. **Fixed:** the Import tooltip claimed it reads a file; it is paste-only. |
| Key search | OK. **Fixed:** Esc now clears it. |

### ConfigMaps — best in class: Lens

| Interaction | Status |
|---|---|
| Add Key | **Fixed.** It wrote straight to the cluster and silently overwrote an existing key. It now refuses an existing key and says to edit it from its row. The sheet has Esc and Return. |
| Edit value (sheet) | **Fixed.** Added Esc and Return, the window's gradient, and pill buttons. |
| Delete key, copy, Export .env | OK. The buttons and wording now match Secrets ("Add Key", ⌥⌘N, tooltips). |

### YAML — best in class: GitHub (view), Xcode (edit)

| Interaction | Status |
|---|---|
| YAML tab: Copy, Edit | **Fixed.** Short manifests floated in the middle of the pane; they now start at the top left. |
| Editor: typing | **Fixed.** No colours before, because it was SwiftUI's TextEditor on a String. It now colours as you type, with no smart quotes. |
| Editor: Esc, Close, discard guard, failed Apply keeps the text | OK (phase 1). Checked live. |
| Diff before Apply; hide managedFields; decode base64 | Later |

### Panels, dialogs, toasts — best in class: macOS alerts (HIG), Linear toasts

| Interaction | Status |
|---|---|
| Confirm dialog default button | **Fixed.** In destructive dialogs, Cancel now looks like the default (Return presses it). Checked live. |
| Error toasts stay until closed; VoiceOver reads them | OK (phase 4). Checked live. Later: Esc to dismiss. |
| Scrim click closes the panel | OK |
| Disabled buttons | **Fixed.** No pill style ever read `isEnabled`, so disabled Apply, Run now, Export and Shell looked live. |
| Icon-button hover | **Fixed.** The hover state sat on the ButtonStyle and often never showed. |

### Cluster switcher, namespace menu, palette, Launcher — best in class: Raycast, Arc

| Interaction | Status |
|---|---|
| Switcher and Launcher with 4 or fewer clusters | **Fixed.** ↑/↓ moved an invisible highlight and Return did nothing. The highlight now shows and Return picks. Checked live. |
| Switcher Esc during the tour | **Fixed.** Esc there now ends the tour rather than closing the panel under it. The tour opens the switcher at the toolbar pill. |
| Namespace menu filter, ↑/↓, Return | OK |
| Palette | OK. **Fixed:** it now says "Switch cluster →", with its own icon (it shared Refresh's). |

### Live Tail window — best in class: Console.app, Datadog Live Tail

| Interaction | Status |
|---|---|
| Follow, scroll up to pause, Jump to bottom | **Fixed.** It never followed, and the jump went to the top. Checked live. |
| Search | **Fixed.** Added ⌘F and Esc to clear. |
| Level pills, wrap, copy, clear, pause | OK. **Fixed:** VoiceOver labels on wrap and pause. |

### Settings, Update, Welcome, Tour, Disconnected

| Interaction | Status |
|---|---|
| Settings (tint, appearance, feedback, tour) | **Fixed:** Esc now closes it. |
| Update banner ✕ and error ✕ | **Fixed:** they now have tooltips and VoiceOver labels. |
| Welcome copy | **Fixed.** It said the switcher is in the status bar; it now points to the toolbar pill and ⌃⌘K. |
| Tour: Esc, Back, Next | OK (phase 4) |
| Disconnected: Retry | **Fixed:** Return now retries. |

## Cleanup for developers

Removed code nothing used:

- `ExportSheet` (60 lines), `exportAsEnv`, `exportAsJSON`
- Four unused status-bar helpers
- Unused icon and colour helpers in the deployment and service views
- The `newKeyName` and `newKeyValue` state

The five places that wrote to the clipboard directly now go through `SecretPasteboard.copyPlain`.

## Left for later

- Two `.env` quoting functions exist: `EnvExport.quote` (used) and `AppState.envQuoted` (tested, unused). They differ on `$`. Merging them changes exported files, so it needs its own decision.
- Keyboard routes for detail tabs, pinning a favourite, and the namespace menu.
- An undo toast after stopping a port forward. A confirm for "Stop All", which covers every cluster.
- Deployment CPU and memory read from the Pods screen's data ("no usage").
- YAML diff before Apply.
