-- QuickRollUIKit: small, generic, reusable flat-widget constructors for a
-- modern, non-default-Blizzard settings UI. Nothing in this file knows
-- about QuickRoll's own data (db/profile/raritySettings/itemOverrides) -
-- see docs/superpowers/specs/2027-01-02-settings-ui-redesign-design.md.
-- Deliberately kept as its own file/global so it can be lifted into AH
-- QuickPost's folder largely as-is in a future phase.

QuickRollUIKit = {}

QuickRollUIKit.Colors = {
    background = { 0.07, 0.07, 0.08 },
    accent = { 0.79, 0.64, 0.15 },
    divider = { 0.16, 0.16, 0.18 },
    muted = { 0.42, 0.42, 0.40 },
    text = { 0.85, 0.83, 0.80 },
}

function QuickRollUIKit.Flat(parent, color)
    local tex = parent:CreateTexture(nil, "BACKGROUND")
    tex:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    return tex
end

function QuickRollUIKit.Divider(parent)
    local tex = QuickRollUIKit.Flat(parent, QuickRollUIKit.Colors.divider)
    tex:SetHeight(1)
    return tex
end

function QuickRollUIKit.GhostButton(parent)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(70, 22)

    local border = {}
    local c = QuickRollUIKit.Colors.divider
    for _, edge in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local line = QuickRollUIKit.Flat(button, c)
        if edge == "TOP" or edge == "BOTTOM" then
            line:SetHeight(1)
            line:SetPoint("LEFT", button, "LEFT", 0, 0)
            line:SetPoint("RIGHT", button, "RIGHT", 0, 0)
            line:SetPoint(edge, button, edge, 0, 0)
        else
            line:SetWidth(1)
            line:SetPoint("TOP", button, "TOP", 0, 0)
            line:SetPoint("BOTTOM", button, "BOTTOM", 0, 0)
            line:SetPoint(edge, button, edge, 0, 0)
        end
        border[edge] = line
    end

    local text = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER")
    button.Text = text

    local function SetBorderColor(color)
        for _, line in pairs(border) do
            line:SetColorTexture(color[1], color[2], color[3], 1)
        end
    end

    button:SetScript("OnEnter", function()
        SetBorderColor(QuickRollUIKit.Colors.accent)
        text:SetTextColor(QuickRollUIKit.Colors.accent[1], QuickRollUIKit.Colors.accent[2], QuickRollUIKit.Colors.accent[3])
    end)
    button:SetScript("OnLeave", function()
        SetBorderColor(QuickRollUIKit.Colors.divider)
        text:SetTextColor(QuickRollUIKit.Colors.text[1], QuickRollUIKit.Colors.text[2], QuickRollUIKit.Colors.text[3])
    end)
    text:SetTextColor(QuickRollUIKit.Colors.text[1], QuickRollUIKit.Colors.text[2], QuickRollUIKit.Colors.text[3])

    function button:SetText(t)
        text:SetText(t)
    end

    return button
end

function QuickRollUIKit.Toggle(parent)
    local toggle = CreateFrame("CheckButton", nil, parent)
    toggle:SetSize(34, 18)

    local track = QuickRollUIKit.Flat(toggle, QuickRollUIKit.Colors.divider)
    track:SetAllPoints(toggle)

    local thumb = QuickRollUIKit.Flat(toggle, QuickRollUIKit.Colors.background)
    thumb:SetSize(14, 14)
    thumb:SetPoint("LEFT", toggle, "LEFT", 2, 0)

    local text = toggle:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("LEFT", toggle, "RIGHT", 6, 0)
    toggle.Text = text

    local function Refresh()
        if toggle:GetChecked() then
            track:SetColorTexture(QuickRollUIKit.Colors.accent[1], QuickRollUIKit.Colors.accent[2], QuickRollUIKit.Colors.accent[3], 1)
            thumb:ClearAllPoints()
            thumb:SetPoint("RIGHT", toggle, "RIGHT", -2, 0)
        else
            track:SetColorTexture(QuickRollUIKit.Colors.divider[1], QuickRollUIKit.Colors.divider[2], QuickRollUIKit.Colors.divider[3], 1)
            thumb:ClearAllPoints()
            thumb:SetPoint("LEFT", toggle, "LEFT", 2, 0)
        end
    end

    -- PostClick, not HookScript: a caller's later SetScript("OnClick", ...)
    -- clears any HookScript on the same handler, but PostClick is a
    -- separate handler slot that survives it.
    toggle:SetScript("PostClick", Refresh)

    local origSetChecked = toggle.SetChecked
    function toggle:SetChecked(checked)
        origSetChecked(self, checked)
        Refresh()
    end

    Refresh()
    return toggle
