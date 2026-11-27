# Design specification

Cupo should feel like an app Apple could have shipped with macOS 26: quiet, legible and built from the system’s own parts. The numbers are the content; everything else stays out of their way. This document describes the interface as it is built. The rules that decide what a view shows are pure functions in `Sources/CupoUI` and `Sources/CupoCore/Presentation`, and the tests cover those functions.

## 1. Principles

1. **Use the system’s containers.** `NavigationSplitView`, the unified toolbar, `Form` with `.formStyle(.grouped)`, the `Settings` scene, `MenuBarExtra` with `.menuBarExtraStyle(.window)`, sheets, `confirmationDialog` and `ContentUnavailableView`. macOS 26 gives them Liquid Glass on its own. Do not imitate glass with custom blurs or translucent rectangles, and do not put `.glassEffect()` on content.
2. **Semantic colours only.** `.primary`, `.secondary`, `.tertiary`, `.quaternary`, `Color(nsColor: .controlBackgroundColor)`, `Color(nsColor: .separatorColor)` and the system palette (`.green`, `.yellow`, `.orange`, `.red`). No hard-coded black, white or grey for text or surfaces, so that the app is right in light mode, dark mode and Increase Contrast.
3. **One answer per glance.** For every window, the user sees without reading how much is left, and reading one line tells when it resets. A window that has no current reading gives no answer at all: it shows an em dash and its note (section 2).
4. **Colour means severity, nothing else.** In the used display mode, gauges take their colour from `Severity(usedFraction:)`. In the remaining display mode, the gauge and its numeral are green while any share is left and red at 0% left, so the ring or bar answers the same question as the number it frames. Text otherwise stays `.primary` or `.secondary`.
5. **Calm motion.** Motion answers something a person did or a value that changed, and it is small (section 9). Nothing loops, except the refresh arrow while a refresh runs. With Reduce Motion on, only opacity changes.
6. **Every control is reachable from the keyboard and described to VoiceOver.**

## 2. Tokens

| Token | Value |
| --- | --- |
| Spacing | 4 · 8 · 12 · 16 · 20 · 24 |
| Card corner radius | 16, `.continuous` |
| Inset corner radius | 12, `.continuous`, for rows and highlights |
| Card padding | 16 |
| Grid gutter | 16 |
| Card fill | `Color(nsColor: .controlBackgroundColor)` |
| Card stroke | `Color(nsColor: .separatorColor)`, 0.5 pt |
| Card shadow | black 8% opacity, radius 6, y 2 (radius 10 while the pointer is over the card) |
| Numerals | `.system(size:, weight: .semibold, design: .rounded)` with `.monospacedDigit()` |
| Countdowns | `.monospacedDigit()` |
| Disabled card | 55% opacity |
| Disabled window gauge | 40% opacity, with a `.secondary` stroke instead of a severity colour |
| Disabled control | 40% opacity (icon buttons) |

Severity colours (`SeverityStyle.color(for:)`): normal → `.green`, elevated → `.yellow`, warning → `.orange`, critical → `.red`, exhausted → `.red`. The thresholds are 60%, 80%, 90% and 99.5% used. A gauge without a colour of its own (the component gallery) keeps a `.quaternary` track.

A gauge draws the share of its display mode. In the used display mode it is the **used** part, in the severity colour over a neutral track: an empty ring means nothing is used, and a full red ring means the limit is reached. In the remaining display mode it is the share **left**, in green over a neutral track, so the arc follows the percentage: 100% left fills the ring, and 20% left fills a fifth of it. At 0% left the ring is empty and its track is painted red, so the exhausted state reads from the ring itself. The numeral follows the display mode (`settings.displayMode`): "78%" with the caption "left", or "22%" with the caption "used". It always comes from `PercentFormatter.headline(for:mode:)`. In the remaining display mode the numeral is green while any share is left and red at 0% left (`WindowPresentation.headlineColor`); otherwise it keeps the primary colour. The ring or bar follows the same rule through `WindowPresentation.gaugeFraction` and `gaugeColor`, which the cards, the rows and the detail panel pass to `UsageRing` and `UsageBar`. A disabled window has no meaningful number, so its headline is an em dash with no caption, and a dimmed "100% left" is never mistaken for live data.

**Windows without a current reading.** A hand-maintained window whose usage has not been entered (its note is "Not entered yet") or whose period has ended since its last entry ("Not updated since the last reset") has no number. Its headline is an em dash with no caption. Its ring or bar is an empty neutral track with no severity colour. Its note is the secondary line, and its reset countdown is shown when the reset time is known. Such a window ranks, colours, forecasts and notifies nothing, as a disabled window does. Accessibility says what is known, for example "5-hour window, not entered yet, resets in 2 hours", never "0 percent".

**Token figures.** A window that the logs on this Mac count shows its figures beneath the reset line, in the secondary style: "≈ 2.5M tokens left · 14.2M used on this Mac". The "≈" is dropped when the remainder is exact, as for an OpenCode budget: "700k tokens left · 4.3M used on this Mac". Without a remainder the line reads "14.2M tokens used on this Mac". The line is omitted for a disabled window and for a window without a current reading. Every view builds the sentence with `TokenSummary.line(for:)`, and VoiceOver reads it after the window’s own sentence.

