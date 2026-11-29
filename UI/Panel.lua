-- Wayorder: player-facing destination and route panel.
-- Docked to the world map. Commands remain as a fallback; this is the
-- primary way to pick stops, plan, choose an alternative, and toggle the layer.
local addonName, addon = ...
addon.UI = addon.UI or {}
local UI = addon.UI
local L = addon.L

local panel
local title
local subtitle
local toggleChip
local countLabel
local messageLabel
local scroll
local scrollChild
local rows = {}
local planButton
local replanButton
local confirmButton
local addPinButton
local addHereButton
local clearButton
local reportButton
local altHeader
local altButtons = {}
local detourHeader
local detourHint
local detourRows = {}
local hearthHeader
local hearthBody
local legsHeader
local legRows = {}
local suppressPrefill = false
local pendingHardMessage = false

local ROW_HEIGHT = 24
local PANEL_WIDTH = 360

local function SetChipLabel(state)
    if not toggleChip then
        return
    end
    if state and state.enabled then
        toggleChip.label:SetText(L.UI_LAYER_ON)
        if toggleChip.SetBackdropBorderColor then
            toggleChip:SetBackdropBorderColor(0.35, 0.75, 1.0, 1)
        end
    else
        toggleChip.label:SetText(L.UI_LAYER_OFF)
        if toggleChip.SetBackdropBorderColor then
            toggleChip:SetBackdropBorderColor(0.75, 0.55, 0.20, 1)
        end
    end
end

