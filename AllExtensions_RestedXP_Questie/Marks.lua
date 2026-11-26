-- RestedXP for Questie: marks on Questie's quest icons, and in their tooltips, for quests a
-- later guide step still needs. The answers are the module's (I.module.Ahead).
--
--   Questie's map and minimap tooltips    RXP logo on needed quests; below, each quest's guide
--                                         and step or "Not in the guide ahead"
--   Questie's "!" icons, map and minimap  RXP badge on needed quests
--
-- It uses Questie's MapIconTooltip.ShowOnTooltip, the tooltip's npcAndObjectOrder/_Rebuild and
-- HBDPins' world map pins (pin.icon.data.Type/Id). If an update renames one of them, that one
-- mark stops showing; errors are kept quietly (/dump AllExtensions.errors).
--
-- Cost: badges are drawn when Questie places an icon, not by polling; a once-a-second sweep
-- only compares each icon with what it was drawn for.

local ADDON, ns = ...
local I = AllExtensions:Integration(ADDON)
local rxp = I.module
local Ahead = rxp.Ahead

local GREY = { 0.6, 0.6, 0.6 }

---------------------------------------------------------------------------------------------
-- Questie's map and minimap tooltips
---------------------------------------------------------------------------------------------
-- After Questie built the tooltip: put the logo on each needed quest's title and, at the bottom,
-- say for every quest in it where the guide uses it or that it does not. Questie redraws through
-- tooltip._Rebuild (Shift), so that is wrapped.

local tips -- the handle of the tooltip feature

local function DecorateMapTooltip(tooltip)
    if type(tooltip) ~= "table" then return end
    local order = tooltip.npcAndObjectOrder
    if type(order) ~= "table" or type(tooltip._Rebuild) ~= "function" then return end
    local list, seen = {}, {}
    for _, quests in pairs(order) do
        if type(quests) == "table" then
            for _, tip in pairs(quests) do
                if type(tip) == "table" and type(tip.questId) == "number" and type(tip.title) == "string" then
                    local status, ref = Ahead.Status(tip.questId)
                    if status == "need" and not tip.rxpAhead then
                        tip.title = Ahead.Icon(12) .. " " .. tip.title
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
    local chain = ns.chainClick and rxp.Chain -- MapFilter.lua: a middle-click opens the quest's chain
    if #list == 0 and not chain then return end
    -- Needed first, by where they come up; then the others by name.
    table.sort(list, function(a, b)
        if (a.ref ~= nil) ~= (b.ref ~= nil) then return a.ref ~= nil end
        if a.ref then return a.ref.rank < b.ref.rank end
        return rxp.QuestName(a.id) < rxp.QuestName(b.id)
    end)
    local wrapped = tips:Wrap(tooltip, "_Rebuild", function(rebuild, self, ...)
        rebuild(self, ...)
        self:AddLine(" ")
        for _, q in ipairs(list) do
            local name = rxp.LevelPrefix(q.id) .. rxp.QuestName(q.id)
            if q.status == "need" then
                self:AddDoubleLine(Ahead.Icon(12) .. " " .. name, Ahead.Where(q.ref), 1, 1, 1, 0.9, 0.9, 0.9)
                if q.ref.via then
                    self:AddLine("    Leads to " .. rxp.LevelName(q.ref.via), GREY[1], GREY[2], GREY[3])
                end
            else
                self:AddDoubleLine(Ahead.Icon(12, true) .. " " .. name, q.status == "no" and Ahead.NOT_USED or Ahead.READING,
                    0.75, 0.75, 0.75, GREY[1], GREY[2], GREY[3])
            end
        end
        if chain then self:AddLine(chain.hint, GREY[1], GREY[2], GREY[3]) end
    end)
    if not wrapped then return end -- this build has our lines already (a throttled show)
    -- Draw it again the way Questie does on a modifier key.
    local owner = tooltip:GetOwner()
    tooltip:Hide()
    tooltip:ClearLines()
    if owner then tooltip:SetOwner(owner, "ANCHOR_CURSOR") end
    tooltip:_Rebuild()
    tooltip:SetFrameStrata("TOOLTIP")
    tooltip:Show()
end

