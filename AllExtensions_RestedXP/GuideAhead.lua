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
--   Questie's map and minimap tooltips   RXP logo on needed quests; below, each quest's guide and
--                                        step or "Not in the guide ahead"
--   Questie's "!" icons, map and minimap  RXP badge on needed quests (two options, on by default)
--   NPC quest lists (gossip and greeting) RXP logo on needed quests, grey logo on the others;
--                                        hover for guide and step
--   the quest text (Accept screen)        a tab above the window
--   the map's quest details (right pane)  a tab at the top of the pane
--   Almanac                               badge on needed rows, a line in quest and chain tooltips
--
-- Frames on the game's own windows: none. Every mark is our own frame parented to UIParent and
-- only anchored to the game's frames (ItemTree found that on Forever an addon frame under a game
-- panel cannot be shown or hidden in combat, and the game blames the addon). No script is hooked
-- on the game's buttons; hover is read with IsMouseOver. Frames are made and anchored out of
-- combat only.
--
-- Changes no file of Questie, RXP or Almanac. It uses Questie's MapIconTooltip.ShowOnTooltip,
-- the tooltip's npcAndObjectOrder/_Rebuild, HBDPins' world map pins (pin.icon.data.Type/Id),
-- the gossip ScrollBox elementData.info.questID, QuestMapFrame_GetDetailQuestID, and Almanac
-- rows' questID/chain fields. If an update renames one of them, that one mark stops showing;
-- every hook runs in pcall (errors are kept quietly: /dump AllExtensions.errors).
--
-- Cost: each quest's answer is worked out once and kept until the step moves, a quest is turned
-- in, the later guides finish reading or a setting changes. Badges are drawn when Questie places
-- an icon, not by polling; a once-a-second sweep only compares each icon with what it was drawn for.

local _, AE = ...

