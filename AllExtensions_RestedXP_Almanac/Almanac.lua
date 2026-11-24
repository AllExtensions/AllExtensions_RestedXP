-- RestedXP for Almanac: opens a quest's chain in Almanac, and shows in Almanac which quests a
-- later guide step still needs.
--
-- An integration reaches its module only through I.module, the table the module shares
-- (AllExtensions_RestedXP: the ends of QuestFocus.lua and GuideAhead.lua say what is in it).
--
-- It changes no file of Almanac. It uses Almanac's window (AlmanacFrame, its quest page and
-- tabs), its /almanac command and its rows' questID and chain fields. If an update renames
-- one of them, that part stops working; errors are kept quietly (/dump AllExtensions.errors).

local ADDON = ...
local I = AllExtensions:Integration(ADDON)
local rxp = I.module
local Ahead = rxp.Ahead

local GREY = { 0.6, 0.6, 0.6 }

---------------------------------------------------------------------------------------------
-- Chains
---------------------------------------------------------------------------------------------
-- The module's panels (and its integration for Questie) open a quest's whole chain with
-- I.module.Chain.Open(questID). Almanac has no public call for it, so this opens its window
-- and asks its quest page (AlmanacFrame.quests) what a click on the quest in a zone list
-- does: show the chain.

local chains -- the handle of the feature below

local function OpenChain(id)
    if not (SlashCmdList.ALMANAC and type(id) == "number") then return end
    local frame = _G.AlmanacFrame
    if not (frame and frame:IsShown()) then SlashCmdList.ALMANAC("") end -- "" opens it when closed
    frame = _G.AlmanacFrame
    if not frame then return end
    if frame.mode ~= "quests" and frame.tabs and frame.tabs.quests then frame.tabs.quests:Click() end

    local tries = 0
    local function try()
        local page = frame.quests
        if not (frame:IsShown() and page and type(page.QuestClicked) == "function") then return end
        if page.kind == "chain" and page.chain and type(page.chain.quests) == "table"
            and tContains(page.chain.quests, id) then
            return -- already showing it
        end
        local kind = page.kind
        page.kind = "zone" -- from a zone list, a click on a chain quest shows its chain
        pcall(page.QuestClicked, page, id)
        if page.kind == "chain" then
            if page.OnNavigate then pcall(page.OnNavigate, page) end
            return
        end
        page.kind = kind
        tries = tries + 1
        -- "Reading the quest database..." means the chains are not built yet: wait for them.
        if frame.problem and frame.problem:IsShown() and tries < 30 then
            chains:After(0.5, try)
        else
            SlashCmdList.ALMANAC(rxp.QuestName(id)) -- not part of a chain Almanac knows: find it by name
        end
    end
    try()
end

I:Feature({
    id = "chains",
    label = "Quest chains in Almanac",
    desc = "Middle-click a quest row in a guide panel to open its chain in Almanac.",
    perCharacter = true,
    start = function(f) chains = f end,
    on = function() rxp.Chain = { Open = OpenChain, hint = "Middle-click: open chain in Almanac" } end,
    off = function() rxp.Chain = nil end,
})

---------------------------------------------------------------------------------------------
-- Marks in Almanac: a line in quest and chain tooltips, a badge on needed rows
---------------------------------------------------------------------------------------------

local generation = 1 -- goes up when the module's answers may have changed

local function InAlmanac(frame)
    local window = _G.AlmanacFrame
    local f = frame
    while window and f do
        if f == window then return true end
        f = f.GetParent and f:GetParent() or nil
    end
    return false
end

local function TooltipHasMark(tooltip)
    local name = tooltip:GetName()
    for i = 1, tooltip:NumLines() do
        local line = _G[name .. "TextLeft" .. i]
        local text = line and line:GetText()
        if text and text:find("rxp_logo", 1, true) then return true end
    end
    return false
end