**Dates and times.** Every date or clock time shown to the user is formatted with `model.settings.displayLocale`. It is the system locale with the user’s clock preference applied (`settings.clockFormat`: follow the system, 12-hour with AM/PM, or 24-hour). Reset times are written by `ResetDescriber`, which takes the day and month names in English and the clock time in the hour cycle of that locale. The same rule applies to chart axes and to notification text. A view never formats a date with `Locale.current` directly.

## 3. Shared components

Every view uses these building blocks, in `Sources/CupoUI/Theme`, `Sources/CupoUI/Components` and `Sources/CupoUI/Motion`.

- `Theme`: the spacing, radii, card metrics, opacities, the numeral font and the motion tokens (section 9).
- `SeverityStyle.color(for:)`, `Color(hex:)` and `View.cupoCard(padding:)`, which applies the card fill, stroke and shadow.
- `UsageRing`: a ring that fills its frame, stroked in the severity colour, or in `gaugeColor` and `trackColor` when a window passes them. `UsageBar`: a capsule bar, with the same two optional colours. Both take `isDisabled`.
- `CountdownText`: a live countdown. It re-renders itself with `TimelineView`, using `CountdownFormatter.refreshInterval`, so only the label updates each second.
- `WindowGaugeView`: a ring with the numeral inside, then the title, the reset line and, when `resetsAt` is set, the clock time as a second, `.secondary` line. A window’s note replaces the reset line when `resetsAt` is `nil`. The gauge is one accessibility element whose label reads, for example, "5-hour window, 78 percent left, resets in 4 hours 5 minutes".
- `WindowRowView`: one line, with the title, a bar, the percentage and the countdown, and beneath it the token line where the surface shows figures.
- `WindowTokenLineView`: the token figures as one caption line in the secondary colour. It wraps rather than being cut off.
- `ProviderIconView`: the agent’s icon at a square size. See the rules below.
- `PlanBadge`: a small capsule with a `.quaternary` fill and caption text.
- `StatusBanner`: explains a status other than OK, with the provider’s hint when there is one. It draws nothing for OK. The symbols are `person.crop.circle.badge.exclamationmark` (needs sign-in, orange), `minus.circle` (unavailable, secondary) and `exclamationmark.triangle.fill` (failed, orange).
- `RefreshIndicator`: `arrow.clockwise`, which spins while a refresh runs.

Text that comes from Core, such as a window title, a group, a note, a status message, a forecast sentence or a fact label, is displayed with `Text(LocalizedStringKey(_:))`. Text that the user typed, such as an agent’s name, a window title they entered, or their notes, is displayed with `Text(verbatim:)`. A title typed as `Team *beta*` appears exactly as typed.

**`ProviderIconView`**, in order: (1) when the account has a `symbolName`, a rounded-square tile (corner radius 22.5% of the size) filled with a vertical gradient of the account’s tint, with the symbol on it; (2) when one of the descriptor’s `appBundleIdentifiers` is installed, that app’s icon, drawn without a clip; (3) when the descriptor declares a `mark`, the tile with that mark, drawn as a vector; (4) otherwise the tile with the descriptor’s `fallbackSymbol` and tint. Resolved icons are cached in memory. The tint is `account.tintHex` or the descriptor’s `tintHex`. The glyph on a tile is chosen for contrast with its tint, so that a light tint never receives a white symbol that cannot be seen. While the card or row that holds the icon is hovered, the icon grows to 1.06. When a refresh delivers a new reading, the icon pops once (section 9).

## 4. Main window

`Window("Cupo", id: "main")`. Default size 1080 × 720, minimum 780 × 520.

```
┌ Sidebar ────────────┬ Detail ─────────────────────────────────────────────┐
│ ▦ Overview          │  Overview                         [⟳]  [+]          │
│                     │  ! Could not save your agents.   [Dismiss]          │
│ AGENTS              │  ┌ Tracking ─┐ ┌ Need attention ┐ ┌ Next reset ────┐ │
│ ◉ Claude Code    ◔  │  │ 6 agents  │ │ ● 2            │ │ Codex · 5-hour │ │
│ ◉ Codex          ◑  │  └───────────┘ └────────────────┘ │ in 1h 12m      │ │
│ ◉ Antigravity    ●  │                                   └────────────────┘ │
│ ◉ Gemini CLI     !  │  ┌ card ─────┐ ┌ card ─────┐ ┌ card ─────┐          │
│ ＋ Add Agent…       │  └───────────┘ └───────────┘ └───────────┘          │
└─────────────────────┴──────────────────────────────────────────────────────┘
```

### Sidebar

