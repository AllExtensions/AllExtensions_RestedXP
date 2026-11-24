-- RestedXP for Questie: two things on Questie's map and minimap icons.
--
-- 1. Hides Questie's "!" icons of quests below your level that the guide ahead doesn't need,
--    not even later in their chain. "Needed" is the module's answer (I.module.Ahead.NeededLater):
--    the current guide from the current step on, every later guide of the group, and every
--    quest in the chain of those. Dungeon quests always stay. Nothing is hidden until the
--    guides ahead are read, so a needed quest never disappears while that runs.
-- 2. Middle-click any Questie quest icon (pick up "!", turn in "?", objectives) to open that
--    quest's chain, when an integration that shows chains is on (the module's for Almanac).
--
-- How: Questie decides with each icon's own ShouldBeHidden method whether to hide it (FakeHide)
-- when it draws the icon and whenever its settings change. Every Questie icon frame gets that
-- method wrapped once: Questie's answer first, then ours, only for "!" icons. When our answer
-- changes (step, turn-in, level-up), icons are hidden or shown again with Questie's own
-- FakeHide/FakeShow, out of combat. Questie's files are not changed; its icon frames are named
-- "QuestieFrame<n>" and found after each QuestieFramePool:GetFrame.

local ADDON, ns = ...
local I = AllExtensions:Integration(ADDON)
local rxp = I.module
local QD = I:Job("questdata")

---------------------------------------------------------------------------------------------
-- Questie's icons
---------------------------------------------------------------------------------------------

local icons = {}  -- every Questie icon frame seen
local found = 0   -- QuestieFrame1..found are known
local onIcon = {} -- what the features below do with each icon

-- fn(icon) for every icon there is, and for each one that turns up later.
local function Each(fn)
    onIcon[#onIcon + 1] = fn
    for _, icon in ipairs(icons) do pcall(fn, icon) end
end

local function FindNew()
    while true do
        local icon = rawget(_G, "QuestieFrame" .. (found + 1))
        if type(icon) ~= "table" then return end
        found = found + 1
        icons[#icons + 1] = icon
        for _, fn in ipairs(onIcon) do pcall(fn, icon) end
    end
end

local poolHooked = {}
I:Feature({
    id = "icons",
    base = true,
    on = function(f)
        -- Questie's frame pool exists once Questie loaded; hook it before it draws much.
        ns.WhenQuestie(f, poolHooked, function()
            local pool = ns.Import("QuestieFramePool")
            if not (pool and type(pool.GetFrame) == "function") then return false end
            f:Hook(pool, "GetFrame", FindNew)
            FindNew()
            return true
        end)
    end,
})

---------------------------------------------------------------------------------------------
-- The filter
---------------------------------------------------------------------------------------------

local hides = {}      -- quest -> true/false, until Refresh
local pending = false -- an Apply that waits for the end of combat

-- Hide this quest's "!" icon?
local function Hides(id)
    if type(id) ~= "number" then return false end
    local ahead = rxp.Ahead
    if not ahead.Ready() then return false end
    local answer = hides[id]
    if answer == nil then
        answer = false
        local level = QD.Level(id)
        local mine = UnitLevel("player") or 0
        if type(level) == "number" and level > 0 and level < mine
            and not rxp.IsDungeonQuest(id) and not ahead.NeededLater(id) then
            answer = true
        end
        hides[id] = answer
    end
    return answer
end

local function OurHide(icon)
    local data = icon.data
    return type(data) == "table" and data.Type == "available" and Hides(data.Id) or false
end

-- Hide or show again what changed. Out of combat only (icons sit on the game's map).
local function Apply()
    if InCombatLockdown() then pending = true return end
    pending = false
    for _, icon in ipairs(icons) do
        local data = icon.data
        if type(data) == "table" and data.Type == "available" and type(icon.FakeHide) == "function"
            and type(icon.ShouldBeHidden) == "function" then
            if not icon.hidden then
                if icon:ShouldBeHidden() then icon:FakeHide() end
            elseif icon.rxpHidden and not icon:ShouldBeHidden() then
                icon:FakeShow()
            end
        end
    end
end

-- Answers may have changed: the step moved, a quest was turned in, the guides ahead finished
-- reading, or your level changed.
local function Refresh()
    wipe(hides)
    Apply()
end

I:Feature({
    id = "filter",
    label = "Hide lower-level quest icons",
    desc = "Hides Questie's \"!\" icons for lower-level quests the guide doesn't need later.",
    tip = "The filter covers the map and minimap. It leaves icons for dungeon quests and quests whose chains the guide needs later.",
    default = rxp.Legacy("questie-filter") ~= false,
    perCharacter = true,
    start = function(f)
        Each(function(icon)
            if type(icon.ShouldBeHidden) ~= "function" then return end
            f:Wrap(icon, "ShouldBeHidden", function(questie, self, ...)
                local ours = OurHide(self)
                self.rxpHidden = ours or nil -- we want it hidden: ours to show again once we don't
                return questie(self, ...) or ours
            end)
        end)
        f:Listen("ahead-changed", Refresh)
        f:Event("PLAYER_LEVEL_UP", function()
            f:After(1, Refresh) -- UnitLevel catches up a moment later
        end)
        f:Event("PLAYER_REGEN_ENABLED", function()
            if pending then Apply() end
        end)
    end,
    on = Refresh,
    -- Off: Questie's own answer counts again (the wrap steps aside). What we hid comes back
    -- now, or in combat the next time Questie draws it.
    off = function()
        wipe(hides)
        pending = false
        if InCombatLockdown() then return end
        for _, icon in ipairs(icons) do
            if icon.rxpHidden then
                icon.rxpHidden = nil
                if icon.hidden and type(icon.FakeShow) == "function" and not icon:ShouldBeHidden() then icon:FakeShow() end
            end
        end
    end,
})

---------------------------------------------------------------------------------------------
-- Middle-click
---------------------------------------------------------------------------------------------

local function MiddleClick(icon, button)
    local chain = rxp.Chain
    if button ~= "MiddleButton" or not chain then return end
    local data = icon.data
    if type(data) == "table" and data.Type ~= "manual" and type(data.Id) == "number" and data.Id > 0 then
        if GameTooltip:IsOwned(icon) then GameTooltip:Hide() end
        chain.Open(data.Id)
    end
end

I:Feature({
    id = "chain-click",
    label = "Quest chain on middle-click",
    desc = "Middle-click a Questie quest icon to open its chain in Almanac.",
    tip = "Turn on \"Quest chains in Almanac\" in the Almanac integration. If Almanac has no chain for the quest, it searches by quest name.",
    perCharacter = true,
    start = function(f)
        Each(function(icon)
            -- OnMouseUp comes for every mouse button; Questie's own clicks stay left-only.
            f:HookScript(icon, "OnMouseUp", MiddleClick)
        end)
    end,
    on = function() ns.chainClick = true end, -- Marks.lua adds the hint to Questie's tooltip
    off = function() ns.chainClick = false end,
})