local function EnsurePanel()
    if panel then
        return panel
    end
    UI.EnsureWorldMapLoaded()
    -- Hang on UIParent so a FULLSCREEN_DIALOG world map cannot bury the panel.
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    panel = CreateFrame("Frame", "WayorderPanel", UIParent, template)
    panel:SetWidth(PANEL_WIDTH)
    panel:SetToplevel(true)
    panel:EnableMouse(true)
    UI.ApplyOverlayLevel(panel)
    panel:SetMovable(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    UI.Draw.ApplyBackdrop(panel, 0.07, 0.08, 0.10, 0.94, 0.38, 0.45, 0.52, 0.95)

    title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText(L.UI_TITLE)

    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function()
        panel:Hide()
    end)

    toggleChip = CreateFrame("Button", nil, panel, template)
    toggleChip:SetSize(118, 22)
    toggleChip:SetPoint("TOPRIGHT", close, "BOTTOMLEFT", -8, -2)
    UI.Draw.ApplyBackdrop(toggleChip, 0.10, 0.12, 0.14, 0.95, 0.40, 0.48, 0.55, 0.95)
    toggleChip.label = toggleChip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    toggleChip.label:SetPoint("CENTER")
    toggleChip:EnableMouse(true)
    toggleChip:RegisterForClicks("LeftButtonUp")
    toggleChip:SetScript("OnClick", function()
        UI.ToggleLayer()
    end)
    UI.BindTooltip(toggleChip, function()
        if addon.GetEnabled() then
            return L.UI_LAYER_TIP_ON
        end
        return L.UI_LAYER_TIP_OFF
    end)

    subtitle = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", 16, -38)
    subtitle:SetPoint("RIGHT", -16, 0)
    subtitle:SetJustifyH("LEFT")
    subtitle:SetText(L.UI_SUBTITLE)

    addPinButton = UI.Draw.NewButton(panel, L.UI_ADD_PIN, 164, 22, function()
        UI.AddMapPin()
    end)
    addPinButton:SetPoint("TOPLEFT", 16, -62)

    addHereButton = UI.Draw.NewButton(panel, L.UI_ADD_HERE, 164, 22, function()
        UI.AddHere()
    end)
    addHereButton:SetPoint("LEFT", addPinButton, "RIGHT", 6, 0)

    scroll = CreateFrame("ScrollFrame", "WayorderPanelScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -92)
    scroll:SetPoint("BOTTOMRIGHT", -36, 192)
    scrollChild = CreateFrame("Frame", "WayorderPanelScrollChild", scroll)
    scrollChild:SetWidth(PANEL_WIDTH - 48)
    scrollChild:SetHeight(1)
    scroll:SetScrollChild(scrollChild)

    countLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    countLabel:SetPoint("BOTTOMLEFT", 16, 170)
    countLabel:SetPoint("RIGHT", -16, 0)
    countLabel:SetJustifyH("LEFT")

    messageLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    messageLabel:SetPoint("BOTTOMLEFT", 16, 134)
    messageLabel:SetPoint("RIGHT", -16, 0)
    messageLabel:SetJustifyH("LEFT")
    messageLabel:SetTextColor(0.95, 0.80, 0.35)
    if messageLabel.SetWordWrap then
        messageLabel:SetWordWrap(true)
    end

    reportButton = UI.Draw.NewButton(panel, L.UI_REPORT, PANEL_WIDTH - 32, 22, function()
        UI.OpenRouteReport()
    end)
    reportButton:SetPoint("BOTTOMLEFT", 16, 106)
    reportButton:SetPoint("BOTTOMRIGHT", -16, 106)

    planButton = UI.Draw.NewButton(panel, L.UI_PLAN, 110, 24, function()
        UI.PlanRoute()
    end)
    planButton:SetPoint("BOTTOMLEFT", 16, 80)

    replanButton = UI.Draw.NewButton(panel, L.UI_REPLAN, 110, 24, function()
        UI.ReplanRemaining()
    end)
    replanButton:SetPoint("LEFT", planButton, "RIGHT", 6, 0)

    confirmButton = UI.Draw.NewButton(panel, L.UI_CONFIRM_PLAN, 220, 24, function()
        UI.PlanRoute({ confirm = true })
    end)
    confirmButton:SetPoint("BOTTOMLEFT", 16, 80)
    confirmButton:Hide()

    clearButton = UI.Draw.NewButton(panel, L.UI_CLEAR_ALL, 100, 24, function()
        UI.ClearAll()
    end)
    clearButton:SetPoint("BOTTOMRIGHT", -16, 80)

    altHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    altHeader:SetPoint("BOTTOMLEFT", 16, 58)
    altHeader:SetText(L.UI_ALTERNATIVES)
    altHeader:Hide()

    local i
    for i = 1, 3 do
        local idx = i
        local b = CreateFrame("Button", nil, panel, template)
        b:SetSize(108, 50)
        if i == 1 then
            b:SetPoint("BOTTOMLEFT", 16, 8)
        else
            b:SetPoint("LEFT", altButtons[i - 1], "RIGHT", 6, 0)
        end
        UI.Draw.ApplyBackdrop(b, 0.10, 0.12, 0.14, 0.95, 0.40, 0.48, 0.55, 0.90)
        b.title = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.title:SetPoint("TOPLEFT", 6, -6)
        b.title:SetPoint("TOPRIGHT", -6, -6)
        b.title:SetJustifyH("LEFT")
        b.meta = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        b.meta:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -2)
        b.meta:SetPoint("BOTTOMRIGHT", -6, 4)
        b.meta:SetJustifyH("LEFT")
        b.meta:SetJustifyV("TOP")
        b:SetScript("OnClick", function()
            UI.PickAlternative(idx)
        end)
        b:Hide()
        altButtons[i] = b
    end

    panel:Hide()
    panel:SetScript("OnShow", function()
        UI.LayoutPanel()
        UI.RefreshPanel()
    end)
    return panel
end

function UI.LayoutPanel()
    EnsurePanel()
    panel:SetParent(UIParent)
    UI.ApplyOverlayLevel(panel)
    panel:ClearAllPoints()
    local anchor = WorldMapFrame
    if anchor and anchor:IsShown() then
        local right = anchor:GetRight()
        local screen = (UIParent and UIParent:GetRight()) or right
        if right and screen and (right + PANEL_WIDTH + 16) <= screen then
            panel:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 8, 0)
            panel:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", 8, 0)
        else
            -- Keep the panel on-screen and above the map; do not tuck it
            -- into ScrollContainer where a lower-strata child would vanish.
            panel:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -72)
            panel:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -24, 72)
        end
    else
        panel:SetPoint("RIGHT", UIParent, "RIGHT", -40, 0)
        panel:SetHeight(520)
    end