- `List(selection:)` with `.listStyle(.sidebar)`, and the selection type `SidebarSelection` (`.overview` or `.agent(UUID)`).
- The first row is "Overview" (`square.grid.2x2`). Then a section "Agents" with one row per account, in `model.accounts` order.
- `.searchable(text:placement: .sidebar)` filters the section by agent name, provider name or vendor. `AgentSearch` folds case and accents, so "codigo" finds "Código" and "anthropic" finds Claude Code. The search text lives in `AppRouter`, so the menu commands visit only the visible agents. When nothing matches, the section reads “No agents match “…”.”
- An agent row shows `ProviderIconView` at 20 pt, the name and, on the trailing edge, a 16 pt `UsageRing` with a line width of 3 for the most constrained window (`WindowRanking.mostConstrained`). When the status is not OK, the ring is replaced by the status symbol. A paused account is dimmed and shows `pause.circle`. The ring and the symbols stay clearly visible on the selected row in both appearances.
- The ring has an accessibility label built from the window’s spoken label, for example "Most constrained window, 58 percent left", and the row’s label includes it. A VoiceOver user hears the usage of every agent while moving down the list.
- Rows reorder by drag, which calls `moveAccounts`. Dragging is disabled while a search is active, because a filtered list has no drop position in the saved order.
- The context menu of a row has, in order: Refresh (disabled for a paused agent), Edit…, Update Usage… (for a hand-maintained agent only), Duplicate, Disable or Enable, Open Usage Page (when the descriptor names a page), Copy Diagnostics, a divider, and Delete…. The Overview card offers the same items. The toolbar’s More menu offers Duplicate, Disable or Enable, and Delete…, under the same names.
- At the bottom of the sidebar, a borderless "Add Agent…" button with a `plus` icon.

### Toolbar and commands

- The navigation title is "Overview" or the agent’s name. On the Overview, the navigation subtitle reads "Updated 2m ago", the age of the most recent successful refresh of any agent.
- On the Overview, the toolbar has Refresh (`arrow.clockwise`, ⌘R, "Refresh every agent") and Add Agent… (`plus`, ⌘N). On an agent, the toolbar has Refresh (⇧⌘R), Edit… (`pencil`, ⌘E) and a "More" menu (`ellipsis.circle`) with Duplicate (⌘D), Disable or Enable and Delete… (⌘⌫). Every toolbar button has `.help(…)`.
- Refresh is disabled when no agent is enabled, both in the toolbar and in the Agent menu, because there is nothing it would refresh. The menu bar popover behaves the same way.
- The application menu gets the same actions: "Add Agent…" replaces New, and an "Agent" menu holds Refresh All (⌘R), Refresh Selected (⇧⌘R), Edit…, Update Usage… (⌘U, for a hand-maintained agent only), Duplicate, Disable or Enable, Copy Diagnostics, and Delete…. The View menu gains "Overview" (⌘1), Next Agent (⌥⌘↓), Previous Agent (⌥⌘↑), Clear Search and Sort Agents by Name. Next and Previous wrap around the ends, start at the first or last agent when the Overview is selected, and move only through the agents the sidebar search shows; they wait while a sheet is open. Sort compares names as the user’s language does and is off with fewer than two agents.
- Deletion always goes through one `confirmationDialog` owned by `RootView`. Its title is `Delete “<name>”?`. Its message reads "Its usage history will be removed. Your sign-in for the agent itself is not affected.", and its buttons are Delete (destructive) and Cancel.
- The File menu has "Scan for Agents…" below "Add Agent…", with the same availability: it is off while a sheet is open, and it has no keyboard shortcut. The "Scan This Mac" button of the Add Agent gallery opens the same sheet.

### Overview

- A `ScrollView` with 20 pt padding.
- **Storage warning.** When the model reports a storage problem, a warning banner is the first element, above the stat tiles. It has the symbol `exclamationmark.triangle.fill` in orange, the sentence the model gives as its message, and a "Dismiss" button. It slides in from the top with its opacity. Dismissing hides it, and it returns only when the message changes. A later problem with a different message shows again at once. The message is built from the notices about saved data that could not be read or were left out, each one a complete sentence such as "2 saved agents could not be read and were left out. A copy of the original file was kept in Cupo’s data folder.", followed by the newest failure that no later successful save has resolved. The sentences are joined with spaces into one message.
- A row of three stat tiles (`OverviewSummary`): "Tracking" with "6 agents"; "Need attention" with the count, and an orange dot in front of it when the count is not zero; and "Next reset" with "Codex · 5-hour window" and a live countdown. Each tile is a small card (`cupoCard(padding: 12)`) with its caption above and a `.title3` rounded value below. `SummaryTilesLayout` gives the three the same width and the height of the tallest, so the cards line up however long the agent and window names are; the row measures itself instead of taking an unbounded height inside the scroll view. The caption under the countdown may wrap to two lines, so that the agent’s name is never cut in the middle of a word at 800 × 560. A "Need attention" tile with a count is a button that opens `AttentionSheet`, which names each account and window with its reason; choosing a row selects that agent and closes the sheet.
- Then the agent cards in a grid (`OverviewGridLayout`): equal-width columns of 300–440 points, the cards flowing left to right and top to bottom. Every card of a row is as tall as the tallest card of that row, so the rows line up. The Antigravity card is the one exception: it is twice as tall as the others, so it spans two rows, and the two rows of cards beside it share its height. Cards that are added or removed fade and scale (opacity with a scale of 0.96), and the cards at the top and bottom edges of the scroll area fade and scale slightly.
- With no agents: `ContentUnavailableView("No Agents Yet", systemImage: "gauge.with.dots.needle.33percent", description: Text("Add an agent to see how much of each usage window you have left."))`, with an "Add Agent…" button.
- The grid is inside a `TimelineView(.periodic(from: .now, by: 30))`, so that the windows are read again every 30 seconds and a window whose reset has passed shows as fresh.
- Every card of a row is stretched to the height of the tallest card of that row, so a row of cards reads as one band. The content of a shorter card stays at the top, and the extra space falls below it.

### Agent card

