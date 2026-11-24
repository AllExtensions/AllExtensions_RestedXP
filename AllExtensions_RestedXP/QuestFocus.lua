-- RestedXP: quest focus, and the panels under the guide window.
--
-- /ae rxp focus toggles the quest tracker between focus mode and showing all quests.
-- Focus mode tracks only the quests in RestedXP's active steps (the current step plus
-- sticky steps such as #completewith side steps) and follows RXP as the step changes.
--
-- Uses the game's own quest watch API; Questie's tracker follows it on Forever
-- (Questie hooks C_QuestLog.AddQuestWatch / RemoveQuestWatch).
--
-- Manual choices, per mode:
--   show all: untrack a quest yourself -> it stays untracked there, across switches
--   focus:    track/untrack yourself   -> lasts until you switch mode (focus starts clean)
--
-- A small panel under the RXP guide window lists quests the active steps need but you
-- cannot do (not in the log, or the chain before them was skipped). A second panel above it lists
-- the ones your level is too low for: the next quest to pick up needs a higher level. Each line
-- shows how
-- many chain quests are left to catch up and where the chain starts. Clicking a line routes
-- there (Shortest Path Forever, else TomTom, else the game's map pin); its RXP-style skip
-- circle skips the quest's elements in RXP too (ticks RXP's own circles), so the step moves
-- on once nothing else in it is open.

--
-- Options are on the RestedXP tab of the AllExtensions window (the rows at the end of this
-- file); settings and manual choices are kept per character.

local _, AE = ...

