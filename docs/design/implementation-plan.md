# Implementation plan: moving the app to the new design system

Status: **plan for review**. No app code changes until the design is approved.

The spec is [`design-system.md`](design-system.md), and the screens are in [`mockups/`](mockups/index.html). Paths below are relative to `macos/Sources/K8Secret/` unless they start with `macos/`.

## Ground rules

- **Behaviour doesn't change.** Each step is visual only. Every rule in [`docs/interaction-audit.md`](../interaction-audit.md) (keys, Esc/Return, default button, name wrapping, one tooltip, Reduce Motion, clipboard handling) must still pass after each step. Anything marked *proposed* in the spec is a separate PR with its own approval.
- **Each step ships on its own.** It builds, passes `swift test`, and leaves the app usable. No step leaves a mix that looks broken. Where old and new have to live side by side, the new token reads the old name until the screen moves.
- **Tokens first, then components, then screens.** Once tokens and components are in, the screen steps are mostly deleting styling code.
- Each step gets its own PR, with before/after screenshots of the screens it touches (light and dark, staging and production) taken from the UI test hooks (`K8SECRET_UITEST_*`).

## Step 0: Guard rails (tests only)

| Change | Files |
|---|---|
| Replace the canvas-based contrast test with one against the new surfaces: every text and state token on `bg.base`, `bg.raised`, `bg.overlay` and `bg.chrome`, ≥ 4.5:1 in both schemes; white on `accent.fill` and `danger.fill` ≥ 4.5:1. Mark it expected-failure until step 1 lands. | `macos/Tests/K8SecretTests/ContrastTests.swift` |
| Extend the token test: no `Color(hex:)` or `.opacity(` literals outside `Theme.swift` and `Tokens.swift` (allow-list the current offenders and shrink the list each step). | `macos/Tests/K8SecretTests/ThemeTokenTests.swift` |
| Add a test that cluster tints migrate (`ocean → blue`, `rose → red + production`). | new `macos/Tests/K8SecretTests/ClusterIdentityTests.swift` |

## Step 1: Tokens (one PR, small diff, large visual change)

Add the new tokens and point the old names at them, so every existing view picks up the new palette without being edited.

| Change | Files |
|---|---|
| New `Tokens.swift`: `Surface` (chrome, base, raised, overlay, inset), `Fill` (hover, selected, pressed), `Line` (subtle, normal, strong), `Ink` (t1–t4), `Accent` (text, fill, soft, ring), `State` (ok, warn, bad, info + soft, dangerFill), `Metric` (cpu, memory), `Syntax`, `Radius` (xs 4, sm 6, md 10, lg 14), `Space` (the 4 pt scale), `Elevation` (shadow + ring per level), `TypeScale` (title, heading, section, label, body, small, caption, stat, mono). Values exactly as in design-system.md §2–4. | new `Views/Tokens.swift` |
| `Theme.text/text2/text3 → Ink.t1/t2/t3`; `raised → Surface.raised`; `inset → Surface.inset`; `line/lineStrong → Line.*`; `ok/warn/bad → State.*`; `accent → Accent.text`; `selRow → Fill.selected`; `cpu/memory → Metric.*`. The scheme-resolved helpers (`raised(_:)`, `ok(_:)` …) resolve the new values. | `Views/Theme.swift` |
| `CanvasBackground` draws flat `Surface.chrome` (keep the type so call sites compile; delete it in step 5). `ModuleWashView` returns `EmptyView`. | `Views/Theme.swift`, `Views/ContentView.swift` (ModuleWashView) |
| `PopGlass`, `FloatGlass` and `FloatGlassShape` become opaque `Surface.overlay` + an elevation-2/3 ring and shadow. `LiveMaterial` is no longer used by them. | `Views/Theme.swift` |
| `Motion`: `stateChange` 0.12, `listChange` 0.18, `panel` 0.20 (expo-out in, ease-in 0.14 out), `progress` 0.5. `Theme.easeOut` becomes the same expo curve at 0.12. `Theme.spring` becomes `easeOut` (no springs on fills). | `Views/Motion.swift`, `Views/Theme.swift` |
| Turn the step 0 contrast test on. | `macos/Tests/K8SecretTests/ContrastTests.swift` |

Risk: on its own this step will look half-done (pills on flat grey). Ship it to a beta channel, or merge steps 1 and 2 if beta isn't available.

## Step 2: Cluster identity and production

