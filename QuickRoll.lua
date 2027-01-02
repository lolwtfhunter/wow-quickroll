-- QuickRoll: lightweight auto Need/Greed/Pass on loot rolls.
-- Standalone addon - no dependency on any other addon.

local PREFIX = "|cff33ff99QuickRoll:|r "

local QUALITY_LABEL = {
    [2] = "Green (Uncommon)",
    [3] = "Blue (Rare)",
    [4] = "Purple (Epic)",
}
local QUALITY_ORDER = { 2, 3, 4 }

local ROLL_TYPE = { need = 1, greed = 2, pass = 0 }
local ROLL_LABEL = { need = "Need", greed = "Greed", pass = "Pass" }
local CYCLE_ORDER = { "off", "need", "greed", "pass" }

-------------------------------------------------------------------------------
--  Profiles: one named settings bundle per profile, assignable per character,
--  via AceDB-3.0 - see CLAUDE.md's "switched to AceDB-3.0" entry for why.
--  Short version: QuickRoll's own hand-rolled profile/SavedVariables system
--  went through seven increasingly elaborate from-scratch versions (v1.1-
--  v1.7) without ever getting a confirmed-clean persistence test. AceDB-3.0
--  is the WoW addon ecosystem's standard library for exactly this problem
--  (profile-based settings, shared/swappable per character, account-wide
--  storage with correct SavedVariables restore) - it's already embedded and
--  working on THIS exact account/client by several other installed addons
--  (BigWigs, GatherMate2, Questie, DeleteCheapestItem, AtlasLootContinued),
--  so this stops reinventing something already solved, rather than
--  attempting an eighth hand-rolled fix. QuickRollSettingsDB itself is still
--  account-wide, so every profile/assignment lives in the same place on
--  disk this client syncs across computers (if anything syncs it at all) -
--  no separate cross-computer mechanism needed.
-------------------------------------------------------------------------------

local function NonEmpty(s)
    if s and s ~= "" then return s end
    return nil
end

-- MUST exactly match AceDB-3.0's own internal `charKey` formula (see its
-- `RegionalUniqueNamesEnabled` branch, AceDB-3.0.lua lines ~255-282) - this
-- client runs with that feature on (confirmed directly: the live
-- SavedVariables file's `profileKeys` key is the bare two-word name, e.g.
-- "Talon Stormshot", not "Name - Realm"), so a plain realm-based formula
-- here would never match AceDB's real key.
local function GetAceCharKey()
    if RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() then
        local name, surname = UnitNameUnmodified("player")
        return name .. " " .. surname
    end
    return UnitNameUnmodified("player") .. " - " .. GetRealmName()
end

if type(QuickRollSettingsDB) ~= "table" then QuickRollSettingsDB = {} end