AE:ModulePart("rxp", function(ns, mod)
    local Q = C_QuestLog
    local db = ns.cdb    -- this character's settings and choices
    db.hidden = db.hidden or {}
    db.pinned = db.pinned or {}
    db.focusHidden = db.focusHidden or {}
    db.keep = db.keep or {} -- quests you chose to keep in the not-needed panel
    -- left over from the standalone RXP Quest Focus addon, which had its own window and button
    db.mapCheck, db.minimapHidden, db.minimapAngle, db.settingsPoint = nil, nil, nil, nil
    local busy = false   -- true while this addon changes watches, so they are not taken as manual
    local accepted = {}  -- questID -> GetTime() of QUEST_ACCEPTED (the game auto-watches new quests)
    local questieTracker -- Questie's tracker module, if Questie is loaded

    -- RXP maps some guide quest IDs to the variant you actually have (faction/mirror quests).
    local function ResolveId(id)
        if RXP and type(RXP.GetQuestId) == "function" then
            local ok, real = pcall(RXP.GetQuestId, id, nil, true)
            if ok and type(real) == "number" then return real end
        end
        return id
    end

    local function ActiveStepQuests()
        local frame = RXP and RXP.RXPFrame
        local steps = frame and frame.activeSteps
        if not steps then return nil end

        local keep = {}
        local function add(id)
            if type(id) ~= "number" then return end
            keep[id] = true
            keep[ResolveId(id)] = true
        end
        for _, step in pairs(steps) do
            for _, e in pairs(step.elements or {}) do
                add(e.questId)
                if type(e.questIds) == "table" then
                    for _, id in pairs(e.questIds) do add(id) end
                end
            end
        end
        return keep
    end

    local function QuestLogIds()
        local ids, inLog = {}, {}
        for i = 1, Q.GetNumQuestLogEntries() do
            local q = Q.GetInfo(i)
            local id = q and not q.isHeader and q.questID
            if id and id > 0 then
                ids[#ids + 1] = id
                inLog[id] = true
            end
        end
        return ids, inLog
    end

    local function NativeWatched(id)
        return Q.GetQuestWatchType(id) ~= nil
    end

    local function QuestieTracked(id)
        if questieTracker and questieTracker.IsTrackedByQuestie then
            local ok, tracked = pcall(questieTracker.IsTrackedByQuestie, id)
            if ok then return tracked end
        end
        return NativeWatched(id)
    end

    local function Forget(id)
        if db then
            db.hidden[id] = nil
            db.pinned[id] = nil
            db.focusHidden[id] = nil
        end
    end

    -- Manual changes -----------------------------------------------------------
    -- Each mode keeps its own:
    --   show all: quests you untrack stay untracked (db.hidden), across switches, until you
    --             track them again or they leave your log
    --   focus:    quests you track or untrack (db.pinned / db.focusHidden) last until you switch
    --             mode, so focus always starts as just RXP's step quests

    local function OnManualAdd(id)
        if busy or not db or type(id) ~= "number" then return end
        -- The game watches newly accepted quests by itself; that is not a manual choice.
        local t = accepted[id]
        if t and GetTime() - t < 3 then return end
        if db.focused then
            db.focusHidden[id] = nil
            db.pinned[id] = true
        else
            db.hidden[id] = nil
        end
    end

    local function OnManualRemove(id)
        if busy or not db or type(id) ~= "number" then return end
        if db.focused then
            db.pinned[id] = nil
            db.focusHidden[id] = true
        else
            db.hidden[id] = true
        end
    end

    -- Main ---------------------------------------------------------------------

    -- Applies focus mode (focus = true) or show-all mode (focus = false).
    -- Only touches quests whose state is wrong, so repeated runs do not
    -- re-expand quests you collapsed in Questie's tracker.
    local function Apply(focus)
        if not (Q and Q.GetInfo and Q.AddQuestWatch and Q.RemoveQuestWatch and db) then return end

        local keep = ActiveStepQuests()
        if focus and not keep then return end -- RXP not loaded: leave the tracker alone
        keep = keep or {}

        local ids, inLog = QuestLogIds()

        -- Drop memory for quests that have left the log.
        for _, list in ipairs({ db.hidden, db.pinned, db.focusHidden }) do
            for id in pairs(list) do if not inLog[id] then list[id] = nil end end
        end

        busy = true
        for _, id in ipairs(ids) do
            local show
            if focus then
                show = (keep[id] or db.pinned[id]) and not db.focusHidden[id]
            else
                show = not db.hidden[id]
            end

            local native, questie = NativeWatched(id), QuestieTracked(id)
            if show and not (native and questie) then
                Q.AddQuestWatch(id)
            elseif not show and (native or questie) then
                Q.RemoveQuestWatch(id)
            end
        end
        busy = false
    end

    -- Switches mode. Focus-mode changes are dropped, so focus starts as just RXP's step quests;
    -- show all brings back your own list (everything except what you untracked there).
    local function SetFocus(on)
        if not db then return end
        db.focused = on and true or false
        wipe(db.pinned)
        wipe(db.focusHidden)
        Apply(db.focused)
    end

    -- A different guide starts focus clean, like switching mode: quests you tracked by hand for
    -- the old guide (e.g. Hillsbrad quests) would otherwise stay in the tracker of a dungeon guide.
    local function GuideChanged()
        local g = RXP and RXP.currentGuide
        if not (db and type(g) == "table" and g.name) or g.empty then return end
        local key = (g.group or "") .. "|" .. g.name
        if db.focusGuide == key then return end
        db.focusGuide = key
        wipe(db.pinned)
        wipe(db.focusHidden)
    end

    -- Re-apply focus mode shortly after something changes; several triggers in a row run once.
    local pending = false
    local function ScheduleRefocus(delay)
        if pending or not (db and db.focused) then return end
        pending = true
        C_Timer.After(delay or 0.5, function()
            pending = false
            if db.focused then Apply(true) end
        end)
    end

    -- Quest data (Questie database) --------------------------------------------

    local questieDB -- Questie's QuestieDB module
    local zoneDB    -- Questie's ZoneDB module (area ID -> map ID)
    local questXP   -- Questie's QuestXP module (quest XP at your level)

    local pretendNothingDone = false -- /ae rxp demo: walk chains as if you never started them

    local function QuestDone(id)
        if pretendNothingDone then return false end
        if Q.IsQuestFlaggedCompleted and Q.IsQuestFlaggedCompleted(id) then return true end
        return Questie and Questie.db and Questie.db.char and Questie.db.char.complete
            and Questie.db.char.complete[id] and true or false
    end

    local function Query(fnName, id, field)
        local fn = questieDB and questieDB[fnName]
        if type(fn) ~= "function" or type(id) ~= "number" then return nil end
        local ok, value = pcall(fn, id, field)
        if ok then return value end
    end

    local function QuestField(id, field) return Query("QueryQuestSingle", id, field) end
    local function NpcField(id, field) return Query("QueryNPCSingle", id, field) end
    local function ObjectField(id, field) return Query("QueryObjectSingle", id, field) end
    local function ItemField(id, field) return Query("QueryItemSingle", id, field) end

    local function QuestName(id)
        local name = QuestField(id, "name")
        if not name and Q.GetTitleForQuestID then name = Q.GetTitleForQuestID(id) end
        if not name and RXP and RXP.GetQuestName then
            local ok, n = pcall(RXP.GetQuestName, id)
            if ok then name = n end
        end
        return name or ("quest " .. id)
    end

    -- RXP's guide-text colors, the ones its steps use (Themes.lua guideTextColors, changeable in
    -- RXP's settings, so read each time): RXP_WARN_ yellow for warnings, RXP_FRIENDLY_ green for
    -- NPCs, RXP_PICK_ for objects, RXP_LOOT_ for items. Quest names stay in the plain text color,
    -- as in RXP's "Accept <quest>" lines; RXP keeps its purple theme accent for tooltips.
    local RXP_DEFAULT_COLORS = {
        RXP_FRIENDLY_ = "FF00FF25", RXP_WARN_ = "FFFCDC00", RXP_PICK_ = "FFDB2EEF", RXP_LOOT_ = "FF00BCD4",
    }
    local function GuideColor(tag)
        local list = RXP and RXP.guideTextColors
        local c = type(list) == "table" and list[tag]
        if type(c) ~= "string" or not c:match("^%x%x%x%x%x%x%x%x$") then c = RXP_DEFAULT_COLORS[tag] end
        return "|c" .. c
    end
    local function Warn() return GuideColor("RXP_WARN_") end

    -- " [24]" after a quest name, colored like the quest log (grey to red by your level), plus
    -- "needs 20" in red when you can't take it yet. Quests can share a name (Chen's Empty Keg is
    -- a level 15 and a level 24 quest), so the level tells them apart.
    local function LevelText(id)
        local level = QuestField(id, "questLevel")
        if type(level) ~= "number" or level <= 0 then return nil end
        local color = "|cffffd100"
        if GetQuestDifficultyColor then
            local c = GetQuestDifficultyColor(level)
            if type(c) == "table" and c.r then
                color = string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
            end
        end
        return color .. "[" .. level .. "]|r"
    end

    -- "[24] " in front of a quest name on the panel rows.
    local function LevelPrefix(id)
        local text = LevelText(id)
        return text and (text .. " ") or ""
    end

    -- The quest's XP at your current level (Questie's estimate, the one its tooltips show), or nil.
    local function QuestXPValue(id)
        if not (questXP and type(questXP.GetQuestLogRewardXP) == "function") then return nil end
        local ok, xp = pcall(questXP.GetQuestLogRewardXP, questXP, id)
        if ok and type(xp) == "number" and xp > 0 then return xp end
    end

    local function FormatXP(xp)
        local text = BreakUpLargeNumbers and BreakUpLargeNumbers(xp) or tostring(xp)
        return text .. " XP"
    end

    -- The level the quest needs when yours is lower (the game doesn't offer it yet), else nil.
    local function NeedsLevel(id)
        local need = QuestField(id, "requiredLevel")
        if type(need) == "number" and need > (UnitLevel("player") or 0) then return need end
    end

    -- "[24] Name needs level 20" for tooltips.
    local function LevelName(id)
        local text = LevelPrefix(id) .. QuestName(id)
        local need = NeedsLevel(id)
        if need then text = text .. " " .. Warn() .. "needs level " .. need .. "|r" end
        return text
    end

    -- Whether your race and class may take the quest (0/nil masks mean everyone).
    local function ForMe(id)
        local races = QuestField(id, "requiredRaces")
        local race = select(3, UnitRace("player"))
        if type(races) == "number" and races > 0 and race and bit.band(races, bit.lshift(1, race - 1)) == 0 then
            return false
        end
        local classes = QuestField(id, "requiredClasses")
        local class = select(3, UnitClass("player"))
        if type(classes) == "number" and classes > 0 and class and bit.band(classes, bit.lshift(1, class - 1)) == 0 then
            return false
        end
        return true
    end

    -- Dungeon quests: tagged Dungeon (Questie fixes the tags the Classic client lacks)
    -- or set inside a dungeon zone. The not-needed panel never suggests abandoning them.
    local DUNGEON_TAG = 81
    local function IsDungeonQuest(id)
        if questieDB and type(questieDB.IsDungeonQuest) == "function" then
            local ok, yes = pcall(questieDB.IsDungeonQuest, id)
            if ok and yes then return true end
        end
        if Q and Q.GetQuestTagInfo then
            local ok, info = pcall(Q.GetQuestTagInfo, id)
            if ok and type(info) == "table" and info.tagID == DUNGEON_TAG then return true end
        end
        local area = QuestField(id, "zoneOrSort")
        if type(area) == "number" and area > 0 and zoneDB and type(zoneDB.IsDungeonZone) == "function" then
            local ok, yes = pcall(zoneDB.IsDungeonZone, area)
            if ok and yes then return true end
        end
        return false
    end

    -- The quests between you and `id`, in the order you do them, ending with `id`.
    -- A quest already in your log stops the walk (you continue from it).
    -- preQuestGroup: all are needed. preQuestSingle: any one is enough, the shortest branch is used.
    local function Chain(id, inLog, memo, visiting)
        if memo[id] then return memo[id] end
        if inLog[id] or visiting[id] then return { id } end
        visiting[id] = true

        local path, have = {}, {}
        local function push(list)
            for _, q in ipairs(list) do
                if not have[q] then
                    have[q] = true
                    path[#path + 1] = q
                end
            end
        end

        local group = QuestField(id, "preQuestGroup")
        if type(group) == "table" then
            for _, p in ipairs(group) do
                p = math.abs(p)
                if not QuestDone(p) then push(Chain(p, inLog, memo, visiting)) end
            end
        end

        local single = QuestField(id, "preQuestSingle")
        if type(single) == "table" and #single > 0 then
            local done = false
            for _, p in ipairs(single) do
                if QuestDone(p) then done = true break end
            end
            if not done then
                -- The options often list both factions' versions; use the ones you can take.
                local options = {}
                for _, p in ipairs(single) do
                    if ForMe(math.abs(p)) then options[#options + 1] = math.abs(p) end
                end
                if #options == 0 then options = single end
                local best
                for _, p in ipairs(options) do
                    local c = Chain(math.abs(p), inLog, memo, visiting)
                    if not best or #c < #best or (inLog[c[1]] and not inLog[best[1]]) then best = c end
                end
                if best then push(best) end
            end
        end

        push({ id })
        visiting[id] = nil
        memo[id] = path
        return path
    end

    -- A quest you did that locks this one out for good, if any.
    local function LockedBy(id)
        local exclusive = QuestField(id, "exclusiveTo")
        if type(exclusive) == "table" then
            for _, other in ipairs(exclusive) do
                if QuestDone(other) then return other end
            end
        end
    end

    local function UiMap(area)
        if not (zoneDB and type(area) == "number") then return nil end
        local ok, map = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, area)
        if ok and map then return map end
        local ok2, parent = pcall(zoneDB.GetParentZoneId, zoneDB, area)
        if ok2 and parent then
            ok, map = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, parent)
            if ok and map then return map end
        end
    end

    -- Adds every spawn of an NPC or object as {map, x, y (0-1), npc, name}.
    local function AddSpots(out, spawns, npc, name)
        if type(spawns) ~= "table" then return end
        for area, list in pairs(spawns) do
            local map = UiMap(area)
            if map and type(list) == "table" then
                for _, s in ipairs(list) do
                    local x, y = s[1], s[2]
                    if type(x) == "number" and type(y) == "number" and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
                        out[#out + 1] = { map = map, x = x / 100, y = y / 100, npc = npc, name = name }
                    end
                end
            end
        end
    end

    -- Where to go for a "startedBy" / "finishedBy" field: {npcIds, objectIds, itemIds}.
    local function Spots(by)
        local out = {}
        if type(by) ~= "table" then return out end
        local faction = UnitFactionGroup("player") == "Alliance" and "A" or "H"
        local npcs = type(by[1]) == "table" and by[1] or {}
        local hostile = {}
        for _, npc in ipairs(npcs) do
            local side = NpcField(npc, "friendlyToFaction")
            if side == "AH" or side == faction then -- nil means hostile to both
                AddSpots(out, NpcField(npc, "spawns"), npc, NpcField(npc, "name"))
            else
                hostile[#hostile + 1] = npc
            end
        end
        if #out == 0 then -- only the other faction's giver is known: better than nothing
            for _, npc in ipairs(hostile) do AddSpots(out, NpcField(npc, "spawns"), npc, NpcField(npc, "name")) end
        end
        for _, obj in ipairs(type(by[2]) == "table" and by[2] or {}) do
            AddSpots(out, ObjectField(obj, "spawns"), nil, ObjectField(obj, "name"))
        end
        return out
    end

    local function WorldPos(map, x, y)
        if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
        local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
        if ok and continent and pos then return continent, pos.x, pos.y end
    end

    -- The spot closest to you (same continent first), else the first one.
    local function Nearest(spots)
        if #spots <= 1 then return spots[1] end
        local pmap = C_Map.GetBestMapForUnit("player")
        local ppos = pmap and C_Map.GetPlayerMapPosition(pmap, "player")
        local pc, px, py
        if ppos then pc, px, py = WorldPos(pmap, ppos.x, ppos.y) end
        if not pc then
            for _, s in ipairs(spots) do if s.map == pmap then return s end end
            return spots[1]
        end
        local best, bestD
        for _, s in ipairs(spots) do
            local c, x, y = WorldPos(s.map, s.x, s.y)
            local d = (c == pc and x) and ((x - px) ^ 2 + (y - py) ^ 2) or math.huge
            if not bestD or d < bestD then best, bestD = s, d end
        end
        return best
    end

    local function ZoneName(map)
        local info = map and C_Map.GetMapInfo(map)
        return info and info.name
    end

    -- Panels -------------------------------------------------------------------
    -- Three panels sit on top of RXP's step frames, bottom to top: missing quests, unavailable
    -- quests (your level is too low for the next quest to pick up) and quests the guide no
    -- longer needs.

    local NEEDS_QUEST = { turnin = true, complete = true, collect = true }
    local MAX_ROWS = 6
    local dismissed = {}   -- questID -> true, skipped with the circle until the step changes
    local entries = {}     -- missing-quest rows
    local unavailable = {} -- unavailable-quest rows: the same entries, blocked by your level
    local unneeded = {}    -- not-needed rows
    local demo             -- /ae rxp demo: fake missing and unavailable rows while on
    local CheckMissing   -- defined below; the skip circle calls it
    local LaterUses      -- defined below; the missing-quest tooltip shows what skipping costs

    -- Skips a quest in RXP the way its own skip circle does (addon.ActiveStepElementPostClick):
    -- every open element of the active steps for this quest gets element.skip (OnComplete first,
    -- as RXP does), its circle is ticked, and RXP's update tick moves on once the step is done.
    -- Optional elements can't be skipped in RXP either. Returns true when nothing for the quest
    -- is left open, so the row goes away by itself (and comes back if you untick it in RXP).
    local function SkipInRXP(id)
        local frame = RXP and RXP.RXPFrame
        local steps = frame and frame.activeSteps
        if not steps then return false end
        local skipped, left = false, false
        for _, step in pairs(steps) do
            for _, e in pairs(step.elements or {}) do
                if type(e.questId) == "number" and ResolveId(e.questId) == id
                    and not (e.completed or e.skip or e.skipIfMissing or e.textOnly) then
                    if e.optional then
                        left = true
                    else
                        if type(e.OnComplete) == "function" then pcall(e.OnComplete, e) end
                        e.skip = true
                        skipped = true
                        local f = e.frame
                        if type(f) == "table" and f.element == e and f.button and f.button.SetChecked then
                            f.button:SetChecked(true)
                        end
                    end
                end
            end
        end
        if skipped then
            RXP.updateSteps = true
            if type(RXP.UpdateMap) == "function" then pcall(RXP.UpdateMap) end
        end
        return skipped and not left
    end

    -- Settings (the RestedXP tab). nil means on.
    --   db.panels          all panels on the RXP window
    --   db.showMissing     the missing-quest panel
    --   db.showUnavailable the unavailable-quest panel
    --   db.showUnneeded    the not-needed (abandon) panel
    local function PanelOn(key)
        return db ~= nil and db.panels ~= false and db[key] ~= false
    end
    local Render         -- defined below; draws the missing-quest panel, route changes redraw it

    -- Routes ---------------------------------------------------------------------
    -- route = {kind = "spf" | "tomtom" | "native", title, uid (TomTom), handBack}
    -- handBack: Shortest Path was following RXP when we took over, so RXP gets it back after.

    local OWNER, RXP_OWNER = "AllExtensions", "RestedXP"
    local route, routeTicker

    local function SPF()
        local api = ShortestPathForever and ShortestPathForever.API
        return type(api) == "table" and type(api.NavigateRoute) == "function" and api or nil
    end

    local function SPFOwns(owner)
        local api = SPF()
        if not (api and api.CurrentStop) then return false end
        local ok, stop = pcall(api.CurrentStop, owner)
        return ok and stop ~= nil and stop ~= false
    end

    -- Hands Shortest Path back to the RXP waypoint, the way its own RestedXP follower starts it
    -- (Core/RestedXP.lua); it only restarts by itself when RXP's waypoint moves.
    local function ResumeRXP()
        local api = SPF()
        local arrow = RXP and RXP.arrowFrame
        local element = arrow and arrow.element
        local step = element and element.step
        if not (api and element and step and step.active) or SPFOwns(RXP_OWNER) then return end
        if ShortestPathForeverDB and ShortestPathForeverDB.restedxp == false then return end
        local map, x, y = element.zone, element.x, element.y
        if type(map) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return end
        local title = (element.title or step.arrowtext or step.title or "RestedXP"):gsub("RXP_[A-Z]+_", "")
        pcall(api.NavigateRoute, RXP_OWNER, { { map = map, x = x / 100, y = y / 100, title = title, hold = true } })
    end

    local function RouteActive()
        if not route then return false end
        if route.kind == "spf" then return SPFOwns(OWNER) end
        if route.kind == "native" then return C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() or false end
        return true -- TomTom: shown until you stop it here or remove it there
    end

    local function RouteEnded()
        local handBack = route and route.kind == "spf" and route.handBack
        local api, reason = SPF(), nil
        if handBack and api and api.Ended then
            local ok, r = pcall(api.Ended, OWNER)
            if ok then reason = r end
        end
        route = nil
        if routeTicker then routeTicker:Cancel() routeTicker = nil end
        -- Arrived or cleared: give RXP its route back. Replaced: another route took over, leave it.
        if handBack and reason ~= "replaced" then ResumeRXP() end
        if Render then Render() end
    end

    local function WatchRoute()
        if routeTicker then routeTicker:Cancel() end
        routeTicker = C_Timer.NewTicker(1, function()
            if not RouteActive() then RouteEnded() end
        end)
    end

    local function StopRoute()
        if not route then return end
        if route.kind == "spf" then
            local api = SPF()
            if api and api.Cancel then pcall(api.Cancel, OWNER) end
        elseif route.kind == "tomtom" then
            if TomTom and TomTom.RemoveWaypoint and route.uid then pcall(TomTom.RemoveWaypoint, TomTom, route.uid) end
        elseif route.kind == "native" then
            if C_Map.ClearUserWaypoint then C_Map.ClearUserWaypoint() end
        end
        RouteEnded()
    end

    local function RouteTo(spot, title)
        if not spot then return end
        if route and route.kind ~= "spf" then StopRoute() end -- drop our old TomTom/map pin
        local api = SPF()
        if api then
            local handBack = SPFOwns(RXP_OWNER) or (route and route.handBack) or false
            local ok, started = pcall(api.NavigateRoute, OWNER, {
                { map = spot.map, x = spot.x, y = spot.y, title = title, npc = spot.npc },
            })
            if ok and started then
                route = { kind = "spf", title = title, handBack = handBack }
                WatchRoute()
                Render()
                return
            end
        end
        if TomTom and TomTom.AddWaypoint then
            local uid = TomTom:AddWaypoint(spot.map, spot.x, spot.y, { title = title, from = OWNER })
            route = { kind = "tomtom", title = title, uid = uid }
            Render()
            return
        end
        if C_Map.SetUserWaypoint and UiMapPoint then
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(spot.map, spot.x, spot.y))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                C_SuperTrack.SetSuperTrackedUserWaypoint(true)
            end
            route = { kind = "native", title = title }
            WatchRoute()
            Render()
        end
    end

    -- Where the entry's next action is: the chain's first quest giver, or its turn-in if that
    -- quest is already in your log and complete.
    local function Target(entry, inLog)
        local start = entry.chain[1]
        if inLog[start] then
            if Q.IsComplete and Q.IsComplete(start) then
                return Spots(QuestField(start, "finishedBy")), "turn in"
            end
            return {}, "in log"
        end
        return Spots(QuestField(start, "startedBy")), "pick up"
    end

    local function Describe(entry, inLog)
        local start = entry.chain[1]
        local behind = #entry.chain - 1
        local warn = Warn()
        local line1 = LevelPrefix(entry.id) .. QuestName(entry.id)
        if entry.locked then
            return line1 .. " " .. warn .. "can't pick up|r",
                "|cff999999You completed |r" .. LevelPrefix(entry.locked) .. "|cff999999" .. QuestName(entry.locked)
                    .. " instead|r", nil, "locked"
        end
        -- With nothing behind, the chain is just this quest: its level, if too low, says why.
        local need = behind == 0 and not inLog[start] and NeedsLevel(start)
        if behind > 0 then
            line1 = line1 .. string.format(" %s%d quest%s behind|r", warn, behind, behind == 1 and "" or "s")
        elseif need then
            line1 = line1 .. " " .. warn .. "needs level " .. need .. "|r"
        else
            line1 = line1 .. " " .. warn .. "not in quest log|r"
        end

        -- Line 2: "Action: [lvl] chain start - place". The quest is named only when it isn't
        -- line 1's quest.
        local spots, action = Target(entry, inLog)
        local spot = Nearest(spots)
        local verb = (action == "turn in" and "Turn in") or (action == "in log" and "Finish")
            or "Pick up"
        -- Who or what, colored as RXP colors them in its steps: NPC green, object, item; the
        -- zone after it in grey.
        local place
        if action == "in log" then
            place = "|cff999999in your quest log|r"
        elseif spot then
            local tag = spot.npc and "RXP_FRIENDLY_" or "RXP_PICK_"
            place = GuideColor(tag) .. (spot.name or "?") .. "|r"
            local zone = ZoneName(spot.map)
            if zone then place = place .. "|cff999999, " .. zone .. "|r" end
        else
            local by = QuestField(start, "startedBy")
            local item = type(by) == "table" and type(by[3]) == "table" and by[3][1]
            local itemName = item and (ItemField(item, "name") or (GetItemInfo and GetItemInfo(item)))
            place = itemName and ("|cff999999from item |r" .. GuideColor("RXP_LOOT_") .. itemName .. "|r")
                or "|cff999999location unknown|r"
        end
        local line2 = verb .. ": "
        if behind > 0 then line2 = line2 .. LevelPrefix(start) .. QuestName(start) .. " - " end
        line2 = line2 .. place
        local level = not need and not inLog[start] and NeedsLevel(start) -- line 1 has it already
        if level then line2 = line2 .. " " .. warn .. "needs level " .. level .. "|r" end
        return line1, line2, spot, action
    end

    -- Quests the guide no longer needs -------------------------------------------
    -- A quest in your log is "not needed" when the current guide used it in a step you are
    -- already past (or an earlier guide used it), and nothing ahead needs it: no later step of
    -- this guide, no step of the next guides, and no quest further down its chain. So with
    -- chain quest 2 in your log and a later step needing chain quest 4, quest 2 is kept.

    -- `ids` holds quest IDs only for these element tags (other tags use it for spells, items...).
    local QUEST_ID_LISTS = {
        turnin = true, daily = true, dailyturnin = true, abandon = true, questcount = true, isQuestOffered = true,
    }

    local function ElementQuests(e, add)
        if type(e) ~= "table" then return end
        if type(e.questId) == "number" then add(e.questId) end
        if type(e.questIds) == "table" then
            for _, id in pairs(e.questIds) do add(id) end
        end
        if type(e.ids) == "table" and e.tag and QUEST_ID_LISTS[e.tag] then
            for _, id in pairs(e.ids) do add(id) end
        end
    end

    local function CurrentStepIndex()
        if RXP and type(RXP.GetGuideProgress) == "function" then
            local ok, n = pcall(RXP.GetGuideProgress)
            if ok and tonumber(n) then return tonumber(n) end
        end
        return (RXPCData and tonumber(RXPCData.currentStep)) or 1
    end

    -- Quests of the next guides (RXP's #next chain, two guides ahead), cached per current guide.
    local nextGuides = { key = nil, quests = {} }
    local function NextGuideQuests(guide, add)
        local key = guide.key or guide.name or tostring(guide)
        if nextGuides.key ~= key then
            -- Each reference keeps where it is, for the skip-impact tooltip: {id, guide name, step, tag}.
            local quests, seen, g = {}, { [key] = true }, guide
            for _ = 1, 3 do
                local list = type(g.next) == "string" and g.next
                if not list or type(RXP.FetchGuide) ~= "function" then break end
                local found
                for part in list:gmatch("[^;]+") do
                    local name = part:match("^%s*(.-)%s*$")
                    local group, short = name:match("^(.*)\\(.-)$")
                    local ok, ng = pcall(RXP.FetchGuide, RXP, group or g.group, short or name)
                    if ok and type(ng) == "table" and type(ng.steps) == "table" then
                        found = found or ng
                        local active = true
                        if type(RXP.IsGuideActive) == "function" then
                            local okA, a = pcall(RXP.IsGuideActive, ng)
                            active = okA and a
                        end
                        if active then found = ng break end
                    end
                end
                local fkey = found and (found.key or found.name or tostring(found))
                if not found or seen[fkey] then break end
                seen[fkey] = true
                for i, step in ipairs(found.steps) do
                    for _, e in pairs(step.elements or {}) do
                        ElementQuests(e, function(id)
                            quests[#quests + 1] = { id = id, guide = found.name or "next guide", step = i, tag = e.tag }
                        end)
                    end
                end
                g = found
            end
            nextGuides.key, nextGuides.quests = key, quests
        end
        for _, r in ipairs(nextGuides.quests) do add(r.id, r.guide, r.step, r.tag) end
    end

    -- Every quest before `id` in its chains (all branches), from Questie. Quest data never changes.
    local ancestors = {}
    local function Ancestors(id)
        if ancestors[id] then return ancestors[id] end
        local set = {}
        local function walk(q, depth)
            if depth > 40 then return end
            for _, field in ipairs({ "preQuestGroup", "preQuestSingle" }) do
                local list = QuestField(q, field)
                if type(list) == "table" then
                    for _, p in ipairs(list) do
                        p = type(p) == "number" and math.abs(p)
                        if p and not set[p] then
                            set[p] = true
                            walk(p, depth + 1)
                        end
                    end
                end
            end
        end
        walk(id, 0)
        if questieDB then ancestors[id] = set end
        return set
    end

    -- The other direction: quest -> quests that need it first. Questie only stores the "before"
    -- side, so this reads every quest's preQuestGroup/preQuestSingle once, a few hundred per frame
    -- (out of combat) so it doesn't stutter. nil until done.
    local followers
    local function BuildFollowers()
        local all = questieDB and questieDB.QuestPointers
        if followers or type(all) ~= "table" then return false end
        local ids = {}
        for id in pairs(all) do
            if type(id) == "number" then ids[#ids + 1] = id end
        end
        local index, i = {}, 0
        C_Timer.NewTicker(0.02, function(ticker)
            if InCombatLockdown() then return end
            local stop = math.min(i + 300, #ids)
            while i < stop do
                i = i + 1
                local q = ids[i]
                for _, field in ipairs({ "preQuestGroup", "preQuestSingle" }) do
                    local list = QuestField(q, field)
                    if type(list) == "table" then
                        for _, p in ipairs(list) do
                            p = type(p) == "number" and math.abs(p)
                            if p and p ~= q then
                                local t = index[p]
                                if not t then t = {}; index[p] = t end
                                t[#t + 1] = q
                            end
                        end
                    end
                end
            end
            if i >= #ids then
                ticker:Cancel()
                followers = index
            end
        end)
        return true
    end

    -- Every quest after `id` in its chains that you can still do (for your race and class, not done,
    -- not in your log), nearest first. nil while the index is still being built.
    local function FollowUps(id, inLog)
        if not followers then return nil end
        local list, seen, queue, head = {}, { [id] = true }, { id }, 1
        while queue[head] and #list < 40 do
            local q = queue[head]
            head = head + 1
            for _, f in ipairs(followers[q] or {}) do
                if not seen[f] then
                    seen[f] = true
                    if ForMe(f) and not QuestDone(f) and not inLog[f] then
                        list[#list + 1] = f
                        queue[#queue + 1] = f
                    end
                end
            end
        end
        return list
    end

    -- Quests something ahead of you still needs, chains included.
    local function NeededQuests(guide, steps, current)
        local refs = {}
        local function add(id)
            if type(id) ~= "number" then return end
            id = math.abs(id)
            refs[id] = true
            refs[ResolveId(id)] = true
        end
        local stepSkip = RXPCData and type(RXPCData.stepSkip) == "table" and RXPCData.stepSkip or {}
        -- An element you skipped with RXP's circle no longer counts (RXP only keeps that flag
        -- on active steps, and clears it when the step frame is released).
        for i = current, #steps do
            if not stepSkip[i] then
                for _, e in pairs(steps[i].elements or {}) do
                    if not e.skip then ElementQuests(e, add) end
                end
            end
        end
        -- Active steps include sticky #completewith steps from before the current one.
        -- An element you skipped with RXP's circle no longer counts.
        local frame = RXP.RXPFrame
        for _, step in pairs(frame and frame.activeSteps or {}) do
            for _, e in pairs(step.elements or {}) do
                if not e.skip then ElementQuests(e, add) end
            end
        end
        NextGuideQuests(guide, add)

        local needed = {}
        for id in pairs(refs) do
            needed[id] = true
            for p in pairs(Ancestors(id)) do needed[p] = true end
        end
        return needed
    end

    -- What skipping a quest costs: later steps that use it, or a quest that needs it first in its
    -- chain. Only real actions count, not RXP's "if you are on this quest" conditions.
    -- Returns the steps of this guide ({step, id, tag}) and the next guides'
    -- (name -> {steps = count, uses = {{id}, ...} one per quest}).
    local USE_TAGS = { accept = true, turnin = true, complete = true, collect = true, daily = true, dailyturnin = true }

    function LaterUses(id)
        local guide = RXP and RXP.currentGuide
        local steps = guide and guide.steps
        if not steps then return {}, {}, {} end
        local function needsIt(q)
            if type(q) ~= "number" then return false end
            q = math.abs(q)
            return q == id or ResolveId(q) == id or Ancestors(q)[id] or false
        end
        local here = {}
        for i = CurrentStepIndex() + 1, #steps do
            local found
            for _, e in pairs(steps[i].elements or {}) do
                if not found and USE_TAGS[e.tag] then
                    ElementQuests(e, function(q)
                        if not found and needsIt(q) then found = { step = i, id = math.abs(q), tag = e.tag } end
                    end)
                end
            end
            if found then here[#here + 1] = found end
        end
        local later, order, seen = {}, {}, {}
        NextGuideQuests(guide, function(q, name, step, tag)
            if USE_TAGS[tag] and needsIt(q) then
                q = math.abs(q)
                local g = later[name]
                if not g then
                    g = { steps = 0, uses = {} }
                    later[name] = g
                    order[#order + 1] = name
                end
                local k = name .. "#" .. tostring(step)
                if not seen[k] then
                    seen[k] = true
                    g.steps = g.steps + 1
                end
                if not seen[name .. "@" .. q] then
                    seen[name .. "@" .. q] = true
                    g.uses[#g.uses + 1] = { id = q }
                end
            end
        end)
        return here, later, order
    end

    -- questID -> index of the last step before the current one that mentions it.
    local function PastRefs(steps, current)
        local past = {}
        for i = 1, math.min(current - 1, #steps) do
            for _, e in pairs(steps[i].elements or {}) do
                ElementQuests(e, function(id)
                    if type(id) ~= "number" then return end
                    id = math.abs(id)
                    past[id] = i
                    past[ResolveId(id)] = i
                end)
            end
        end
        return past
    end

    -- quest -> name of an earlier guide that uses it. RXP reads a guide only when it is opened, so
    -- after a relog it knows none of the earlier ones: this reads them itself, one guide every
    -- 0.3 s out of combat, after login. Earlier = a guide for your faction and class whose level
    -- range starts at or below the current guide's. The latest such guide wins.
    local guideOf, guideStart = {}, {}
    local CheckUnneeded -- defined below; the keep circle and this index call it
    local function StartLevel(name)
        return tonumber(type(name) == "string" and name:match("^(%d+)%-%d+") or "")
    end

    -- A guide you do on the side and then leave, not a leveling route: RXP's "Dungeon Quests"
    -- guides ("104. Shadowfang Keep": no level range, no #next, "pick another guide to continue")
    -- and prep guides. Your other quests belong to the route you come back to, and the guide has
    -- no levels to compare yours with.
    local function IsSideGuide(guide)
        if type(guide) ~= "table" then return false end
        local group = type(guide.group) == "string" and guide.group:lower() or ""
        if group:find("prep") or group:find("dungeon quests") then return true end
        local name = type(guide.name) == "string" and guide.name or ""
        return not guide.next and not name:find("%d+%s*%-%s*%d+")
    end

    local function IndexEarlierGuides()
        local current = RXP and RXP.currentGuide
        local top = current and StartLevel(current.name)
        if not (top and type(RXP.guides) == "table" and RXP.FetchGuide) then return false end
        local todo = {}
        for _, g in pairs(RXP.guides) do
            local start = type(g) == "table" and StartLevel(g.name)
            if start and start <= top and g.name ~= current.name and not g.internal and not g.empty then
                local ok, active = pcall(RXP.IsGuideActive, g)
                if ok and active then todo[#todo + 1] = { group = g.group, name = g.name, start = start } end
            end
        end
        local i = 0
        C_Timer.NewTicker(0.3, function(ticker)
            if InCombatLockdown() then return end
            i = i + 1
            local t = todo[i]
            if not t then
                ticker:Cancel()
                if CheckUnneeded then CheckUnneeded() end -- rows can now name the other guide
                return
            end
            local ok, g = pcall(RXP.FetchGuide, RXP, t.group, t.name)
            if not (ok and type(g) == "table" and type(g.steps) == "table") then return end
            for _, step in ipairs(g.steps) do
                for _, e in pairs(step.elements or {}) do
                    if USE_TAGS[e.tag] then
                        ElementQuests(e, function(q)
                            if type(q) ~= "number" then return end
                            q = math.abs(q)
                            if not guideOf[q] or guideStart[q] < t.start then
                                guideOf[q], guideStart[q] = t.name, t.start
                            end
                        end)
                    end
                end
            end
        end)
        return true
    end

    -- Another guide that uses the quest, for the "other guide" label: one RXP has read this
    -- session, else one from the index above. nil when none is known (yet).
    local function OtherGuide(id, guide)
        for _, list in ipairs({ RXP.pickUpList, RXP.turnInList }) do
            local refs = type(list) == "table" and list[id]
            if type(refs) == "table" then
                for _, r in ipairs(refs) do
                    if type(r) == "table" and type(r.name) == "string" and r.name ~= guide.name then
                        return r.name
                    end
                end
            end
        end
        local name = guideOf[id]
        if name and name ~= guide.name then return name end
    end

    -- Abandoning ------------------------------------------------------------------

    local function InCombat()
        if InCombatLockdown() then
            if UIErrorsFrame then UIErrorsFrame:AddMessage("Can't abandon quests in combat.", 1, 0.3, 0.3) end
            return true
        end
    end

    -- One quest: the game's own confirmation ("Abandon X?").
    local function AbandonOne(id)
        if InCombat() or not Q.GetLogIndexForQuestID(id) then return end
        if type(QuestMapQuestOptions_AbandonQuest) == "function" then
            QuestMapQuestOptions_AbandonQuest(id)
            return
        end
        if not (Q.SetSelectedQuest and Q.SetAbandonQuest) then return end
        Q.SetSelectedQuest(id)
        Q.SetAbandonQuest()
        StaticPopup_Show("ABANDON_QUEST", (Q.GetAbandonQuestName and Q.GetAbandonQuestName()) or QuestName(id))
    end

    -- Several quests after one confirmation, a short pause between each (as RXP's own cleanup does).
    local function AbandonList(ids)
        local i = 0
        local function nextOne()
            i = i + 1
            local id = ids[i]
            if not id then return end
            if not InCombatLockdown() and Q.GetLogIndexForQuestID(id) and Q.SetSelectedQuest
                and Q.SetAbandonQuest and Q.AbandonQuest then
                Q.SetSelectedQuest(id)
                Q.SetAbandonQuest()
                Q.AbandonQuest()
            end
            C_Timer.After(0.2, nextOne)
        end
        nextOne()
    end

    -- Only a key of the game's table is written. Never assign the global StaticPopupDialogs itself
    -- (not even "StaticPopupDialogs = StaticPopupDialogs or {}"): that makes the variable ours, every
    -- read of it by the game's code is then tainted, and Escape (ToggleGameMenu -> SpellStopCasting)
    -- gets blocked with "<addon> has been blocked from an action only available to the
    -- Blizzard UI" (taint.log, 2026-11-14).
    StaticPopupDialogs.ALLEXTENSIONS_RXP_ABANDON_ALL = {
        text = "Abandon %s the guide no longer needs?\n\n%s",
        button1 = ABANDON_QUEST_ABBREV or "Abandon",
        button2 = CANCEL or "Cancel",
        OnAccept = function(_, data) if type(data) == "table" then AbandonList(data) end end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        showAlert = true,
        preferredIndex = 3,
    }

    local function AbandonAll()
        if InCombat() or #unneeded == 0 then return end
        local ids, names = {}, {}
        for i, entry in ipairs(unneeded) do
            ids[i] = entry.id
            if i <= 10 then names[#names + 1] = QuestName(entry.id) end
        end
        if #ids > 10 then names[#names + 1] = "...and " .. (#ids - 10) .. " more" end
        StaticPopup_Show("ALLEXTENSIONS_RXP_ABANDON_ALL", #ids .. " quests", table.concat(names, "\n"), ids)
    end

    -- Panel look and layout ----------------------------------------------------------

    -- RXP's look: the same backdrop, theme colors, font and title tab as its step frames
    -- (GuideWindow.lua, the stepframe / stepframe.number setup).
    local BACKDROP = BackdropTemplateMixin and "BackdropTemplate" or nil
    local ORPHAN_ICON = "Interface\\AddOns\\RXPGuides\\Textures\\orphaned_quest-64"
    local panels = {} -- bottom to top
    local missingPanel, unavailablePanel, unneededPanel

    local function FontSize()
        local profile = RXP and RXP.settings and RXP.settings.profile
        return profile and tonumber(profile.guideFontSize) or 9
    end

    local function Accent()
        local theme = RXP and RXP.activeTheme
        return theme and type(theme.tooltip) == "string" and theme.tooltip or "|cffffd100"
    end

    local function Style(p)
        local theme = RXP and RXP.activeTheme
        local edge = RXP and RXP.RXPFrame and RXP.RXPFrame.backdrop and RXP.RXPFrame.backdrop.edge
        local bg = (RXP and RXP.colors and RXP.colors.background) or (theme and theme.background) or { 12 / 255, 12 / 255, 27 / 255, 1 }
        local font = (RXP and RXP.font) or (theme and theme.font) or GameFontNormal:GetFont()
        local color = (theme and theme.textColor) or { 1, 1, 1 }
        local size = FontSize()

        for _, f in ipairs({ p, p.tab, p.action }) do
            if f.SetBackdrop then
                if f.ClearBackdrop then f:ClearBackdrop() end
                f:SetBackdrop(edge or {
                    bgFile = "Interface/BUTTONS/WHITE8X8",
                    edgeFile = "Interface/BUTTONS/WHITE8X8",
                    edgeSize = 1,
                })
                f:SetBackdropColor(unpack(bg))
            end
        end
        for _, t in ipairs({ p.tab.text, p.action.text }) do
            t:SetFont(font, size, "")
            t:SetTextColor(unpack(color))
        end
        local texture = RXP and type(RXP.GetV1Texture) == "function" and RXP.GetV1Texture
        local blank = texture and texture("rxp-btn-blank-32") or "Interface\\Buttons\\UI-CheckBox-Up"
        local checked = texture and texture("rxp-checked-32") or "Interface\\Buttons\\UI-CheckBox-Check"
        for _, row in ipairs(p.rows) do
            row.text:SetFont(font, size + 2, "")
            row.text:SetTextColor(unpack(color))
            row.skip:SetNormalTexture(blank)
            row.skip:SetCheckedTexture(checked)
        end
        p.theme, p.fontSize = theme, size
    end

    -- Stacks the shown panels on RXP's step frames: each sits on top of the one below it.
    local function Layout()
        local window = RXP and RXP.RXPFrame
        local below = window and (window.CurrentStepFrame or window)
        for _, p in ipairs(panels) do
            p:ClearAllPoints()
            if below then
                p:SetPoint("BOTTOMLEFT", below, "TOPLEFT", 0, 5)
                p:SetPoint("BOTTOMRIGHT", below, "TOPRIGHT", 0, 5)
            else
                p:SetPoint("CENTER", UIParent, "CENTER", 0, 150)
                p:SetWidth(235)
            end
            if p:IsShown() then below = p end
        end
    end

    -- Wraps the rows' text to the panel's current width and sizes rows and panel to fit.
    -- Draw calls it, and so does OnSizeChanged: the panels follow RXP's window, which can be
    -- resized by dragging its corner, and a text width set once would then run past the edge.
    local function Fit(p)
        local width = p:GetWidth()
        if not width or width < 50 then width = 235 end
        p.fitWidth = width
        -- RXP step spacing: rows start 10 px down, text starts at 6 + 12 (circle) + 11 and wraps
        -- 5 px from the right edge.
        local textWidth = width - 6 - 12 - 11 - 5
        local y, total = -10, 0
        for _, row in ipairs(p.rows) do
            if row.entry then
                row.text:SetWidth(textWidth)
                local h = math.ceil(row.text:GetStringHeight() * 1.1) + 1
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", p, "TOPLEFT", 0, y)
                row:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, y)
                row:SetHeight(h)
                row:Show()
                y, total = y - h, total + h
            end
        end
        p:SetHeight(math.ceil(total + 18))
    end

    -- h = {click(row), skip(entry), tooltip(row), skipTitle, skipText, action(), actionTooltip()}
    local function NewPanel(name, h)
        local window = RXP and RXP.RXPFrame
        local anchor = window and (window.CurrentStepFrame or window)
        local p = CreateFrame("Frame", name, anchor or UIParent, BACKDROP)
        p:SetClampedToScreen(true)
        -- Re-wrap when the width changes (Fit's own SetHeight fires this too: same width, no-op).
        p:SetScript("OnSizeChanged", function(self, w)
            if self:IsShown() and w and math.abs(w - (self.fitWidth or 0)) >= 1 then Fit(self) end
        end)

        -- The little title tab RXP puts on each step ("Step 12").
        local tab = CreateFrame("Frame", nil, p, BACKDROP)
        tab:SetPoint("TOPLEFT", p, 7, 5)
        tab:SetFrameLevel(p:GetFrameLevel() + 2)
        tab.text = tab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        tab.text:SetPoint("CENTER", tab, 2, 1)
        tab.text:SetJustifyH("CENTER")
        p.tab = tab

        -- A matching clickable tab on the right ("Stop route", "Abandon all").
        local action = CreateFrame("Button", nil, p, BACKDROP)
        action:SetPoint("TOPRIGHT", p, -7, 5)
        action:SetFrameLevel(p:GetFrameLevel() + 2)
        action.text = action:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        action.text:SetPoint("CENTER", action, 1, 1)
        local actionHl = action:CreateTexture(nil, "HIGHLIGHT")
        actionHl:SetPoint("TOPLEFT", 3, -2)
        actionHl:SetPoint("BOTTOMRIGHT", -2, 3)
        actionHl:SetTexture("Interface\\Worldmap\\UI-QuestPoi-HighlightBar")
        actionHl:SetBlendMode("ADD")
        action:SetScript("OnClick", function()
            GameTooltip:Hide()
            h.action()
        end)
        action:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            h.actionTooltip()
            GameTooltip:Show()
        end)
        action:SetScript("OnLeave", function() GameTooltip:Hide() end)
        action:Hide()
        p.action = action

        p.rows = {}
        for i = 1, MAX_ROWS do
            local row = CreateFrame("Button", nil, p)
            row:RegisterForClicks("LeftButtonUp", "MiddleButtonUp", "RightButtonUp")
            -- RXP's skip circle, same size and place as on its steps.
            local skip = CreateFrame("CheckButton", nil, row)
            skip:SetSize(12, 12)
            skip:SetPoint("TOPLEFT", row, 6, -1)
            skip:SetHighlightTexture("Interface/MINIMAP/UI-Minimap-ZoomButton-Highlight", "ADD")
            skip:SetScript("OnClick", function(self)
                self:SetChecked(false)
                if not row.entry then return end
                GameTooltip:Hide()
                h.skip(row.entry)
            end)
            skip:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(h.skipTitle, 1, 1, 1)
                GameTooltip:AddLine(h.skipText, 0.9, 0.9, 0.9, true)
                GameTooltip:Show()
            end)
            skip:SetScript("OnLeave", function() GameTooltip:Hide() end)
            row.skip = skip
            -- Icon and text where RXP puts them (GuideWindow.lua, active step elements): its tag
            -- icon is a |T..:0|t in GameFontNormalSmall (10 px) right after the circle, and the
            -- text starts 11 px after the circle.
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(10, 10)
            row.icon:SetPoint("TOPLEFT", skip, "TOPRIGHT", 0, -1)
            row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.text:SetPoint("TOPLEFT", skip, "TOPRIGHT", 11, -1)
            row.text:SetJustifyH("LEFT")
            row.text:SetJustifyV("MIDDLE")
            row.text:SetWordWrap(true)
            local hl = row:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(row.text)
            hl:SetTexture("Interface\\Worldmap\\UI-QuestPoi-HighlightBar")
            hl:SetBlendMode("ADD")
            row:SetScript("OnClick", function(self, button)
                if self.entry then h.click(self, button) end
            end)
            row:SetScript("OnEnter", h.tooltip)
            row:SetScript("OnLeave", function() GameTooltip:Hide() end)
            row:Hide()
            p.rows[i] = row
        end
        p:Hide()
        panels[#panels + 1] = p
        return p
    end

    -- Draws a panel; tabText nil hides it. describe(entry) -> line1, line2, icon, grey, spot.
    local function Draw(p, tabText, actionText, list, describe)
        if not tabText then
            if p:IsShown() then
                p:Hide()
                Layout()
            end
            return
        end
        if p.theme ~= (RXP and RXP.activeTheme) or p.fontSize ~= FontSize() then Style(p) end

        p.tab.text:SetText(tabText)
        p.tab:SetSize(p.tab.text:GetStringWidth() + 10, 17)
        if actionText then
            p.action.text:SetText(actionText)
            p.action:SetSize(p.action.text:GetStringWidth() + 10, 17)
            p.action:Show()
        else
            p.action:Hide()
        end

        for i, row in ipairs(p.rows) do
            local entry = list[i]
            if entry then
                local line1, line2, icon, grey, spot = describe(entry)
                row.entry, row.spot = entry, spot
                row.icon:SetTexture(icon)
                row.icon:SetDesaturated(grey and true or false)
                row.text:SetText(line2 and (line1 .. "\n" .. line2) or line1)
            else
                row.entry, row.spot = nil, nil
                row:Hide()
            end
        end
        -- Anchor first, then measure: a panel shown for the first time (the hint panel from
        -- Resync.lua) has no points before Layout, so its width read 0 and the 235 px fallback
        -- made the text wider than RXP's window.
        if not p:IsShown() then
            p:Show()
            Layout()
        end
        Fit(p)
    end


    -- Tooltips ------------------------------------------------------------------------
    -- Both panels use the same pieces: the quest with level and XP, its chain (done quests
    -- included), one short "Lose N quests, ~X XP" line and grey hints.

    local TIP_LIST, TIP_NOTE, TIP_XP = { 0.9, 0.9, 0.9 }, { 0.6, 0.6, 0.6 }, { 0.6, 0.8, 1 }

    -- The quest's XP for the right-hand column, "" when Questie has no number for it.
    local function XPText(id)
        local xp = QuestXPValue(id)
        return xp and FormatXP(xp) or ""
    end

    local DONE_CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t" -- the game's green ready-check tick

    local function TipQuest(indent, id, mark, done)
        if done then
            -- Done: greyed out, with a green check where the XP would be.
            GameTooltip:AddDoubleLine(indent .. LevelPrefix(id) .. QuestName(id), DONE_CHECK, 0.6, 0.6, 0.6, 1, 1, 1)
            return
        end
        GameTooltip:AddDoubleLine(indent .. LevelName(id) .. (mark or ""), XPText(id),
            TIP_LIST[1], TIP_LIST[2], TIP_LIST[3], TIP_XP[1], TIP_XP[2], TIP_XP[3])
    end

    local function TipNote(text, good)
        if good then
            GameTooltip:AddLine(text, 0.4, 1, 0.4, true)
        else
            GameTooltip:AddLine(text, TIP_NOTE[1], TIP_NOTE[2], TIP_NOTE[3], true)
        end
    end

    -- Tooltip layout: the quest (and why it's listed), then sections (chain, loss, hints), each
    -- opened by one blank line. Only these helpers add blank lines.
    local function TipSection()
        GameTooltip:AddLine(" ")
    end

    -- "Lose 3 quests, ~3,400 XP" (XP left out when Questie knows none).
    local function TipLoss(ids)
        TipSection()
        local xpTotal, unknown = 0, 0
        for _, id in ipairs(ids) do
            local xp = QuestXPValue(id)
            if xp then xpTotal = xpTotal + xp else unknown = unknown + 1 end
        end
        local n = #ids
        local text = string.format("Lose %d quest%s", n, n == 1 and "" or "s")
        if xpTotal > 0 then text = text .. ", ~" .. FormatXP(xpTotal) .. (unknown > 0 and "+" or "") end
        GameTooltip:AddLine(text, 1, 0.55, 0.25)
    end

    local function TipHints(hints)
        TipSection()
        for _, text in ipairs(hints) do
            GameTooltip:AddLine(text, TIP_NOTE[1], TIP_NOTE[2], TIP_NOTE[3])
        end
    end

    -- How many quests come before a quest, at most: Almanac's chain depth, which its focused
    -- chain view indents each quest by. Loops in the data are cut.
    local depthOf, visiting = {}, {}
    local function Depth(id)
        if depthOf[id] then return depthOf[id] end
        if visiting[id] then return 0 end
        visiting[id] = true
        local deepest = 0
        for _, field in ipairs({ "preQuestGroup", "preQuestSingle" }) do
            local list = QuestField(id, field)
            if type(list) == "table" then
                for _, p in ipairs(list) do
                    p = type(p) == "number" and math.abs(p)
                    if p and p ~= id then
                        local d = Depth(p) + 1
                        if d > deepest then deepest = d end
                    end
                end
            end
        end
        visiting[id] = nil
        if questieDB then depthOf[id] = deepest end
        return deepest
    end

    -- Almanac's chain order: by depth, then quest level, then ID.
    local function ChainSort(list)
        table.sort(list, function(a, b)
            local da, db_ = Depth(a), Depth(b)
            if da ~= db_ then return da < db_ end
            local la, lb = QuestField(a, "questLevel") or 0, QuestField(b, "questLevel") or 0
            if la ~= lb then return la < lb end
            return a < b
        end)
        return list
    end

    -- The done quests before `id` in its chain.
    local function DoneBefore(id)
        local list = {}
        for q in pairs(Ancestors(id)) do
            if QuestDone(q) and ForMe(q) then list[#list + 1] = q end
        end
        return list
    end

    -- "Chain:" and its quests, in Almanac's order and indented by depth like its focused chain.
    -- More than 4 done quests: the earliest fold into one line, keeping the last 3.
    local function TipChain(done, rest, marks)
        if #done + #rest <= 1 then return end
        TipSection()
        local isDone, all = {}, {}
        for _, q in ipairs(done) do
            isDone[q] = true
            all[#all + 1] = q
        end
        for _, q in ipairs(rest) do
            if not isDone[q] then all[#all + 1] = q end
        end
        ChainSort(all)
        local base = math.huge
        for _, q in ipairs(all) do base = math.min(base, Depth(q)) end
        GameTooltip:AddLine("Chain:", 1, 1, 1)
        local fold = #done > 4 and (#done - 3) or 0
        if fold > 0 then TipNote(string.format("  %d earlier quests completed", fold)) end
        local folded, shown = 0, 0
        for _, q in ipairs(all) do
            if isDone[q] and folded < fold then
                folded = folded + 1
            else
                shown = shown + 1
                if shown > 12 then
                    TipNote(string.format("  ...and %d more", #all - fold - 12))
                    break
                end
                TipQuest("  " .. string.rep("  ", Depth(q) - base), q, marks[q], isDone[q])
            end
        end
    end

    local function RowTooltip(row)
        local entry = row.entry
        if not entry then return end
        local _, inLog = QuestLogIds()
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddDoubleLine(LevelName(entry.id), XPText(entry.id), 1, 1, 1, TIP_XP[1], TIP_XP[2], TIP_XP[3])

        -- Skipping costs this quest, the chain quests before it that aren't in your log, and every
        -- later quest (this guide and the next ones) that needs it. Each counted once. Shown first,
        -- then the chain, then where the guide needs those later quests.
        local ok, here, later, order = pcall(LaterUses, entry.id)
        local quests = {}
        if ok then
            local lost, lostSeen = {}, {}
            local function Lose(id)
                if lostSeen[id] or inLog[id] or QuestDone(id) then return end
                lostSeen[id] = true
                lost[#lost + 1] = id
            end
            for _, q in ipairs(entry.chain) do Lose(q) end
            -- Later quests in this guide, one line each with its steps (several steps often share one).
            local byId = {}
            for _, use in ipairs(here) do
                local q = byId[use.id]
                if not q then
                    q = { id = use.id, steps = {} }
                    byId[use.id] = q
                    quests[#quests + 1] = q
                end
                q.steps[#q.steps + 1] = use.step
                Lose(use.id)
            end
            for _, name in ipairs(order) do
                for _, use in ipairs(later[name].uses) do Lose(use.id) end
            end
            TipLoss(lost)
            if #quests == 0 and #order == 0 then
                TipNote("  Nothing later needs it", true)
            end
        end

        -- Chain: what you did, then the quests to catch up (entry.chain ends with this one).
        local marks = { [entry.id] = " |cff999999(this quest)|r" }
        for _, q in ipairs(entry.chain) do
            if q ~= entry.id and inLog[q] then marks[q] = " |cff999999(in quest log)|r" end
        end
        TipChain(DoneBefore(entry.chain[1]), entry.chain, marks)

        if ok and (#quests > 0 or #order > 0) then
            TipSection()
            GameTooltip:AddLine("Needed later:", 1, 1, 1)
            for i, q in ipairs(quests) do
                if i > 6 then
                    TipNote(string.format("  ...and %d more", #quests - 6))
                    break
                end
                local list = table.concat(q.steps, ", ", 1, math.min(#q.steps, 10))
                if #q.steps > 10 then list = list .. ", +" .. (#q.steps - 10) end
                TipQuest("  ", q.id)
                TipNote("      Steps: " .. list)
            end
            -- Next guides: their step count, then quests not named above (each quest's XP shows once).
            local listed = {}
            for _, q in ipairs(entry.chain) do listed[q] = true end
            for _, q in ipairs(quests) do listed[q.id] = true end
            for _, name in ipairs(order) do
                local g = later[name]
                GameTooltip:AddLine(string.format("  %s: %d step%s", name, g.steps, g.steps == 1 and "" or "s"),
                    TIP_LIST[1], TIP_LIST[2], TIP_LIST[3])
                local new = {}
                for _, use in ipairs(g.uses) do
                    if not listed[use.id] then
                        listed[use.id] = true
                        new[#new + 1] = use.id
                    end
                end
                for i, id in ipairs(new) do
                    if i > 4 then
                        TipNote(string.format("      ...and %d more", #new - 4))
                        break
                    end
                    TipQuest("      ", id)
                end
            end
        end

        local hints = {}
        if row.spot then hints[#hints + 1] = "Click: route to it" end
        hints[#hints + 1] = "Right-click: open quest details"
        if SlashCmdList.ALMANAC then hints[#hints + 1] = "Middle-click: open chain in Almanac" end
        hints[#hints + 1] = "Circle: skip in the guide, or hide until the step changes"
        TipHints(hints)
        GameTooltip:Show()
    end

    local function UnneededTooltip(row)
        local entry = row.entry
        if not entry then return end
        local _, inLog = QuestLogIds()
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddDoubleLine(LevelName(entry.id), XPText(entry.id), 1, 1, 1, TIP_XP[1], TIP_XP[2], TIP_XP[3])
        if entry.step then
            TipNote("Guide passed it at step " .. entry.step)
        elseif entry.guide then
            TipNote("Used in " .. entry.guide)
        else
            TipNote("Not in this guide")
        end

        -- Abandoning costs this quest and the follow-ups you could still do (RXP doesn't route you
        -- to them); then the chain: what you did, this quest, those follow-ups.
        local after = FollowUps(entry.id, inLog)
        local rest = { entry.id }
        for _, q in ipairs(after or {}) do rest[#rest + 1] = q end
        if after then
            TipLoss(rest)
            if #after == 0 then TipNote("  No follow-ups found", true) end
        else
            TipSection()
            TipNote("Follow-ups are still loading. Hover again in a moment.")
        end
        TipChain(DoneBefore(entry.id), rest, { [entry.id] = " |cff999999(this quest)|r" })

        local hints = { "Click: abandon (asks first)", "Right-click: open quest details" }
        if SlashCmdList.ALMANAC then hints[#hints + 1] = "Middle-click: open chain in Almanac" end
        hints[#hints + 1] = "Circle: keep this quest"
        TipHints(hints)
        GameTooltip:Show()
    end

    local function DescribeUnneeded(entry)
        local warn = Warn()
        local line1, line2 = LevelPrefix(entry.id) .. QuestName(entry.id) .. " "
        -- Line 2 only when there is something to add: the step, or the other guide's name.
        if entry.step then
            line1 = line1 .. warn .. "guide passed it|r"
            line2 = "|cff999999at step " .. entry.step .. "|r"
        elseif entry.guide then
            line1 = line1 .. warn .. "other guide|r"
            line2 = "|cff999999" .. entry.guide .. "|r"
        else
            line1 = line1 .. warn .. "not in this guide|r"
        end
        return line1, line2, ORPHAN_ICON, false, nil
    end

    -- Almanac ---------------------------------------------------------------------
    -- Middle-click on a missing quest opens Almanac on that quest's whole chain. Almanac has no
    -- public call for it, so this opens its window and asks its quest page (AlmanacFrame.quests)
    -- what a click on the quest in a zone list does: show the chain.

    local function OpenAlmanacChain(id)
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
                C_Timer.After(0.5, try)
            else
                SlashCmdList.ALMANAC(QuestName(id)) -- not part of a chain Almanac knows: find it by name
            end
        end
        try()
    end

    -- Right-click: the game's quest details (map quest log page with XP and rewards), the way
    -- ForeverCore's tracker opens them. Only for quests in your log.
    local function UiError(text)
        if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.3, 0.3) end
    end

    local function OpenQuestDetails(id)
        if not (id and Q.GetLogIndexForQuestID(id)) then return false end
        if InCombatLockdown() then
            UiError("Can't open quest details in combat.")
            return true
        end
        -- The world map with the quest on its right-hand details pane (what ForeverCore's tracker
        -- does for "open in map"); the separate quest window only if the map can't.
        if type(QuestMapFrame_OpenToQuestDetails) == "function" then
            QuestMapFrame_OpenToQuestDetails(id)
        elseif QuestUtil and type(QuestUtil.OpenQuestDetails) == "function" then
            QuestUtil.OpenQuestDetails(id)
        elseif QuestLogFrame and type(QuestLog_SetSelection) == "function" then
            ShowUIPanel(QuestLogFrame)
            QuestLog_SetSelection(Q.GetLogIndexForQuestID(id))
        else
            UiError("Can't open quest details.")
        end
        return true
    end

    -- For a missing quest: the step's quest if you have it, else the latest chain quest in your log.
    local function OpenEntryDetails(entry)
        if OpenQuestDetails(entry.id) then return end
        for i = #entry.chain, 1, -1 do
            if OpenQuestDetails(entry.chain[i]) then return end
        end
        UiError("No quest from this chain is in your quest log.")
    end

    -- Missing and unavailable rows work the same way; only the missing panel has an action tab
    -- (Stop route).
    local function QuestRowHandlers()
        return {
            click = function(row, button)
                if button == "MiddleButton" then
                    OpenAlmanacChain(row.entry.id)
                elseif button == "RightButton" then
                    OpenEntryDetails(row.entry)
                elseif row.spot then
                    RouteTo(row.spot, QuestName(row.entry.chain[1]))
                end
            end,
            skip = function(entry)
                -- Demo rows are not in the guide: only hide them.
                if demo or not SkipInRXP(entry.id) then dismissed[entry.id] = true end
                CheckMissing()
            end,
            tooltip = RowTooltip,
            skipTitle = "Skip",
            skipText = "Skips this quest in the guide if possible. Otherwise, hides the row until the step changes.",
            action = StopRoute,
            actionTooltip = function()
                GameTooltip:AddLine("Stop route", 1, 1, 1)
                if route and route.title then GameTooltip:AddLine("To " .. route.title, 0.9, 0.9, 0.9) end
                if route and route.handBack then GameTooltip:AddLine("The guide's route resumes after you stop this route.", 0.6, 0.6, 0.6) end
            end,
        }
    end

    local function EnsurePanels()
        if missingPanel then return end
        -- Created in stacking order: missing quests right on RXP's steps, unavailable quests
        -- above them, not-needed on top.
        missingPanel = NewPanel("AllExtensionsRXPMissing", QuestRowHandlers())
        unavailablePanel = NewPanel("AllExtensionsRXPUnavailable", QuestRowHandlers())
        unneededPanel = NewPanel("AllExtensionsRXPUnneeded", {
            click = function(row, button)
                if button == "MiddleButton" then
                    OpenAlmanacChain(row.entry.id)
                elseif button == "RightButton" then
                    OpenQuestDetails(row.entry.id)
                else
                    AbandonOne(row.entry.id)
                end
            end,
            skip = function(entry)
                if db then db.keep[entry.id] = true end
                CheckUnneeded()
            end,
            tooltip = UnneededTooltip,
            skipTitle = "Keep",
            skipText = "Hides this suggestion while the quest stays in your quest log.",
            action = AbandonAll,
            actionTooltip = function()
                GameTooltip:AddLine("Abandon all", 1, 1, 1)
                GameTooltip:AddLine("Abandon every quest listed (asks first)", 0.9, 0.9, 0.9)
            end,
        })
        Layout()
    end

    -- Draws the missing-quest and unavailable-quest panels (route changes redraw them too).
    function Render(inLog)
        EnsurePanels()
        if not inLog and (#entries > 0 or #unavailable > 0 or route) then inLog = select(2, QuestLogIds()) end
        local function describe(entry)
            local line1, line2, spot, action = Describe(entry, inLog)
            local icon = action == "turn in" and "Interface\\GossipFrame\\ActiveQuestIcon"
                or "Interface\\GossipFrame\\AvailableQuestIcon"
            return line1, line2, icon, not spot, spot
        end
        local suffix = demo and " - demo" or ""

        local routing = RouteActive()
        local tabText
        if not PanelOn("showMissing") then
            tabText = nil -- hidden
        elseif #entries > 0 then
            tabText = (#entries == 1 and "Missing quest" or ("Missing quests (" .. #entries .. ")")) .. suffix
        elseif routing then
            tabText = "Route" -- nothing missing, but the route runs: stay up so it can be stopped
        end
        Draw(missingPanel, tabText, routing and "Stop route" or nil, entries, describe)

        local n = PanelOn("showUnavailable") and #unavailable or 0
        tabText = n > 0 and ((n == 1 and "Unavailable quest" or ("Unavailable quests (" .. n .. ")")) .. suffix) or nil
        Draw(unavailablePanel, tabText, nil, unavailable, describe)
    end

    local function RenderUnneeded()
        EnsurePanels()
        local n = #unneeded
        local tabText = n == 1 and "Quest not needed" or (n > 1 and ("Quests not needed (" .. n .. ")")) or nil
        Draw(unneededPanel, tabText, n > 1 and "Abandon all" or nil, unneeded, DescribeUnneeded)
    end

    function CheckUnneeded()
        wipe(unneeded)
        local guide = RXP and RXP.currentGuide
        local steps = guide and guide.steps
        if not PanelOn("showUnneeded") or not (db and steps and Q and Q.GetLogIndexForQuestID)
            or RXP.isHidden or guide.empty or IsSideGuide(guide) then
            RenderUnneeded()
            return
        end

        local current = CurrentStepIndex()
        local ok, needed = pcall(NeededQuests, guide, steps, current)
        if not ok or type(needed) ~= "table" then
            RenderUnneeded()
            return
        end
        -- NeededQuests reads only three guides ahead. GuideAhead reads every later guide of the
        -- group (a few seconds after login or a guide change); until it is done, list nothing,
        -- so a quest a far guide still needs is never offered for abandoning.
        local ahead = ns.Ahead
        if not (ahead and ahead.Ready and ahead.Ready() and ahead.NeededLater) then
            RenderUnneeded()
            return
        end
        local past = PastRefs(steps, current)
        local ids, inLog = QuestLogIds()
        for id in pairs(db.keep) do
            if not inLog[id] then db.keep[id] = nil end
        end
        for _, id in ipairs(ids) do
            -- Finished quests are left alone: turning them in is free XP. Dungeon quests are
            -- kept too: they wait for the run, whatever the guide says.
            if not needed[id] and not db.keep[id] and not (Q.IsComplete and Q.IsComplete(id))
                and not IsDungeonQuest(id) and not ahead.NeededLater(id) then
                -- Nothing ahead uses it: from an earlier guide, passed in this one, or never in a guide.
                local step = past[id]
                unneeded[#unneeded + 1] = { id = id, step = step, guide = not step and OtherGuide(id, guide) or nil }
            end
        end
        RenderUnneeded()
    end

    -- Demo (temporary): /ae rxp demo ---------------------------------------------
    -- Finds a quest in the current RXP guide that is 3rd in its chain and shows it as if you
    -- had not started the chain. Real quest data, so clicking routes to the real first giver.
    -- A second row: the nearest quest the guide picks up that your level doesn't allow yet,
    -- one with a known giver if there is one. A guide at your level often has none: then the
    -- next guides' pick-ups, then any quest the later guides of the group need.

    local function BuildDemo()
        local guide = RXP and RXP.currentGuide
        local steps = guide and guide.steps
        if not steps then return nil end
        local current = (RXPCData and tonumber(RXPCData.currentStep)) or 1
        local order = {}
        for i = current, #steps do order[#order + 1] = i end
        for i = 1, math.min(current - 1, #steps) do order[#order + 1] = i end

        local best, low, lowPlaced, memo, checked = nil, nil, false, {}, {}
        local function done() return best and #best.chain == 3 and lowPlaced end
        local function considerLow(id)
            if lowPlaced or not ForMe(id) or not NeedsLevel(id) then return end
            lowPlaced = #Spots(QuestField(id, "startedBy")) > 0
            if lowPlaced or not low then low = { id = id, chain = { id } } end
        end
        pretendNothingDone = true
        local ok = pcall(function()
            for _, i in ipairs(order) do
                for _, e in pairs(steps[i].elements or {}) do
                    local id = type(e.questId) == "number" and ResolveId(e.questId)
                    if id and not checked[id] and (e.tag == "turnin" or e.tag == "complete" or e.tag == "accept") then
                        checked[id] = true
                        if e.tag == "accept" then considerLow(id) end
                        if ForMe(id) then
                            if not (best and #best.chain == 3) then
                                local chain = Chain(id, {}, memo, {})
                                if #chain >= 3 and #Spots(QuestField(chain[1], "startedBy")) > 0
                                    and (not best or #chain < #best.chain) then
                                    best = { id = id, chain = chain }
                                end
                            end
                        end
                    end
                    if done() then return end
                end
            end
        end)
        pretendNothingDone = false
        if not ok then return nil end
        if not lowPlaced then
            pcall(NextGuideQuests, guide, function(q, _, _, tag)
                if tag == "accept" and type(q) == "number" then considerLow(ResolveId(math.abs(q))) end
            end)
        end
        if not lowPlaced and ns.Ahead and ns.Ahead.Later then
            for _, q in ipairs(ns.Ahead.Later()) do
                considerLow(q)
                if lowPlaced then break end
            end
        end
        local list = {}
        if best then list[#list + 1] = best end
        if low and not (best and best.id == low.id) then list[#list + 1] = low end
        return #list > 0 and list or nil
    end

    -- An entry belongs on the unavailable panel when the next quest to pick up (the quest itself,
    -- or the first chain quest you haven't picked up) needs a higher level than yours. Quests
    -- another quest locked out stay missing: no level opens them.
    local function Unavailable(entry, inLog)
        local start = entry.chain[1]
        return not entry.locked and not inLog[start] and NeedsLevel(start) ~= nil
    end

    -- Puts an entry on its panel, if that panel is on.
    local function Place(entry, inLog)
        if Unavailable(entry, inLog) then
            if PanelOn("showUnavailable") then unavailable[#unavailable + 1] = entry end
        elseif PanelOn("showMissing") then
            entries[#entries + 1] = entry
        end
    end

    function CheckMissing()
        if not (PanelOn("showMissing") or PanelOn("showUnavailable")) then
            wipe(entries)
            wipe(unavailable)
            Render()
            return
        end
        if demo then
            wipe(entries)
            wipe(unavailable)
            for _, entry in ipairs(demo) do
                if not dismissed[entry.id] then Place(entry, {}) end
            end
            if #entries + #unavailable == 0 then demo = nil else Render({}) return end
        end

        local frame = RXP and RXP.RXPFrame
        local steps = frame and frame.activeSteps
        if not (steps and Q and Q.GetLogIndexForQuestID) then return end

        local _, inLog = QuestLogIds()
        local memo, seen = {}, {}
        wipe(entries)
        wipe(unavailable)

        -- An element that gives you the quest during these steps: an accept, or a collect with
        -- objFlags 0 (RXP's mark for an item that starts the quest, e.g. a drop you loot and use).
        local function PicksUp(e)
            return e.tag == "accept" or (e.tag == "collect" and (e.objFlags or 0) == 0)
        end
        local function Open(e)
            return not (e.completed or e.skip or e.skipIfMissing or e.textOnly)
        end
        -- Quests one of the active steps still picks up: not having them yet is expected.
        -- Quests these steps still turn in: a follow-up picked up here may wait on them
        -- (turn in Battle of Hillsbrad 527, then accept Battle of Hillsbrad 528 from the same NPC).
        local pickedUpHere, turnedInHere = {}, {}
        for _, step in pairs(steps) do
            for _, e in pairs(step.elements or {}) do
                local id = type(e.questId) == "number" and ResolveId(e.questId)
                if id and Open(e) then
                    if PicksUp(e) then pickedUpHere[id] = true end
                    if e.tag == "turnin" then turnedInHere[id] = true end
                end
            end
        end
        -- Earlier chain quests still to do, not counting ones these steps turn in: from your log,
        -- or picked up and turned in right here (accept and turn in Welcome to the Jungle 583,
        -- then accept Raptor Mastery 194, all in one step).
        local function Behind(chain, id)
            for _, q in ipairs(chain) do
                if q ~= id and not (turnedInHere[q] and (inLog[q] or pickedUpHere[q])) then return true end
            end
            return false
        end

        for _, step in pairs(steps) do
            for _, e in pairs(step.elements or {}) do
                local id = type(e.questId) == "number" and ResolveId(e.questId)
                local tag = e.tag
                -- An auction house step (#ah) buys items ahead for a quest you pick up later: you
                -- don't need the quest to buy them (37-38 Swamp of Sorrows: a Moonsteel Broadsword
                -- for Jarl Needs a Blade 1203, picked up in the next guide).
                local buys = tag == "collect" and step.ah
                if id and (NEEDS_QUEST[tag] or tag == "accept") and not buys and not seen[id]
                    and not dismissed[id] and Open(e) and not inLog[id] and not QuestDone(id) then
                    local chain = Chain(id, inLog, memo, {})
                    local locked = LockedBy(id)
                    -- A quest these steps pick up is only a problem when it cannot be offered yet
                    -- (an earlier chain quest is missing, another quest locked it out, or your
                    -- level is too low: 35-37 guide, Nothing But the Truth at level 36).
                    if (NEEDS_QUEST[tag] and not pickedUpHere[id]) or Behind(chain, id) or locked
                        or NeedsLevel(id) then
                        seen[id] = true
                        Place({ id = id, chain = chain, locked = locked }, inLog)
                    end
                end
            end
        end
        Render(inLog)
    end

    local checkPending = false
    local function ScheduleCheck(delay)
        if checkPending then return end
        checkPending = true
        -- Wait a moment: right after a turn-in the game may not report the quest as completed yet.
        C_Timer.After(delay or 1.5, function()
            checkPending = false
            CheckMissing()
            CheckUnneeded()
        end)
    end

    -- Options: the rows of the RestedXP tab ---------------------------------------------
    -- For these settings nil means on.

    local function IsOn(key) return db[key] ~= false end

    local function QuestieLoaded() return QuestieLoader ~= nil end

    local function PanelsChanged()
        CheckMissing()
        CheckUnneeded()
    end

    local function ResetChoices()
        wipe(db.hidden)
        wipe(db.pinned)
        wipe(db.focusHidden)
        wipe(db.keep)
        Apply(db.focused and true or false)
        CheckUnneeded()
    end

    local function PanelRow(key, label, desc, tip, indent)
        return {
            kind = "toggle", label = label, desc = desc, tip = tip, indent = indent,
            get = function() return IsOn(key) end,
            set = function(on)
                db[key] = on
                PanelsChanged()
            end,
            enabled = indent and function() return IsOn("panels") end or nil,
        }
    end

    mod:AddGroup("Quest tracker", {
        {
            kind = "toggle", label = "Track only step quests",
            desc = "The quest tracker follows the guide's current steps.",
            tip = "Same as /ae rxp focus. In step quests mode, your tracking choices last until you switch modes. In all quests mode, quests you untrack stay untracked.",
            get = function() return db.focused and true or false end,
            set = function(on) SetFocus(on) end,
        },
        {
            kind = "action", label = "Reset quest choices", button = "Reset",
            desc = "Forgets which quests you chose to track, untrack or keep.",
            run = ResetChoices,
        },
    })

    mod:AddGroup("Panels under the guide window", {
        PanelRow("panels", "Show guide panels", "Shows the panels you turned on under the guide window."),
        PanelRow("showMissing", "Missing quests", "Lists step quests missing from your quest log, except those in Unavailable quests.",
            "Each row shows earlier quests still to do and your next action. Click a row with a known location to route there. Its circle can skip the quest in the guide immediately.", true),
        PanelRow("showUnavailable", "Unavailable quests", "Lists step quests that need a higher level for the next quest you pick up.",
            "Each row shows the level you need for the next quest. Click a row with a known location to route there. The row goes away when you reach the level it shows.", true),
        PanelRow("showUnneeded", "Quests not needed", "Lists quests in your quest log that the guide doesn't need later.",
            "Finished quests and dungeon quests stay off this list. Click a row to abandon its quest or its circle to keep it. Abandon and \"Abandon all\" ask first.", true),
    })

    mod:AddGroup("Quests the guide needs later", {
        {
            kind = "toggle", label = "Mark quests needed later",
            desc = "Shows which guide and step need a quest or its chain.",
            tip = "Look for marks in NPC quest lists, quest details, Questie tooltips and Almanac. They cover the current and later guides in the same group. In a side guide, they follow the leveling guide you'll return to.",
            get = function() return IsOn("markAhead") end,
            set = function(on)
                db.markAhead = on
                if ns.Ahead then ns.Ahead.Refresh() end
            end,
        },
        {
            kind = "toggle", indent = true, label = "Questie's map icons",
            desc = "Marks Questie's map \"!\" icons for quests needed later.",
            get = function() return IsOn("aheadMapBadge") end,
            set = function(on)
                db.aheadMapBadge = on
                if ns.Ahead then ns.Ahead.Refresh() end
            end,
            enabled = function() return IsOn("markAhead") and QuestieLoaded() end,
        },
        {
            kind = "toggle", indent = true, label = "Questie's minimap icons",
            desc = "Marks Questie's minimap \"!\" icons for quests needed later.",
            get = function() return IsOn("aheadMinimapBadge") end,
            set = function(on)
                db.aheadMinimapBadge = on
                if ns.Ahead then ns.Ahead.Refresh() end
            end,
            enabled = function() return IsOn("markAhead") and QuestieLoaded() end,
        },
    })

    mod:AddGroup("Map", {
        {
            kind = "toggle", label = "Hide lower-level quest icons",
            desc = "Hides Questie's \"!\" icons for lower-level quests the guide doesn't need later.",
            tip = "The filter covers the map and minimap. It leaves icons for dungeon quests and quests whose chains the guide needs later. With Almanac loaded, middle-click a Questie quest icon to open its chain, even with this filter off.",
            get = function() return IsOn("hideLowMap") end,
            set = function(on)
                db.hideLowMap = on
                if ns.MapFilter then ns.MapFilter.Refresh() end
            end,
            enabled = QuestieLoaded,
        },
    })

    -- Shared with GuideAhead.lua ----------------------------------------------------

    ns.DB = function() return db end
    ns.HasQuestie = function() return questieDB ~= nil end
    ns.ResolveId = ResolveId
    ns.QuestDone = QuestDone
    ns.QuestField = QuestField
    ns.QuestName = QuestName
    ns.LevelPrefix = LevelPrefix
    ns.LevelName = LevelName
    ns.ForMe = ForMe
    ns.IsDungeonQuest = IsDungeonQuest
    ns.ElementQuests = ElementQuests
    ns.CurrentStepIndex = CurrentStepIndex
    ns.Ancestors = Ancestors
    ns.StartLevel = StartLevel
    ns.IsSideGuide = IsSideGuide
    ns.USE_TAGS = USE_TAGS
    ns.Accent = Accent
    ns.Warn = Warn
    ns.FontSize = FontSize
    ns.BACKDROP = BACKDROP

    -- Shared with Resync.lua (in `git stash`, "RestedXP skip ahead"; kept so it drops back in)
    ns.BaseXP = function(id) -- Questie's XP for the quest before level scaling, or nil
        local row = questXP and type(questXP.db) == "table" and questXP.db[id]
        return type(row) == "table" and tonumber(row[2]) or nil
    end
    ns.Chain = Chain
    ns.ZoneName = ZoneName
    ns.QuestLogIds = QuestLogIds
    ns.QuestXPValue = QuestXPValue
    ns.FormatXP = FormatXP
    ns.XPText = XPText
    ns.Describe = Describe
    ns.RouteTo = RouteTo
    ns.OpenEntryDetails = OpenEntryDetails
    ns.OpenAlmanacChain = OpenAlmanacChain
    ns.UiError = UiError
    ns.DoneBefore = DoneBefore
    ns.TipQuest = TipQuest
    ns.TipNote = TipNote
    ns.TipSection = TipSection
    ns.TipLoss = TipLoss
    ns.TipHints = TipHints
    ns.TipChain = TipChain
    ns.TIP_XP = TIP_XP
    ns.PanelOn = PanelOn
    ns.CheckUnneeded = function() if CheckUnneeded then CheckUnneeded() end end
    ns.EnsurePanels = EnsurePanels
    ns.NewPanel = NewPanel
    ns.Draw = Draw

    -- Events -------------------------------------------------------------------

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:RegisterEvent("QUEST_ACCEPTED")
    f:RegisterEvent("QUEST_REMOVED")
    f:RegisterEvent("QUEST_TURNED_IN")
    f:RegisterEvent("QUEST_WATCH_UPDATE")
    f:RegisterEvent("PLAYER_LEVEL_UP")
    f:SetScript("OnEvent", function(_, event, arg1, arg2)
        if event == "PLAYER_LOGIN" then
            if Q and Q.AddQuestWatch then
                hooksecurefunc(Q, "AddQuestWatch", OnManualAdd)
                hooksecurefunc(Q, "RemoveQuestWatch", OnManualRemove)
            end

            -- Questie's tracker "Untrack" skips the native call when the native watch is already off.
            local ok, tracker = pcall(function()
                return QuestieLoader and QuestieLoader:ImportModule("QuestieTracker")
            end)
            if ok and type(tracker) == "table" then
                questieTracker = tracker
                if tracker.UntrackQuestId then
                    hooksecurefunc(tracker, "UntrackQuestId", function(_, id) OnManualRemove(id) end)
                end
            end

            if RXP and type(RXP.SetStep) == "function" then
                -- RXP rebuilds its active step list in SetStep (step change, sticky step done, guide loaded).
                hooksecurefunc(RXP, "SetStep", function()
                    wipe(dismissed)
                    GuideChanged() -- LoadGuide sets currentGuide, then calls SetStep
                    ScheduleRefocus()
                    ScheduleCheck()
                end)
            end
            if RXP and type(RXP.UpdateStepCompletion) == "function" then
                -- Clicking one of RXP's skip circles only flags the element; RXP's update tick then
                -- runs UpdateStepCompletion, which moves on (SetStep) once the whole step is done.
                -- Hooking it catches single skipped elements too.
                hooksecurefunc(RXP, "UpdateStepCompletion", function()
                    ScheduleCheck(0.5)
                end)
            end

            questieDB = (RXP and RXP.questieDB) or (QuestieLoader and select(2, pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieDB")))
            if type(questieDB) ~= "table" then questieDB = nil end
            if QuestieLoader then
                local okZ, z = pcall(QuestieLoader.ImportModule, QuestieLoader, "ZoneDB")
                if okZ and type(z) == "table" then zoneDB = z end
                local okX, x = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestXP")
                if okX and type(x) == "table" then questXP = x end
            end
            -- Follow-up index for the not-needed tooltips, once Questie has its quest list
            -- (it loads after login); tries for up to two minutes.
            local tries = 0
            local function StartFollowers()
                tries = tries + 1
                if questieDB and not BuildFollowers() and tries < 24 then C_Timer.After(5, StartFollowers) end
            end
            C_Timer.After(5, StartFollowers)
            -- Earlier guides' quests, once RXP has loaded the current guide (tries for two minutes).
            local guideTries = 0
            local function StartGuideIndex()
                guideTries = guideTries + 1
                if not IndexEarlierGuides() and guideTries < 24 then C_Timer.After(5, StartGuideIndex) end
            end
            C_Timer.After(8, StartGuideIndex)

            ScheduleRefocus(3)
            ScheduleCheck(6)
        elseif event == "QUEST_ACCEPTED" then
            -- Classic-style clients pass (logIndex, questID); modern ones pass (questID).
            local id = arg2 or arg1
            if type(id) == "number" then
                accepted[id] = GetTime()
                Forget(id) -- a fresh quest has no manual choice yet
            end
            ScheduleRefocus(1) -- after the game's own auto-watch of the new quest
            ScheduleCheck()    -- picking up a chain quest moves the chain on
        elseif event == "QUEST_WATCH_UPDATE" then
            -- An objective moved: the game may auto-watch the quest now. That is not a manual
            -- choice either (it pinned Hillsbrad quests into focus mode for good).
            if type(arg1) == "number" then accepted[arg1] = GetTime() end
            ScheduleRefocus(1)
        elseif event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
            if type(arg1) == "number" then
                Forget(arg1)
                if db then db.keep[arg1] = nil end
            end
            ScheduleCheck() -- abandoning a quest the current step needs, or a chain step done
        elseif event == "PLAYER_LEVEL_UP" then
            ScheduleCheck() -- a quest that needed this level can be picked up now
        end
    end)

    -- Commands: /ae rxp <name> (Core\Core.lua has the format) ----------------------------

    mod:AddCommand({
        name = "focus", alias = { "track", "tracker" },
        on = { "only", "steps" }, off = { "all" },
        get = function() return db.focused and true or false end,
        set = SetFocus,
    })

    mod:AddCommand({ name = "reset", alias = { "forget" }, run = ResetChoices })

    mod:AddCommand({
        name = "demo",
        get = function() return demo and true or false end,
        set = function(on)
            -- The fake missing rows.
            if not on then
                demo = nil
            else
                local list = BuildDemo()
                if list then
                    demo = list
                elseif UIErrorsFrame then
                    UIErrorsFrame:AddMessage("Can't find a quest chain of at least 3 quests for the demo.", 1, 0.3, 0.3)
                end
            end
            wipe(dismissed)
            CheckMissing()
        end,
    })

    -- The command of the standalone RXP Quest Focus addon, for those who know it by heart:
    -- "/rxpfocus reset" is "/ae rxp reset", and a word that is no command of this tab is
    -- one for focus ("/rxpfocus", "/rxpfocus all"). Anything else opens the tab.
    SLASH_ALLEXTENSIONS_RXPFOCUS1 = "/rxpfocus"
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS = function(msg)
        msg = msg or ""
        if not (mod:Command(msg) or mod:Command("focus " .. msg)) then AE:Open("rxp") end
    end
end)
