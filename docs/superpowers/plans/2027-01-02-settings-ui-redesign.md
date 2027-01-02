# QuickRoll Settings UI Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace QuickRoll's settings panel (`BuildOptionsPanel()` in `QuickRoll.lua`) — currently built entirely from raw Blizzard widget templates — with a flat, modern-looking panel built from a new reusable `UIKit.lua` module, fixing the reported label/header overflow bug along the way.

**Architecture:** A new file, `UIKit.lua`, provides small, generic, reusable flat-widget constructors (solid-color fills, dividers, toggle switches, ghost buttons, segmented controls) with no QuickRoll-specific logic, so it can be lifted into AH QuickPost largely as-is in a future phase. `QuickRoll.lua`'s `BuildOptionsPanel()` and `CreateItemRow()` are rewritten to compose these constructors instead of `UIPanelButtonTemplate`/`UICheckButtonTemplate`/manual backdrop textures, keeping every existing data read/write (`db`, `profile`, `raritySettings`, `itemOverrides`) untouched.

**Tech Stack:** Lua (WoW addon API, Interface 16001), `CreateFrame`/`SetColorTexture` only — no external libraries or image assets.

**Spec:** `docs/superpowers/specs/2027-01-02-settings-ui-redesign-design.md`

## Global Constraints

- No external image/texture assets — every visual element is a plain solid-color texture (`SetColorTexture`), so the addon stays a single portable, CurseForge-safe package.
- No new embedded library dependency (no AceGUI, no LibSharedMedia).
- No behavior conditional on another addon's presence (no ElvUI detection or similar).
- UI layer only — must not change how `db`/`profile`/`raritySettings`/`itemOverrides` are read or written, and must not change any non-UI behavior (roll logic, bind-confirm logic, slash commands).
- Scope is QuickRoll only. AH QuickPost is explicitly out of scope for this plan.
- Colors (from the approved mockup): background `{0.07, 0.07, 0.08}`, accent/gold `{0.79, 0.64, 0.15}`, divider `{0.16, 0.16, 0.18}`, muted text `{0.42, 0.42, 0.40}`.
- **No automated test framework exists in this repo** (no Lua mocking of the WoW API, no CI, no local Lua interpreter on this machine). Every "test" step in this plan is a manual in-game verification (deploy via `deploy.ps1`, `/reload` or relaunch, visually confirm, and — for anything touching saved data — read the live SavedVariables file directly), matching this project's own established verification convention throughout its history (see `CLAUDE.md`).
- Keep using Blizzard's `UIDropDownMenuTemplate` for the profile dropdown and `UIPanelScrollFrameTemplate` for the item list's scrollbar — reimplementing full dropdown-menu or scrollbar mechanics from scratch is out of scope; only the widgets the design doc names (toggles, segmented controls, flat panels/dividers, ghost buttons) are being replaced.

## Review Focus

