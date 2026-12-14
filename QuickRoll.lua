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

QuickRollDB = QuickRollDB or {}

local function EnsureDB()
    local db = QuickRollDB
    if db.enabled == nil then db.enabled = true end
    db.raritySettings = db.raritySettings or {}
    db.itemOverrides = db.itemOverrides or {}
    return db
end

local db = EnsureDB()

-------------------------------------------------------------------------------
--  Decision logic
-------------------------------------------------------------------------------

local function DecideRollChoice(itemID, quality, canNeed, canGreed)
    local choice = db.itemOverrides[itemID] or db.raritySettings[quality]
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
--  Loot roll handling
-------------------------------------------------------------------------------

local rollFrame = CreateFrame("Frame")
rollFrame:RegisterEvent("START_LOOT_ROLL")
rollFrame:SetScript("OnEvent", function(self, event, rollID)
    if not db.enabled then return end

    local function TryDecide(attempts)
        local _, _, _, quality, _, canNeed, canGreed = GetLootRollItemInfo(rollID)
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
        end
    end

    TryDecide(0)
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
        local cur = db.itemOverrides[itemID] or "greed"
        local idx = 1
        for i, v in ipairs(order) do
            if v == cur then idx = i break end
        end
        local nextChoice = order[(idx % #order) + 1]
        db.itemOverrides[itemID] = nextChoice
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
    for itemID in pairs(db.itemOverrides) do
        table.insert(ids, itemID)
    end
    table.sort(ids)

    for _, itemID in ipairs(ids) do
        local row = CreateItemRow(listContent, itemID, db.itemOverrides[itemID], function(removedID)
            db.itemOverrides[removedID] = nil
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

    return nil
end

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

    local rarityHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    rarityHeader:SetPoint("TOPLEFT", enableButton, "BOTTOMLEFT", 0, -16)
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
        local current = db.raritySettings[quality] or "off"
        cycleButton:SetText(current == "off" and "Off" or ROLL_LABEL[current])
        cycleButton:SetScript("OnClick", function(self)
            local cur = db.raritySettings[quality] or "off"
            local idx = 1
            for i, v in ipairs(CYCLE_ORDER) do
                if v == cur then idx = i break end
            end
            local nextChoice = CYCLE_ORDER[(idx % #CYCLE_ORDER) + 1]
            db.raritySettings[quality] = nextChoice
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
    addLabel:SetText("Paste an item link or type an item ID, then Enter:")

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
        local itemID = GetItemIDFromInput(self:GetText())
        if itemID then
            db.itemOverrides[itemID] = db.itemOverrides[itemID] or "greed"
            RefreshItemList(listContent)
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

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(category)
    else
        InterfaceOptions_AddCategory(panel)
    end

    return panel
end

BuildOptionsPanel()

print(PREFIX .. "Loaded. Type /qr to open settings.")