end

local function AcquireRow(index)
    local row = rows[index]
    if row then
        return row
    end
    row = CreateFrame("Frame", nil, scrollChild)
    row:SetSize(scrollChild:GetWidth(), ROW_HEIGHT)
    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetSize(20, 20)
    row.check:SetPoint("LEFT", 0, 0)
    row.check:SetScript("OnClick", function(self)
        if row.onToggle then
            row.onToggle(self:GetChecked())
        end
    end)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row.check, "RIGHT", 4, 0)
    row.text:SetPoint("RIGHT", 0, 0)
    row.text:SetJustifyH("LEFT")
    if row.text.SetWordWrap then
        row.text:SetWordWrap(false)
    end
    rows[index] = row
    return row
end

local function SelectedQuestIds()
    local ids = {}
    local stops = addon.Destinations.GetStops()
    local i
    for i = 1, #stops do
        local q = stops[i].questId or stops[i].questID
        if q then
            ids[q] = stops[i].id or stops[i].stopId
        end
    end
    return ids
end

local function TryAddQuest(entry)
    pendingHardMessage = false
    local ok, reason = addon.Destinations.AddQuestEntry(entry)
    if not ok and reason == "HARD_LIMIT" then
        pendingHardMessage = true
    end
    return ok, reason
end

local function BuildRows()
    local items = {}
    local quests = addon.QuestLog.Enumerate()
    local selected = SelectedQuestIds()
    local i
    -- Turn-ins first, then in-progress, matching the visual selector.
    local function push(entry)
        items[#items + 1] = {
            kind = "quest",
            entry = entry,
            checked = selected[entry.questID] ~= nil,
            disabled = not addon.Util.HasReadableCoords(entry),
        }
    end
    for i = 1, #quests do
        if quests[i].isTurnIn then
            push(quests[i])
        end
    end
    for i = 1, #quests do
        if not quests[i].isTurnIn then
            push(quests[i])
        end
    end
    local stops = addon.Destinations.GetStops()
    for i = 1, #stops do
        local s = stops[i]
        local source = s.source or s.kind
        if source == "user" or source == "map_point" or s.kind == addon.KIND_MAP_POINT then
            items[#items + 1] = {
                kind = "user",
                stop = s,
                checked = true,
                disabled = false,
            }
        end
    end
    return items
end

local function RenderRows()
    local items = BuildRows()
    local i
    for i = 1, #items do
        local item = items[i]
        local row = AcquireRow(i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -((i - 1) * ROW_HEIGHT))
        row:SetPoint("RIGHT", 0, 0)
        row:Show()
        if item.kind == "quest" then
            local e = item.entry
            local src = e.isTurnIn and L.UI_SOURCE_TURNIN or L.UI_SOURCE_OBJECTIVE
            local text = src .. "  ·  " .. (e.title or ("任务 " .. tostring(e.questID)))
            if not addon.Util.HasReadableCoords(e) then
                text = text .. "  ·  " .. L.UI_NO_MISSING_COORDS
            elseif e.coordSource == "questie" then
                text = text .. "  ·  " .. addon.Util.FormatCoords(e)
            end
            row.text:SetText(text)
            if addon.Util.HasReadableCoords(e) then
                row.text:SetTextColor(0.92, 0.93, 0.95)
            else
                row.text:SetTextColor(0.62, 0.64, 0.66)
            end
            row.check:SetChecked(item.checked)
            if item.disabled then
                row.check:Disable()
            else
                row.check:Enable()
            end
            row.onToggle = function(checked)
                if checked then
                    TryAddQuest(e)
                else
                    local stopId = "quest:" .. tostring(e.questID)
                    addon.Destinations.Remove(stopId)
                end
            end
        else
            local s = item.stop
            row.text:SetText(L.UI_SOURCE_USER .. "  ·  " .. (s.label or s.title or s.id or s.stopId))
            row.text:SetTextColor(0.92, 0.93, 0.95)
            row.check:Enable()
            row.check:SetChecked(true)
            row.onToggle = function(checked)
                if not checked then
                    addon.Destinations.Remove(s.id or s.stopId)
                end
            end
        end
    end
    for i = #items + 1, #rows do
        rows[i]:Hide()
        rows[i].onToggle = nil
    end
    return items