```
┌──────────────────────────────────────────────────┐
│ [icon 32]  Claude Code              ( Pro )   ⟳  │   name · plan badge · refresh indicator
│            Anthropic · Updated 2m ago            │   caption, secondary
│                                                  │
│   ╭────╮ 5-hour window       ╭────╮ Weekly       │
│   │78% │ Resets in 4h 05m    │39% │ Resets in 6d 16h
│   │left│ Today 17:49         │left│ Sunday 04:59 │
│   ╰────╯                     ╰────╯              │
│ ──────────────────────────────────────────────── │
│ ◷ Weekly · On pace to reach 64% by the reset     │   forecast of the most constrained window
└──────────────────────────────────────────────────┘
```

- One window → one `WindowGaugeView` with a 72 pt ring. Two ungrouped windows → two `WindowGaugeView`s with 56 pt rings, sharing the width. Three or more ungrouped windows → a compact list of `WindowRowView`s. Windows with a group, such as Antigravity’s model groups → the same gauges as every other agent, under each group name as a small `.caption` heading: the group says which models a window covers, not that the card should switch to bars.
- The footer is below a `Divider`. It shows `Forecast.summary(now:)` for the most constrained window. When the agent has more than one window, the sentence starts with that window’s name, so that it is clear which window it describes: "Weekly · On pace to reach 64% by the reset". A grouped window starts with its group as well: "Gemini Models · Weekly · Limit reached". The footer has a leading symbol: `chart.line.uptrend.xyaxis` (on track), `exclamationmark.circle` (tight), `flame` (will run out), `xmark.octagon` (exhausted), `moon.zzz` (idle), and `clock` (not enough data).
- **The footer is hidden** whenever the agent’s status is not OK (sign-in needed, unavailable or failed), and for a paused agent, together with the divider above it. A forecast computed from a stale reading would describe a pace the agent may no longer keep, and a paused agent is not read.
- A hand-maintained agent has a footer of its own, below the windows: the Update Usage… button and, while a window needs its usage, the prompt "Enter your current usage to start tracking." (a window never entered) or "A window has reset. Enter your current usage to keep tracking." (a window that has reset). Both prompts give the same prominence to the button.
- A status other than OK → a `StatusBanner` between the header and the gauges. The windows kept from the last success stay visible beneath it at 60% opacity, and the subtitle reads "<vendor> · Last updated 3h ago".
- No snapshot yet, for an enabled agent → a centred `ProgressView` with "Loading…".
- A paused agent with no reading → one line in the secondary style, "Paused. Turn tracking back on to read this agent.", in place of the windows.
- A paused agent → the card at 55% opacity, with the subtitle "Paused".
- The subtitle shows the snapshot’s source when it is not live: "From the app’s local cache · as of 3h ago" (`.localCache`, using `effectiveDataDate`; OpenCode’s reading is of this kind), "Entered by you · 2h ago" (`.manual`, the age of the latest entry), "Demo data" (`.demo`).
- The whole card is a plain-style button that selects the agent. On hover the shadow deepens. The card has the same context menu as the sidebar row.

## 5. Agent detail

A `ScrollView`. Its content is at most 880 pt wide, centred, with 24 pt padding.

1. **Header.** `ProviderIconView` at 56 pt; the name in `.title` bold; the plan badge; beneath it, in `.subheadline` `.secondary`, the vendor, the status and the age: "Anthropic · Updated 2m ago". The account label appears under that only when account labels are not hidden. The header’s buttons are **Update Usage…** (bordered, for a hand-maintained agent) and **Open Usage Page** (`arrow.up.right.square`), the latter only for a provider that names a page. Refresh and Edit… are in the toolbar. The identity and the buttons sit side by side when the window is wide enough, and stack when it is not.
2. **Status.** A `StatusBanner` when the status is not OK, followed by the provider’s sign-in hint for a sign-in problem.
3. **Windows.**
   - For each `WindowRanking.grouped` group, a heading when the group has a name.
   - **One window takes the full width of the column** as one panel. Two or more windows share the column in an adaptive grid (`.adaptive(minimum: 380)`).
   - A panel holds: a 112 pt `UsageRing` with a line width of 12, with the numeral (34 pt) and its caption inside; the title in `.title3` semibold; "22% used · 78% left"; the reset line ("Resets in 4h 05m", a live countdown) and the clock time below it; and the token line, when the logs count the window.
   - When the window’s start is known, a thin time-elapsed bar with the caption "62% of the window has elapsed". The bar is grey, because colour carries severity and this bar measures time.
   - The forecast sentence with its symbol, bare: the panel’s title is right above it, so the window’s name is not repeated.
   - The history chart, 150 pt high, when the window has started and is in use.
   - A panel does not stretch to the height of its row. Its content starts at the top, so a window that has not started is not drawn as a tall empty card beside a taller neighbour.
   - A window that has not started has no chart. Its forecast sentence is "Nothing used yet" with the symbol `clock`. A disabled window shows neither a forecast nor a chart; its headline is the em dash described in section 2. A window without a current reading shows its note and no forecast.
   - A window with a current reading shows a "Tokens on this Mac" block when its token breakdown exists: Input, Output, Written to cache and Re-read from cache, as label and value rows like the facts, with compact numbers. The block is omitted for a window without a current reading.
   - A window whose reset is unknown shows no countdown and no clock time. A window with a placeholder schedule says so in place of its reset time.
   - Windows kept from an earlier success are dimmed to 60% beneath a failed refresh.
   - An agent with a reading and no windows shows "No usage windows reported." when its status is OK. A failed status explains the card by its banner instead.