AE:ModulePart("rxp", function(ns, mod)
    local A = {}
    ns.Ahead = A

    local LOGO = "Interface\\AddOns\\RXPGuides\\Textures\\rxp_logo-64"
    local GREY = { 0.6, 0.6, 0.6 }
    local NOT_USED = "Not in the guide ahead"
    local READING = "Reading the guides ahead"

    local function Safe(fn, ...)
        local ok, problem = pcall(fn, ...)
        if not ok then AE.Note("rxp guide ahead", problem) end
    end

    local function On()
        local db = ns.DB()
        return db ~= nil and db.markAhead ~= false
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
        C_Timer.NewTicker(0.02, function(ticker)
            if gen ~= generation then ticker:Cancel() return end
            if InCombatLockdown() then return end
            if not ns.HasQuestie() then -- no chains without Questie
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
        C_Timer.NewTicker(0.3, function(ticker)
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

    -- The quests of the later guides of the group, nearest first (the demo picks one from them).
    function A.Later()
        local list = {}
        for id in pairs(others) do list[#list + 1] = id end
        table.sort(list, function(a, b) return others[a].rank < others[b].rank end)
        return list
    end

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
    -- nil (marks off, no quest, or a quest you already did).
    function A.Status(id)
        if not On() or type(id) ~= "number" or id <= 0 then return nil end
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

    -- Questie's map and minimap tooltips ----------------------------------------------
    -- After Questie built the tooltip: put the logo on each needed quest's title and, at the bottom,
    -- say for every quest in it where the guide uses it or that it does not. Questie redraws through
    -- tooltip._Rebuild (Shift), so that is wrapped.

    local function DecorateMapTooltip(tooltip)
        if not On() or type(tooltip) ~= "table" then return end
        local order = tooltip.npcAndObjectOrder
        if type(order) ~= "table" or type(tooltip._Rebuild) ~= "function" then return end
        if tooltip._Rebuild == tooltip.rxpAheadRebuild then return end -- already done (throttled show)
        local list, seen = {}, {}
        for _, quests in pairs(order) do
            if type(quests) == "table" then
                for _, tip in pairs(quests) do
                    if type(tip) == "table" and type(tip.questId) == "number" and type(tip.title) == "string" then
                        local status, ref = A.Status(tip.questId)
                        if status == "need" and not tip.rxpAhead then
                            tip.title = Icon(12) .. " " .. tip.title
                            tip.rxpAhead = true
                        end
                        if status and not seen[tip.questId] then
                            seen[tip.questId] = true
                            list[#list + 1] = { id = tip.questId, status = status, ref = ref }
                        end
                    end
                end
            end
        end
        local almanac = SlashCmdList.ALMANAC ~= nil -- MapFilter.lua: middle-click opens the chain there
        if #list == 0 and not almanac then return end
        -- Needed first, by where they come up; then the others by name.
        table.sort(list, function(a, b)
            if (a.ref ~= nil) ~= (b.ref ~= nil) then return a.ref ~= nil end
            if a.ref then return a.ref.rank < b.ref.rank end
            return ns.QuestName(a.id) < ns.QuestName(b.id)
        end)
        local rebuild = tooltip._Rebuild
        local function Rebuild(self, ...)
            rebuild(self, ...)
            Safe(function()
                self:AddLine(" ")
                for _, q in ipairs(list) do
                    local name = ns.LevelPrefix(q.id) .. ns.QuestName(q.id)
                    if q.status == "need" then
                        self:AddDoubleLine(Icon(12) .. " " .. name, Where(q.ref), 1, 1, 1, 0.9, 0.9, 0.9)
                        if q.ref.via then
                            self:AddLine("    Leads to " .. ns.LevelName(q.ref.via), GREY[1], GREY[2], GREY[3])
                        end
                    else
                        self:AddDoubleLine(Icon(12, true) .. " " .. name, q.status == "no" and NOT_USED or READING,
                            0.75, 0.75, 0.75, GREY[1], GREY[2], GREY[3])
                    end
                end
                if almanac then
                    self:AddLine("Middle-click: open chain in Almanac", GREY[1], GREY[2], GREY[3])
                end
            end)
        end
        tooltip._Rebuild = Rebuild
        tooltip.rxpAheadRebuild = Rebuild
        -- Draw it again the way Questie does on a modifier key.
        local owner = tooltip:GetOwner()
        tooltip:Hide()
        tooltip:ClearLines()
        if owner then tooltip:SetOwner(owner, "ANCHOR_CURSOR") end
        tooltip:_Rebuild()
        tooltip:SetFrameStrata("TOOLTIP")
        tooltip:Show()
    end

    -- Badges on Questie's "!" icons, world map and minimap ------------------------------------
    -- Questie's icons are Questie's frames (not the game's), so a texture on them is fine. A badge is
    -- decided when Questie places the icon (HBDPins Add*IconMap, the icon already has its data) and
    -- again only when the answers change (Invalidate). It is anchored once, so it scales with the
    -- icon, and as the icon's child it hides with it. Its alpha follows the icon's own texture alpha
    -- (Questie fades minimap icons by distance) through a hook on that texture's SetVertexColor.
    -- A light sweep (once a second) catches icons placed some other way; it is a compare per icon.

    local HBDPins
    local known = setmetatable({}, { __mode = "k" }) -- every Questie icon seen

    local function BadgeWanted(icon)
        local data = icon.data
        if not (data and data.Type == "available") then return false end
        local db = ns.DB()
        if not (On() and db) then return false end
        if icon.miniMapIcon then
            if db.aheadMinimapBadge == false then return false end
        elseif db.aheadMapBadge == false then
            return false
        end
        return A.Lookup(data.Id) ~= nil
    end

    local function FollowAlpha(texture, _, _, _, a)
        local b = texture.rxpAheadBadge
        if b then b:SetAlpha(a or 1) end
    end

    local function BadgeIcon(icon)
        if type(icon) ~= "table" or not icon.texture then return end
        known[icon] = true
        if icon.rxpAheadGen == answerGen and icon.rxpAheadData == icon.data then return end
        icon.rxpAheadGen, icon.rxpAheadData = answerGen, icon.data
        local b = icon.rxpAheadBadge
        if not BadgeWanted(icon) then
            if b then b:Hide() end
            return
        end
        if not b then
            b = icon:CreateTexture(nil, "OVERLAY", nil, 7)
            b:SetTexture(LOGO)
            -- The icon's lower right quarter, a little past its edge: scales with the icon.
            b:SetPoint("TOPLEFT", icon, "CENTER", 0, 0)
            b:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
            icon.rxpAheadBadge = b
            icon.texture.rxpAheadBadge = b
            hooksecurefunc(icon.texture, "SetVertexColor", FollowAlpha)
        end
        b:SetAlpha(icon.texture.a or 1)
        b:Show()
    end

    -- After Invalidate: every icon seen gets its badge decided again.
    local function RebadgeAll()
        for icon in pairs(known) do BadgeIcon(icon) end
    end

    -- The safety net: icons on the open world map and on the minimap.
    local function SweepBadges(mapShown)
        if not HBDPins then return end
        if mapShown then
            local provider = HBDPins.worldmapProvider
            local map = provider and provider.GetMap and provider:GetMap()
            if map and map.EnumeratePinsByTemplate then
                for pin in map:EnumeratePinsByTemplate(HBDPins.worldmapPinTemplate) do
                    if pin.icon then BadgeIcon(pin.icon) end
                end
            end
        end
        for icon in pairs(HBDPins.activeMinimapPins or {}) do BadgeIcon(icon) end
    end

    local function HookQuestie()
        if not QuestieLoader then return false end
        local ok, tip = pcall(QuestieLoader.ImportModule, QuestieLoader, "MapIconTooltip")
        if not (ok and type(tip) == "table" and type(tip.ShowOnTooltip) == "function") then return false end
        hooksecurefunc(tip, "ShowOnTooltip", function(_, tooltip) Safe(DecorateMapTooltip, tooltip) end)
        local okP, pins = pcall(QuestieLoader.ImportModule, QuestieLoader, "HBDPins")
        if okP and type(pins) == "table" then
            HBDPins = pins
            for _, name in ipairs({ "AddWorldMapIconMap", "AddMinimapIconMap" }) do
                if type(pins[name]) == "function" then
                    hooksecurefunc(pins, name, function(_, ref, icon)
                        if ref == Questie then Safe(BadgeIcon, icon) end
                    end)
                end
            end
        end
        return true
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
            if On() and panel and panel:IsVisible() and type(id) == "number" and id > 0 then
                ShowTab(offerTab, QuestFrame, id)
            else
                offerTab:Hide()
            end
        end
        if mapTab then
            local d = QuestMapFrame.DetailsFrame
            local id = d:IsVisible() and DetailQuestID()
            if On() and id then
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
            if not (On() and button:IsVisible()) then Release(button) end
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

    -- Almanac ---------------------------------------------------------------------------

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

    local function AlmanacTooltip(tooltip)
        if not On() then return end
        local owner = tooltip:GetOwner()
        if type(owner) ~= "table" or not InAlmanac(owner) or TooltipHasMark(tooltip) then return end
        if type(owner.questID) == "number" then
            local status, ref = A.Status(owner.questID)
            if not status then return end
            AddStatusLines(tooltip, status, ref)
            tooltip:Show()
        elseif type(owner.chain) == "table" and type(owner.chain.quests) == "table" then
            local count, first, open = 0, nil, 0
            for _, q in ipairs(owner.chain.quests) do
                local ref = A.Lookup(q)
                if ref then
                    count = count + 1
                    if not first or ref.rank < first.rank then first = ref end
                elseif not ns.QuestDone(q) then
                    open = open + 1
                end
            end
            if count > 0 then
                tooltip:AddLine(Icon(12) .. " " .. ns.Accent() .. "RXP|r  " .. count .. (count == 1 and " quest" or " quests")
                    .. " of this chain ahead, first at " .. Where(first), 0.9, 0.9, 0.9)
            elseif open > 0 then
                tooltip:AddLine(Icon(12, true) .. " RXP  " .. (ready and "None of this chain is in the guide ahead" or READING),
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
        if row.rxpAheadQuest == id and row.rxpAheadGen == answerGen then return end
        row.rxpAheadQuest, row.rxpAheadGen = id, answerGen
        local ref = type(id) == "number" and A.Lookup(id)
        local b = row.rxpAheadBadge
        if not ref then
            if b then b:Hide() end
            return
        end
        if not b then
            b = row:CreateTexture(nil, "OVERLAY", nil, 7)
            b:SetTexture(LOGO)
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

    -- One updater of ours (UIParent's child) for everything above ------------------------
    -- 0.1 s: the tabs and NPC overlays follow their window (a few IsVisible checks when nothing is
    -- open). 0.5 s: Almanac rows. 1 s: the badge safety sweep (a compare per Questie icon).

    local updater = CreateFrame("Frame", nil, UIParent)
    local fast, mid, slow = 0, 0, 0
    updater:SetScript("OnUpdate", function(_, elapsed)
        fast, mid, slow = fast - elapsed, mid - elapsed, slow - elapsed
        if fast <= 0 then
            fast = 0.1
            Safe(UpdateTabs)
            Safe(UpdateOverlays)
        end
        if mid <= 0 then
            mid = 0.5
            Safe(UpdateAlmanac, 0.5)
        end
        if slow <= 0 then
            slow = 1
            Safe(SweepBadges, WorldMapFrame and WorldMapFrame:IsVisible() or false)
        end
    end)

    -- Refresh ---------------------------------------------------------------------------

    -- The answers may have changed: forget them and draw again what shows them.
    local function Invalidate()
        answerGen = answerGen + 1
        wipe(answers)
        if offerTab then offerTab.key = nil end
        if mapTab then mapTab.key = nil end
        Safe(RebadgeAll)
        if GossipFrame and GossipFrame:IsShown() then Safe(MarkGossip) end
        if QuestFrameGreetingPanel and QuestFrameGreetingPanel:IsShown() then Safe(MarkGreeting) end
        Safe(UpdateTabs)
        if ns.MapFilter then Safe(ns.MapFilter.Refresh) end -- MapFilter.lua hides low quests by these answers
    end

    -- the later guides finished reading: the "Quests not needed" panel waits for that too
    Changed = function()
        Invalidate()
        if ns.CheckUnneeded then Safe(ns.CheckUnneeded) end
    end

    -- Settings changed (or the step): read again and redraw what is open.
    function A.Refresh()
        Safe(RefreshCurrent)
        Invalidate()
    end

    -- Events ----------------------------------------------------------------------------

    local turnInPending = false
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_LOGIN")
    ev:RegisterEvent("GOSSIP_SHOW")
    ev:RegisterEvent("QUEST_GREETING")
    ev:RegisterEvent("QUEST_LOG_UPDATE")
    ev:RegisterEvent("QUEST_TURNED_IN")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LOGIN" then
            if RXP and type(RXP.SetStep) == "function" then
                local pending = false
                hooksecurefunc(RXP, "SetStep", function()
                    if pending then return end
                    pending = true
                    C_Timer.After(0.5, function()
                        pending = false
                        A.Refresh()
                    end)
                end)
            end
            -- Almanac's quest and chain tooltips (any tooltip owned by a frame inside AlmanacFrame).
            hooksecurefunc(GameTooltip, "Show", function(tooltip) Safe(AlmanacTooltip, tooltip) end)
            -- Questie and RXP finish loading after login; try for two minutes.
            local tries, questie, guide = 0, false, false
            local function Start()
                tries = tries + 1
                if not questie then questie = select(2, pcall(HookQuestie)) == true end
                if not guide then
                    guide = select(2, pcall(RefreshCurrent)) == true
                    if guide then Invalidate() end -- answers given before the guide loaded
                end
                Safe(MakeTabs)
                if not (questie and guide) and tries < 24 then C_Timer.After(5, Start) end
            end
            C_Timer.After(8, Start)
        elseif event == "GOSSIP_SHOW" then
            -- After Blizzard (and Questie, which also waits a frame) filled the list.
            C_Timer.After(0.05, function() Safe(MarkGossip) end)
        elseif event == "QUEST_GREETING" then
            C_Timer.After(0.05, function() Safe(MarkGreeting) end)
        elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_TURNED_IN" then
            if event == "QUEST_TURNED_IN" and not turnInPending then
                -- A turn-in can finish a chain; the game flags the quest done a moment later.
                turnInPending = true
                C_Timer.After(1, function()
                    turnInPending = false
                    Invalidate()
                end)
            end
            -- Blizzard rebuilds the gossip list on quest log updates.
            if GossipFrame and GossipFrame:IsShown() then
                C_Timer.After(0.05, function() Safe(MarkGossip) end)
            end
            if QuestFrameGreetingPanel and QuestFrameGreetingPanel:IsShown() then
                C_Timer.After(0.05, function() Safe(MarkGreeting) end)
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            Safe(MakeTabs) -- a window first opened in combat gets its tab now
        end
    end)
end)