end

local function AcquireDetourRow(index)
    local row = detourRows[index]
    if row then
        return row
    end
    row = CreateFrame("Frame", nil, scrollChild)
    row:SetHeight(22)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("TOPLEFT", 8, 0)
    row.text:SetPoint("TOPRIGHT", 0, 0)
    row.text:SetJustifyH("LEFT")
    if row.text.SetWordWrap then
        row.text:SetWordWrap(true)
    end
    detourRows[index] = row
    return row
end

local function EnsureDetourHeader()
    if detourHeader then
        return
    end
    detourHeader = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    detourHeader:SetJustifyH("LEFT")
    detourHeader:SetText(L.UI_DETOUR_HEADER)
    detourHeader:SetTextColor(0.98, 0.62, 0.32)
    detourHint = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    detourHint:SetJustifyH("LEFT")
    detourHint:SetText(L.UI_DETOUR_HINT)
    if detourHint.SetWordWrap then
        detourHint:SetWordWrap(true)
    end
end

-- Consume state.route.detourStops only. Hide the block when the list is empty
-- (including a single-target route, which the planner never marks as a detour).
local function RenderDetours(state, itemCount)
    local y = itemCount * ROW_HEIGHT
    local list = UI.Draw.DetourStops(state)
    if not list then
        if detourHeader then
            detourHeader:Hide()
        end
        if detourHint then
            detourHint:Hide()
        end
        local i
        for i = 1, #detourRows do
            detourRows[i]:Hide()
        end
        return y
    end
    EnsureDetourHeader()
    if itemCount > 0 then
        y = y + 10
    end
    detourHeader:ClearAllPoints()
    detourHeader:SetPoint("TOPLEFT", 0, -y)
    detourHeader:SetPoint("RIGHT", 0, 0)
    detourHeader:Show()
    y = y + 18
    detourHint:ClearAllPoints()
    detourHint:SetPoint("TOPLEFT", 0, -y)
    detourHint:SetPoint("RIGHT", 0, 0)
    detourHint:Show()
    y = y + 16
    local i
    for i = 1, #list do
        local d = list[i]
        local row = AcquireDetourRow(i)
        local label = (d and (d.label or d.id)) or ""
        local reasons = UI.Draw.FormatDetourReasons(d)
        row.text:SetText("·  " .. label .. "  ·  " .. reasons)
        row.text:SetTextColor(0.98, 0.78, 0.48)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", 0, 0)
        row:Show()
        y = y + 22
    end
    for i = #list + 1, #detourRows do
        detourRows[i]:Hide()
    end
    return y
end

local function FontHeight(fs, fallback)
    if fs and fs.GetStringHeight then
        local h = fs:GetStringHeight()
        if type(h) == "number" and h > 0 then
            return math.ceil(h)
        end
    end
    return fallback
end

local function EnsureHearthBlock()
    if hearthHeader then
        return
    end
    hearthHeader = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hearthHeader:SetJustifyH("LEFT")
    hearthHeader:SetText(L.UI_HEARTH_HEADER)
    hearthHeader:SetTextColor(0.95, 0.72, 0.42)
    hearthBody = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hearthBody:SetJustifyH("LEFT")
    hearthBody:SetJustifyV("TOP")
    if hearthBody.SetWordWrap then
        hearthBody:SetWordWrap(true)
    end
    hearthBody:SetTextColor(0.92, 0.86, 0.72)
end

local function HideHearthBlock()
    if hearthHeader then
        hearthHeader:Hide()
    end
    if hearthBody then
        hearthBody:Hide()
    end
end