4. **Facts.** The snapshot’s facts as label and value rows in one card, shown only when there are facts.
5. **About this data.** The descriptor’s note on how its windows behave (`windowsNote`), then its data-source note (`dataSourceNote`), both in `.footnote` `.secondary`.
6. **Notes.** The account’s notes in one card, shown only when the notes contain text. They are shown verbatim.

A paused agent with no reading shows the same single line as its card, "Paused. Turn tracking back on to read this agent.", where the windows would be.

**The history chart** (Swift Charts) shows the current period of the window: the samples of the window’s period plus the current reading. It is an area with a gradient under a line, both in the agent’s tint, with monotone interpolation. The horizontal axis runs from the start of the period, or the first sample, to the reset time. The vertical axis runs from 0% to 100%, with labels at 0, 50 and 100%. A dashed grey line from the start at 0% to the reset at 100% is the **even pace**. A legend beside the dashed line reads "Even pace to reset", so the line is explained where it is drawn. A vertical rule marks "now".

- With fewer than two samples, the chart is replaced by a secondary caption: "History builds up as Cupo keeps refreshing."
- The chart has an accessibility label, "Usage history", and an accessibility value that summarises the series: the used share now and the share the even pace would have reached at the same moment, for example "Used 42% now; even pace would be 58%".

A missing agent, deleted while it was shown, renders `ContentUnavailableView("Agent Not Found", systemImage: "questionmark.circle")`.

## 6. Editor

A sheet 560 pt wide and at most 640 pt high, titled "Add Agent" or "Edit Agent". It works on a local draft of the account. Nothing reaches the model until Save.