-- Almanac's quest and chain tooltips: any tooltip owned by a frame inside AlmanacFrame.
local function AlmanacTooltip(tooltip)
    local owner = tooltip:GetOwner()
    if type(owner) ~= "table" or not InAlmanac(owner) or TooltipHasMark(tooltip) then return end
    if type(owner.questID) == "number" then
        local status, ref = Ahead.Status(owner.questID)
        if not status then return end
        Ahead.StatusLines(tooltip, status, ref)
        tooltip:Show()
    elseif type(owner.chain) == "table" and type(owner.chain.quests) == "table" then
        local count, first, open = 0, nil, 0
        for _, q in ipairs(owner.chain.quests) do
            local ref = Ahead.Lookup(q)
            if ref then
                count = count + 1
                if not first or ref.rank < first.rank then first = ref end
            elseif not rxp.QuestDone(q) then
                open = open + 1
            end
        end
        if count > 0 then
            tooltip:AddLine(Ahead.Icon(12) .. " " .. rxp.Accent() .. "RXP|r  " .. count .. (count == 1 and " quest" or " quests")
                .. " of this chain ahead, first at " .. Ahead.Where(first), 0.9, 0.9, 0.9)
        elseif open > 0 then
            tooltip:AddLine(Ahead.Icon(12, true) .. " RXP  " .. (Ahead.Ready() and "None of this chain is in the guide ahead" or Ahead.READING),
                GREY[1], GREY[2], GREY[3])
        else
            return
        end
        tooltip:Show()
    end
end

-- Badges on Almanac's quest rows (Almanac's frames), over the corner of the row's state icon.
-- A row is drawn again only when its quest or the answers changed; the badge is the row's child,
-- so it hides with the row.
local almanacRows = setmetatable({}, { __mode = "k" })

local function MarkAlmanacRow(row)
    local id = row.questID
    if row.rxpAheadQuest == id and row.rxpAheadGen == generation then return end
    row.rxpAheadQuest, row.rxpAheadGen = id, generation
    local ref = type(id) == "number" and Ahead.Lookup(id)
    local b = row.rxpAheadBadge
    if not ref then
        if b then b:Hide() end
        return
    end
    if not b then
        b = row:CreateTexture(nil, "OVERLAY", nil, 7)
        b:SetTexture(Ahead.LOGO)
        b:SetSize(10, 10)
        if row.icon and row.icon.GetObjectType then
            b:SetPoint("CENTER", row.icon, "BOTTOMRIGHT", -1, 1)
        else
            b:SetPoint("LEFT", row, "LEFT", 1, 0)
        end
        row.rxpAheadBadge = b
    end
    b:Show()
end

-- Rows are found by walking Almanac's shown frames; a row's own children (reward icons) and
-- hidden parts of the window are skipped.
local function FindRows(frame, depth)
    if depth > 6 then return end
    for _, child in ipairs({ frame:GetChildren() }) do
        if type(child.questID) == "number" then
            almanacRows[child] = true
        elseif child:IsShown() then
            FindRows(child, depth + 1)
        end
    end
end

local almanacScan = 0
local function UpdateAlmanac(elapsed)
    local window = _G.AlmanacFrame
    if not (window and window:IsVisible()) then almanacScan = 0 return end
    almanacScan = almanacScan - elapsed
    if almanacScan <= 0 then -- Almanac makes rows as it needs them
        almanacScan = 1
        FindRows(window, 0)
    end
    for row in pairs(almanacRows) do
        if row:IsShown() then MarkAlmanacRow(row) end
    end
end

I:Feature({
    id = "marks",
    label = "Marks in Almanac",
    desc = "Shows in Almanac's lists and tooltips which quests the guide needs later.",
    default = rxp.Legacy("almanac-marks") ~= false,
    perCharacter = true,
    start = function(f)
        f:Hook(GameTooltip, "Show", AlmanacTooltip)
        f:Ticker(0.5, function() UpdateAlmanac(0.5) end)
        f:Listen("ahead-changed", function() generation = generation + 1 end)
    end,
    off = function()
        for row in pairs(almanacRows) do
            if row.rxpAheadBadge then row.rxpAheadBadge:Hide() end
            row.rxpAheadQuest = nil
        end
    end,
})