---------------------------------------------------------------------------------------------
-- Badges on Questie's "!" icons, world map and minimap
---------------------------------------------------------------------------------------------
-- Questie's icons are Questie's frames (not the game's), so a texture on them is fine. A badge is
-- decided when Questie places the icon (HBDPins Add*IconMap, the icon already has its data) and
-- again only when the answers change. It is anchored once, so it scales with the icon, and as
-- the icon's child it hides with it. Its alpha follows the icon's own texture alpha (Questie
-- fades minimap icons by distance) through a hook on that texture's SetVertexColor. A light
-- sweep (once a second) catches icons placed some other way; it is a compare per icon.

local HBDPins
local badges                                     -- the handle of the feature that draws them
local known = setmetatable({}, { __mode = "k" }) -- every Questie icon seen
local show = { map = false, minimap = false }    -- the two switches below
local generation = 1                             -- goes up when a badge may have to change

local function BadgeWanted(icon)
    local data = icon.data
    if not (data and data.Type == "available") then return false end
    if not show[icon.miniMapIcon and "minimap" or "map"] then return false end
    return Ahead.Lookup(data.Id) ~= nil
end

local function FollowAlpha(texture, _, _, _, a)
    local b = texture.rxpAheadBadge
    if b then b:SetAlpha(a or 1) end
end

local function BadgeIcon(icon)
    if type(icon) ~= "table" or not icon.texture then return end
    known[icon] = true
    if icon.rxpAheadGen == generation and icon.rxpAheadData == icon.data then return end
    icon.rxpAheadGen, icon.rxpAheadData = generation, icon.data
    local b = icon.rxpAheadBadge
    if not BadgeWanted(icon) then
        if b then b:Hide() end
        return
    end
    if not b then
        b = icon:CreateTexture(nil, "OVERLAY", nil, 7)
        b:SetTexture(Ahead.LOGO)
        -- The icon's lower right quarter, a little past its edge: scales with the icon.
        b:SetPoint("TOPLEFT", icon, "CENTER", 0, 0)
        b:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
        icon.rxpAheadBadge = b
        icon.texture.rxpAheadBadge = b
        badges:Hook(icon.texture, "SetVertexColor", FollowAlpha)
    end
    b:SetAlpha(icon.texture.a or 1)
    b:Show()
end

-- Every icon seen gets its badge decided again.
local function RebadgeAll()
    generation = generation + 1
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

---------------------------------------------------------------------------------------------
-- Features
---------------------------------------------------------------------------------------------

-- What both kinds of badge share. No switch of its own: the two below decide what is drawn.
local pinsHooked = {}
I:Feature({
    id = "badges",
    base = true,
    start = function(f)
        badges = f
        f:Listen("ahead-changed", RebadgeAll)
        f:Ticker(1, function()
            SweepBadges(WorldMapFrame and WorldMapFrame:IsVisible() or false)
        end)
    end,
    on = function(f)
        ns.WhenQuestie(f, pinsHooked, function()
            local pins = ns.Import("HBDPins")
            if not pins then return false end
            HBDPins = pins
            for _, name in ipairs({ "AddWorldMapIconMap", "AddMinimapIconMap" }) do
                if type(pins[name]) == "function" then
                    f:Hook(pins, name, function(_, ref, icon)
                        if ref == Questie then BadgeIcon(icon) end
                    end)
                end
            end
            return true
        end)
    end,
})

-- where: "map" or "minimap". old: what 1.0.0 saved for it, kept by the module until taken.
local function BadgeFeature(id, where, old, label, desc)
    I:Feature({
        id = id, label = label, desc = desc,
        default = rxp.Legacy(old) ~= false,
        perCharacter = true,
        on = function()
            show[where] = true
            RebadgeAll()
        end,
        off = function()
            show[where] = false
            RebadgeAll()
        end,
    })
end
BadgeFeature("map-marks", "map", "questie-map", "Mark map icons",
    "Shows the RXP mark on \"!\" map icons of quests the guide needs later.")
BadgeFeature("minimap-marks", "minimap", "questie-minimap", "Mark minimap icons",
    "Shows the RXP mark on \"!\" minimap icons of quests the guide needs later.")

local tipHooked = {}
I:Feature({
    id = "tooltips",
    label = "Show guide steps in icon tooltips",
    desc = "Adds guide steps to Questie tooltips for quests needed later.",
    default = rxp.Legacy("questie-tooltips") ~= false,
    perCharacter = true,
    start = function(f) tips = f end,
    on = function(f)
        ns.WhenQuestie(f, tipHooked, function()
            local tip = ns.Import("MapIconTooltip")
            if not (tip and type(tip.ShowOnTooltip) == "function") then return false end
            f:Hook(tip, "ShowOnTooltip", function(_, tooltip) DecorateMapTooltip(tooltip) end)
            return true
        end)
    end,
})
