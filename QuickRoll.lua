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

-- Three files run before this one (QuickRollCapture.lua,
-- QuickRollSettingsDB_Restore.lua - a symlink to the live save file -, then
-- QuickRollMerge.lua), working around a confirmed WoW Forever client bug
-- where SavedVariables are never restored natively AND the save mechanism
-- appears bound to whatever table object it originally created, ignoring
-- any later reassignment - see CLAUDE.md "SavedVariables never restored"
-- and the later "save mechanism freezes a snapshot" update for the full
-- mechanism. By the time this line runs, QuickRollSettingsDB should be the
-- client's own original table object, now populated with the real saved
-- data. Defensive guard, not expected in normal operation: if the live save
-- file were ever read mid-write (a real, if rare, risk of depending on a
-- live, actively-overwritten file instead of Blizzard's own buffered
-- restore) and ended up setting it to something other than a table, fall
-- back to a fresh one instead of erroring on the very first `d.enabled`
-- index below.
if type(QuickRollSettingsDB) ~= "table" then QuickRollSettingsDB = {} end
QuickRollSettingsDB = QuickRollSettingsDB or {}

-- One-time migration (2026-12-23 rename, QuickRollDB -> QuickRollSettingsDB -
-- part of the SavedVariables-persistence investigation, see CLAUDE.md): a
-- player who already has real data under the OLD global name must not
-- silently lose it just because the variable it lives under changed name -
-- same "never discard user data" rule this project already follows for the
-- raritySettings/itemOverrides flat-to-profile migration below. Only runs
-- once: if QuickRollSettingsDB is still completely empty (a fresh install,
-- or this migration already ran a prior session) but the old global has
-- real content, copy it over wholesale - it's the exact same shape either
-- way, just a renamed container.
-- Copies keys IN PLACE rather than reassigning QuickRollSettingsDB to the
-- QuickRollDB table object - a plain reassignment here would reintroduce
-- the exact table-identity bug QuickRollCapture.lua/QuickRollMerge.lua
-- (above) exist to fix: by this point QuickRollSettingsDB may already be
-- the client's own original, save-bound table object, and swapping it out
-- for a different one would silently orphan it again, this time via the
-- migration path instead of the restore path.
if type(QuickRollDB) == "table" and next(QuickRollDB) ~= nil and next(QuickRollSettingsDB) == nil then
    for k, v in pairs(QuickRollDB) do
        QuickRollSettingsDB[k] = v
    end
    print("|cff33ff99QuickRoll:|r migrated your existing settings from the old save format - nothing should have changed, but let us know if something looks off.")
end

-------------------------------------------------------------------------------
--  Profiles: one named settings bundle per profile, assignable per character.
--  QuickRollSettingsDB itself is account-wide, so every profile/assignment already
--  lives in the same place on disk this client syncs across computers (if
--  anything syncs it at all) - no separate cross-computer mechanism needed.
-------------------------------------------------------------------------------

local function NonEmpty(s)
    if s and s ~= "" then return s end
    return nil
end

-- GetRealmName() can return "" (not nil) on some servers - treat that the
-- same as missing rather than producing a malformed "Name-" key.
local function CharKey()
    local name = UnitName("player") or "?"
    local realm = NonEmpty(GetRealmName()) or "?"
    return name .. "-" .. realm
end

local function EnsureDB()
    local d = QuickRollSettingsDB
    if d.enabled == nil then d.enabled = true end
    if d.promptOnUnhandledRoll == nil then d.promptOnUnhandledRoll = true end
    if d.autoConfirmBind == nil then d.autoConfirmBind = false end
    d.profiles = d.profiles or {}
    d.charProfile = d.charProfile or {}
    d.defaultProfile = d.defaultProfile or "Default"

    -- One-time migration: the very first version of this addon stored
    -- raritySettings/itemOverrides flat on QuickRollSettingsDB, before profiles
    -- existed.
    if d.raritySettings or d.itemOverrides then
        local p = d.profiles[d.defaultProfile] or {}
        d.profiles[d.defaultProfile] = p
        p.raritySettings = p.raritySettings or {}
        p.itemOverrides = p.itemOverrides or {}
        for q, choice in pairs(d.raritySettings or {}) do
            p.raritySettings[q] = p.raritySettings[q] or choice
        end
        for itemID, choice in pairs(d.itemOverrides or {}) do
            p.itemOverrides[itemID] = p.itemOverrides[itemID] or choice
        end
        d.raritySettings = nil
        d.itemOverrides = nil
    end

    return d
end

local db = EnsureDB()

-- Temporary, readable-in-game diagnostic (not written to SavedVariables
-- this time) for the restore-fix investigation - prints once, on
-- PLAYER_ENTERING_WORLD (so it's visible in chat without needing to log
-- out first), showing exactly what EnsureDB() produced THIS session from
-- whatever QuickRollSettingsDB_Restore.lua loaded. Remove once resolved.
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        print(PREFIX .. ("[debug] after EnsureDB(): autoConfirmBind=%s promptOnUnhandledRoll=%s profiles=%s charProfile=%s defaultProfile=%s legacy_raritySettings=%s legacy_itemOverrides=%s debugLogoutSnapshot=%s"):format(
            tostring(db.autoConfirmBind), tostring(db.promptOnUnhandledRoll), tostring(db.profiles ~= nil),
            tostring(db.charProfile ~= nil), tostring(db.defaultProfile), tostring(db.raritySettings ~= nil),
            tostring(db.itemOverrides ~= nil), tostring(db.debugLogoutSnapshot)))
    end)
end

local function EnsureProfile(name)
    db.profiles[name] = db.profiles[name] or {}
    local p = db.profiles[name]
    p.raritySettings = p.raritySettings or {}
    p.itemOverrides = p.itemOverrides or {}
    return p
end

local function GetActiveProfileName()
    return db.charProfile[CharKey()] or db.defaultProfile or "Default"
end

local function GetProfileNames()
    local names = {}
    for name in pairs(db.profiles) do
        table.insert(names, name)
    end
    table.sort(names)
    return names
end

local activeProfileName = GetActiveProfileName()
local profile = EnsureProfile(activeProfileName)

-- Assigned once the options panel is built; safe no-op default so an early
-- SwitchProfile call (shouldn't happen, but just in case) never errors.
local RefreshOptionsUI = function() end

local function SwitchProfile(name)
    activeProfileName = name
    profile = EnsureProfile(name)
    db.charProfile[CharKey()] = name
    RefreshOptionsUI()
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
    else
        if Settings and Settings.OpenToCategory then
            Settings.OpenToCategory("QuickRoll")
        else
            InterfaceOptionsFrame_OpenToCategory("QuickRoll")
            InterfaceOptionsFrame_OpenToCategory("QuickRoll")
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
        if not name or not db.profiles[name] then return end
        if #GetProfileNames() <= 1 then
            print(PREFIX .. "Can't delete the only profile.")
            return
        end

        db.profiles[name] = nil
        for charKey, assigned in pairs(db.charProfile) do
            if assigned == name then db.charProfile[charKey] = nil end
        end
        if db.defaultProfile == name then
            db.defaultProfile = GetProfileNames()[1]
        end

        if activeProfileName == name then
            SwitchProfile(GetActiveProfileName())
        else
            RefreshOptionsUI()
        end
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
        db.defaultProfile = activeProfileName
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
    else
        InterfaceOptions_AddCategory(panel)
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