| Change | Files |
|---|---|
| Replace `ClusterTint` (ocean, violet, mint, amber, rose) with `ClusterColour` (graphite, blue, violet, teal, green, amber, orange, red) plus `isProduction: Bool`. Store under the new keys `cluster.colour.<ctx>` and `cluster.production.<ctx>`. Read the old `clusterTint.<ctx>` once and migrate it (`rose` → red + production). | `Views/Theme.swift`, `ViewModels/AppState.swift` (`clusterTint`, `loadClusterTint`, `setClusterTint` ~l.34, 721–729) |
| The `clusterAccent` environment value always provides `Accent.text`; add a `clusterIdentity` environment value (colour + production) for the strip, dots and `PROD` tag. | `Views/Theme.swift` (`ClusterAccentKey`), `Views/ContentView.swift`, `Views/LogStreamWindow.swift` (l.11–24) |
| New `ClusterStrip` view: a 2 pt bar at the window top, striped for production. New `ProdTag`. | `Views/SharedComponents.swift`, `Views/ContentView.swift`, `Views/LogStreamWindow.swift` |

## Step 3: Components

One PR per row, in this order. Each one replaces the implementation behind an existing name, so call sites don't change unless noted.

| # | Component | Change | Files |
|---|---|---|---|
| 3a | Buttons | `PrimaryPill` → primary (accent fill, r6, 28 pt). `SoftPill` → secondary. `DangerPill` → danger soft. New `GhostButton` and `DangerFillButton`. `ChipButton` → chip (22 pt, r5). `IconButtonStyle` → 28 pt with a `.toggled` variant. Each style reads `isEnabled` (keep the audit fix) and draws a focus ring. Optional trailing `KeyCap`. | `Views/Theme.swift`, `Views/ContentView.swift` (`SoftDangerPill`, `DangerAwarePill` l.1512–1555 collapse into these) |
| 3b | Key caps | New `KeyCap` / `KeyCaps("⌘","K")`, used by tooltips, buttons, menus and the sidebar. | `Views/SharedComponents.swift`, `Views/Tooltip.swift` |
| 3c | Tags | `StatusPill` → tag (r4, 20 pt, soft fill, dot pulses only when `pulses`). `NamespaceBadge` → plain mono `text.3` (no box). `MetricChip` → tag `mono`. | `Views/SharedComponents.swift` |
| 3d | Inputs | `FilterField`: inset well, r6, ⌘F key cap while empty, accent focus halo; keep the Esc and ⌘F logic as is. `SegmentedPills` → segmented (no matched-geometry slide). New `ToggleSwitch` style (accent / danger). | `Views/SharedComponents.swift`, `Views/Theme.swift` |
| 3e | Rows | `VNextRow`: rest / hover / selected / selected+focused (accent soft + 2 pt bar); read list focus from `@FocusState` in `vnextKeyboardSelection`. `RolloutBanner` progress stays an overlay. The favourite star appears on hover. | `Views/SharedComponents.swift` (`VNextRow`, `FavouriteRow`, `vnextKeyboardSelection`, `RolloutBanner`) |
| 3f | List chrome | `PaneHeader` → 48 pt, 14 pt title, scope button. `ListColumnHeader` → 26 pt caption. New `ListFooter`. | `Views/SharedComponents.swift` |
| 3g | Cards and panels | `StatCard` → r10, hairline, 76 pt, optional `Sparkline`. New `Panel` and `KVGrid`. `KVDetailRow` moves into `KVGrid`. | `Views/SharedComponents.swift` |
| 3h | Tabs | `UnderlineTabBar` → 34 pt, 2 pt accent underline, optional count badge. | `Views/SharedComponents.swift` |
| 3i | Detail header | `DetailBreadcrumb` + name + meta line + actions in one `DetailHeader`. `fullName()` stays selectable. | `Views/SharedComponents.swift` |
| 3j | Overlays | New `Modal` (r14, elevation 3, header/footer slots) and `Popover` (r10, elevation 2). `scrim` colours from the tokens. | `Views/ContentView.swift` (scrim and overlay ZStacks l.80–200), `Views/Theme.swift` |
| 3k | Tooltip | Dark chip in both themes, r6, 26 pt, key caps. Timing unchanged (500 ms, 600 ms warm window). | `Views/Tooltip.swift` |
| 3l | Toast | 360 pt, r10, icon/title/message/chips/✕; success auto-dismisses after 4 s. | `Views/ContentView.swift` (`ToastView` l.1629) |
| 3m | States | `EmptyPane` → glyph tile + title + one line + ≤ 2 buttons. New `SkeletonRows`. Error variant. | `Views/SharedComponents.swift`, `Views/DisconnectedView.swift` |
| 3n | Code well | Shared `CodeWell` (gutter, syntax colours from `Syntax`, changed-line marker) for the YAML viewer, the YAML editor and ConfigMap values. | `Views/ResourceYAMLView.swift`, `Views/YAMLEditorView.swift`, `Views/ConfigMapViews.swift` |

## Step 4: Screens