end

function QuickRollUIKit.Segmented(parent, segments, totalWidth)
    local widget = CreateFrame("Frame", nil, parent)
    widget:SetHeight(20)
    widget:SetWidth(totalWidth or 200)

    widget.segments = segments
    widget.buttons = {}
    widget.value = nil
    widget.callback = nil

    local function Layout()
        local w = widget:GetWidth() / #segments
        local prev
        for i, seg in ipairs(segments) do
            local btn = widget.buttons[i]
            btn:SetWidth(w)
            btn:ClearAllPoints()
            if prev then
                btn:SetPoint("LEFT", prev, "RIGHT", 0, 0)
            else
                btn:SetPoint("LEFT", widget, "LEFT", 0, 0)
            end
            btn:SetPoint("TOP", widget, "TOP", 0, 0)
            btn:SetPoint("BOTTOM", widget, "BOTTOM", 0, 0)
            prev = btn
        end
    end

    local function Highlight()
        for i, seg in ipairs(segments) do
            local btn = widget.buttons[i]
            if seg.value == widget.value then
                btn.bg:SetColorTexture(QuickRollUIKit.Colors.accent[1], QuickRollUIKit.Colors.accent[2], QuickRollUIKit.Colors.accent[3], 1)
                btn.text:SetTextColor(QuickRollUIKit.Colors.background[1], QuickRollUIKit.Colors.background[2], QuickRollUIKit.Colors.background[3])
            else
                btn.bg:SetColorTexture(QuickRollUIKit.Colors.background[1], QuickRollUIKit.Colors.background[2], QuickRollUIKit.Colors.background[3], 1)
                btn.text:SetTextColor(QuickRollUIKit.Colors.muted[1], QuickRollUIKit.Colors.muted[2], QuickRollUIKit.Colors.muted[3])
            end
        end
    end

    for i, seg in ipairs(segments) do
        local btn = CreateFrame("Button", nil, widget)

        -- Regions on the SAME frame draw in fixed layer order
        -- (BACKGROUND < BORDER < ARTWORK < OVERLAY), not creation order -
        -- unlike a separate child frame, which would draw above all of
        -- btn's own regions regardless of layer and hide the text.
        local border = QuickRollUIKit.Flat(btn, QuickRollUIKit.Colors.divider)
        border:SetAllPoints(btn)

        local bgTex = btn:CreateTexture(nil, "BORDER")
        bgTex:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
        bgTex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
        bgTex:SetColorTexture(0, 0, 0, 0)
        btn.bg = bgTex

        local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("CENTER")
        text:SetText(seg.label)
        btn.text = text

        btn:SetScript("OnClick", function()
            widget.value = seg.value
            Highlight()
            if widget.callback then
                widget.callback(seg.value)
            end
        end)

        widget.buttons[i] = btn
    end

    Layout()
    Highlight()

    function widget:SetValue(value)
        self.value = value
        Highlight()
    end

    function widget:GetValue()
        return self.value
    end

    function widget:SetCallback(fn)
        self.callback = fn
    end

    local origSetWidth = widget.SetWidth
    function widget:SetWidth(w)
        origSetWidth(self, w)
        Layout()
    end

    return widget
end