- `RefreshOptionsUI()` must correctly re-sync every new widget (toggles, segments, ghost-button-adjacent state) after a profile switch, not just the old checkboxes/buttons — a stale widget showing the wrong profile's values would silently break the "assignable per character" feature.
- Item-override list with zero items: the fixed-height scroll container must render sanely empty, with no stray row artifacts left over from `RefreshItemList`'s hide/wipe/reuse cycle.
- Item-override list with many items (the actual reported bug scenario): confirm the list scrolls internally and never pushes other panel elements down or past the category frame's visible bounds.
- Rapid/repeated clicks on a segmented control (including clicking the segment that's already active) must not double-fire the callback or desync the highlighted segment from the underlying `raritySettings`/`itemOverrides` value.
- The rarity row's "Off" segment must stay fully reachable and distinguishable from Need/Greed/Pass, and clicking it must set `raritySettings[quality] = "off"` exactly as today's cycling button does — it's the default/no-rule state and easy to under-test since it's visually the least prominent choice.

---

### Task 1: UIKit.lua foundation

**Files:**
- Create: `UIKit.lua`
- Modify: `QuickRoll.toc` (add `UIKit.lua` before `QuickRoll.lua`)

**Interfaces:**
- Produces: global table `QuickRollUIKit` with:
  - `QuickRollUIKit.Colors` — `{ background, accent, divider, muted, text }`, each `{r, g, b}` (0-1 floats, values from Global Constraints)
  - `QuickRollUIKit.Flat(parent, color) -> texture` — a solid-fill texture covering `parent`, colored by `color` (`{r,g,b}` or `{r,g,b,a}`, default alpha 1)
  - `QuickRollUIKit.Divider(parent) -> texture` — a 1px-tall solid line in `Colors.divider`; caller sets its own `SetPoint`/width
  - `QuickRollUIKit.GhostButton(parent) -> button` — a `CreateFrame("Button", nil, parent)` with a `Colors.divider`-bordered, transparent-fill look (bg hidden, 1px border via four `Flat` textures or a single bordered backdrop-less frame), gold border + gold text on hover, exposing `button:SetText(text)` (sets an internal `.Text` FontString) and native `:SetScript("OnClick", fn)`/`:SetSize(w, h)`
  - `QuickRollUIKit.Toggle(parent) -> checkButton` — `CreateFrame("CheckButton", nil, parent)` with a flat 34x18 track (`Colors.divider` off / `Colors.accent` on) and a small square "thumb" texture that moves left/right based on `:GetChecked()`; exposes native `:SetChecked(bool)`/`:GetChecked()`/`:SetScript("OnClick", fn)` plus `checkButton.Text` (a FontString for an adjacent label, positioned by the caller)
  - `QuickRollUIKit.Segmented(parent, segments, totalWidth) -> widget` — `segments` is an ordered array of `{value, label}`; divides `totalWidth` evenly into one flat button per segment (`Colors.divider` border, `Colors.accent` fill when active); exposes `widget:SetValue(value)` (re-highlights the matching segment, no-op/safe if `value` matches none), `widget:GetValue()`, `widget:SetCallback(fn)` (calls `fn(value)` once per real click on a segment, including re-clicking the already-active one — callback fires every time, de-duplication if needed is the caller's job), and `widget:SetWidth(w)` to resize after creation

- [ ] **Step 1: Write `UIKit.lua`** with `QuickRollUIKit.Colors` and the five constructors above (`Flat`, `Divider`, `GhostButton`, `Toggle`, `Segmented`), each a standalone function with no reference to anything QuickRoll-specific (no `db`, `profile`, `ROLL_LABEL`, etc.)
- [ ] **Step 2: Add `UIKit.lua` to `QuickRoll.toc`**, listed after the `Libs\...` entries and before `QuickRoll.lua` (so `QuickRollUIKit` exists as a global by the time `QuickRoll.lua` executes)
- [ ] **Step 3: Add `UIKit.lua` to `deploy.ps1`'s `$files` list**, alongside the existing `QuickRoll.toc`/`QuickRoll.lua`/`Bindings.xml` entries
- [ ] **Step 4: Deploy and verify clean load** — run `.\deploy.ps1`, then in-game `/reload` (or login). Expected: no Lua error (QuickRoll.lua doesn't call `QuickRollUIKit` yet, so this only proves `UIKit.lua` itself parses and loads cleanly — check `!Swatter`/chat for any `UIKit.lua` error)
- [ ] **Step 5: Commit**
  ```bash
  git add UIKit.lua QuickRoll.toc deploy.ps1
  git commit -m "Add UIKit.lua: reusable flat-widget constructors for the settings UI redesign"
  ```

---

### Task 2: Top toggles and profile-row ghost buttons

**Files:**
- Modify: `QuickRoll.lua` (`BuildOptionsPanel()` only — the three checkbox declarations and the New/Delete/Make Default button declarations)

**Interfaces:**
- Consumes: `QuickRollUIKit.Toggle(parent)`, `QuickRollUIKit.GhostButton(parent)`, `QuickRollUIKit.Flat(parent, color)`, `QuickRollUIKit.Colors` (Task 1)
- Produces: `BuildOptionsPanel()`'s `enableButton`, `promptButton`, `autoConfirmBindButton` are now `QuickRollUIKit.Toggle` instances; `newProfileButton`/`deleteProfileButton`/`makeDefaultButton` are now `QuickRollUIKit.GhostButton` instances. `RefreshOptionsUI`'s existing three `:SetChecked(...)` calls are unchanged (native CheckButton method, works identically on the new toggles).

- [ ] **Step 1: Add a flat panel background** — at the top of `BuildOptionsPanel()`, right after `panel` is created, call `QuickRollUIKit.Flat(panel, QuickRollUIKit.Colors.background)` sized to fill `panel` (`SetAllPoints`)
- [ ] **Step 2: Replace the three checkboxes** (`enableButton`, `promptButton`, `autoConfirmBindButton`) — change their `CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")` calls to `QuickRollUIKit.Toggle(panel)`; keep every existing `:SetPoint`, `.Text:SetText(...)`, `:SetChecked(...)`, and `:SetScript("OnClick", ...)` call exactly as-is (only the constructor call changes, since `Toggle` exposes the same methods)
- [ ] **Step 3: Replace the three profile-row buttons** (`newProfileButton`, `deleteProfileButton`, `makeDefaultButton`) — change their `CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")` calls to `QuickRollUIKit.GhostButton(panel)`; keep every existing `:SetSize`, `:SetPoint`, `:SetText(...)`, and `:SetScript("OnClick", ...)` call
- [ ] **Step 4: Deploy and verify in-game** — `.\deploy.ps1`, `/reload`, open `/qr`. Confirm: the three top checkboxes now render as flat toggle switches and still reflect/persist their saved state (toggle one off, `/reload`, confirm it's still off); the three profile buttons now render as flat ghost-style buttons (no red pill) and still work (click New → the existing `QUICKROLL_NEW_PROFILE` popup still appears; Delete/Make Default still behave as before)
- [ ] **Step 5: Commit**
  ```bash
  git add QuickRoll.lua
  git commit -m "Restyle top toggles and profile buttons with UIKit flat widgets"
  ```

---

### Task 3: Rarity rows as 4-segment controls

**Files:**
- Modify: `QuickRoll.lua` (the rarity-row loop in `BuildOptionsPanel()`, and `RefreshOptionsUI`'s rarity-sync block)

**Interfaces:**
- Consumes: `QuickRollUIKit.Segmented(parent, segments, totalWidth)` (Task 1); existing `QUALITY_ORDER`, `QUALITY_LABEL`, `CYCLE_ORDER` (`{"off","need","greed","pass"}`), `ROLL_LABEL`, `profile.raritySettings`, `ITEM_QUALITY_COLORS` (Blizzard global)
- Produces: `rarityButtons[quality]` now holds a `Segmented` widget (was a plain `Button`); `RefreshOptionsUI`'s rarity loop calls `:SetValue(cur)` instead of `:SetText(...)`

- [ ] **Step 1: Add a color swatch per rarity row** — before each row's label, create a small (e.g. 9x9) `QuickRollUIKit.Flat(panel, {r,g,b})` texture using `ITEM_QUALITY_COLORS[quality]`, anchored left of the existing rarity label
- [ ] **Step 2: Replace the cycling `cycleButton` with a 4-segment control** — build `segments = {{value="off", label="Off"}, {value="need", label="Need"}, {value="greed", label="Greed"}, {value="pass", label="Pass"}}` (matching `CYCLE_ORDER`'s real order) and construct `QuickRollUIKit.Segmented(panel, segments, <width>)` in place of the old `CreateFrame("Button", ..., "UIPanelButtonTemplate")`; call `:SetValue(profile.raritySettings[quality] or "off")` to set initial state; `:SetCallback(function(value) profile.raritySettings[quality] = value end)` replaces the old `OnClick` cycling logic entirely
- [ ] **Step 3: Update `RefreshOptionsUI`'s rarity-sync loop** — change `for quality, btn in pairs(rarityButtons) do ... btn:SetText(...) end` to call `btn:SetValue(profile.raritySettings[quality] or "off")` instead
- [ ] **Step 4: Deploy and verify in-game** — `.\deploy.ps1`, `/reload`, open `/qr`. For each of the three rarity rows: confirm the swatch color matches the item-quality color named in the label; click each of the four segments in turn and confirm it visually highlights (and the other three un-highlight); after setting a non-default value, `/reload` and read the live SavedVariables file (`WTF\Account\...\SavedVariables\QuickRoll.lua`) to confirm `raritySettings[quality]` holds the expected value — explicitly re-test clicking "Off" specifically (Review Focus item). Also click the already-active segment a second time in a row and rapidly click between two segments several times, confirming the highlight never shows two segments active at once and ends up matching whichever segment was clicked last (Review Focus item: no double-fire/desync on repeated clicks)
- [ ] **Step 5: Commit**
  ```bash
  git add QuickRoll.lua
  git commit -m "Replace rarity cycling buttons with 4-segment Off/Need/Greed/Pass controls"
  ```

---

### Task 4: Item-override rows, fixed-height list, and the overflow-bug fix

**Files:**
- Modify: `QuickRoll.lua` (`CreateItemRow()`, the `listFrame`/`listScroll` construction in `BuildOptionsPanel()`, and the `itemHeader`/`addLabel`/`addBox` spacing)

**Interfaces:**
- Consumes: `QuickRollUIKit.Segmented(parent, segments, totalWidth)`, `QuickRollUIKit.Flat(parent, color)`, `QuickRollUIKit.Divider(parent)` (Task 1)
- Produces: `CreateItemRow(parent, itemID, choice, onRemove)`'s signature and return value (a `row` frame) are unchanged — only its internal construction changes, so `RefreshItemList` needs no changes beyond what the spacing fix touches

- [ ] **Step 1: Fix the overflow bug** — in `BuildOptionsPanel()`, increase the gap in `addLabel:SetPoint("BOTTOMLEFT", addBox, "TOPLEFT", 0, 2)` and/or `addBox:SetPoint("TOPLEFT", itemHeader, "BOTTOMLEFT", 6, -10)` so the rendered height of `addLabel` (GameFontHighlightSmall, single line ≈ 12px) fits inside the gap between `itemHeader`'s bottom and `addBox`'s top with room to spare (e.g. widen the `itemHeader`-to-`addBox` gap to at least 28px total, keeping `addLabel` positioned within it) — use one consistent spacing constant (e.g. a local `SECTION_GAP = 16` and `LABEL_GAP = 4`) rather than the current ad hoc magic numbers
- [ ] **Step 2: Restyle the item list container** — replace `listFrame`'s `BackdropTemplate` (`bgFile`/`edgeFile` tooltip-border textures) with `QuickRollUIKit.Flat(listFrame, QuickRollUIKit.Colors.background)` plus a thin `QuickRollUIKit.Divider`-based border (four thin dividers, one per edge) — keep `listFrame`'s fixed `SetSize(280, 180)` and the existing `UIPanelScrollFrameTemplate` scroll frame/scroll child unchanged (per Global Constraints)
- [ ] **Step 3: Rewrite `CreateItemRow`'s action button** — replace the cycling `actionButton` (`order = {"need","greed","pass"}`, `UIPanelButtonTemplate`) with `QuickRollUIKit.Segmented(row, {{value="need",label="Need"},{value="greed",label="Greed"},{value="pass",label="Pass"}}, <width>)`, initialized via `:SetValue(choice)` and `:SetCallback(function(value) profile.itemOverrides[itemID] = value end)`; keep the existing `icon`, `removeButton` (`"x"`, can stay a plain small button or become a `QuickRollUIKit.GhostButton` sized small — caller's call, not spec-mandated), and `nameText` (with its existing `ITEM_QUALITY_COLORS` tint) exactly as they are, repositioned only as needed around the new segmented control's width
- [ ] **Step 4: Deploy and verify in-game** — `.\deploy.ps1`, `/reload`, open `/qr`. Confirm the "Paste an item link..." label no longer overlaps "Specific items (overrides rarity)" above it. Add an item via the add box; confirm its row shows a 3-segment Need/Greed/Pass control defaulting to "Greed" (matching today's default), click through all three segments and confirm the value changes (cross-check via live file read after `/reload`), then remove it via the "x" button. Explicitly test the **zero-items** state (remove every override, confirm the list area renders as a clean empty flat box with no stray row remnants) and the **many-items** state (add 6+ overrides, confirm the list scrolls internally via the existing scrollbar and nothing pushes past the panel's visible bounds) — both Review Focus items
- [ ] **Step 5: Commit**
  ```bash
  git add QuickRoll.lua
  git commit -m "Restyle item-override rows as 3-segment controls; fix list container and label/header overflow bug"
  ```

---

### Task 5: Section dividers, final polish, version bump, full regression pass

**Files:**
- Modify: `QuickRoll.lua` (add `QuickRollUIKit.Divider` calls between each section in `BuildOptionsPanel()`)
- Modify: `QuickRoll.toc` (version bump)

**Interfaces:**
- Consumes: `QuickRollUIKit.Divider(parent)` (Task 1)
- Produces: no new interfaces — this task is visual polish plus a full regression pass over everything built in Tasks 1-4 plus everything that existed before this redesign (profile switching, bind-confirm, slash commands)

- [ ] **Step 1: Add dividers between sections** — insert a `QuickRollUIKit.Divider(panel)` (spanning the panel's width, in `QuickRollUIKit.Colors.divider`) between the top-toggles block and the profile block, between the profile block and the rarity block, and between the rarity block and the item-overrides block, replacing the current blank negative-offset gaps
- [ ] **Step 2: Bump `QuickRoll.toc`'s `## Version`** to the next version number after whatever was last deployed (check the current `.toc` value first — this redesign should ship as its own version bump, separate from the v1.22 bind-confirm diagnostic already shipped)
- [ ] **Step 3: Deploy** — `.\deploy.ps1`
- [ ] **Step 4: Full manual regression pass in-game** — `/reload`, open `/qr` and walk every control: all three top toggles, profile New/Delete/Make Default (including the actual popups they trigger), all three rarity rows' four segments each, the add-item box (paste a link, type a name, type an ID), every item row's three segments and its remove button, then **switch profiles** (Review Focus: confirm every widget — toggles, segments — re-syncs to the new profile's values, not left showing the old profile's state)ic. Separately, confirm the v1.22 bind-confirm success/fail print (unrelated code path, not touched by this redesign, but verify no regression) still fires correctly by looting a bind-on-pickup item
- [ ] **Step 5: Persistence check** — change one rarity rule and one item override, fully exit and relaunch WoW (not just `/reload`), and read the live SavedVariables file directly to confirm both changes survived — the project's own standing verification rule for any change touching this panel
- [ ] **Step 6: Commit**
  ```bash
  git add QuickRoll.lua QuickRoll.toc
  git commit -m "Add section dividers; vX.XX - settings UI redesign complete"
  ```
- [ ] **Step 7: Push** — `git push origin master` (no tag — per standing project rule, a version tag is never created/pushed without explicit user go-ahead)
