-- RestedXP: guide ahead. Marks quests a later RestedXP step still needs, so you can pick them up while
-- you wander off the route, and says so plainly when no later step needs a quest.
--
-- "Later" means the current guide from the current step on, plus every later guide of the same
-- group (RXP's guide list for your faction and class, starting at or above the current guide's
-- level). A quest also counts when it starts the chain of such a quest (Questie's
-- preQuestGroup/preQuestSingle), then it says which quest it leads to.
-- In a side guide (RXP's dungeon quest and prep guides) the leveling guide you return to stays
-- the route, from its saved step on, so the marks keep showing while you do a dungeon.
--
-- Shown in:
--   NPC quest lists (gossip and greeting) RXP logo on needed quests, grey logo on the others;
--                                        hover for guide and step
--   the quest text (Accept screen)        a tab above the window
--   the map's quest details (right pane)  a tab at the top of the pane
--   the map's quest log (right pane)      RXP logo after the title of each needed quest
-- The module's integrations show the same answers elsewhere: on Questie's map icons and in
-- their tooltips, and in Almanac. They ask through M.shared.Ahead and hear the signal
-- "ahead-changed" when the answers may have changed.
--
-- Frames on the game's own windows: none. Every mark is our own frame parented to UIParent and
-- only anchored to the game's frames (ItemTree found that on Forever an addon frame under a game
-- panel cannot be shown or hidden in combat, and the game blames the addon). No script is hooked
-- on the game's buttons; hover is read with IsMouseOver. Frames are made and anchored out of
-- combat only.
--
-- Changes no file of RXP. It uses the gossip ScrollBox elementData.info.questID,
-- QuestMapFrame_GetDetailQuestID, and for the quest log QuestScrollFrame,
-- QuestLogQuests_GetQuestButton, QuestLogQuests_Update and the title buttons' Text. If an update
-- renames one of them, that one mark stops showing; errors are kept quietly
-- (/dump AllExtensions.errors).
--
-- Cost: each quest's answer is worked out once and kept until the step moves, a quest is turned
-- in or the later guides finish reading.

local ADDON, ns = ...
local M = AllExtensions:Module(ADDON)

local A = {}
ns.Ahead = A
local index -- the handle of the feature that reads the guides (end of this file): its timers

local LOGO = "Interface\\AddOns\\RXPGuides\\Textures\\rxp_logo-64"
local GREY = { 0.6, 0.6, 0.6 }
local NOT_USED = "Not in the guide ahead"
local READING = "Reading the guides ahead"

local function Safe(fn, ...)
    local ok, problem = pcall(fn, ...)
    if not ok then M:LogError("guide ahead", problem) end
end

local function Icon(size, grey)
    size = size or 12
    if grey then -- the logo drawn in grey (texture coords and a vertex color)
        return "|T" .. LOGO .. ":" .. size .. ":" .. size .. ":0:0:64:64:0:64:0:64:110:110:110|t"
    end
    return "|T" .. LOGO .. ":" .. size .. ":" .. size .. "|t"
end

-- Index -----------------------------------------------------------------------
-- ref = { guide = name, step = n, rank = order (current guide first) }

local current = {}     -- quest -> ref, current guide from the current step on
local others = {}      -- quest -> ref, the later guides of the group
local leadsTo = {}     -- quest -> quests above whose chain it is in
local ready = false    -- later guides and chains read
local builtFor         -- guide the later-guide index belongs to
local generation = 0   -- a new build stops an older one

local function GuideKey(g)
    return g and ((g.group or "") .. "||" .. (g.name or "")) or nil
end

local function Remember(map, id, ref)
    if type(id) ~= "number" then return end
    id = math.abs(id)
    if id == 0 then return end
    if not map[id] then map[id] = ref end
    local real = ns.ResolveId(id)
    if type(real) == "number" and real ~= id and not map[real] then map[real] = ref end
end

