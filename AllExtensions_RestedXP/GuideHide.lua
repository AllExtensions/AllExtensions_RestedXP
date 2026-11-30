-- RestedXP: hiding the addon. RestedXP Guides' own hide (settings.ToggleActive: its minimap
-- button, /rxp hide, "Show all Enabled Frames") hides its frames and nothing else. Seen in
-- v4.11.40: the pins and lines stay on the map and the minimap, and RXP.isHidden keeps its
-- old value until the next loading screen. The feature here finishes that hide. The command
-- shows or hides the addon, with a word for each state: RXP's own "show" and "hide" both flip.
--
-- Changes no file and no saved setting of RXP.

local ADDON, ns = ...
local M = AllExtensions:Module(ADDON)

local hooked = false

local function Settings()
    local settings = RXP and RXP.settings
    if settings and settings.profile and type(settings.ToggleActive) == "function" then return settings end
end

local function Hidden()
    local settings = Settings()
    return settings ~= nil and settings.profile.showEnabled == false
end

-- RXP's map generators (generatePins and generateLines in map.lua) return nothing for an
-- empty guide. With numMapPins at 0 they still draw the lines of the current step.
local function DrawMap(original, reset)
    local guide = RXP.currentGuide
    if not (reset and guide and Hidden()) then return original(reset) end
    local empty = guide.empty
    guide.empty = true
    local ok, problem = pcall(original, reset)
    guide.empty = empty
    if not ok then error(problem, 0) end
end

local function AfterToggle()
    local frame = RXP.RXPFrame
    -- RXP's own rule, from its PLAYER_ENTERING_WORLD.
    RXP.isHidden = (RXP.settings.profile.hideGuideWindow or not (frame and frame:IsShown())) and true or false
    if Hidden() then
        RXP.UpdateMap(true)
        return
    end
    -- The steps did not follow your progress while isHidden was set.
    if not RXP.isHidden and RXP.currentGuide and type(RXP.SetStep) == "function"
        and type(RXP.GetGuideProgress) == "function" then
        RXP.SetStep((RXP.GetGuideProgress()))
    end
    RXP.UpdateMap()
end

M:Feature({
    id = "full-hide",
    label = "Hide the guide's map pins and lines when you hide it",
    desc = "Removes pins and lines from the world map and pins from the minimap.",
    tip = "Left-click the RestedXP Guides minimap button or choose Hide from its menu. "
        .. "The \"Show all Enabled Frames\" setting and slash commands work too. "
        .. "Showing the guide again restores its pins and lines. Your pin settings stay the same.",
    perCharacter = true,
    start = function(f)
        f:OnLogin(function()
            if not (Settings() and type(RXP.UpdateMap) == "function") then return end
            f:Wrap(RXP, "UpdateMap", DrawMap)
            f:Hook(RXP.settings, "ToggleActive", AfterToggle)
            hooked = true
        end)
    end,
    on = function(f)
        f:OnLogin(function()
            if hooked and Hidden() then RXP.UpdateMap(true) end
        end)
    end,
    -- The wrap is cut off by now: RXP draws its pins again, as it does while hidden.
    off = function()
        if hooked and Hidden() then RXP.UpdateMap(true) end
    end,
})

M:Command({
    name = "guide",
    summary = "Show or hide RestedXP Guides",
    get = function() return not Hidden() end,
    set = function(on)
        local settings = Settings()
        if settings and on == Hidden() then settings.ToggleActive() end
    end,
})

ns.DeclareReset()