-- Uses state.hearth (pass-through of RouteResult.hearth) or state.route.hearth.
-- Suggestion only; this block is never a click-to-use control.
local function RenderHearth(state, y)
    local hearth = UI.Draw.HearthFromState(state)
    local text = UI.Draw.FormatHearthStatus(hearth)
    if not text or text == "" then
        HideHearthBlock()
        return y
    end
    EnsureHearthBlock()
    if y > 0 then
        y = y + 12
    end
    hearthHeader:ClearAllPoints()
    hearthHeader:SetPoint("TOPLEFT", 0, -y)
    hearthHeader:SetPoint("RIGHT", 0, 0)
    hearthHeader:Show()
    y = y + 18
    hearthBody:ClearAllPoints()
    hearthBody:SetPoint("TOPLEFT", 0, -y)
    hearthBody:SetPoint("RIGHT", 0, 0)
    hearthBody:SetWidth(scrollChild:GetWidth())
    hearthBody:SetText(text)
    hearthBody:Show()
    y = y + FontHeight(hearthBody, 48) + 4
    return y
end

local function EnsureLegsHeader()
    if legsHeader then
        return
    end
    legsHeader = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    legsHeader:SetJustifyH("LEFT")
    legsHeader:SetText(L.UI_LEGS_HEADER)
    legsHeader:SetTextColor(0.85, 0.95, 1)
end