-- The actions (accept, turn in, do, collect) of steps first..#steps. skip: RXP's skipped steps
-- and circles count only for the current guide.
local function ScanSteps(map, guide, first, rankBase, skip)
    for i = first, #guide.steps do
        local step = guide.steps[i]
        if not (skip and skip[i]) and type(step) == "table" then
            for _, e in pairs(step.elements or {}) do
                if type(e) == "table" and ns.USE_TAGS[e.tag] and not (skip and e.skip) then
                    ns.ElementQuests(e, function(q)
                        Remember(map, q, { guide = guide.name, step = i, rank = rankBase + i })
                    end)
                end
            end
        end
    end
end

local Changed -- redraws what is open; defined below

-- Every quest of these guides with the quests whose chain it is in, a few per frame.
local function BuildChains(guides, gen)
    local ids, seen = {}, {}
    for _, g in ipairs(guides) do
        local map = {}
        ScanSteps(map, g, 1, 0)
        for q in pairs(map) do
            if not seen[q] then seen[q] = true; ids[#ids + 1] = q end
        end
    end
    local i = 0
    index:Ticker(0.02, function(ticker)
        if gen ~= generation then ticker:Cancel() return end
        if InCombatLockdown() then return end
        if not ns.HasQuestData() then -- no chains without quest data
            ticker:Cancel(); ready = true; Changed() return
        end
        local stop = math.min(i + 40, #ids)
        while i < stop do
            i = i + 1
            local q = ids[i]
            for p in pairs(ns.Ancestors(q)) do
                if p ~= q then
                    local t = leadsTo[p]
                    if not t then t = {}; leadsTo[p] = t end
                    t[#t + 1] = q
                end
            end
        end
        if i >= #ids then
            ticker:Cancel()
            ready = true
            Changed()
        end
    end)
end

-- Reads the later guides of the current guide's group, one every 0.3 s out of combat.
-- side: a dungeon/prep guide loaded on top of the route (guide); its quests join the chains.
local function BuildLater(guide, side)
    generation = generation + 1
    local gen = generation
    builtFor = GuideKey(guide) .. "##" .. (GuideKey(side) or "")
    ready = false
    wipe(others)
    wipe(leadsTo)
    local top = ns.StartLevel(guide.name) or 0
    local todo = {}
    for _, t in pairs(type(RXP.guides) == "table" and RXP.guides or {}) do
        if type(t) == "table" and t.group == guide.group and t.name ~= guide.name and not t.internal and not t.empty then
            local start = ns.StartLevel(t.name)
            if start and start >= top then
                local ok, active = pcall(RXP.IsGuideActive, t)
                if ok and active then todo[#todo + 1] = { group = t.group, name = t.name, start = start } end
            end
        end
    end
    table.sort(todo, function(a, b)
        if a.start ~= b.start then return a.start < b.start end
        return a.name < b.name
    end)
    local read, i = { guide }, 0
    if side then read[2] = side end
    index:Ticker(0.3, function(ticker)
        if gen ~= generation then ticker:Cancel() return end
        if InCombatLockdown() then return end
        i = i + 1
        local t = todo[i]
        if not t then
            ticker:Cancel()
            BuildChains(read, gen)
            return
        end
        local ok, g = pcall(RXP.FetchGuide, RXP, t.group, t.name)
        if ok and type(g) == "table" and type(g.steps) == "table" then
            ScanSteps(others, g, 1, i * 100000)
            read[#read + 1] = g
        end
    end)
end

-- The leveling guide you come back to after a side guide (dungeon quests, prep). Remembered
-- whenever a leveling guide is loaded (db.routeGuide); without that, the leveling guide with
-- saved RXP progress that starts highest at or below your level + 2.
local function Progress(key)
    local p = key and RXPCData and type(RXPCData.guideProgress) == "table" and RXPCData.guideProgress[key]
    return type(p) == "table" and tonumber(p.step) or nil
end

local function Fetch(group, name)
    local ok, g = pcall(RXP.FetchGuide, RXP, group, name)
    if ok and type(g) == "table" and type(g.steps) == "table" and g.name and not ns.IsSideGuide(g) then return g end
end

local function RouteGuide()
    local db = ns.DB()
    local want = db and type(db.routeGuide) == "table" and db.routeGuide
    local g = want and Fetch(want.group, want.name)
    if g then return g end
    local level = UnitLevel("player") or 60
    local best, bestFit
    for _, t in pairs(type(RXP.guides) == "table" and RXP.guides or {}) do
        local start = type(t) == "table" and not t.internal and not t.empty and ns.StartLevel(t.name)
        if start and Progress(t.key) and not ns.IsSideGuide(t) then
            local fit = start <= level + 2
            if not best or (fit and not bestFit) or (fit == bestFit and start > best.start) then
                best, bestFit = { group = t.group, name = t.name, start = start }, fit
            end
        end
    end
    return best and Fetch(best.group, best.name)
end

-- The current guide from the current step on; a new guide also re-reads the later ones.
-- In a side guide the leveling guide you return to stays the route: its quests from its saved
-- step on (and its later guides) still count, after the side guide's own.
local function RefreshCurrent()
    local guide = RXP and RXP.currentGuide
    if not (guide and type(guide.steps) == "table" and guide.name) then return false end
    wipe(current)
    local skip = RXPCData and type(RXPCData.stepSkip) == "table" and RXPCData.stepSkip or {}
    local step = ns.CurrentStepIndex()
    ScanSteps(current, guide, step, 0, skip)
    local route, side = guide, nil
    if ns.IsSideGuide(guide) then
        local main = type(RXP.FetchGuide) == "function" and RouteGuide()
        if main then
            route, side = main, guide
            ScanSteps(current, main, Progress(main.key) or 1, 50000)
        end
    else
        local db = ns.DB()
        if db then db.routeGuide = { group = guide.group, name = guide.name } end
    end
    -- Sticky #completewith steps from before the current one are still running.
    local frame = RXP.RXPFrame
    for _, s in pairs(frame and frame.activeSteps or {}) do
        for _, e in pairs(type(s) == "table" and s.elements or {}) do
            if type(e) == "table" and ns.USE_TAGS[e.tag] and not e.skip then
                local n = tonumber(s.index) or step
                ns.ElementQuests(e, function(q)
                    Remember(current, q, { guide = guide.name, step = n, rank = n })
                end)
            end
        end
    end
    if GuideKey(route) .. "##" .. (GuideKey(side) or "") ~= builtFor
        and type(RXP.FetchGuide) == "function" and type(RXP.IsGuideActive) == "function" then
        BuildLater(route, side)
    end
    return true
end

--@do-not-package@
-- The quests of the later guides of the group, nearest first (the demo picks one from them).
function A.Later()
    local list = {}
    for id in pairs(others) do list[#list + 1] = id end
    table.sort(list, function(a, b) return others[a].rank < others[b].rank end)
    return list
end
--@end-do-not-package@

-- Where a quest is needed: { guide, step, rank, via = the later quest it leads to }, or nil.
local function Find(id)
    local ref = current[id] or others[id]
    local chain = not ref and leadsTo[id]
    if not (ref or chain) then return nil end
    if ns.QuestDone(id) or not ns.ForMe(id) then return nil end
    if ref then return ref end
    local best, via
    for _, q in ipairs(chain) do
        local r = current[q] or others[q]
        if r and (not best or r.rank < best.rank) and not ns.QuestDone(q) then best, via = r, q end
    end
    if best then return { guide = best.guide, step = best.step, rank = best.rank, via = via } end
end

-- Answers are kept until something that can change them happens (Invalidate): the step moves,
-- a quest is turned in, the later guides finish reading, a setting changes. Everything that
-- draws asks through here, so a map full of icons costs a table lookup per icon.
local answers = {}  -- quest -> { status, ref }
local answerGen = 1 -- bumped by Invalidate; badges remember the generation they were drawn for

-- "need", ref | "no" (no later step uses it) | "reading" (later guides not read yet) |
-- nil (no quest, or a quest you already did).
function A.Status(id)
    if type(id) ~= "number" or id <= 0 then return nil end
    local a = answers[id]
    if not a then
        local ref = Find(id)
        if ref then
            a = { "need", ref }
        elseif ns.QuestDone(id) then
            a = {}
        else
            a = { ready and "no" or "reading" }
        end
        answers[id] = a
    end
    return a[1], a[2]
end

function A.Lookup(id)
    local status, ref = A.Status(id)
    return status == "need" and ref or nil
end

function A.Ready() return ready end

-- For the "Quests not needed" panel: where a later step of the whole group still uses the quest
-- (or a quest it leads to), whether or not the marks are switched on. That panel used to look
-- only three guides ahead and called quests not needed that a guide further on turns in
-- (Souvenirs of Death: 22-24 Hillsbrad -> turned in at 31-32 Hillsbrad/Arathi, 8 guides on).
function A.NeededLater(id)
    if type(id) ~= "number" or id <= 0 then return nil end
    return Find(id)
end

-- "18-21 The Barrens, step 64"
local function Where(ref)
    return (ref.guide or "guide") .. ", step " .. ref.step
end

-- The guide lines of a quest, for a tooltip.
local function AddStatusLines(tooltip, status, ref)
    if status == "need" then
        tooltip:AddLine(Icon(12) .. " " .. ns.Accent() .. "RXP|r  " .. Where(ref), 0.9, 0.9, 0.9)
        if ref.via then
            tooltip:AddLine("Leads to " .. ns.LevelName(ref.via), GREY[1], GREY[2], GREY[3])
        end
    elseif status == "no" then
        tooltip:AddLine(Icon(12, true) .. " RXP  " .. NOT_USED, GREY[1], GREY[2], GREY[3])
    elseif status == "reading" then
        tooltip:AddLine(Icon(12, true) .. " RXP  " .. READING, GREY[1], GREY[2], GREY[3])
    end
end

-- One line for the tabs: guide and step (and the quest it leads to), or why there is none.
local function StatusText(status, ref)
    if status == "need" then
        local text = ns.Accent() .. "RXP|r  " .. Where(ref)
        if ref.via then text = text .. "|cff999999  leads to " .. ns.QuestName(ref.via) .. "|r" end
        return text
    elseif status == "no" then
        return "|cff999999RXP  " .. NOT_USED .. "|r"
    elseif status == "reading" then
        return "|cff999999RXP  " .. READING .. "|r"
    end
end

-- Our frames over the game's windows ------------------------------------------------

local function ThemeLook(frame, text, size)
    local theme = RXP and RXP.activeTheme
    local edge = RXP and RXP.RXPFrame and RXP.RXPFrame.backdrop and RXP.RXPFrame.backdrop.edge
    local bg = (RXP and RXP.colors and RXP.colors.background) or (theme and theme.background) or { 12 / 255, 12 / 255, 27 / 255, 1 }
    if frame.SetBackdrop then
        if frame.ClearBackdrop then frame:ClearBackdrop() end
        frame:SetBackdrop(edge or { bgFile = "Interface/BUTTONS/WHITE8X8", edgeFile = "Interface/BUTTONS/WHITE8X8", edgeSize = 1 })
        frame:SetBackdropColor(unpack(bg))
    end
    local font = (RXP and RXP.font) or (theme and theme.font)
    if font then text:SetFont(font, size or (ns.FontSize() + 1), "") end
end

-- A tab: RXP's look, logo and one line of text, with the quest's lines on hover.
local function NewTab()
    local t = CreateFrame("Frame", nil, UIParent, ns.BACKDROP)
    t:Hide()
    t:EnableMouse(true)
    t.icon = t:CreateTexture(nil, "OVERLAY")
    t.icon:SetTexture(LOGO)
    t.icon:SetSize(14, 14)
    t.icon:SetPoint("LEFT", 6, 0)
    t.text = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.text:SetPoint("LEFT", t.icon, "RIGHT", 4, 0)
    t.text:SetJustifyH("LEFT")
    if t.text.SetWordWrap then t.text:SetWordWrap(false) end
    t:SetScript("OnEnter", function(self)
        if not self.quest then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(ns.LevelName(self.quest), 1, 1, 1)
        AddStatusLines(GameTooltip, self.status, self.ref)
        GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    return t
end

-- Shows the tab for quest `id` over `host` (a game frame), or hides it. maxWidth: room it has.
local function ShowTab(t, host, id, maxWidth)
    local status, ref = A.Status(id)
    if not status then t:Hide() return end
    local key = tostring(id) .. ":" .. status .. ":" .. (ref and ref.rank or 0) .. ":" .. tostring(ref and ref.via)
    if t:IsShown() and t.key == key then return end
    t.key, t.quest, t.status, t.ref = key, id, status, ref
    t:SetFrameStrata(host:GetFrameStrata())
    t:SetFrameLevel(host:GetFrameLevel() + 20)
    ThemeLook(t, t.text)
    t.text:SetWidth(0)
    t.text:SetText(StatusText(status, ref))
    t.icon:SetDesaturated(status ~= "need")
    local width = t.text:GetStringWidth() + 34
    if maxWidth and width > maxWidth then
        width = maxWidth
        t.text:SetWidth(maxWidth - 34)
    end
    t:SetSize(width, 22)
    t:Show()
end

local offerTab, mapTab -- the quest text (Accept screen) and the map's quest details

-- Made and anchored out of combat, once each game frame exists.
local function MakeTabs()
    if InCombatLockdown() then return end
    if not offerTab and QuestFrame then
        offerTab = NewTab()
        offerTab:SetPoint("BOTTOM", QuestFrame, "TOP", 0, 2)
    end
    local details = QuestMapFrame and QuestMapFrame.DetailsFrame
    if not mapTab and details then
        mapTab = NewTab()
        mapTab:SetPoint("TOPRIGHT", details, "TOPRIGHT", -6, -4)
    end
end

local function DetailQuestID()
    if QuestMapFrame_GetDetailQuestID then
        local ok, id = pcall(QuestMapFrame_GetDetailQuestID)
        if ok and type(id) == "number" and id > 0 then return id end
    end
    local d = QuestMapFrame and QuestMapFrame.DetailsFrame
    local id = d and d.questID
    return type(id) == "number" and id > 0 and id or nil
end

local function UpdateTabs()
    MakeTabs()
    if offerTab then
        local panel = QuestFrameDetailPanel
        local id = GetQuestID and GetQuestID()
        if panel and panel:IsVisible() and type(id) == "number" and id > 0 then
            ShowTab(offerTab, QuestFrame, id)
        else
            offerTab:Hide()
        end
    end
    if mapTab then
        local d = QuestMapFrame.DetailsFrame
        local id = d:IsVisible() and DetailQuestID()
        if id then
            -- Right of the Back button, if the pane has one.
            local back = d.BackFrame and d.BackFrame.BackButton or d.BackButton
            local room = (d:GetWidth() or 300) - 12
            if back and back.GetWidth and back:IsShown() then room = room - (back:GetWidth() or 0) - 8 end
            ShowTab(mapTab, d, id, math.max(120, room))
        else
            mapTab:Hide()
        end
    end
end

-- The map's quest log: the logo after the title of each quest the guide needs -------------
-- The logos are textures of one frame of ours over the list. It clips them, so a logo leaves
-- with its row when the list scrolls.

local logBox          -- our frame over the quest list
local logIcons = {}   -- the game's title button -> our logo

local function UpdateQuestLog()
    local scroll = QuestMapFrame and QuestScrollFrame
    if not (scroll and scroll:IsVisible() and QuestLogQuests_GetQuestButton) then
        if logBox then logBox:Hide() end
        return
    end
    if not logBox then
        if InCombatLockdown() then return end
        logBox = CreateFrame("Frame", nil, UIParent)
        logBox:SetAllPoints(scroll)
        logBox:SetClipsChildren(true)
    end
    logBox:SetFrameStrata(scroll:GetFrameStrata())
    logBox:SetFrameLevel(scroll:GetFrameLevel() + 20)
    local shown = {}
    for _, id in ipairs(ns.QuestLogIds()) do
        local button = A.Status(id) == "need" and QuestLogQuests_GetQuestButton(id)
        local text = button and button.Text
        if text then
            local icon = logIcons[button]
            if not icon then
                icon = logBox:CreateTexture(nil, "OVERLAY")
                icon:SetTexture(LOGO)
                logIcons[button] = icon
            end
            local _, size = text:GetFont()
            size = (size or 12) + 2
            icon:SetSize(size, size)
            icon:ClearAllPoints()
            if (text:GetNumLines() or 1) > 1 then
                icon:SetPoint("BOTTOMRIGHT", text, "BOTTOMRIGHT") -- wrapped title: the end of its last line
            else
                -- after the title; a title that fills its room gets the logo over its last letters
                icon:SetPoint("LEFT", text, "LEFT", math.min(text:GetStringWidth() + 4, text:GetWidth() - size), 0)
            end
            icon:Show()
            shown[icon] = true
        end
    end
    for _, icon in pairs(logIcons) do
        if not shown[icon] then icon:Hide() end
    end
    logBox:Show()
end

-- NPC quest lists: an overlay of ours over the right end of each quest button -----------

local overlays = {}   -- pool of our overlay frames
local used = {}       -- button -> overlay
local hovered         -- overlay whose tooltip is up

local function Overlay()
    for _, o in ipairs(overlays) do
        if not o.button then return o end
    end
    if InCombatLockdown() then return nil end
    local o = CreateFrame("Frame", nil, UIParent)
    o:SetSize(14, 14)
    o:EnableMouse(false) -- clicks go to the game's button underneath
    o.icon = o:CreateTexture(nil, "OVERLAY")
    o.icon:SetAllPoints()
    o.icon:SetTexture(LOGO)
    o:Hide()
    overlays[#overlays + 1] = o
    return o
end

local function Release(button)
    local o = used[button]
    if not o then return end
    if hovered == o then
        if GameTooltip:IsOwned(o) then GameTooltip:Hide() end
        hovered = nil
    end
    o:Hide()
    o:ClearAllPoints()
    o.button, o.quest, o.status, o.ref = nil, nil, nil, nil
    used[button] = nil
end

local function MarkButton(button, id, strata)
    local status, ref = A.Status(id)
    if not status then Release(button) return end
    local o = used[button] or Overlay()
    if not o then return end
    if not o.button then
        o.button = button
        used[button] = o
        o:SetPoint("RIGHT", button, "RIGHT", -6, 0)
    end
    o.quest, o.status, o.ref = id, status, ref
    o:SetFrameStrata(strata or "DIALOG")
    o:SetFrameLevel((button:GetFrameLevel() or 1) + 10)
    o.icon:SetDesaturated(status ~= "need")
    o.icon:SetAlpha(status == "need" and 1 or 0.6)
    o:Show()
end

local function MarkGossip()
    local panel = GossipFrame and GossipFrame:IsShown() and GossipFrame.GreetingPanel
    local box = panel and panel.ScrollBox
    if not (box and box.ForEachFrame) then return end
    local strata = GossipFrame:GetFrameStrata()
    box:ForEachFrame(function(button)
        local data = button.GetElementData and button:GetElementData()
        local id = data and data.availableQuestButton and data.info and data.info.questID
        if type(id) == "number" and id > 0 then MarkButton(button, id, strata) else Release(button) end
    end)
end

local function GreetingQuestID(button)
    if button.isActive == 1 or not GetAvailableQuestInfo then return nil end
    local index = button:GetID()
    if not index or index < 1 or index > (GetNumAvailableQuests() or 0) then return nil end
    local id = select(5, GetAvailableQuestInfo(index)) -- Forever adds the quest ID in position 5
    return (type(id) == "number" and id > 0) and id or nil
end

local function MarkGreeting()
    local panel = QuestFrameGreetingPanel
    if not (panel and panel:IsShown()) then return end
    local strata = QuestFrame and QuestFrame:GetFrameStrata()
    local function mark(button)
        if not button:IsShown() then Release(button) return end
        local id = GreetingQuestID(button)
        if id then MarkButton(button, id, strata) else Release(button) end
    end
    local pool = panel.titleButtonPool
    if pool and pool.EnumerateActive then
        for button in pool:EnumerateActive() do mark(button) end
        return
    end
    for i = 1, 32 do
        local button = _G["QuestTitleButton" .. i]
        if not button then break end
        mark(button)
    end
end

-- Hides overlays whose button went away and shows the tooltip of the one under the mouse.
local function UpdateOverlays()
    for button, o in pairs(used) do
        if not button:IsVisible() then Release(button) end
    end
    local over
    for button, o in pairs(used) do
        if button:IsMouseOver() then over = o break end
    end
    if over ~= hovered then
        if hovered and GameTooltip:IsOwned(hovered) then GameTooltip:Hide() end
        hovered = over
        if over then
            GameTooltip:SetOwner(over, "ANCHOR_RIGHT")
            GameTooltip:AddLine(ns.LevelName(over.quest), 1, 1, 1)
            AddStatusLines(GameTooltip, over.status, over.ref)
            GameTooltip:Show()
        end
    end
end

-- Refresh ---------------------------------------------------------------------------

-- The answers may have changed: forget them and tell everything that shows them. The
-- marks below and the integrations' listen to the signal.
local function Invalidate()
    answerGen = answerGen + 1
    wipe(answers)
    M:Fire("ahead-changed")
end

-- the later guides finished reading: the "Quests not needed" panel waits for that too
Changed = function()
    Invalidate()
    M:Fire("ahead-ready")
end

-- The step moved: read again and redraw what is open.
function A.Refresh()
    Safe(RefreshCurrent)
    Invalidate()
end

-- What the integrations get (M.shared.Ahead) -----------------------------------------

M.shared.Ahead = {
    Status = A.Status, Lookup = A.Lookup, Ready = A.Ready, NeededLater = A.NeededLater,
    Where = Where, StatusLines = AddStatusLines, Icon = Icon,
    LOGO = LOGO, NOT_USED = NOT_USED, READING = READING,
}

-- Features --------------------------------------------------------------------------

-- Reading the guides ahead. The panels and the integrations ask it too, so it has no
-- switch of its own.
local stepPending, turnInPending = false, false
M:Feature({
    id = "ahead",
    base = true,
    start = function(f)
        index = f
        f:OnLogin(function()
            if RXP and type(RXP.SetStep) == "function" then
                f:Hook(RXP, "SetStep", function()
                    if stepPending then return end
                    stepPending = true
                    f:After(0.5, function()
                        stepPending = false
                        A.Refresh()
                    end)
                end)
            end
            -- RXP finishes loading after login; try for two minutes.
            local tries = 0
            local function Start()
                tries = tries + 1
                if select(2, pcall(RefreshCurrent)) == true then
                    Invalidate() -- answers given before the guide loaded
                elseif tries < 24 then
                    f:After(5, Start)
                end
            end
            f:After(8, Start)
        end)
        f:Event("QUEST_TURNED_IN", function()
            if turnInPending then return end
            -- A turn-in can finish a chain; the game flags the quest done a moment later.
            turnInPending = true
            f:After(1, function()
                turnInPending = false
                Invalidate()
            end)
        end)
    end,
    -- timers that came due while the module was off are gone
    on = function() stepPending, turnInPending = false, false end,
})

-- Draws again what is open in the game's own windows.
local function Redraw()
    if offerTab then offerTab.key = nil end
    if mapTab then mapTab.key = nil end
    if GossipFrame and GossipFrame:IsShown() then Safe(MarkGossip) end
    if QuestFrameGreetingPanel and QuestFrameGreetingPanel:IsShown() then Safe(MarkGreeting) end
    Safe(UpdateTabs)
end

M:Feature({
    id = "marks",
    label = "Mark quests needed later",
    desc = "Shows the RXP mark in NPC quest lists and quest details.",
    tip = "The mark shows which guide and step need the quest or its chain. Marks cover the current and later guides in the same group. In a side guide, they follow the leveling guide you'll return to.",
    default = ns.Legacy("marks") ~= false,
    perCharacter = true,
    start = function(f)
        -- Every 0.1 s the tabs and the NPC overlays follow their window (a few IsVisible
        -- checks when nothing is open).
        local wait = 0
        f:OnUpdate(function(elapsed)
            wait = wait - elapsed
            if wait > 0 then return end
            wait = 0.1
            Safe(UpdateTabs)
            Safe(UpdateOverlays)
        end)
        f:Listen("ahead-changed", Redraw)
        -- After Blizzard (and Questie, which also waits a frame) filled the list.
        f:Event("GOSSIP_SHOW", function()
            f:After(0.05, function() Safe(MarkGossip) end)
        end)
        f:Event("QUEST_GREETING", function()
            f:After(0.05, function() Safe(MarkGreeting) end)
        end)
        -- Blizzard rebuilds the gossip list on quest log updates.
        f:Events({ "QUEST_LOG_UPDATE", "QUEST_TURNED_IN" }, function()
            if GossipFrame and GossipFrame:IsShown() then
                f:After(0.05, function() Safe(MarkGossip) end)
            end
            if QuestFrameGreetingPanel and QuestFrameGreetingPanel:IsShown() then
                f:After(0.05, function() Safe(MarkGreeting) end)
            end
        end)
        -- a window first opened in combat gets its tab now
        f:Event("PLAYER_REGEN_ENABLED", function() Safe(MakeTabs) end)
    end,
    on = function(f) f:OnLogin(Redraw) end,
    off = function()
        if offerTab then offerTab:Hide() end
        if mapTab then mapTab:Hide() end
        for button in pairs(used) do Release(button) end
    end,
})

M:Feature({
    id = "quest-log",
    needs = "marks",
    label = "Quest log",
    desc = "Shows the mark beside quest titles in the map's quest log.",
    default = true,
    perCharacter = true,
    start = function(f)
        -- Every 0.1 s the logos follow the guide's answers.
        local wait = 0
        f:OnUpdate(function(elapsed)
            wait = wait - elapsed
            if wait > 0 then return end
            wait = 0.1
            Safe(UpdateQuestLog)
        end)
        -- The game rebuilt the list (a header folds, a search), showed or hid it (the map opens or
        -- closes): the logos follow in the same frame, not at the next 0.1 s.
        if QuestMapFrame and QuestScrollFrame then
            if type(QuestLogQuests_Update) == "function" then
                f:Hook("QuestLogQuests_Update", function() Safe(UpdateQuestLog) end)
            end
            f:HookScript(QuestScrollFrame, "OnShow", function() Safe(UpdateQuestLog) end)
            f:HookScript(QuestScrollFrame, "OnHide", function() if logBox then logBox:Hide() end end)
        end
    end,
    off = function()
        if logBox then logBox:Hide() end
    end,
})