**Add** starts with the gallery, which has a search field ("Search Agents") that filters the tiles by name and vendor. Its three groups are "Read automatically", with each agent Cupo reads, as a tile with the icon (36 pt), the display name, the vendor and the window summary, and a badge from `model.detectAll()`: "Detected on this Mac" (green `checkmark.circle.fill`) or "Not found" (secondary); "Tracked by hand", with the templates, each with its own icon, name and summary; and "Custom Agent", last, without a badge. Choosing a tile opens the form with a draft from `model.makeDraftAccount(kind:)`, or, for a template, from the template’s account, with its name, symbol, tint, windows and plan note. A Back button (`chevron.backward`, ⌘[) returns to the gallery. "Scan This Mac" opens the Agents on This Mac sheet.

**Form** (`Form`, `.formStyle(.grouped)`):

- *Agent.* The name (`TextField`), and "Track this agent" (`Toggle`), which sets whether the agent is enabled.
- *Appearance.* The icon source is "App icon" (the default) or "Symbol". With "Symbol", a grid of about 24 curated SF Symbols is shown. A row of tint swatches follows: the provider default first, then nine presets. A live `ProviderIconView` previews the choice.
- *Windows* (agents tracked by hand: the custom agent, the Gemini app and the templates). An editable list of windows. Each window has:
  - a title, which is shown verbatim, and falls back to "Window" when empty;
  - a length, chosen from 5 hours, 1 day, 7 days, 30 days or Custom. Custom shows an hours field that accepts whole hours from 1 to 8 760;
  - "Used", a slider from 0 to 100 with the value beside it. The value is the usage of the current period. A window whose period has ended counts nothing until a new value is entered, so the field never shows a value that the card no longer counts: it shows an em dash for usage that was never entered or belongs to an earlier period. Changing the slider records the time of the change;
  - "Next reset", a `DatePicker` for the date and time. It never offers a time at or before now, and it sets the window’s anchor. A monthly window also has a "Resets" choice: "On the same day each month", the default for a new monthly window, or "Every 30 days". A window whose reset has never been set labels the field "Resets — check this date" and shows no countdown.

  An Add Window button adds one; each window’s section has a Remove Window button. A window whose reset or length changes keeps the usage it has in its current period, and the period that changed is converted first, so that a schedule change never makes an old value count again. A new window starts with its usage not entered.
- *Data Source* (agents tracked by hand). The button **Open Usage Limits**, when the agent names a page. The footer of the section gives the notes on how the windows behave and where their figures come from.
- *Data Source* (agents read automatically). The descriptor’s data-source note as footnote text. One `TextField` for each setting field of the descriptor, in the descriptor’s order, with its label, placeholder, help text (as `.help` and as a caption). For Claude Code, the fields are Keychain service, Credentials file and "Claude executable". For OpenCode, they are Daily token budget, Weekly token budget, OpenCode database and Provider keys file. An empty field restores the default.
- *Test Connection* (agents read automatically). A button that calls `model.testConnection(for: draft)` and shows, inline, a spinner, then either the windows it found, such as "5-hour window — 78% left · Resets in 4h 05m", with a green check, or the error with the descriptor’s sign-in hint. The result is labelled with the time it was checked, such as "Checked at 17:45", and it does not show a countdown that would stop being true. Test Connection is not offered for an agent tracked by hand.
- *Notes.* A three-line text editor.

Bottom bar: on the leading side, "Delete Agent…" in edit mode only, with the destructive role, which goes through the delete confirmation. On the trailing side, Cancel (Esc) and the default button, which reads "Add Agent" or "Save" (⌘↩). The default button is disabled while the name is empty, or while an agent tracked by hand has no window. Cancelling a changed draft asks "Discard Changes?", with the buttons Discard (destructive) and Cancel.

## 7. Menu bar

**Label.** A template image of 18 × 18 pt, drawn in code: a ring track at 35% alpha, and the used arc at full alpha, starting at 12 o'clock and running clockwise, with a line width of 2.5 and round caps. The image is cached per rounded percentage. When `MenuBarSummary.text` is not `nil`, it follows the image in `.monospacedDigit()`. The data comes from `MenuBarSummary.make`, recalculated every 30 seconds and whenever the model changes. The label itself does not animate.

**Popover.** 340 pt wide, at most 560 pt high. It scrolls beyond that, and its list fades at each edge where rows lie beyond the visible area.

- Header: "Cupo" (`.headline`). Trailing borderless buttons: Refresh All (`arrow.clockwise`), disabled when no agent is enabled, and Open Cupo (`macwindow`). Each has `.help`.
- One block per enabled agent: `ProviderIconView` at 22 pt, the name (`.subheadline` semibold), the plan badge at the trailing edge, then one `WindowRowView` per window, without token figures, with group names as tiny headings when present. A one-line status message replaces the windows when there is no data. A click on the block opens the main window on that agent. A block is a row button: it highlights under the pointer and sinks when pressed.
- With no enabled agents, "All agents are paused." When there are no agents, "No agents yet" and an "Add Agent" button, which opens the main window with the add sheet.
- The footer, below a divider, shows "Next reset: Codex · 5-hour window in 1h 12m" (`.caption`, `.secondary`), then "Settings…" (`SettingsLink`) and "Quit Cupo" (⌘Q). When no window is in use, the footer reads "No window is in use". When the countdown reaches zero, the footer reads "Resetting now" in place of the countdown, until the next reading.

## 8. Settings, onboarding, services and sheets

**Settings** is a `TabView` of grouped forms, 520 pt wide, with five tabs, each with its title and symbol: General (`gearshape`), Menu Bar (`menubar.rectangle`), Notifications (`bell.badge`), Privacy & Data (`hand.raised`) and About (`info.circle`).

- **General.**
  - "Refresh every" (`Picker`) with 1, 2, 5, 10, 15 or 30 minutes.
  - "Show" (`Picker`): "Remaining — 78% left" or "Used — 22% used".
  - "Appearance" (`Picker`): "System", "Light" or "Dark". It is stored as `settings.appearance`; `AppearanceService` sets `NSApplication.shared.appearance` (clearing it for System), and the caption reads "System follows the Light or Dark appearance of your Mac."
  - "Time format" (`Picker`) with "System default", "12-hour (5:49 PM)" and "24-hour (17:49)", bound to `settings.clockFormat`. The two examples are written from a fixed sample time in the corresponding locale. A caption beneath the picker shows a live example in the chosen format, such as "Resets Today 17:49".
  - "Open at login". It shows the login item that the system reports and any error from changing it. In demo mode the toggle is disabled, with the note "Demo mode leaves login items alone.", because a demo session must not start Cupo at login. Outside an application bundle the toggle is disabled too.
  - "Show icon in the Dock", and "Show the most constrained window on the Dock icon", which is off by default. The caption beneath reads "When off, Cupo lives in the menu bar only."
  - "Reset All Settings…" asks for confirmation and returns every preference to its default. It keeps the agents, the usage history, the sign-ins, `hasCompletedOnboarding` and the offered lists, so the welcome and New Agents sheets do not return; the confirmation says so.
- **Menu Bar.** A picker of the style: "Icon only", "Most constrained window" (the default) or "A specific agent". With "A specific agent", a picker lists the enabled agents. A live preview of the label follows.
  - When the chosen agent is missing or paused, the picker shows no agent chosen, and the caption reads that the menu bar shows the most constrained window until an agent is chosen. Opening the tab never changes the setting: only the user’s choice does.
- **Notifications.**
  - "Allow notifications" turns Cupo’s own notifications on or off. The line under it explains the state: when macOS has not yet asked for permission, it says so and offers to ask; when notifications for Cupo are turned off in System Settings, it says so and offers "Open System Settings".
  - "Warn at": one row for each level from 50% to 99%, with a stepper, and add and remove buttons. There are one to three levels. The footer reads "Cupo sends one notification when a window reaches each level."
  - "Tell me when a window resets", on by default.
  - "Warn me when a window is on pace to run out", on by default, with the caption "A pace warning comes once per window, while there is still time before it resets."
  - "Send Test Notification" sends a sample. It is enabled only while Cupo’s own switch is on and macOS allows notifications, and it is never offered in demo mode. Demo mode never asks macOS for notification permission, because that prompt would be real; the tab says so instead of showing the permission controls.
- **Privacy & Data.**
  - "Hide account email addresses", on by default.
  - Under "Backup": "Export Backup…" writes the agents and settings as a versioned JSON document; "Export Usage History…" writes every stored sample as CSV; "Import Backup…" reads a backup and, after a confirmation that names how many agents it holds, replaces the current agents and settings and clears the current readings. The footer reads "A backup holds your agents and settings, never a sign-in token. Restoring one replaces the agents and settings you have now." All three are disabled in demo mode and while another copy holds the data folder.
  - "Show Data Folder in Finder" reveals the data folder of the running copy: the default one, or the folder that `--data-directory` names.
  - "Clear Usage History…" asks for confirmation, then removes the saved history of every agent. Agents, sign-ins and current readings are not affected.
  - "What each agent reads": a list of every provider, with its icon, its name and its data-source note. The list has a fixed height and scrolls. Its top and bottom edges fade where rows lie beyond them, so that no row appears cut without a cue. Its footer is the sandbox paragraph: "Cupo runs each agent’s own command-line tool in a sandbox that cannot open or change your Desktop, Documents, Downloads, Movies, Music, Pictures or cloud-storage folders, so checking usage never touches your files."
  - The tab’s form is capped at 620 pt and scrolls inside that height, so the Settings window stays on a laptop display; the data actions come before the long provider list.
- **About.** The app icon, "Cupo", the version from the bundle (or "Development build"), "Keeps your AI agents’ usage windows in view.", the line "Cupo is open source, released under the MIT License.", and "Cupo is an independent tool and is not affiliated with Anthropic, OpenAI, Google or xAI." Two optional links, "Source Code" and "Support Development", follow. Each one is shown only when its address is set in `AppLinks`, and a missing link leaves no gap.

**Welcome sheet**, about 480 pt wide: the app icon (72 pt), "Welcome to Cupo", and "Your AI agents’ limits, always in view." Under "Cupo found these agents on this Mac. Choose the ones to track:" comes the discovery list (`AgentDiscoveryList`), in two groups, "Read automatically" and "Tracked by hand". Each row has a check box, the agent’s icon, its name and the sentence that says what was found, and a template row also shows its summary. Automatic agents and templates start checked. When nothing was found, the sheet reads "No agents were found on this Mac. You can add one by hand." Then three lines with symbols: `lock.shield`, "Your sign-in tokens stay on this Mac. Cupo uses them only to ask each provider for your own usage."; `menubar.rectangle`, "The menu bar shows the window closest to its limit."; and `bell.badge`, "Get a heads-up before you run out, and when a window resets." The buttons are "Add an Agent…" (bordered) and the default button, "Track Selected" while an agent is checked, otherwise "Get Started". Nothing is added, and no provider is contacted, before a button is pressed. The rows appear staggered, and their check marks use the symbol transition.

**New Agents Found sheet**, about 480 pt wide. It appears after an update, when agents that this version can track are set up on this Mac, have no account yet, and were not offered before. It never appears together with the welcome sheet. Its title is "New Agents Found", followed by "This version of Cupo can track these agents, and they are set up on this Mac." The same discovery list shows the agents in their two groups, every agent starting checked. A row is a button that toggles its check mark. The buttons are "Not Now" (Escape), which declines the whole offer, and "Add Agent" for one agent or "Add Agents" for more (the default). The add button is disabled while no agent is checked.

**Agents on This Mac sheet** ("Scan for Agents…" and "Scan This Mac"), about 480 pt wide, titled "Agents on This Mac". While it looks for agents, a small progress line reads "Looking for agents on this Mac…". Agents that have no account are listed in the same discovery list as the welcome sheet. When nothing new is found, it reads "Every agent Cupo recognizes on this Mac is already tracked." and has a single "Done" button.

**Update Usage sheet**, 420 pt wide. It enters the current figures of one agent tracked by hand, without the rest of the editor. Its header has the agent’s icon, the title "Update Usage", the agent’s name and, when the agent names a page, the bordered button "Open Usage Limits". Each window is a section, headed by its title, with a "Used" slider from 0 to 100 and the value beside it (an em dash until a value is chosen), and a "Resets" date and time picker. Cancel (Escape) closes without a change. Save (⌘↩) writes only the windows that changed.

**Services.**

- **Notifications.** A threshold notification has the title "Claude Code — 5-hour window at 80%" and the body "20% left. Resets in 4h 05m (Today 17:49)." In used mode the body reads "80% used." A reset notification has the title "Claude Code — 5-hour window has reset" and the body "A fresh window is available." A pace warning has the title "Claude Code — 5-hour window may run out early" and the body "At this pace it runs out in 40m, before it resets at 17:49." (without the second clause when the reset time is unknown). When the window has a group, the group name comes before the window’s title, as in "Claude Code — Gemini Models · Weekly at 80%". Each notification’s identifier is the event’s identifier, so a repeated event replaces its earlier notification, and its thread is the agent. Nothing is delivered from demo mode.
- **Dock badge.** While the setting is on, the Dock icon shows the percentage of the most constrained window, the same figure as the menu bar. It is refreshed whenever the agents or their readings change, and every 30 seconds. Windows without a current reading are not counted.
- **Login item.** `SMAppService.mainApp` registers and unregisters the app. It does nothing outside an application bundle.
- **Dock icon.** The activation policy is regular (Dock icon shown) or accessory (menu bar only), as the setting says.

## 9. Motion

Cupo’s motion is the system’s own in character: quick, springy and small, and always in answer to something a person did or to a value that changed. Nothing loops for decoration.

**Tokens** (`Motion`, in `Sources/CupoUI/Motion/Motion.swift`). Every animation in the interface is one of these, chosen through `Motion.resolved` or `MotionPolicy`. Two older animations are not yet on these tokens and are to be moved onto them: the hover shadow of an agent card (the `cupoCard` modifier in `CardStyle.swift`, a literal 0.25 s smooth animation) and the value change of the history chart (`Theme.valueAnimation`, 0.5 s). Both respect Reduce Motion but not `--motion off`:

| Token | Animation | Used for |
| --- | --- | --- |
| `press` | spring, response 0.22 s, damping 0.70 | a control that sinks under the pointer and comes back |
| `hover` | ease out, 0.16 s | a control lifting or highlighting as the pointer enters or leaves |
| `state` | spring, response 0.38 s, damping 0.82 | a card, banner, severity or sheet stage that changes |
| `gauge` | spring, response 0.70 s, damping 0.86 | a ring or bar settling on its new value |
| `appear` | ease out, 0.28 s | something that appears for the first time |
| `reducedFade` | ease out, 0.12 s | the only animation under Reduce Motion, for opacity |

`Motion.stagger(index:)` delays the entrance of the item at `index` by 35 ms per item, and the ninth and later items start together. `Motion.resolved` returns no animation when motion is off (`--motion off`), the reduced fade under Reduce Motion, and the token otherwise. Under Reduce Motion, and under `--motion off`, nothing moves, scales or rotates: a change is an opacity change or no change.

**Button styles** (plain `ButtonStyle`s, each reading hover from the pointer, the press from the button, and the disabled state from the environment):

- `CupoCardButtonStyle` — a card or tile that acts as a button. Hover lifts it: scale 1.012, a shadow of 12% opacity, radius 14 and y 6, and a 14% primary hairline on the border. A press sinks it to 0.985. The provider tiles of the Add Agent gallery use it. An agent card uses the press alone, because its container draws the lift.
- `CupoIconButtonStyle` — an icon-only button. Hover grows the glyph to 1.08 over a primary background at 10%. A press shrinks the glyph to 0.90 over 16%. The hit area is the padded background, so the glyph’s scale never shrinks it. A disabled button is drawn at rest at 40% opacity. The menu bar popover, the Notifications tab and the appearance grid of the editor use it.
- `CupoRowButtonStyle` — a row that acts as a button. Hover shows a rounded `.quaternary` highlight, and a press sinks the row to 0.985. The highlight is opacity, so it appears under Reduce Motion too. Menu bar agent blocks and the rows of the New Agents Found sheet use it.

The keyboard focus ring is the system’s, for all three styles. A disabled control neither lifts nor highlights.

**Provider icons.** While the card or row that holds an icon is hovered, the icon grows to 1.06 with the `press` spring. When a refresh of that agent delivers a new reading, the icon pops once: 1 → 1.08 → 1 over 0.35 s. A fallback symbol bounces with the pop.

**Symbol roles** (`SymbolMotionRole`, in `Sources/CupoUI/Motion/SymbolMotion.swift`). Each job a symbol does has one role, and each role has one effect:

| Role | Effect | Where it is used |
| --- | --- | --- |
| `refresh` | rotate, one turn per press; continuous while a refresh runs | the Refresh buttons; `RefreshIndicator` |
| `add` | bounce | Add Agent in the sidebar and in the Overview toolbar |
| `remove` | bounce down | no control yet |
| `edit` | wiggle | Edit… in the toolbar and in the agent header |
| `settings` | rotate by layer | no control yet |
| `notify` | wiggle | no control yet |
| `success` | bounce | a provider icon’s pop; a tick in the New Agents Found and Welcome rows; a green check in Test Connection |
| `failure` | wiggle | an orange cross in Test Connection |
| `openLink` | bounce up | Open Usage Page; Open Usage Limits |
| `attention` | pulse, twice | the forecast footer’s symbol, when the outlook of a window becomes more severe |

Only `refresh` runs continuously, and only while its agent (or any agent, for Refresh All) is refreshing. A symbol that changes between two states (a tick and an empty circle, a spinner and a result) uses a symbol replace transition instead: the connection check, the tick of a New Agents row, and the status symbols of the sidebar.

**Gauges and numbers.** Rings and bars animate value changes with the `gauge` spring. A ring or bar draws in from zero the first time its card or panel appears, staggered by row. Severity colours cross-fade with the `state` spring, and so does the numeral’s colour when it changes between green and red. Percentages use a numeric text transition, so that a changing number animates, and monospaced digits keep its width steady. A countdown that shows minutes or coarser uses a counting numeric transition; a countdown that ticks every second does not, so that the text never jumps.

**Containers.** Cards are inserted and removed with opacity and a scale of 0.96. The storage banner slides in from the top with its opacity. Switching agents in the detail cross-fades. The Add Agent sheet moves from the gallery to the form with a push from the trailing edge. The connection check goes from spinner to tick or cross with a replace transition.

**Guard rails.**

- Nothing loops except the refresh arrow while a refresh runs. Idle periods run no animation: the periodic timers (every 30 seconds) only update values.
- No animation delays an action or changes what a control does.
- Every custom modifier checks Reduce Motion and the app’s motion switch through `MotionPolicy`, which reads them from the environment in one place. The two older animations named above are the exception.
- The menu bar label is static: it is always on screen, so it does not animate.
- Hit areas do not shrink when a control scales.
- `--motion off` renders every view in its final state at once. Snapshots use it for a settled frame. `--show gallery:motion` shows the button styles, each in its rest, hovered and pressed state, and each symbol role at rest.