Each screen PR swaps in the step 3 components, removes local styling, and matches the mockup. Do them in order of traffic, so the most-used screens are checked first.

| # | Screen | Files | Mockup |
|---|---|---|---|
| 4a | Window chrome: titlebar pills (cluster / namespace path, search pill), the inset content panel, the status bar | `Views/ContentView.swift` (`TitlebarPill`, `ClusterScopeButton`, `NamespaceScopeButton` l.832–940, main layout l.570–600), `Views/StatusBarView.swift`, `Views/Theme.swift` (`ToolbarGeometry` unchanged) | all |
| 4b | Sidebar: monochrome SF Symbols, 28 pt rows, shortcut-on-hover, the rail and its hover card, port forwards footer | `Views/VNextSidebar.swift` (remove `DimensionalIcon` and its shapes, l.3–216; restyle `ExpandedNavRow`, `CollapsedChip`, `RailHoverCard`, `PortForwardsFooter`, `PortForwardChip`) | 02 |
| 4c | Overview | `Views/OverviewView.swift` (health sentence and bar replace the ring; stat grid; Needs attention; Top CPU; Recent warnings) | 01 |
| 4d | Deployments | `Views/DeploymentsListView.swift`, `Views/DeploymentDetailView.swift` (replica stepper in the header, ⋯ menu) | 02 |
| 4e | Pods and the Logs tab | `Views/PodsListView.swift`, `Views/PodDetailView.swift` | 03 |
| 4f | Live Tail window | `Views/LogStreamWindow.swift` (titlebar, toolbar, level chips, pod hues, pause pill, status bar) | 03 |
| 4g | Secrets | `Views/SecretsListView.swift`, `Views/SecretDetailView.swift` (key table, reveal countdown, staged rows and staged bar, Add/Edit sheets), `Views/BulkImportSheet.swift`, `Views/EnvExport.swift` | 04 |
| 4h | ConfigMaps | `Views/ConfigMapViews.swift` | 05 |
| 4i | Services, Ingresses, CronJobs, Events | `Views/ServicesListView.swift`, `Views/ServiceDetailView.swift`, `Views/IngressViews.swift`, `Views/CronJobViews.swift`, `Views/EventsFeedView.swift` | patterns from 02 and 05 |
| 4j | Palette, switcher, namespace menu, Launcher | `Views/CommandPalette.swift`, `Views/ContentView.swift` (`NamespaceMenuPanel`, `ClusterSwitcherPanel` l.943–1437), `Views/LauncherView.swift` | 06 |
| 4k | Dialogs and YAML editor | `Views/ContentView.swift` (`ConfirmDialogView` l.1439: tone tile, target box, change list, prod line; keep the shortcut and first-responder logic as is), `Views/YAMLEditorView.swift`, `ViewModels/AppState.swift` (`ConfirmAction` gains optional `target` and `changes` fields; display only) | 08, 04 |
| 4l | Settings | `Views/SettingsView.swift` (sheet with sidebar; Clusters pane with colour + production; General; Keyboard reference; About), `Views/UpdateView.swift` | 07 |
| 4m | Boot, Welcome, Tour, Disconnected | `Views/BootView.swift`, `Views/WelcomeView.swift`, `Views/GuidedTourView.swift`, `Views/DisconnectedView.swift` | — |

## Step 5: Cleanup

| Change | Files |
|---|---|
| Delete `canvasStops`, `CanvasBackground`, `moduleHue`, `ModuleWashView`, the glass modifiers (if unused), `LiveMaterial` (if unused) and the old `ClusterTint`. Remove the allow-list from `ThemeTokenTests`. | `Views/Theme.swift`, `Views/ContentView.swift`, `macos/Tests/K8SecretTests/ThemeTokenTests.swift`, `macos/Tests/K8SecretTests/VNextTests.swift` |
| Update the screenshots and the README. | `docs/screenshots/*`, `README.md` |
| Re-run the interaction audit end to end on a local cluster and record the result. | `docs/interaction-audit.md` |

## Proposed behaviour, separate PRs after approval

None of these is part of the restyle. Each needs its own yes.

1. ⌘↵ applies in the YAML editor.
2. ⌃Tab / ⌃⇧Tab switches detail tabs.
3. Esc dismisses the newest toast.
4. An undo toast after stopping a port forward.
5. A per-cluster Read-only switch.
6. Settings for reveal duration, clipboard clear time and automatic update checks.
7. A one-time "mark as production?" prompt for contexts named `*prod*`.
8. A YAML diff before Apply.

## Rough size

Step 1–2: about 2 days. Step 3: about 4 days. Step 4: about 6–8 days (Secrets, Live Tail and ContentView's overlays are the big ones). Step 5: about 1 day. Each step is independently reviewable and revertable.