local function AcquireLegRow(index)
    local row = legRows[index]
    if row then
        return row
    end
    row = CreateFrame("Frame", nil, scrollChild)
    row:SetHeight(22)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("TOPLEFT", 0, 0)
    row.text:SetPoint("TOPRIGHT", 0, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetJustifyV("TOP")
    if row.text.SetWordWrap then
        row.text:SetWordWrap(true)
    end
    legRows[index] = row
    return row
end

local function HideLegs()
    if legsHeader then
        legsHeader:Hide()
    end
    local i
    for i = 1, #legRows do
        legRows[i]:Hide()
    end
end

-- Full in-order leg list from GetDisplayState segments. Keep destination
-- checkboxes and alternatives; this only appends after those blocks.
local function RenderLegs(state, y)
    local status = state and (state.status or (state.route and state.route.status))
    local list = (status == "ok") and UI.Draw.FlattenLegs(state) or {}
    if #list == 0 then
        HideLegs()
        return y
    end
    EnsureLegsHeader()
    if y > 0 then
        y = y + 12
    end
    legsHeader:ClearAllPoints()
    legsHeader:SetPoint("TOPLEFT", 0, -y)
    legsHeader:SetPoint("RIGHT", 0, 0)
    legsHeader:Show()
    y = y + 18
    local i
    for i = 1, #list do
        local entry = list[i]
        local row = AcquireLegRow(i)
        local line = UI.Draw.FormatLegLine(i, entry)
        row.text:SetText(line)
        if entry.isCurrent then
            row.text:SetTextColor(0.55, 0.90, 1.0)
        elseif entry.isPast then
            row.text:SetTextColor(0.62, 0.64, 0.66)
        else
            row.text:SetTextColor(0.90, 0.92, 0.94)
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", 0, 0)
        row.text:SetWidth(scrollChild:GetWidth())
        local h = FontHeight(row.text, 22)
        if h < 20 then
            h = 22
        end
        row:SetHeight(h + 2)
        row:Show()
        y = y + h + 4
    end
    for i = #list + 1, #legRows do
        legRows[i]:Hide()
    end
    return y
end

local function StyleAltButton(button, alt, selected)
    local style = UI.Draw.ProfileStyle(alt.profile)
    local fillA = selected and 0.28 or 0.10
    if button.SetBackdropColor then
        button:SetBackdropColor(style.r * fillA * 2, style.g * fillA * 2, style.b * fillA * 2, 0.95)
        button:SetBackdropBorderColor(style.r, style.g, style.b, selected and 1 or 0.7)
    end
    local titleText = alt.title or UI.Draw.ProfileLabel(alt.profile)
    if selected then
        titleText = titleText .. "  ·  " .. L.UI_SELECTED
    end
    button.title:SetText(titleText)
    local visible = UI.Draw.VisibleTraits(alt.traits)
    if #visible > 0 then
        button.meta:SetText(table.concat(visible, "；"))
    else
        button.meta:SetText("")
    end
end

local function RefreshAlternatives(state)
    local alts = state.alternatives or {}
    -- Only show a choice when two or more truly distinct routes exist.
    local show = state.status == "ok" and #alts >= 2
    if altHeader then
        if show then
            altHeader:Show()
        else
            altHeader:Hide()
        end
    end
    local i
    for i = 1, 3 do
        local b = altButtons[i]
        if show and alts[i] then
            b:Show()
            StyleAltButton(b, alts[i], alts[i].selected or alts[i].id == state.selectedId)
        else
            b:Hide()
        end
    end
end

local function StatusMessage(state)
    if pendingHardMessage then
        return L.UI_HARD_HINT
    end
    if state.needsApproximateConfirmation then
        return string.format(L.UI_NEED_CONFIRM, state.stopLimit.count)
    end
    if state.stopLimit.count == state.stopLimit.defaultLimit then
        return L.UI_SOFT_HINT
    end
    local status = state.status
    local route = state.route
    if status == "over_cap" then
        return (route and (route.message or route.infeasibleMessage)) or L.UI_STATUS_OVER_CAP
    end
    if status == "infeasible" then
        local text = (route and (route.message or route.infeasibleMessage)) or L.UI_STATUS_INFEASIBLE
        if (not text or text == "") and route and route.infeasibleReason then
            text = L.UI_STATUS_INFEASIBLE .. "（" .. tostring(route.infeasibleReason) .. "）"
        end
        return text
    end
    if status == "empty" then
        return (route and route.message) or L.UI_STATUS_EMPTY
    end
    if status == "ok" then
        local bits = {}
        if state.selectedTitle then
            bits[#bits + 1] = state.selectedTitle
        end
        return table.concat(bits, "  ·  ")
    end
    if state.stopLimit.count == 0 then
        return L.UI_NO_STOPS_HINT
    end
    return ""
end

function UI.SetSuppressPrefill(value)
    suppressPrefill = not not value
end

function UI.PrefillTurnInsIfEmpty()
    if suppressPrefill then
        return
    end
    if addon.Destinations.Count() > 0 then
        return
    end
    local turnIns = addon.QuestLog.GetTurnIns()
    local i
    for i = 1, #turnIns do
        if addon.Util.HasReadableCoords(turnIns[i]) then
            if addon.Destinations.Count() >= addon.SOFT_STOP_LIMIT then
                break
            end
            addon.Destinations.AddQuestEntry(turnIns[i])
        end
    end
end

function UI.RefreshPanel()
    if not panel or not panel:IsShown() then
        SetChipLabel(UI.GetDisplayState())
        return
    end
    local state = UI.GetDisplayState()
    SetChipLabel(state)
    local items = RenderRows()
    local y = RenderDetours(state, #items)
    y = RenderHearth(state, y)
    y = RenderLegs(state, y)
    scrollChild:SetHeight(math.max(1, y))
    countLabel:SetText(string.format(L.UI_STOP_COUNT, state.stopLimit.count, state.stopLimit.defaultLimit, state.stopLimit.hardLimit))
    if #items == 0 then
        messageLabel:SetText(L.UI_EMPTY_QUESTS)
    else
        messageLabel:SetText(StatusMessage(state))
    end
    -- Show the confirm control when the planner is blocked on 9–12 stops.
    if state.needsApproximateConfirmation then
        planButton:Hide()
        replanButton:Hide()
        confirmButton:Show()
    else
        confirmButton:Hide()
        planButton:Show()
        replanButton:Show()
    end
    RefreshAlternatives(state)
end

function UI.ShowPanel()
    EnsurePanel()
    UI.PrefillTurnInsIfEmpty()
    UI.LayoutPanel()
    panel:Show()
    if panel.Raise then
        panel:Raise()
    end
    UI.ApplyOverlayLevel(panel)
    UI.RefreshPanel()
end

function UI.HidePanel()
    if panel then
        panel:Hide()
    end
end

function UI.TogglePanel()
    EnsurePanel()
    if panel:IsShown() then
        UI.HidePanel()
    else
        UI.ShowPanel()
    end
end

function UI.IsPanelShown()
    return panel and panel:IsShown()
end