-- One-time migration from the old hand-rolled QuickRollSettingsDB shape
-- (flat enabled/promptOnUnhandledRoll/autoConfirmBind/defaultBindSet, plus
-- a profiles/charProfile/defaultProfile trio) into the shape AceDB-3.0
-- expects, on the SAME SavedVariables global, before handing it to AceDB -
-- so upgrading from v1.7 doesn't lose anything. Only runs once: the "needs
-- migration" signal is the old flat `enabled` field still being present at
-- the top level, which AceDB itself never writes there.
if type(QuickRollSettingsDB) == "table" and QuickRollSettingsDB.enabled ~= nil and not QuickRollSettingsDB.profileKeys then
    local old = QuickRollSettingsDB
    old.global = old.global or {}
    old.global.enabled = old.enabled
    old.global.promptOnUnhandledRoll = old.promptOnUnhandledRoll
    old.global.autoConfirmBind = old.autoConfirmBind
    old.global.defaultBindSet = old.defaultBindSet
    old.enabled, old.promptOnUnhandledRoll, old.autoConfirmBind, old.defaultBindSet = nil, nil, nil, nil

    -- old.profiles is already the exact shape AceDB expects (name ->
    -- {raritySettings=.., itemOverrides=..}) - left as-is, AceDB picks it
    -- up directly as its own `self.profiles`.

    -- Carry over THIS character's current profile assignment specifically -
    -- the old and new per-character key formats differ (old: "Name-Realm",
    -- AceDB's own: "Name - Realm"), so a blanket dictionary copy can't map
    -- every character losslessly, but the one that matters right now (the
    -- character actually logging in) can be computed directly from both
    -- formulas and carried across.
    if old.charProfile then
        local oldKey = (UnitName("player") or "?") .. "-" .. (NonEmpty(GetRealmName()) or "?")
        local assigned = old.charProfile[oldKey]
        if assigned and old.profiles and old.profiles[assigned] then
            old.profileKeys = old.profileKeys or {}
            old.profileKeys[GetAceCharKey()] = assigned
        end
        old.charProfile = nil
    end
    old.defaultProfile = nil
    print(PREFIX .. "Migrated your existing settings to a more reliable save system - everything should look the same, but let us know if something's off.")
end

local defaults = {
    global = {
        enabled = true,
        promptOnUnhandledRoll = true,
        autoConfirmBind = false,
        defaultBindSet = false,
    },
    profile = {
        raritySettings = {},
        itemOverrides = {},
    },
}

-- Captured before AceDB's :New() touches anything, so "Make Default" below
-- can tell a genuinely-new character (never assigned a profile before) from
-- one just re-logging in - AceDB itself always defaults new characters to
-- the literal profile named "Default" (passing `true` as the 3rd argument
-- to :New() below means exactly that), but QuickRoll's own "Make Default"
-- button lets the player redirect that to a different profile of their
-- choosing, same as the old hand-rolled version did. Previously used a
-- realm-based formula that never matched AceDB's real key on this client
-- (see `GetAceCharKey` above) - `isFirstLoginForThisCharacter` was
-- silently always true for every character, every login, which would have
-- made "Make Default" force EVERY login back onto the preferred profile,
-- discarding whatever profile was actually active, the instant that
-- feature was ever used.
local aceCharKey = GetAceCharKey()
local isFirstLoginForThisCharacter = not (type(QuickRollSettingsDB) == "table"
    and QuickRollSettingsDB.profileKeys and QuickRollSettingsDB.profileKeys[aceCharKey])

local aceDB = LibStub("AceDB-3.0"):New("QuickRollSettingsDB", defaults, true)
local db = aceDB.global

if isFirstLoginForThisCharacter and db.preferredDefaultProfile
    and db.preferredDefaultProfile ~= "Default" and aceDB.profiles[db.preferredDefaultProfile] then
    aceDB:SetProfile(db.preferredDefaultProfile)
end

local profile = aceDB.profile
local activeProfileName = aceDB:GetCurrentProfile()

-- Assigned once the options panel is built; safe no-op default so an early
-- profile-change callback (shouldn't happen, but just in case) never errors.
local RefreshOptionsUI = function() end

local function OnProfileChanged(_, _, newName)
    profile = aceDB.profile
    activeProfileName = aceDB:GetCurrentProfile()
    RefreshOptionsUI()
end
aceDB:RegisterCallback("OnProfileChanged", OnProfileChanged)
aceDB:RegisterCallback("OnProfileCopied", OnProfileChanged)
aceDB:RegisterCallback("OnProfileReset", OnProfileChanged)

-- TEMPORARY diagnostic (v1.15) - NOT a permanent instrumentation layer,
-- removed again once this specific question is answered either way.
-- /dump is confirmed non-functional on this client (it echoes the typed
-- text back instead of evaluating it). v1.14's approach (print() directly
-- inside the PLAYER_LOGOUT handler) turned out to be unobservable too -
-- screen recordings confirmed the UI tears down within a single frame of
-- /reload being submitted, before any such print ever gets a chance to
-- render, and it also wasn't present in the chat scrollback after the
-- reload completed (checked directly - the old session's last line is
-- immediately followed by the new session's first addon-load line, no
-- diag line between them).
--
-- v1.15 instead writes the count into QuickRollSettingsDB itself (a
-- sibling key, same global that's already proven to reliably save/load
-- every other session - profileKeys and defaultBindSet both survive
-- correctly) during PLAYER_LOGOUT, then PRINTS that stored value back out
-- at the START of the *next* load - turning "was it still there right
-- after AceDB's own cleanup" into an ordinary load-time message, which we
-- already know is visible and persists (the existing "QuickRoll: Loaded
-- ..." line proves that).
if QuickRollSettingsDB.diagRaritySettingsCountAtLogout ~= nil then
    local n = QuickRollSettingsDB.diagRaritySettingsCountAtLogout
    print(PREFIX .. ("diag: raritySettings had %d entr%s at last logout"):format(
        n, n == 1 and "y" or "ies"))
    QuickRollSettingsDB.diagRaritySettingsCountAtLogout = nil
end

do
    local diagFrame = CreateFrame("Frame")
    diagFrame:RegisterEvent("PLAYER_LOGOUT")
    diagFrame:SetScript("OnEvent", function()
        local count = 0
        if profile and profile.raritySettings then
            for _ in pairs(profile.raritySettings) do
                count = count + 1
            end
        end
        QuickRollSettingsDB.diagRaritySettingsCountAtLogout = count
    end)
end

local function GetProfileNames()
    local names = aceDB:GetProfiles()
    table.sort(names)
    return names
end

-- AceDB auto-creates a profile on first SetProfile to a new name - no
-- separate "create" step needed. Validated the same way AceDB itself would
-- (it raises a hard Lua error for an empty/too-long/all-whitespace name;
-- checking first here turns that into a normal chat message instead).
local function SwitchProfile(name)
    if type(name) ~= "string" then return end
    name = name:trim()
    local len = strlenutf8 and strlenutf8(name) or #name
    if len == 0 or len > 50 then
        print(PREFIX .. "Profile names must be between 1 and 50 characters.")
        return
    end
    aceDB:SetProfile(name)
end

-------------------------------------------------------------------------------
--  Decision logic
-------------------------------------------------------------------------------

local function DecideRollChoice(itemID, quality, canNeed, canGreed)
    local choice = profile.itemOverrides[itemID] or profile.raritySettings[quality]
    if not choice or choice == "off" then return nil end

    if choice == "need" and not canNeed then
        choice = canGreed and "greed" or "pass"
    elseif choice == "greed" and not canGreed then
        choice = "pass"
    end

    return choice
end

local function GetItemIDFromLink(link)
    if not link then return nil end
    return tonumber(link:match("item:(%d+)"))
end

-------------------------------------------------------------------------------
--  "Always Need/Greed/Pass" row - attached directly to Blizzard's own native
--  roll popup (GroupLootFrame1-4) rather than a separate floating frame, so
--  it reads as part of the same prompt instead of a second competing one.
--  Anchoring to the native frame also means it rides along for free when
--  Blizzard repositions/stacks multiple simultaneous roll popups itself.
-------------------------------------------------------------------------------

local GROUP_LOOT_FRAME_COUNT = 4
local alwaysRows = {}

local function CreateAlwaysRow(i)
    local nativeFrame = _G["GroupLootFrame" .. i]
    if not nativeFrame then return nil end

    local row = CreateFrame("Frame", nil, nativeFrame, "BackdropTemplate")
    row:SetSize(176, 22)
    row:SetPoint("TOP", nativeFrame, "BOTTOM", 0, -1)
    row:SetFrameStrata(nativeFrame:GetFrameStrata())
    row:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 8,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    row:SetBackdropColor(0, 0, 0, 0.75)
    row:Hide()

    local label = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    label:SetPoint("LEFT", 6, 0)
    label:SetText("Always:")

    local closeButton = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    closeButton:SetSize(16, 16)
    closeButton:SetPoint("RIGHT", -2, 0)
    closeButton:SetScript("OnClick", function()
        row.boundRollID = nil
        row:Hide()
    end)

    local buttons = {}
    local lastAnchor
    for _, choice in ipairs({ "need", "greed", "pass" }) do
        local btn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        btn:SetSize(44, 18)
        if lastAnchor then
            btn:SetPoint("LEFT", lastAnchor, "RIGHT", 2, 0)
        else
            btn:SetPoint("LEFT", label, "RIGHT", 4, 0)
        end
        btn:SetText(ROLL_LABEL[choice])
        buttons[choice] = btn
        lastAnchor = btn
    end
    row.buttons = buttons

    -- The native frame gets reused for a later, different roll - make sure
    -- a stale row can never linger on top of that new roll.
    nativeFrame:HookScript("OnHide", function()
        row.boundRollID = nil
        row:Hide()
    end)

    return row
end

local function GetAlwaysRow(i)
    if not alwaysRows[i] then
        alwaysRows[i] = CreateAlwaysRow(i)
    end
    return alwaysRows[i]
end

local function HideAlwaysRowForRoll(rollID)
    for i = 1, GROUP_LOOT_FRAME_COUNT do
        local row = alwaysRows[i]
        if row and row.boundRollID == rollID then
            row.boundRollID = nil
            row:Hide()
        end
    end
end

local function TryAttachAlwaysRow(rollID, itemID, link, name, attempts)
    if not db.promptOnUnhandledRoll then return end

    for i = 1, GROUP_LOOT_FRAME_COUNT do
        local nativeFrame = _G["GroupLootFrame" .. i]
        if nativeFrame and nativeFrame:IsShown() and nativeFrame.rollID == rollID then
            local row = GetAlwaysRow(i)
            if row then
                row.boundRollID = rollID
                for choice, btn in pairs(row.buttons) do
                    btn:SetScript("OnClick", function()
                        profile.itemOverrides[itemID] = choice
                        RollOnLoot(rollID, ROLL_TYPE[choice])
                        print(PREFIX .. ("Will always %s: %s"):format(ROLL_LABEL[choice], link or name or ("item " .. itemID)))
                        RefreshOptionsUI()
                    end)
                end
                row:Show()
            end
            return
        end
    end

    attempts = attempts or 0
    if attempts < 10 then
        C_Timer.After(0.15, function() TryAttachAlwaysRow(rollID, itemID, link, name, attempts + 1) end)
    end
end

hooksecurefunc("RollOnLoot", function(rollID)
    HideAlwaysRowForRoll(rollID)
end)

-------------------------------------------------------------------------------
--  Loot roll handling
-------------------------------------------------------------------------------

local rollFrame = CreateFrame("Frame")
rollFrame:RegisterEvent("START_LOOT_ROLL")
rollFrame:RegisterEvent("CANCEL_LOOT_ROLL")
rollFrame:SetScript("OnEvent", function(self, event, rollID)
    if event == "CANCEL_LOOT_ROLL" then
        HideAlwaysRowForRoll(rollID)
        return
    end

    if not db.enabled then return end

    local function TryDecide(attempts)
        local _, name, _, quality, _, canNeed, canGreed = GetLootRollItemInfo(rollID)
        local link = GetLootRollItemLink(rollID)
        local itemID = GetItemIDFromLink(link)

        if not quality or not itemID then
            if attempts < 5 then
                C_Timer.After(0.3, function() TryDecide(attempts + 1) end)
            end
            return
        end

        local choice = DecideRollChoice(itemID, quality, canNeed, canGreed)
        if choice then
            RollOnLoot(rollID, ROLL_TYPE[choice])
            print(PREFIX .. ("Auto-%s: %s"):format(ROLL_LABEL[choice], link or ("item " .. itemID)))
        else
            TryAttachAlwaysRow(rollID, itemID, link, name)
        end
    end

    TryDecide(0)
end)

-------------------------------------------------------------------------------
--  "Looting X will bind it to you" confirmation - a separate popup from the
--  roll itself, shown when actually looting a BoP item. Optional bypass.
-------------------------------------------------------------------------------

-- Intercepting at StaticPopup_Show itself (rather than ACTING on our own
-- LOOT_BIND_CONFIRM event alongside Blizzard's default UI) sidesteps any
-- event-ordering race between the two listeners - this fires exactly once,
-- synchronously, for the exact popup Blizzard itself is about to show, with
-- the real slot already available as its own `data` argument. A race here
-- previously left the native popup sitting on screen (looking like it was
-- "blocking" everything) even though the setting was on.
--
-- LOOT_BIND_CONFIRM is still listened for below, but only to RECORD which
-- slot Blizzard itself says needs a bind confirmation right now - a
-- corroborating signal for the loot-state fallback further down, not a
-- second trigger path, so the race avoided above can't come back.
local lastBindConfirmSlot, lastBindConfirmTime
do
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("LOOT_BIND_CONFIRM")
    watcher:SetScript("OnEvent", function(_, _, slot)
        lastBindConfirmSlot = slot
        lastBindConfirmTime = GetTime()
    end)
end

-- An item QuickRoll already has a rule for (a rarity rule, or a specific
-- override - including one just set via an "Always" click) has already had
-- its real decision made; the bind confirmation adds nothing further for
-- the player to decide, so it bypasses automatically regardless of the
-- general toggle below. Returns a reason string too, purely for the debug
-- print below - this is what to read if the popup ever shows unexpectedly.
local function SlotHasQuickRollRule(slot)
    local link = GetLootSlotLink and GetLootSlotLink(slot)
    local itemID = link and GetItemIDFromLink(link)
    if not itemID then
        return false, "couldn't identify the item for this loot slot"
    end

    if profile.itemOverrides[itemID] then
        return true, ("item override: %s"):format(ROLL_LABEL[profile.itemOverrides[itemID]] or profile.itemOverrides[itemID])
    end

    local _, _, _, _, quality = GetLootSlotInfo(slot)
    local rule = quality and profile.raritySettings[quality]
    if rule and rule ~= "off" then
        return true, ("rarity rule: %s"):format(ROLL_LABEL[rule] or rule)
    end

    return false, ("no override or rarity rule for itemID %d (quality %s)"):format(itemID, tostring(quality))
end

-- Blizzard shows a near-identically-worded "will bind it to you" popup for
-- EQUIPPING a bind-on-equip item from your bags (key "EQUIP_BIND"), separate
-- from the loot one (key "LOOT_BIND") this feature is meant for. A text-based
-- fallback match previously caught the equip popup too, and since its `data`
-- isn't a loot slot number, passing it to GetLootSlotLink threw a hard error
-- (seen in-game: "QuickRoll.lua:303: Usage: GetLootSlotLink(slot)") - so the
-- numeric-`data` check below is the real safeguard against ever acting on
-- that popup, not the literal key name.
--
-- This client ("Forever") has already shown other nonstandard API behavior
-- (GetRealmName() returning "" instead of nil, handled in CharKey above) -
-- its loot-bind popup may not actually be registered under the key
-- "LOOT_BIND" at all, and a real case (Frayed Abomination Stitching) showed
-- the template-text fallback below ALSO failing to match, even though the
-- popup's wording was the standard "will bind it to you" - most likely
-- because this server's version of that dialog sets its `.text` field to a
-- function (computed per-call) rather than a plain string, which the text
-- fallback can't read without knowing that function's own call signature.
--
-- Final fallback: corroborated by Blizzard's own LOOT_BIND_CONFIRM event
-- (see the watcher above), not just "data looks like a plausible loot slot
-- number." An earlier version of this fallback only checked that `data`
-- fell within 1..GetNumLootItems() while the loot window was open - too
-- loose: loot windows commonly only have a handful of slots, so an entirely
-- unrelated StaticPopup_Show (a delete-item confirmation, a trade/mail
-- popup, anything else that happens to fire mid-loot with a small numeric
-- `data` of its own) could coincidentally land in that same tiny range and
-- get silently treated as a loot-bind confirmation - which would hide that
-- unrelated popup and call ConfirmLootSlot on the wrong slot. Requiring
-- `data` to match the EXACT slot LOOT_BIND_CONFIRM just reported, and
-- within a couple seconds of it, is a far more specific signal: Blizzard
-- itself is the one saying "this slot needs a bind confirmation," not an
-- inferred coincidence.
local function IsBindLootPopup(which, data)
    if type(data) ~= "number" then return false end
    if which == "LOOT_BIND" then return "key" end
    local def = StaticPopupDialogs[which]
    local text = def and def.text
    if type(text) == "string" and text:lower():find("bind it to you", 1, true) then
        return "text"
    end
    if lastBindConfirmSlot == data and lastBindConfirmTime and (GetTime() - lastBindConfirmTime) < 2 then
        return "loot-bind-event"
    end
    return false
end
-- Two residual edge cases, both acceptable: (1) if Blizzard's own loot UI's
-- LOOT_BIND_CONFIRM handler happens to run before this file's watcher frame
-- (registration/load-order dependent), StaticPopup_Show could fire before
-- lastBindConfirmTime is set for this slot - fails open/safe, just doesn't
-- auto-confirm that one time, same as if the setting were off. (2) looting
-- two items within 2 seconds where the second one reuses the exact same
-- slot index as the first's now-resolved bind confirmation could in theory
-- coincidentally match - narrow (needs same slot number reused, an
-- unrelated popup with that same numeric `data`, within the 2s window) and
-- far tighter than the loose range check this replaced.

-- One-time-per-key diagnostic: if this client's loot-bind popup is only
-- ever caught via a fallback (never the "LOOT_BIND" key itself), print the
-- real key and which fallback caught it once, so it can be hardcoded as a
-- second known-good key going forward instead of relying on a fallback
-- every time.
local seenBindPopupKeys = {}

hooksecurefunc("StaticPopup_Show", function(which, text_arg1, text_arg2, data)
    local matchedVia = IsBindLootPopup(which, data)
    if not matchedVia then return end

    if matchedVia ~= "key" and not seenBindPopupKeys[which] then
        seenBindPopupKeys[which] = true
        print(PREFIX .. ("Loot-bind confirmation uses popup key '%s' on this client (not 'LOOT_BIND') - matched via %s instead."):format(which, matchedVia))
    end

    local hasRule, reason = SlotHasQuickRollRule(data)
    if db.autoConfirmBind or hasRule then
        StaticPopup_Hide(which)
        ConfirmLootSlot(data)
    else
        print(PREFIX .. ("Didn't auto-confirm the bind prompt (popup key: %s): %s."):format(which, reason))
    end
end)

-------------------------------------------------------------------------------
--  Slash command
-------------------------------------------------------------------------------

-- Set by BuildOptionsPanel() once the options panel registers itself -
-- Settings.OpenToCategory needs the real engine-assigned numeric ID
-- (optionsCategory.ID), NOT the panel's name string. Passing a string here
-- throws "bad argument #1 to 'OpenSettingsPanel' (outside of expected
-- range - -2147483648 to 2147483647)" on this client - the identical bug
-- AHQuickPost hit and fixed the same way (see its CLAUDE.md, v2.59).
local optionsCategory
local optionsPanelFrame

SLASH_QUICKROLL1 = "/qr"
SLASH_QUICKROLL2 = "/quickroll"
SlashCmdList["QUICKROLL"] = function(msg)
    msg = (msg or ""):lower():trim()
    if msg == "on" then
        db.enabled = true
        print(PREFIX .. "Enabled.")
    elseif msg == "off" then
        db.enabled = false
        print(PREFIX .. "Disabled.")
    elseif msg == "test2" then
        -- TEMPORARY diagnostic (v1.17) - isolates whether this client's
        -- native save has a nesting-depth problem specifically. `/qr test`
        -- (a depth-1 plain key) already confirmed mid-session writes
        -- survive fine; profiles.Default.raritySettings (depth 3 from
        -- QuickRollSettingsDB: profiles -> Default -> raritySettings,
        -- with quality->choice entries a 4th level down) never has. This
        -- writes an isolated, AceDB-independent table of the same shape/
        -- depth directly as a sibling key, so a reload can show exactly
        -- which depth level survives and which doesn't.
        QuickRollSettingsDB.diagNestTest = {
            level2 = {
                level3 = "hello-" .. date("%H:%M:%S"),
            },
        }
        print(PREFIX .. "diag: wrote diagNestTest (3 levels deep)")
    elseif msg == "test3" then
        -- TEMPORARY diagnostic (v1.18) - test2 proved a FRESH top-level
        -- assignment of a nested table survives fine, even 3 levels deep.
        -- The one thing raritySettings has that none of the earlier
        -- diagnostics reproduced: the table already EXISTED (created
        -- empty by AceDB's copyDefaults at load time), and the click only
        -- MUTATES it in place (profile.raritySettings[q] = x) - it never
        -- reassigns raritySettings, profiles.Default, or anything above
        -- it, this session. This tests exactly that pattern: run `/qr
        -- test3` once (creates diagMutateTest fresh this session - not
        -- the real test yet), /reload, then run `/qr test3` AGAIN in the
        -- new session (this time diagMutateTest already exists from disk,
        -- so only .foo gets mutated in place, nothing at or above
        -- diagMutateTest itself gets reassigned) - /reload once more and
        -- check whether THIS second change survived.
        if type(QuickRollSettingsDB.diagMutateTest) ~= "table" then
            QuickRollSettingsDB.diagMutateTest = {}
            print(PREFIX .. "diag: created diagMutateTest fresh (first run - reload, then run /qr test3 again)")
        else
            print(PREFIX .. "diag: diagMutateTest already existed - mutating .foo in place")
        end
        QuickRollSettingsDB.diagMutateTest.foo = date("%H:%M:%S")
        print(PREFIX .. ("diag: diagMutateTest.foo = %s"):format(QuickRollSettingsDB.diagMutateTest.foo))
    elseif msg == "test4" then
        -- TEMPORARY diagnostic (v1.19) - test3 proved mutating an already-
        -- existing PLAIN table in place survives fine. The one remaining
        -- difference: profile.raritySettings' own CONTAINER was created
        -- via AceDB's copyDefaults using rawset(dest, k, {}), not a plain
        -- `=` assignment like diagMutateTest's container. Reproduces that
        -- exact creation method directly, outside AceDB entirely, to test
        -- whether rawset-created containers behave differently. Same two-
        -- run protocol as test3: run once, /reload, run again, /reload,
        -- then check diagRawsetTest.bar.
        if type(QuickRollSettingsDB.diagRawsetTest) ~= "table" then
            rawset(QuickRollSettingsDB, "diagRawsetTest", {})
            print(PREFIX .. "diag: rawset-created diagRawsetTest fresh (first run - reload, then run /qr test4 again)")
        else
            print(PREFIX .. "diag: diagRawsetTest already existed - mutating .bar in place")
        end
        QuickRollSettingsDB.diagRawsetTest.bar = date("%H:%M:%S")
        print(PREFIX .. ("diag: diagRawsetTest.bar = %s"):format(QuickRollSettingsDB.diagRawsetTest.bar))
    elseif msg == "test5" then
        -- TEMPORARY diagnostic (v1.19) - the single most direct remaining
        -- test: write into the REAL profile.raritySettings table (the
        -- exact one the rarity buttons themselves write to, same `profile`
        -- upvalue used everywhere else in this file) via a slash command
        -- instead of a button click. If this ALSO fails to survive, the
        -- bug is specifically about this AceDB-managed table, not about
        -- the UI button/closure. If this SURVIVES while the button click
        -- doesn't, the bug is in the options panel's button code/closures
        -- specifically, not AceDB or persistence at all.
        profile.raritySettings[2] = "greed"
        print(PREFIX .. ("diag: set profile.raritySettings[2] = %s directly"):format(tostring(profile.raritySettings[2])))
    elseif msg == "test6" then
        -- TEMPORARY diagnostic (v1.20) - tests the one theory that would
        -- reconcile EVERYTHING seen so far: this client is already known
        -- (see the 2026-12-23 entry in CLAUDE.md) to have a SavedVariables
        -- restore step that doesn't reliably complete before an addon's
        -- own file executes. AceDB-3.0's `:New()` captures `_G[name]`
        -- ONCE, at file-load time, into `aceDB.sv` (and from there into
        -- `profile`, a module-level upvalue never re-fetched afterward).
        -- Every write that's ever survived in this investigation
        -- (`/qr test`..`test4`) used the literal global name directly in
        -- the writing statement, which always re-reads whatever
        -- `QuickRollSettingsDB` CURRENTLY is. Every write that's ever
        -- failed went through `profile`/`aceDB.sv`. If a delayed restore
        -- replaces `_G["QuickRollSettingsDB"]` with a DIFFERENT table
        -- sometime after `:New()` already ran, `aceDB.sv` would be left
        -- pointing at an orphaned table nothing ever saves - explaining
        -- every single result so far in one stroke. This is a pure
        -- read-only identity check - no write, no reload needed, answer
        -- is immediate in chat.
        local sameObject = (aceDB.sv == QuickRollSettingsDB)
        print(PREFIX .. ("diag: aceDB.sv == QuickRollSettingsDB? %s"):format(tostring(sameObject)))
    elseif msg == "test" then
        -- TEMPORARY diagnostic (v1.16) - isolates whether an ordinary
        -- mid-session write (no AceDB, no PLAYER_LOGOUT handler involved
        -- at all - just a plain table field set from a slash command,
        -- same mechanism profileKeys/global already use successfully)
        -- survives a reload. Run `/qr test` mid-session, then /reload -
        -- whoever reads the live SavedVariables file after can check
        -- diagTestMarker directly; no need to catch anything in chat.
        QuickRollSettingsDB.diagTestMarker = date("%H:%M:%S")
        print(PREFIX .. ("diag: set diagTestMarker to %s"):format(QuickRollSettingsDB.diagTestMarker))
    else
        if Settings and Settings.OpenToCategory and optionsCategory then
            Settings.OpenToCategory(optionsCategory.ID)
        elseif InterfaceOptionsFrame_OpenToCategory and optionsPanelFrame then
            InterfaceOptionsFrame_OpenToCategory(optionsPanelFrame)
            InterfaceOptionsFrame_OpenToCategory(optionsPanelFrame)
        end
    end
end

-------------------------------------------------------------------------------
--  Options panel
-------------------------------------------------------------------------------

local function CreateItemRow(parent, itemID, choice, onRemove)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(260, 22)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", row, "LEFT", 0, 0)

    local removeButton = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    removeButton:SetSize(20, 20)
    removeButton:SetText("x")
    removeButton:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    removeButton:SetScript("OnClick", function() onRemove(itemID) end)

    local actionButton = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    actionButton:SetSize(60, 20)
    actionButton:SetPoint("RIGHT", removeButton, "LEFT", -4, 0)
    actionButton:SetText(ROLL_LABEL[choice] or "Greed")
    actionButton:SetScript("OnClick", function(self)
        local order = { "need", "greed", "pass" }
        local cur = profile.itemOverrides[itemID] or "greed"
        local idx = 1
        for i, v in ipairs(order) do
            if v == cur then idx = i break end
        end
        local nextChoice = order[(idx % #order) + 1]
        profile.itemOverrides[itemID] = nextChoice
        self:SetText(ROLL_LABEL[nextChoice])
    end)

    local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    nameText:SetPoint("RIGHT", actionButton, "LEFT", -6, 0)
    nameText:SetJustifyH("LEFT")
    nameText:SetText("Item " .. itemID)

    local itemName, _, itemQuality, _, _, _, _, _, _, itemIcon = GetItemInfo(itemID)
    if itemName then
        nameText:SetText(itemName)
        local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[itemQuality]
        if c then nameText:SetTextColor(c.r, c.g, c.b) end
    end
    if itemIcon then icon:SetTexture(itemIcon) end

    return row
end

local itemRows = {}

local function RefreshItemList(listContent)
    for _, row in ipairs(itemRows) do
        row:Hide()
        row:SetParent(nil)
    end
    wipe(itemRows)

    local y = 0
    local ids = {}
    for itemID in pairs(profile.itemOverrides) do
        table.insert(ids, itemID)
    end
    table.sort(ids)

    for _, itemID in ipairs(ids) do
        local row = CreateItemRow(listContent, itemID, profile.itemOverrides[itemID], function(removedID)
            profile.itemOverrides[removedID] = nil
            RefreshItemList(listContent)
        end)
        row:SetParent(listContent)
        row:SetPoint("TOPLEFT", listContent, "TOPLEFT", 4, -y)
        row:Show()
        table.insert(itemRows, row)
        y = y + 24
    end

    listContent:SetHeight(math.max(y, 1))
end

local function GetItemIDFromInput(input)
    input = input and input:trim()
    if not input or input == "" then return nil end

    local linkID = input:match("item:(%d+)")
    if linkID then return tonumber(linkID) end

    local numericID = tonumber(input)
    if numericID then return numericID end

    -- Resolve by name via the client's local item cache - works for any
    -- item the player has already seen once (tooltip, bags, vendor, etc.),
    -- since that's the only way the client even knows the name exists.
    local _, link = GetItemInfo(input)
    if link then
        return tonumber(link:match("item:(%d+)"))
    end

    return nil
end

local function GetPopupEditBox(self)
    return self.EditBox or self.editBox
end

-------------------------------------------------------------------------------
--  Keybind: add the hovered item to the Need/Greed/Pass list after the fact
--  (e.g. it's already sitting in your bags from a loot you didn't have a
--  rule for yet). See Bindings.xml.
-------------------------------------------------------------------------------

BINDING_HEADER_QUICKROLL = "QuickRoll"
BINDING_NAME_QUICKROLL_ADDITEM = "Add Hovered Item to Need/Greed/Pass List"

local addItemMenuFrame = CreateFrame("Frame", "QuickRollAddItemMenuFrame", UIParent, "UIDropDownMenuTemplate")

function QuickRoll_AddHoveredItemKey()
    local _, link = GameTooltip:GetItem()
    if not link then
        print(PREFIX .. "No item under your cursor.")
        return
    end

    local itemID = GetItemIDFromLink(link)
    if not itemID then
        print(PREFIX .. "Couldn't identify that item.")
        return
    end

    local function SetOverride(choice)
        profile.itemOverrides[itemID] = choice
        print(PREFIX .. ("Added to Always %s: %s"):format(ROLL_LABEL[choice], link))
        RefreshOptionsUI()
    end

    local menuList = {
        { text = link, isTitle = true, notCheckable = true },
        { text = "Always Need", notCheckable = true, func = function() SetOverride("need") end },
        { text = "Always Greed", notCheckable = true, func = function() SetOverride("greed") end },
        { text = "Always Pass", notCheckable = true, func = function() SetOverride("pass") end },
    }

    if profile.itemOverrides[itemID] then
        table.insert(menuList, {
            text = "Remove Override",
            notCheckable = true,
            func = function()
                profile.itemOverrides[itemID] = nil
                print(PREFIX .. ("Removed override: %s"):format(link))
                RefreshOptionsUI()
            end,
        })
    end

    EasyMenu(menuList, addItemMenuFrame, "cursor", 0, 0, "MENU")
end

-- Auto-assign a default key the first time this addon ever runs.
local bindLoader = CreateFrame("Frame")
bindLoader:RegisterEvent("PLAYER_LOGIN")
bindLoader:SetScript("OnEvent", function()
    if db.defaultBindSet then return end
    db.defaultBindSet = true
    if not GetBindingKey("QUICKROLL_ADDITEM") then
        SetBinding("CTRL-INSERT", "QUICKROLL_ADDITEM")
        SaveBindings(GetCurrentBindingSet())
        print(PREFIX .. "Keybind set: hover an item and press CTRL-INSERT to add it to your Need/Greed/Pass list. Change it anytime under Key Bindings > QuickRoll.")
    end
end)

StaticPopupDialogs["QUICKROLL_NEW_PROFILE"] = {
    text = "New profile name:",
    button1 = "Create",
    button2 = "Cancel",
    hasEditBox = true,
    OnAccept = function(self)
        local editBox = GetPopupEditBox(self)
        local name = editBox and editBox:GetText()
        name = name and name:trim()
        if name and name ~= "" then
            SwitchProfile(name)
        end
    end,
    EditBoxOnEnterPressed = function(self)
        self:GetParent().button1:Click()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

StaticPopupDialogs["QUICKROLL_DELETE_PROFILE"] = {
    text = "Delete profile '%s'? This cannot be undone.",
    button1 = "Delete",
    button2 = "Cancel",
    OnAccept = function(self, name)
        if not name or not aceDB.profiles[name] then return end
        local names = GetProfileNames()
        if #names <= 1 then
            print(PREFIX .. "Can't delete the only profile.")
            return
        end

        -- AceDB refuses to delete the active profile - this UI always
        -- deletes whichever one is currently active, so switch to some
        -- other existing profile first, then delete the old one.
        if name == activeProfileName then
            for _, otherName in ipairs(names) do
                if otherName ~= name then
                    aceDB:SetProfile(otherName)
                    break
                end
            end
        end
        if db.preferredDefaultProfile == name then
            db.preferredDefaultProfile = nil
        end
        aceDB:DeleteProfile(name, true)
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

local function BuildOptionsPanel()
    local panel = CreateFrame("Frame")
    panel.name = "QuickRoll"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("QuickRoll")

    local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    subtitle:SetJustifyH("LEFT")
    subtitle:SetWidth(520)
    subtitle:SetText("Automatically rolls Need/Greed/Pass on loot by item rarity, with per-item overrides. Only affects your own roll prompts.")

    local enableButton = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    enableButton:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -12)
    enableButton.Text:SetText("Enable QuickRoll")
    enableButton:SetChecked(db.enabled)
    enableButton:SetScript("OnClick", function(self)
        db.enabled = self:GetChecked() and true or false
    end)

    local promptButton = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    promptButton:SetPoint("TOPLEFT", enableButton, "BOTTOMLEFT", 0, -4)
    promptButton.Text:SetText("Pop up \"Always Need/Greed/Pass\" for unhandled rolls")
    promptButton:SetChecked(db.promptOnUnhandledRoll)
    promptButton:SetScript("OnClick", function(self)
        db.promptOnUnhandledRoll = self:GetChecked() and true or false
    end)

    local autoConfirmBindButton = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    autoConfirmBindButton:SetPoint("TOPLEFT", promptButton, "BOTTOMLEFT", 0, -4)
    autoConfirmBindButton.Text:SetText("Auto-confirm \"will bind\" loot prompts")
    autoConfirmBindButton:SetChecked(db.autoConfirmBind)
    autoConfirmBindButton:SetScript("OnClick", function(self)
        db.autoConfirmBind = self:GetChecked() and true or false
    end)

    local autoConfirmHelp = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    autoConfirmHelp:SetPoint("TOPLEFT", autoConfirmBindButton, "BOTTOMLEFT", 26, -2)
    autoConfirmHelp:SetJustifyH("LEFT")
    autoConfirmHelp:SetWidth(420)
    autoConfirmHelp:SetText("Items QuickRoll already has a rule for (rarity rule, override, or an \"Always\" click) always skip this popup. This setting additionally skips it for EVERY bind, including manual rolls with no rule - irreversible once confirmed, so it's off by default.")

    -- Profiles
    local profileHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    profileHeader:SetPoint("TOPLEFT", autoConfirmHelp, "BOTTOMLEFT", -26, -16)
    profileHeader:SetText("Profile (shared settings - assignable per character):")

    local profileDropdown = CreateFrame("Frame", "QuickRollProfileDropdown", panel, "UIDropDownMenuTemplate")
    profileDropdown:SetPoint("TOPLEFT", profileHeader, "BOTTOMLEFT", -16, -4)
    UIDropDownMenu_SetWidth(profileDropdown, 140)
    UIDropDownMenu_Initialize(profileDropdown, function()
        for _, name in ipairs(GetProfileNames()) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = name
            info.checked = (name == activeProfileName)
            info.func = function() SwitchProfile(name) end
            UIDropDownMenu_AddButton(info)
        end
    end)
    UIDropDownMenu_SetText(profileDropdown, activeProfileName)

    local newProfileButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    newProfileButton:SetSize(70, 22)
    newProfileButton:SetPoint("LEFT", profileDropdown, "RIGHT", 10, 2)
    newProfileButton:SetText("New")
    newProfileButton:SetScript("OnClick", function()
        StaticPopup_Show("QUICKROLL_NEW_PROFILE")
    end)

    local deleteProfileButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    deleteProfileButton:SetSize(70, 22)
    deleteProfileButton:SetPoint("LEFT", newProfileButton, "RIGHT", 6, 0)
    deleteProfileButton:SetText("Delete")
    deleteProfileButton:SetScript("OnClick", function()
        if #GetProfileNames() <= 1 then
            print(PREFIX .. "Can't delete the only profile.")
            return
        end
        StaticPopup_Show("QUICKROLL_DELETE_PROFILE", activeProfileName, nil, activeProfileName)
    end)

    local makeDefaultButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    makeDefaultButton:SetSize(110, 22)
    makeDefaultButton:SetPoint("LEFT", deleteProfileButton, "RIGHT", 6, 0)
    makeDefaultButton:SetText("Make Default")
    makeDefaultButton:SetScript("OnClick", function()
        db.preferredDefaultProfile = activeProfileName
        print(PREFIX .. ("'%s' is now the default profile for new characters."):format(activeProfileName))
    end)

    -- One-time reminder that this profile is shared account-wide, not just
    -- a per-character thing, since every control below writes directly into
    -- the active profile the instant it's changed - no "unsaved changes"/
    -- new-profile prompt exists anywhere in this addon (deliberately not
    -- built - see CLAUDE.md's UX writeup on why not). This is the smaller,
    -- lower-friction fix for the same worry that proposal was meant to
    -- solve: a player editing "Default" not realizing other characters
    -- assigned to it see the change too.
    local profileShareHelp = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    profileShareHelp:SetPoint("TOPLEFT", profileDropdown, "BOTTOMLEFT", -16, -10)
    profileShareHelp:SetWidth(480)
    profileShareHelp:SetJustifyH("LEFT")
    profileShareHelp:SetText("Changes below apply immediately to every character currently assigned to this profile, not just this one - click New and switch to it if you want this character's own separate settings.")

    local rarityHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    rarityHeader:SetPoint("TOPLEFT", profileShareHelp, "BOTTOMLEFT", 16, -16)
    rarityHeader:SetText("By rarity:")

    local anchor = rarityHeader
    local rarityButtons = {}
    for _, quality in ipairs(QUALITY_ORDER) do
        local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 4, -10)
        label:SetWidth(140)
        label:SetJustifyH("LEFT")
        label:SetText(QUALITY_LABEL[quality])

        local cycleButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        cycleButton:SetSize(80, 22)
        cycleButton:SetPoint("LEFT", label, "RIGHT", 8, 0)
        local current = profile.raritySettings[quality] or "off"
        cycleButton:SetText(current == "off" and "Off" or ROLL_LABEL[current])
        cycleButton:SetScript("OnClick", function(self)
            local cur = profile.raritySettings[quality] or "off"
            local idx = 1
            for i, v in ipairs(CYCLE_ORDER) do
                if v == cur then idx = i break end
            end
            local nextChoice = CYCLE_ORDER[(idx % #CYCLE_ORDER) + 1]
            profile.raritySettings[quality] = nextChoice
            self:SetText(nextChoice == "off" and "Off" or ROLL_LABEL[nextChoice])
        end)

        rarityButtons[quality] = cycleButton
        anchor = label
    end

    local itemHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    itemHeader:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -4, -24)
    itemHeader:SetText("Specific items (overrides rarity):")

    local addBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    addBox:SetSize(220, 20)
    addBox:SetAutoFocus(false)
    addBox:SetPoint("TOPLEFT", itemHeader, "BOTTOMLEFT", 6, -10)

    local addLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    addLabel:SetPoint("BOTTOMLEFT", addBox, "TOPLEFT", 0, 2)
    addLabel:SetText("Paste an item link, or type an item name/ID, then Enter:")

    local listFrame = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    listFrame:SetSize(280, 180)
    listFrame:SetPoint("TOPLEFT", addBox, "BOTTOMLEFT", -6, -16)
    listFrame:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    listFrame:SetBackdropColor(0, 0, 0, 0.5)

    local listScroll = CreateFrame("ScrollFrame", nil, listFrame, "UIPanelScrollFrameTemplate")
    listScroll:SetPoint("TOPLEFT", 6, -6)
    listScroll:SetPoint("BOTTOMRIGHT", -26, 6)

    local listContent = CreateFrame("Frame", nil, listScroll)
    listContent:SetSize(240, 1)
    listScroll:SetScrollChild(listContent)

    addBox:SetScript("OnEnterPressed", function(self)
        local text = self:GetText()
        local itemID = GetItemIDFromInput(text)
        if itemID then
            profile.itemOverrides[itemID] = profile.itemOverrides[itemID] or "greed"
            RefreshItemList(listContent)
        elseif text and text:trim() ~= "" and not tonumber(text) and not text:match("item:%d+") then
            print(PREFIX .. ("Don't recognize \"%s\" - it needs to have shown up in a tooltip, bags, or vendor at least once this session."):format(text))
        end
        self:SetText("")
        self:ClearFocus()
    end)

    hooksecurefunc("ChatEdit_InsertLink", function(link)
        if addBox:HasFocus() and link then
            addBox:Insert(link)
        end
    end)

    RefreshItemList(listContent)

    RefreshOptionsUI = function()
        enableButton:SetChecked(db.enabled)
        promptButton:SetChecked(db.promptOnUnhandledRoll)
        autoConfirmBindButton:SetChecked(db.autoConfirmBind)
        for quality, btn in pairs(rarityButtons) do
            local cur = profile.raritySettings[quality] or "off"
            btn:SetText(cur == "off" and "Off" or ROLL_LABEL[cur])
        end
        RefreshItemList(listContent)
        UIDropDownMenu_SetText(profileDropdown, activeProfileName)
    end

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(category)
        optionsCategory = category
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
        optionsPanelFrame = panel
    end

    return panel
end

BuildOptionsPanel()

local function SummarizeLoadedState()
    local parts = {}
    for _, quality in ipairs(QUALITY_ORDER) do
        local rule = profile.raritySettings[quality]
        if rule and rule ~= "off" then
            table.insert(parts, ("%s=%s"):format(QUALITY_LABEL[quality]:match("^%a+"), ROLL_LABEL[rule]))
        end
    end
    local itemCount = 0
    for _ in pairs(profile.itemOverrides) do itemCount = itemCount + 1 end
    table.insert(parts, itemCount .. " item override(s)")
    return table.concat(parts, ", ")
end

print(PREFIX .. ("Loaded. Profile \"%s\": %s. Type /qr to open settings."):format(activeProfileName, SummarizeLoadedState()))
