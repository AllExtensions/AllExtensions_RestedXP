-- RestedXP for Questie: what the integration's files share, and Questie's quest tracker.
--
-- An integration reaches its module only through I.module, the table the module shares
-- (AllExtensions_RestedXP: the ends of QuestFocus.lua and GuideAhead.lua say what is in it).
-- It changes no file of Questie.

local ADDON, ns = ...
local I = AllExtensions:Integration(ADDON)
local rxp = I.module

function ns.Import(name)
    if not QuestieLoader then return nil end
    local ok, module = pcall(QuestieLoader.ImportModule, QuestieLoader, name)
    return ok and type(module) == "table" and module or nil
end

-- Questie's parts are there a moment after login. Tries until `hook` answers true, for two
-- minutes. Called from a feature's on(f): a feature that was off in between gets its hook
-- when it is turned on. `state` keeps one such try going at a time.
function ns.WhenQuestie(f, state, hook)
    if state.done then return end
    state.round = (state.round or 0) + 1
    local round, tries = state.round, 0
    local function try()
        if state.done or round ~= state.round then return end
        tries = tries + 1
        if select(2, pcall(hook)) == true then
            state.done = true
        elseif tries < 24 then
            f:After(5, try)
        end
    end
    f:OnLogin(try)
end

-- Questie's tracker keeps its own list of tracked quests beside the game's. The module's
-- quest tracker asks it, and hears when a quest is untracked there.
local tracker
local hooked = {}

I:Feature({
    id = "tracker",
    base = true,
    on = function(f)
        ns.WhenQuestie(f, hooked, function()
            tracker = ns.Import("QuestieTracker")
            if not tracker then return false end
            -- Questie's "Untrack" skips the game's call when the game's watch is already off.
            if tracker.UntrackQuestId then
                f:Hook(tracker, "UntrackQuestId", function(_, id) rxp.Tracker.ManualRemove(id) end)
            end
            return true
        end)
        rxp.Tracker.IsTracked = function(id)
            if tracker and tracker.IsTrackedByQuestie then return tracker.IsTrackedByQuestie(id) end
        end
    end,
    off = function() rxp.Tracker.IsTracked = nil end,
})
