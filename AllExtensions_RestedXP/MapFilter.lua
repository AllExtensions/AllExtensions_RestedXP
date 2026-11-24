-- RestedXP: map filter. Two things on Questie's map and minimap icons.
--
-- 1. Middle-click any Questie quest icon (pick up "!", turn in "?", objectives) to open Almanac
--    on that quest's chain (the same as middle-click on a missing-quest row).
-- 2. Hides Questie's "!" icons of quests below your level that the guide ahead doesn't need,
--    not even later in their chain. "Needed" is GuideAhead's answer (ns.Ahead.NeededLater): the
--    current guide from the current step on, every later guide of the group, and every quest in
--    the chain of those. Dungeon quests always stay. Nothing is hidden until the guides ahead are
--    read, so a needed quest never disappears while that runs. Setting: db.hideLowMap (nil = on).
--
-- How: Questie decides with each icon's own ShouldBeHidden method whether to hide it (FakeHide)
-- when it draws the icon and whenever its settings change. Every Questie icon frame gets that
-- method wrapped once: Questie's answer first, then ours, only for "!" icons. When our answer
-- changes (step, turn-in, level-up, setting), icons are hidden or shown again with Questie's
-- own FakeHide/FakeShow, out of combat. Questie's files are not changed; its icon frames are
-- named "QuestieFrame<n>" and found after each QuestieFramePool:GetFrame.

local _, AE = ...

AE:ModulePart("rxp", function(ns, mod)
    local M = {}
    ns.MapFilter = M

    local function Safe(fn, ...)
        local ok, problem = pcall(fn, ...)
        if not ok then AE.Note("rxp map filter", problem) end
        return ok
    end

    local function FilterOn()
        local db = ns.DB()
        return db ~= nil and db.hideLowMap ~= false
    end

    -- Answers -------------------------------------------------------------------------

    local hides = {} -- quest -> true/false, until Refresh

    -- Hide this quest's "!" icon?
    function M.Hides(id)
        if type(id) ~= "number" or not FilterOn() then return false end
        local A = ns.Ahead
        if not (A and A.Ready()) then return false end
        local answer = hides[id]
        if answer == nil then
            answer = false
            local level = ns.QuestField(id, "questLevel")
            local mine = UnitLevel("player") or 0
            if type(level) == "number" and level > 0 and level < mine
                and not ns.IsDungeonQuest(id) and not A.NeededLater(id) then
                answer = true
            end
            hides[id] = answer
        end
        return answer
    end

    local function OurHide(icon)
        local data = icon.data
        return type(data) == "table" and data.Type == "available" and M.Hides(data.Id) or false
    end

    -- Questie's icons ------------------------------------------------------------------

    local icons = {}  -- every Questie icon frame, wrapped
    local found = 0   -- QuestieFrame1..found are wrapped

    local function MiddleClick(icon, button)
        if button ~= "MiddleButton" then return end
        local data = icon.data
        if type(data) == "table" and data.Type ~= "manual" and type(data.Id) == "number" and data.Id > 0
            and ns.OpenAlmanacChain then
            if GameTooltip:IsOwned(icon) then GameTooltip:Hide() end
            Safe(ns.OpenAlmanacChain, data.Id)
        end
    end

    local function Wrap(icon)
        if type(icon) ~= "table" or icon.rxpMapFilter or type(icon.ShouldBeHidden) ~= "function" then return end
        icon.rxpMapFilter = true
        icons[#icons + 1] = icon
        local questie = icon.ShouldBeHidden
        icon.ShouldBeHidden = function(self, ...)
            local ok, ours = pcall(OurHide, self)
            ours = ok and ours or false
            self.rxpHidden = ours or nil -- we want it hidden: ours to show again once we don't
            return questie(self, ...) or ours
        end
        -- OnMouseUp comes for every mouse button; Questie's own clicks stay left-only.
        icon:HookScript("OnMouseUp", function(self, button) Safe(MiddleClick, self, button) end)
    end

    local function FindNew()
        while true do
            local icon = _G["QuestieFrame" .. (found + 1)]
            if type(icon) ~= "table" then return end
            found = found + 1
            Wrap(icon)
        end
    end

    -- Hide or show again what changed. Out of combat only (icons sit on the game's map).
    local pending = false
    local function Apply()
        if InCombatLockdown() then pending = true return end
        pending = false
        for _, icon in ipairs(icons) do
            local data = icon.data
            if type(data) == "table" and data.Type == "available" and type(icon.FakeHide) == "function" then
                if not icon.hidden then
                    if icon:ShouldBeHidden() then icon:FakeHide() end
                elseif icon.rxpHidden and not icon:ShouldBeHidden() then
                    icon:FakeShow()
                end
            end
        end
    end

    -- Answers may have changed: the step moved, a quest was turned in, the guides ahead finished
    -- reading (GuideAhead's Invalidate calls this), your level changed or the setting did.
    function M.Refresh()
        wipe(hides)
        Safe(Apply)
    end

    local function HookQuestie()
        if not QuestieLoader then return false end
        local ok, pool = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieFramePool")
        if not (ok and type(pool) == "table" and type(pool.GetFrame) == "function") then return false end
        hooksecurefunc(pool, "GetFrame", function() Safe(FindNew) end)
        Safe(FindNew)
        return true
    end

    -- Events ---------------------------------------------------------------------------

    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_LOGIN")
    ev:RegisterEvent("PLAYER_LEVEL_UP")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LOGIN" then
            -- Questie's frame pool exists once Questie loaded; hook it before it draws much.
            local tries = 0
            local function Start()
                tries = tries + 1
                if select(2, pcall(HookQuestie)) == true then
                    M.Refresh()
                elseif tries < 60 then
                    C_Timer.After(1, Start)
                end
            end
            Start()
        elseif event == "PLAYER_LEVEL_UP" then
            C_Timer.After(1, M.Refresh) -- UnitLevel catches up a moment later
        elseif event == "PLAYER_REGEN_ENABLED" then
            if pending then Safe(Apply) end
        end
    end)
end)
