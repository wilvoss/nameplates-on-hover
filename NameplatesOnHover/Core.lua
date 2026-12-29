local ADDON_NAME, ns = ...

-- What this add-on does: nameplates stay hidden until you hover over a unit, and
-- then its nameplate shows at the cursor (Card.lua draws that one). The ones over heads are the game's or
-- ForeverUI's: NOH hides and reveals them.

-- Unit categories, mirroring the standard WoW unit divisions.
ns.CATEGORIES = {
    { key = "friendlyPlayer", label = "Friendly Players" },
    { key = "friendlyPet",    label = "Friendly Pets & Minions" },
    { key = "friendlyNPC",    label = "Friendly NPCs" },
    { key = "neutralNPC",     label = "Neutral NPCs" },
    { key = "enemyPlayer",    label = "Enemy Players" },
    { key = "enemyPet",       label = "Enemy Pets & Minions" },
    { key = "enemyNPC",       label = "Enemy NPCs" },
}

-- Friends and family. These add to the unit types above: a group member shows even with
-- Friendly Players off. Each test is defined below, once the safe readers exist.
-- "party" is Party Members: your own group of five, in a party or in a raid (never the whole
-- raid). Until 2026-12-18 it was Group Members (your party or your whole raid), with a separate
-- Raid Subgroup ("raid") tied to it; the two were merged.
-- sparkle: the colour of the stars circling a member's plate (see ns.SparkleColors).
-- colorblind: the colour used instead while the game's Colorblind Mode is on, if its item-quality colours
-- can't be read (see ns.GlowColor): orange, white and blue, as magenta, green and blue run together for
-- red-green colour blindness.
ns.RELATIONSHIPS = {
    { key = "friends", label = "Friends",
      sparkle = { 1, 0.35, 1 },
      colorblind = { 1, 0.55, 0.1 } },
    { key = "guild",   label = "Guild",
      sparkle = { 0.3, 1, 0.4 },
      colorblind = { 0.95, 0.95, 0.95 } },
    { key = "party",   label = "Party",
      sparkle = { 0.15, 0.7, 1 },
      colorblind = { 0.25, 0.55, 1 } },
    -- npc: groups of NPCs, not people. They keep their colours in Colorblind Mode: the
    -- game's Colorblind Filter adjusts them.
    { key = "boss",    label = "Bosses", npc = true,
      sparkle = { 1, 0.15, 0.1 } },
    { key = "rare",    label = "Rares", npc = true,
      sparkle = { 1, 0.6, 0 } }, -- fluorescent orange
}

-- The game's Colorblind Mode is on. Its Colorblind Filter is ignored: that
-- already corrects colours across the whole screen.
local function ColorblindMode()
    local ok, mode = pcall(GetCVarBool, "colorblindMode")
    return ok and mode == true
end

-- With the colour-blind settings on, each group takes an item-quality colour, which players can
-- adjust in the game's Accessibility settings: Guild Uncommon, Friends Epic,
-- Party Rare. The colorblind sets above are the fallback if those colours can't be read.
local GLOW_QUALITY = { guild = 2, friends = 4, party = 3 } -- Enum.ItemQuality: 2 Uncommon, 3 Rare, 4 Epic

-- An item quality's colour as r, g, b (the player's adjusted one where the game has those), or nil.
local function QualityRGB(quality)
    local function Clean(r, g, b)
        if type(r) == "number" and type(g) == "number" and type(b) == "number" then return r, g, b end
    end
    local ok, r, g, b = pcall(function()
        if ColorManager and ColorManager.GetColorDataForItemQuality then
            local data = ColorManager.GetColorDataForItemQuality(quality)
            if data and data.color then return data.color:GetRGB() end
        end
    end)
    if ok and Clean(r, g, b) then return r, g, b end
    ok, r, g, b = pcall(function()
        if C_Item and C_Item.GetItemQualityColor then return C_Item.GetItemQualityColor(quality) end
        return GetItemQualityColor(quality)
    end)
    if ok and Clean(r, g, b) then return r, g, b end
    ok, r, g, b = pcall(function()
        local color = ITEM_QUALITY_COLORS[quality]
        return color.r, color.g, color.b
    end)
    if ok and Clean(r, g, b) then return r, g, b end
    return nil
end

-- Kept per quality and replaced only when its colour changes, so a glow (which compares colour
-- tables) notices a change but isn't repainted every check.
local qualityColors = {}
local function QualityColor(quality)
    local r, g, b = QualityRGB(quality)
    if not r then return nil end
    local color = qualityColors[quality]
    if not color or color[1] ~= r or color[2] ~= g or color[3] ~= b then
        color = { r, g, b }
        qualityColors[quality] = color
    end
    return color
end

-- A group's glow colour ({ r, g, b }), allowing for the game's colour-blind settings. Always one
-- of the same few tables, so a glow can tell when its colours change.
function ns.GlowColor(info)
    if not ColorblindMode() then return info.sparkle end
    local quality = GLOW_QUALITY[info.key]
    return (quality and QualityColor(quality)) or info.colorblind or info.sparkle
end

-- Modifier keys that can be required for hovering to show the plate.
ns.MODIFIERS = {
    { key = "CTRL",  label = "Control", isDown = IsControlKeyDown },
    { key = "SHIFT", label = "Shift", isDown = IsShiftKeyDown },
    { key = "ALT",   label = "Alt", isDown = IsAltKeyDown },
}
-- On a Mac, the keys its keyboard has: the game's Alt is Option there, and Command is one
-- more, which the game calls Meta. Saved under the same keys on both, and a ticked Command does nothing on a PC,
-- as it isn't in the list there.
if IsMacClient and IsMacClient() then
    ns.MODIFIERS[3].label = "Option"
    if IsMetaKeyDown then
        ns.MODIFIERS[4] = { key = "META", label = "Command", isDown = IsMetaKeyDown }
    end
end

-- Bumped when the meaning of saved settings changes, so old values are replaced.
local DB_VERSION = 4

ns.DEFAULTS = {
    version = DB_VERSION,
    enabled = true,
    -- Keys that must all be held for hovering to show the plate. None ticked: hover alone.
    modifiers = {
        SHIFT = false,
        CTRL = false,
        ALT = false,
        META = false, -- Command, on a Mac only
    },
    -- Ignored: the contexts in which NOH steps aside. None by default (someone installing NOH in a
    -- city would see nothing happen).
    disableInRaid = false,
    disableInDungeon = false,
    disableInCity = false,
    categories = {
        friendlyPlayer = true,
        friendlyPet = true,
        friendlyNPC = true,
        neutralNPC = true,
        enemyPlayer = true,
        enemyPet = true,
        enemyNPC = true,
    },
    -- Each type's combat icon. true: NOH works in combat for it. false: its units' nameplates show
    -- while they're fighting.
    combat = {
        friendlyPlayer = true,
        friendlyPet = true,
        friendlyNPC = true,
        neutralNPC = true,
        enemyPlayer = true,
        enemyPet = true,
        enemyNPC = true,
    },
    -- true: NOH sets how far away nameplates appear by place (/noh distance). false: left to the game.
    distanceByPlace = false,
    -- The game settings NOH has changed or leaves alone (see HOVER_SETTINGS).
    applied = false,
    turnedOn = {},
    distanceWas = {}, -- character GUID -> their own nameplate distance (the game saves it per character)
    playerDistanceWas = {}, -- and the one for players' nameplates
    leftOff = {},
    -- A person in "Groups" hovered in an "Ignored" place gets no plate: Ignored always wins
    -- (the People Win / Places Win choice was removed 2026-12-18).
    relationships = {
        party = true,
        guild = true,
        friends = true,
        boss = true,
        rare = true,
    },
    -- Always On and Hide Others: members of the ticked groups always show their nameplate, and other
    -- friendly players' (and their pets') are hidden until hovered.
    alwaysOn = false,
    guildName = true, -- your guild's name under its members' nameplates (on by default)
    -- Sparkles round the plates of a group's members, for groups with a sparkle colour.
    sparkles = {
        friends = true,
        guild = true,
        party = true,
        boss = true,
        rare = true,
    },
    -- The Glow box: how fast the sparkles go round (1 slow to 5 fast) and their look (a key in
    -- ns.SPARKLE_STYLES, Card.lua).
    sparkleSpeed = 3,
    sparkleIntensity = 5,
    sparkleSpeeds = {},      -- each look's own speed, by its key (falls back to sparkleSpeed)
    sparkleIntensities = {}, -- and its own intensity (falls back to sparkleIntensity)
    sparkleStyle = "dots", -- for friendly units (the groups of people)
    unitStyles = { boss = "dots", rare = "dots" }, -- and for the groups of NPCs, each its own
    -- The settings in their own window (Pop Out) instead of the Options window. Where the window
    -- sits and its size go in window = { point, relativePoint, x, y, width, height }.
    popout = false,
    -- I'd Hit That (HitThat.lua), the side of the nameplate it's on (LEFT, RIGHT, TOP or BOTTOM), and its
    -- look: LIGHT (the traffic light), STRAW (the straw target), ARCHER (the paper target) or DUCK.
    hitThat = false,
    hitThatSide = "LEFT",
    hitThatStyle = "LIGHT",
    settingsTab = "hover", -- the settings page's tab shown last (Options.lua, SETTINGS_TABS)
    -- The minimap button: where it sits round the map's edge (degrees, 0 = east, counter-
    -- clockwise) and whether /noh minimap has hidden it.
    minimap = {
        angle = 225,
        hide = false,
    },
    -- /noh tester: shows the Testers box in the CurseForge alphas (ns.IsTesterBuild).
    tester = false,
    -- The last few Lua errors from NOH's own files (only for testers: ns.IsTesterBuild), newest last,
    -- each { time = <unix time>, message = "<text>" }, for the Open Report text.
    testerErrors = {},
}

-- From the .toc, so the version lives in one place.
local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.VERSION = (getMetadata and getMetadata(ADDON_NAME, "Version")) or "?"

---------------------------------------------------------------------------
-- Tester builds (Channel.lua)
---------------------------------------------------------------------------

-- Tester and dev builds always show the Testers box on the settings page. The CurseForge zip shows it after
-- /noh tester (db.tester), and only while the version is an alpha, so the command stops working by itself in
-- the first beta. In any version it shows while testing alone, as Back to My Setup is in it: someone may
-- update in the middle of a test.
ns.CHANNEL = ns.CHANNEL or "release"
ns.TESTER_COMMAND = ns.CHANNEL == "release" and ns.VERSION:find("alpha", 1, true) ~= nil
function ns.IsTesterBuild()
    if ns.CHANNEL ~= "release" then return true end
    local saved = ns.db -- nil until the saved settings load
    if not saved then return false end
    return saved.testAlone ~= nil or (ns.TESTER_COMMAND and saved.tester == true)
end

-- Lua errors from NOH's own files, kept for the Open Report text (only for testers:
-- ns.IsTesterBuild). The game's error handler is wrapped, not replaced: every error still goes on to it.
-- An add-on that sets its own handler later (an error catcher) takes over, and then nothing is
-- kept here; that's fine, it has the errors.
local MAX_TESTER_ERRORS = 5
local pendingErrors = {} -- caught before the saved settings load
local function KeepError(message)
    local list = ns.db and ns.db.testerErrors or pendingErrors
    list[#list + 1] = { time = time(), message = message }
    while #list > MAX_TESTER_ERRORS do table.remove(list, 1) end
end
-- Called as this file loads in tester and dev builds, and once the saved settings have loaded in the others.
local function CatchErrors()
    if not (geterrorhandler and seterrorhandler) then return end
    local previous = geterrorhandler()
    seterrorhandler(function(message, ...)
        local text = tostring(message)
        if text:find("NameplatesOnHover", 1, true) then pcall(KeepError, text) end
        if previous then return previous(message, ...) end
    end)
end
if ns.IsTesterBuild() then CatchErrors() end
ns.KeepError = function(message) if ns.IsTesterBuild() then pcall(KeepError, message) end end
local function MovePendingErrors()
    for _, entry in ipairs(pendingErrors) do KeepError(entry.message) end
    pendingErrors = {}
end

-- Saved settings worth putting in a report: everything but the big recordings.
local REPORT_SKIP = { plateDump = true, testerErrors = true, window = true,
    distanceWas = true, playerDistanceWas = true, testAlone = true }
local function Describe(value, depth)
    if type(value) ~= "table" then return tostring(value) end
    if depth > 2 then return "{...}" end
    local keys = {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, k in ipairs(keys) do
        parts[#parts + 1] = tostring(k) .. "=" .. Describe(value[k], depth + 1)
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

-- The text testers copy into a message about a problem: what build, what client, which settings,
-- and the last errors.
function ns.ReportText()
    local lines = {}
    -- A line holding a value the game keeps secret can't be joined into the report, so it's
    -- replaced (the plate recording made some before 2026-12-18).
    local function Add(line)
        if ns.IsSecret(line) then line = "  (a line with a value the game keeps secret)" end
        lines[#lines + 1] = line
    end
    Add("Nameplates on Hover v" .. ns.VERSION .. " (" .. ns.CHANNEL
        .. (ns.BUILD and (" build " .. ns.BUILD) or "") .. ")")
    local okBuild, gameVersion, gameBuild, _, interface = pcall(GetBuildInfo)
    if okBuild then
        Add(("Game: %s (%s), interface %s, %s"):format(tostring(gameVersion), tostring(gameBuild),
            tostring(interface), tostring(GetLocale and GetLocale() or "?")))
    end
    local okFui, fuiVersion = false, nil
    if getMetadata then okFui, fuiVersion = pcall(getMetadata, "ForeverUI", "Version") end
    Add("ForeverUI: " .. ((okFui and type(fuiVersion) == "string") and ("v" .. fuiVersion) or "not found")
        .. (ns.ForeverUIPlatesOn and (", nameplates " .. (select(2, pcall(ns.ForeverUIPlatesOn)) == true
            and "on" or "off")) or ""))
    Add("Time: " .. date("%Y-%m-%d %H:%M:%S"))
    if ns.db then
        local keys = {}
        for k in pairs(ns.db) do if not REPORT_SKIP[k] then keys[#keys + 1] = k end end
        table.sort(keys)
        Add("")
        Add("Settings:")
        for _, k in ipairs(keys) do Add("  " .. k .. " = " .. Describe(ns.db[k], 1)) end
        local errors = ns.db.testerErrors
        Add("")
        if type(errors) == "table" and #errors > 0 then
            Add("Recent errors (newest last):")
            for _, entry in ipairs(errors) do
                Add("  [" .. date("%Y-%m-%d %H:%M", entry.time or 0) .. "] " .. tostring(entry.message))
            end
        else
            Add("Recent errors: none")
        end
        -- A plate recording (/noh dumpplate, dropped at the next login), when there is one, so a tester asked
        -- to make one only has to send the report.
        local recorded = ns.db.plateDump
        if type(recorded) == "table" and #recorded > 0 then
            Add("")
            Add("Plate recording:")
            for _, line in ipairs(recorded) do
                if ns.IsSecret(line) then Add(line) else Add("  " .. tostring(line)) end
            end
        end
    end
    local okSettings, gameSettings = pcall(ns.GameSettingsLine)
    if okSettings then
        Add("")
        Add("Game nameplate settings: " .. gameSettings)
    end
    local okHovers, hovers = pcall(ns.RecentHoverLines)
    if okHovers and #hovers > 0 then
        Add("")
        Add("Last units hovered (newest last):")
        for _, line in ipairs(hovers) do Add("  " .. line) end
    end
    local okScales, scales = pcall(ns.PlateScaleLines)
    if okScales then
        Add("")
        Add("Plate scales:")
        for _, line in ipairs(scales) do Add("  " .. line) end
    end
    return table.concat(lines, "\n")
end

local UPDATE_INTERVAL = 0.05
local PREFIX = "|cff66ccffNameplates on Hover:|r "
-- Every chat line goes through here: after the prefix, the first word always starts with a capital,
-- past any colour codes at the start.
function ns.Say(text)
    text = tostring(text)
    local i = 1
    while true do
        local _, last = text:find("^|c%x%x%x%x%x%x%x%x", i)
        if not last then _, last = text:find("^|r", i) end
        if not last then break end
        i = last + 1
    end
    print(PREFIX .. text:sub(1, i - 1) .. text:sub(i, i):upper() .. text:sub(i + 1))
end

local db

---------------------------------------------------------------------------
-- Reading unit info safely
---------------------------------------------------------------------------

-- Forever can return "secret" values that throw when tested. Ask first, then test.
function ns.IsSecret(value)
    if not issecretvalue then return false end
    local ok, secret = pcall(issecretvalue, value)
    return not ok or secret == true
end
local IsSecret = ns.IsSecret

local function Bool(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok or IsSecret(value) then return nil end
    return value and true or false
end
ns.Bool = Bool

local function ClassifyUnit(unit)
    if Bool(UnitExists, unit) ~= true then return false end
    if Bool(UnitIsUnit, unit, "player") then
        return "self"
    end
    local isPlayer = Bool(UnitIsPlayer, unit)
    if isPlayer == nil then return false end
    local isPet = not isPlayer and Bool(UnitPlayerControlled, unit)
    local isFriend = Bool(UnitIsFriend, "player", unit)
    if isFriend == nil then return false end
    if isFriend then
        return isPlayer and "friendlyPlayer" or isPet and "friendlyPet" or "friendlyNPC"
    end
    if isPlayer then return "enemyPlayer" end
    if isPet then return "enemyPet" end
    local ok, reaction = pcall(UnitReaction, unit, "player")
    if ok and not IsSecret(reaction) and reaction == 4 then
        return "neutralNPC"
    end
    return "enemyNPC"
end

-- false when the game won't say (e.g. some units in a group).
local function SafeClassify(unit)
    local ok, category = pcall(ClassifyUnit, unit)
    return ok and category or false
end
-- Every ticked modifier key is held (true when none are ticked).
local function IsModifierHeld()
    for _, info in ipairs(ns.MODIFIERS) do
        if db.modifiers[info.key] and not info.isDown() then
            return false
        end
    end
    return true
end

-- The major cities, by the game's map and area numbers. Inns and smaller towns don't count.
local InCity
do
local CITY_MAPS = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }
local CITY_AREAS = {
    1519, -- Stormwind City
    1537, -- Ironforge
    1657, -- Darnassus
    1637, -- Orgrimmar
    1638, -- Thunder Bluff
    1497, -- Undercity
}
local cityNames -- the areas' names in the game's language -> true
local cityAnswer, cityAskedAt -- asked several times a frame, so the answer is kept for that frame

local function LookUpCity()
    local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
    if ok and map and not IsSecret(map) and CITY_MAPS[map] then return true end
    -- The map can be the zone round the city near its edges, so the zone's name counts as well.
    if not cityNames then
        cityNames = {}
        for _, area in ipairs(CITY_AREAS) do
            local okName, name = pcall(C_Map.GetAreaInfo, area)
            if okName and type(name) == "string" and not IsSecret(name) then cityNames[name] = true end
        end
    end
    local zone = GetRealZoneText()
    return type(zone) == "string" and not IsSecret(zone) and cityNames[zone] == true
end

function InCity()
    if cityAskedAt ~= GetTime() then cityAnswer, cityAskedAt = LookUpCity(), GetTime() end
    return cityAnswer
end
end

-- Whether the add-on applies right now, given where the player is and what they are doing.
local function IsActive()
    if not db or not db.enabled then return false end
    if db.disableInRaid or db.disableInDungeon then
        local _, instanceType = IsInInstance()
        if db.disableInRaid and instanceType == "raid" then return false end
        if db.disableInDungeon and instanceType == "party" then return false end
    end
    if db.disableInCity and InCity() then return false end
    return true
end

-- Why NOH isn't working right now, for the settings page and the minimap button: "off" while
-- it's turned off, "raid", "dungeon" or "city" while it steps aside in an Ignored place, nil while working.
function ns.SteppingAside()
    if not db then return nil end
    if not db.enabled then return "off" end
    if IsActive() then return nil end
    local _, instanceType = IsInInstance()
    if db.disableInRaid and instanceType == "raid" then return "raid" end
    if db.disableInDungeon and instanceType == "party" then return "dungeon" end
    return "city"
end

-- The red of the lines saying NOH is stepping aside in an Ignored place, or that the game is at its nameplate
-- limit: light enough to read on the dark page, dark enough not to look pink.
ns.WARNING_RED = { 0.91, 0.34, 0.29 }
ns.WARNING_RED_CODE = "|cffe8574a"

-- The sentence for ns.SteppingAside(), or nil while NOH is working.
function ns.SteppingAsideText()
    local why = ns.SteppingAside()
    if why == "off" then
        return "Nameplates on Hover is turned off. Right-click the minimap button or type /noh on to turn it back on."
    end
    if not why then return nil end
    local place = why == "raid" and "a raid" or why == "dungeon" and "a dungeon" or "a city"
    return "You're in " .. place .. ", which is ticked under Ignored In, so Nameplates on Hover is stepping aside."
end

-- The mouse is on a unit in the 3D world (or on a nameplate there), not on a unit frame,
-- raid frame or other piece of the interface, which already shows that unit.
local function MouseFocus()
    if not GetMouseFoci then return GetMouseFocus and GetMouseFocus() end
    local foci = GetMouseFoci()
    return foci and foci[1]
end
local function MouseOverWorld()
    local focus = MouseFocus()
    if not focus or focus == WorldFrame then return true end
    for _ = 1, 20 do
        if focus.IsForbidden and focus:IsForbidden() then return true end -- protected nameplates
        if focus == WorldFrame then return true end
        if focus == UIParent then return false end
        local ok, parent = pcall(focus.GetParent, focus)
        if not ok or not parent then return false end
        focus = parent
    end
    return false
end

-- For /noh debug: the frame under the mouse and its parents, e.g. "WorldFrame" or
-- "SomeFrame < UIParent".
function ns.DescribeMouseFocus()
    local focus = MouseFocus()
    local names = {}
    for _ = 1, 6 do
        if not focus then break end
        if focus.IsForbidden and focus:IsForbidden() then
            names[#names + 1] = "(protected frame)"
            break
        end
        local ok, frameName = pcall(focus.GetDebugName or focus.GetName, focus)
        names[#names + 1] = ok and frameName or "?"
        local okParent, parent = pcall(focus.GetParent, focus)
        focus = okParent and parent or nil
    end
    return #names > 0 and table.concat(names, " < ") or "nothing"
end

-- A plain string from a value that may be secret, or nil.
local function PlainString(value)
    if type(value) == "string" and not IsSecret(value) then return value end
end

local IsGameFriend
do
local function LookUpFriend(guid)
    if C_FriendList and C_FriendList.IsFriend and Bool(C_FriendList.IsFriend, guid) then
        return true
    end
    if C_BattleNet and C_BattleNet.GetAccountInfoByGUID then
        local okInfo, info = pcall(C_BattleNet.GetAccountInfoByGUID, guid)
        if okInfo and type(info) == "table" and not IsSecret(info.isFriend) and info.isFriend then
            return true
        end
    end
    return false
end

-- Asked ten times a second for every player on screen, so answers are kept for a moment.
local FRIENDS_KEPT = 1 -- seconds
local friendAnswers, friendsAskedAt = {}, 0 -- GUID -> whether they're a friend
function IsGameFriend(unit)
    if Bool(UnitIsPlayer, unit) ~= true then return false end
    local ok, guid = pcall(UnitGUID, unit)
    guid = ok and PlainString(guid)
    if not guid then return false end
    if GetTime() - friendsAskedAt >= FRIENDS_KEPT then friendAnswers, friendsAskedAt = {}, GetTime() end
    if friendAnswers[guid] == nil then friendAnswers[guid] = LookUpFriend(guid) end
    return friendAnswers[guid]
end
end

local RELATIONSHIP_TESTS = {
    -- Party Members: the party1-4 units are always your own group of five, in a raid too. Outside
    -- a raid UnitInParty (what Group Members used) counts as well; in a raid it would take in
    -- the whole raid.
    party = function(unit)
        if Bool(IsInGroup) == false then return false end
        for i = 1, 4 do
            if Bool(UnitIsUnit, unit, "party" .. i) == true then return true end
        end
        -- In a raid, the same by the game's own word for it: unlike the test above, it isn't kept secret for a
        -- nameplate's unit.
        if Bool(IsInRaid) == true then return Bool(UnitInSubgroup, unit) == true end
        return Bool(UnitInParty, unit) == true
    end,
    guild = function(unit) return Bool(UnitIsInMyGuild, unit) == true end,
    friends = IsGameFriend,
    -- Bosses: world bosses, a boss frame's unit (boss1-5) and NPCs at boss level (shown as ??). Not players:
    -- one far above you is at ?? too. What the game keeps secret counts as no.
    boss = function(unit)
        if Bool(UnitIsPlayer, unit) ~= false then return false end
        if UnitIsBossMob and Bool(UnitIsBossMob, unit) == true then return true end
        local ok, class = pcall(UnitClassification, unit)
        if ok and PlainString(class) == "worldboss" then return true end
        local okLevel, level = pcall(UnitLevel, unit)
        if okLevel and not IsSecret(level) and level == -1 then return true end
        for i = 1, 5 do
            if Bool(UnitIsUnit, unit, "boss" .. i) == true then return true end
        end
        return false
    end,
    -- Rares: rare and rare elite NPCs.
    rare = function(unit)
        if Bool(UnitIsPlayer, unit) ~= false then return false end
        local ok, class = pcall(UnitClassification, unit)
        class = ok and PlainString(class)
        return class == "rare" or class == "rareelite"
    end,
}

-- /noh glow: a few random friendly players whose plates are on screen sparkle as group members would,
-- in the settings page preview's colours, to try the look out.
-- Until it's turned off nobody else counts as in a group, so over heads exactly the number asked for glow. At
-- the cursor every unit glows (see ns.SparkleColors). Not saved.
local testSparkle = false
local testPlates = {} -- plate -> true for the ones picked (see PickTestPlates)

local function IsTestUnit(unit)
    if not testSparkle then return false end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    return ok and plate and testPlates[plate] or false
end

local RELATIONSHIP_BY_KEY = {}
for _, info in ipairs(ns.RELATIONSHIPS) do RELATIONSHIP_BY_KEY[info.key] = info end

-- The order the sparkles were switched on (group keys, earliest first), kept in db.sparkleOrder:
-- the colours take turns round the ring in this order. Tidied
-- so it holds exactly the groups whose sparkle is on; any missing (an old save, the defaults) go
-- on the end in the settings page's order.
local function TidySparkleOrder()
    local order = type(db.sparkleOrder) == "table" and db.sparkleOrder or {}
    local tidy, seen = {}, {}
    for _, key in ipairs(order) do
        if db.sparkles[key] and not seen[key] then
            seen[key] = true
            tidy[#tidy + 1] = key
        end
    end
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if info.sparkle and db.sparkles[info.key] and not seen[info.key] then
            tidy[#tidy + 1] = info.key
        end
    end
    db.sparkleOrder = tidy
end

-- Each kind of unit has its own glow look (ns.PREVIEW_UNITS: "friendly", "boss", "rare"):
-- friendly units db.sparkleStyle, the groups of NPCs db.unitStyles. Speed and Intensity stay
-- the look's own, whichever kind uses it.
function ns.GlowStyleFor(kind)
    local styles = type(db.unitStyles) == "table" and db.unitStyles or {}
    return (kind ~= "friendly" and styles[kind]) or db.sparkleStyle
end
function ns.SetGlowStyle(kind, key)
    if kind == "boss" or kind == "rare" then
        if type(db.unitStyles) ~= "table" then db.unitStyles = {} end
        db.unitStyles[kind] = key
    else
        db.sparkleStyle = key
    end
end
-- The kind of unit a glow's colours are for: a boss's or a rare's if they include that group's (a rare boss
-- counts as a boss), else friendly. GlowColor hands out the same tables each time, so they're compared as such.
function ns.GlowKind(colors)
    if type(colors) ~= "table" then return "friendly" end
    local kind = "friendly"
    for _, color in ipairs(colors) do
        if color == RELATIONSHIP_BY_KEY.boss.sparkle then return "boss" end
        if color == RELATIONSHIP_BY_KEY.rare.sparkle then kind = "rare" end
    end
    return kind
end

-- Switches a group's sparkle on (to the outside) or off. Used by the settings page.
function ns.SetSparkle(key, on)
    db.sparkles[key] = on and true or false
    if type(db.sparkleOrder) == "table" then
        for i = #db.sparkleOrder, 1, -1 do
            if db.sparkleOrder[i] == key then table.remove(db.sparkleOrder, i) end
        end
        if on then db.sparkleOrder[#db.sparkleOrder + 1] = key end
    end
    TidySparkleOrder()
end

-- The sparkle colours for this unit's plate, as a list, or nil: one for each group it is in that
-- is ticked and has its sparkle on, in the order the sparkles were switched on. They share the
-- ring of stars equally.
-- isMember: optional test (group key) to use in place of the usual ones; game plates pass one,
-- because the Party Members test (UnitIsUnit with party1-4) doesn't work on a plate's unit.

-- The colours the settings page's previews (and /noh glow) sparkle in, as a list, or nil (no
-- sparkle): the groups that are ticked and have their sparkle on, in the order the sparkles were
-- switched on (as a plate in all of them would show).
-- kind: only the groups for that kind of unit (the Glow tab's Unit menu, ns.PREVIEW_UNITS): "friendly" the
-- groups of people (also /noh glow, whose picks are friendly players), "boss" or "rare" that group.
-- nil: every group.
function ns.PreviewSparkleColors(kind)
    if not db then return nil end
    if type(db.sparkleOrder) ~= "table" then TidySparkleOrder() end
    local colors = {}
    for _, key in ipairs(db.sparkleOrder) do
        local info = RELATIONSHIP_BY_KEY[key]
        if info and info.sparkle and db.relationships[key] and db.sparkles[key]
            and (kind == nil or (kind == "friendly" and not info.npc) or kind == key) then
            colors[#colors + 1] = ns.GlowColor(info)
        end
    end
    return #colors > 0 and colors or nil
end

function ns.SparkleColors(unit, isMember)
    if not db or not unit then return nil end
    if IsTestUnit(unit) then return ns.PreviewSparkleColors("friendly") end
    if testSparkle then
        if isMember then return nil end -- over heads only the test's picks glow, so their number is the one asked for
        -- At the cursor every unit does, picked or not: there's only ever one, and one too
        -- far away for a nameplate can't be picked. A boss or a rare in its own glow, if that's on.
        for _, key in ipairs({ "boss", "rare" }) do
            local colors = RELATIONSHIP_TESTS[key](unit) and ns.PreviewSparkleColors(key)
            if colors then return colors end
        end
        return ns.PreviewSparkleColors("friendly")
    end
    if type(db.sparkleOrder) ~= "table" then TidySparkleOrder() end
    local colors = {}
    for _, key in ipairs(db.sparkleOrder) do
        local info = RELATIONSHIP_BY_KEY[key]
        if info and info.sparkle and db.relationships[key] and db.sparkles[key] then
            local member
            if isMember then member = isMember(key) else member = RELATIONSHIP_TESTS[key](unit) end
            if member then colors[#colors + 1] = ns.GlowColor(info) end
        end
    end
    return #colors > 0 and colors or nil
end

-- How visible a plate must be for a glow to go round it. Faded ones still count (ForeverUI fades
-- non-targets to 60% and units out of range to 35%); one nearly invisible behind a wall doesn't.
local SHOWN_ALPHA = 0.25

-- plate -> its glow, for the game plates NOH is marking (see "Glows on game plates" below).
local sparkles = {}

-- After the mouse leaves a unit frame (the target frame, its buffs, a raid frame), the game
-- keeps that frame's unit as mouseover for a moment, so crossing the gap between two pieces of
-- the interface looks like hovering the unit in the world and the plate flashes. A mouseover
-- picked up over the interface is ignored until the game names a new one (UPDATE_MOUSEOVER_UNIT)
-- or the mouse has stayed on the world for STALE_MOUSEOVER_TIME.
local STALE_MOUSEOVER_TIME = 0.25
local mouseoverFromUI, worldSince = false, nil

local function MouseoverInWorld()
    if Bool(UnitExists, "mouseover") ~= true then
        mouseoverFromUI = false
        return false
    end
    if not MouseOverWorld() then
        mouseoverFromUI, worldSince = true, nil
        return false
    end
    if mouseoverFromUI then
        worldSince = worldSince or GetTime()
        if GetTime() - worldSince < STALE_MOUSEOVER_TIME then return false end
        mouseoverFromUI = false
    end
    return true
end

-- What the mouse is revealing right now, worked out by ns.Refresh and used by MarkPlate:
--   plate: the game's nameplate of the unit under the mouse in the world, or nil
--   reveal: hovering shows its nameplate, if it's hidden
--   groups: the ticked groups that unit is in (key -> true); their members' nameplates show too
--   atCursor: NOH draws its nameplate at the cursor (Card.lua), and hides the one over its head
--   signature: changes whenever any of that does
local NO_HOVER = { groups = {}, signature = "" }
local hover = NO_HOVER

-- For Open Report: how big each nameplate over a head is drawn while its unit is left alone,
-- hovered and selected, as shares of the normal interface scale. "game" is the game's own plate, "drawn"
-- the one you see (ForeverUI's, or the game's). Only read, never changed. Only for testers (ns.IsTesterBuild).
local sizesSeen = setmetatable({}, { __mode = "k" }) -- plate -> { state -> text }, new for each unit
local function ScaleOf(frame)
    local ok, share = pcall(function()
        local scale = frame:GetEffectiveScale()
        if IsSecret(scale) then return nil end
        return scale / UIParent:GetEffectiveScale()
    end)
    return ok and share and ("%.2f"):format(share) or "?"
end
local sizesError -- why measuring failed, for the report
local function NoteSize(plate, unit)
    if plate.IsForbidden and plate:IsForbidden() then return end
    local state = Bool(UnitIsUnit, unit, "target") == true and "selected"
        or Bool(UnitIsUnit, unit, "mouseover") == true and "hovered" or "left alone"
    local frame = rawget(plate, "UnitFrame")
    local forever = ns.ForeverUINameplates() and rawget(plate, "foreverPlate")
    local okSimple, simple = pcall(function() return frame:IsSimplified() end)
    if not okSimple or IsSecret(simple) then simple = "unknown" end
    sizesSeen[plate] = sizesSeen[plate] or {}
    sizesSeen[plate][state] = ("%s: game %s, drawn %s, simplified %s"):format(
        state, ScaleOf(plate), ScaleOf(forever or frame), tostring(simple))
end
local function NoteSizes()
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local unit = ns.PlateUnit(plate)
        if unit then NoteSize(plate, unit) end
    end
    -- Asked for by unit too, in case the game doesn't say whose a plate is.
    for _, unit in ipairs({ "mouseover", "target" }) do
        local plate = C_NamePlate.GetNamePlateForUnit(unit)
        if plate then NoteSize(plate, unit) end
    end
end
function ns.WatchPlateSizes()
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    watcher:SetScript("OnEvent", function(_, _, unit)
        local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
        if ok and plate then sizesSeen[plate] = nil end -- the game reuses plates for other units
    end)
    C_Timer.NewTicker(0.2, function()
        pcall(ns.NotePartyPlates)
        local ok, err = pcall(NoteSizes)
        if not ok then sizesError = tostring(err) end
    end)
end
if ns.IsTesterBuild() then ns.WatchPlateSizes() end

-- The last few units hovered in the world, for Open Report: whether the game had a nameplate for
-- each, and what became of it. Kept in memory only; players aren't named.
local recentHovers, HOVERS_KEPT = {}, 6
local function NoteHover(now)
    local function Ask(fn, ...)
        local ok, value = pcall(fn, ...)
        if not ok then return "error" end
        if IsSecret(value) then return "secret" end
        return value
    end
    local guid = Ask(UnitGUID, "mouseover")
    local entry = recentHovers[#recentHovers]
    if not entry or entry.guid ~= guid then
        for i = #recentHovers, 1, -1 do
            if recentHovers[i].guid == guid then table.remove(recentHovers, i) end
        end
        entry = { guid = guid }
        recentHovers[#recentHovers + 1] = entry
        if #recentHovers > HOVERS_KEPT then table.remove(recentHovers, 1) end
    end
    local target = Bool(UnitIsUnit, "mouseover", "target") == true
    local look = "none"
    if now.atCursor then entry.cursorSize = ("%.2f"):format(ns.Card.Scale("mouseover")) end
    if now.plate then
        entry.sizes = sizesSeen[now.plate] or entry.sizes
        local frame = rawget(now.plate, "UnitFrame")
        look = frame and ("shown %s, opacity %s"):format(tostring(Ask(frame.IsVisible, frame)),
            tostring(Ask(frame.GetEffectiveAlpha, frame))) or "no game frame"
    end
    -- What it was like before it was selected is the useful part, so that's kept apart.
    local quest = C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest
    entry[target and "selected" or "hovered"] = ("%s, %s %s%s: nameplate %s, hovering reveals it %s (%s); "
        .. "interactive %s, active quest %s, type ticked %s"):format(
        tostring(SafeClassify("mouseover") or "unknown type"), tostring(Ask(UnitClassification, "mouseover")),
        tostring(Ask(UnitCreatureType, "mouseover")), target and ", your target" or "",
        now.plate and "exists" or "doesn't exist", tostring(now.reveal == true),
        (now.atCursor and "drawn at the cursor; over its head: " or "") .. look,
        tostring(UnitIsInteractable and Ask(UnitIsInteractable, "mouseover")), tostring(quest and Ask(quest, "mouseover")),
        tostring(ns.HoverWanted(now)))
end

function ns.RecentHoverLines()
    local lines = {}
    if sizesError then lines[1] = "measuring sizes failed: " .. sizesError end
    for _, entry in ipairs(recentHovers) do
        if entry.hovered then lines[#lines + 1] = entry.hovered end
        if entry.selected then lines[#lines + 1] = entry.selected end
        if entry.cursorSize then lines[#lines + 1] = "    size at the cursor: " .. entry.cursorSize end
        for _, state in ipairs({ "left alone", "hovered", "selected" }) do
            local size = entry.sizes and entry.sizes[state]
            if size then lines[#lines + 1] = "    size " .. size end
        end
    end
    return lines
end

local function ReadHover()
    local inWorld = MouseoverInWorld() -- asked every time: it keeps track of the mouse
    if not inWorld or not IsActive() then return NO_HOVER end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, "mouseover")
    local now = { plate = ok and plate or nil, groups = {} }
    local parts = { tostring(now.plate) }
    -- A unit behind a wall keeps its name: hovering it doesn't bring its nameplate out.
    local walled = now.plate and ns.IsConcealed(now.plate) and ns.BehindWall(now.plate)
    if walled then parts[#parts + 1] = "walled" end
    if IsModifierHeld() and not walled then
        for _, info in ipairs(ns.RELATIONSHIPS) do
            if db.relationships[info.key] and RELATIONSHIP_TESTS[info.key]("mouseover") then
                now.groups[info.key] = true
                parts[#parts + 1] = info.key
            end
        end
        now.reveal = true -- every type: Reveal For only decides what's hidden until then
        parts[#parts + 1] = "reveal"
        now.atCursor = ns.BelongsAtCursor(now)
        if now.atCursor then parts[#parts + 1] = "cursor" end
    end
    now.signature = table.concat(parts, " ")
    pcall(NoteHover, now)
    return now
end

---------------------------------------------------------------------------
-- Updating
---------------------------------------------------------------------------

local cursorError -- told once
function ns.Refresh()
    if not db then return end
    if db.enabled then ns.ClearHighlight() end
    local now = ReadHover()
    local ok, err = true, nil
    if now.atCursor then ok, err = pcall(ns.Card.ShowFor, "mouseover") end -- every time: its health and cast change
    if not now.atCursor or not ok then ns.Card.Hide() end
    if not ok then
        now.atCursor = false -- then the one over its head shows instead
        if not cursorError then
            cursorError = true
            ns.KeepError("cursor nameplate: " .. tostring(err))
        end
    end
    local changed = now.signature ~= hover.signature
    hover = now
    if changed then ns.MarkPlates() end
end

-- Repaints the settings page once, at the end of this frame, however many settings changed in it
-- (Sync changes several at a time). Nothing happens while the page isn't open (RefreshPage).
function ns.RefreshOptionsSoon()
    if ns.refreshOptionsPending then return end
    ns.refreshOptionsPending = true
    C_Timer.After(0, function()
        ns.refreshOptionsPending = nil
        if ns.RefreshOptions then pcall(ns.RefreshOptions) end
    end)
end

-- The on/off switch: /noh toggle, the key binding, and the Enable checkbox all use this.
function ns.SetEnabled(on)
    db.enabled = on and true or false
    ns.SyncSettings() -- the game settings NOH turned on go off and on with it
    ns.Refresh()
    ns.MarkPlates() -- glows and hidden plates change at once
    if ns.RefreshOptions then ns.RefreshOptions() end
    if ns.RefreshMinimapButton then ns.RefreshMinimapButton() end
end

function NameplatesOnHover_Toggle()
    if not db then return end
    ns.SetEnabled(not db.enabled)
    ns.Say((db.enabled and "|cff66ff66on|r" or "|cffff6666off|r"))
end

-- /noh debug: what the add-on sees right now.
function ns.Debug()
    local okName, name = pcall(UnitName, "mouseover")
    local lines = {
        ("on: %s, active here: %s, modifier held: %s"):format(
            tostring(db.enabled), tostring(IsActive()), tostring(IsModifierHeld())),
        ("unit under the mouse: %s (%s), type: %s, in the world: %s"):format(
            tostring(Bool(UnitExists, "mouseover")), okName and not IsSecret(name) and tostring(name) or "?",
            tostring(SafeClassify("mouseover")), tostring(MouseOverWorld())),
        ("its nameplate exists: %s, hovering reveals it: %s, at the cursor: %s"):format(
            tostring(hover.plate ~= nil), tostring(hover.reveal == true), tostring(hover.atCursor == true)),
        "mouse is over: " .. ns.DescribeMouseFocus(),
        "ForeverUI tooltip: " .. ns.DescribeTooltip(),
        "your target: " .. ns.DescribeTargetGlow(),
        "glow layers: at the cursor, " .. ns.Card.GlowLayers() .. "; hovered, " .. ns.GlowLayersOf("mouseover")
            .. "; your target, " .. ns.GlowLayersOf("target") .. "; highest nameplate " .. ns.HighestPlateLevel(),
    }
    for _, line in ipairs(ns.DescribeFriendlyPlates()) do lines[#lines + 1] = line end
    for _, line in ipairs(lines) do ns.Say(line) end
end

---------------------------------------------------------------------------
-- ForeverUI's tooltip at the cursor
---------------------------------------------------------------------------

-- ForeverUI can put the game's tooltip at the cursor ("Where they show: At the cursor"). For a
-- unit in the world that lands on top of NOH's plate, so while NOH is on, that tooltip is
-- hidden. Unit frames, items, spells and the rest keep theirs, and so does the game's corner.
local function ForeverUITooltipAtCursor()
    local fui = rawget(_G, "ForeverUI")
    if type(fui) ~= "table" then return false end
    local isRunning = fui.ModuleRunning or fui.IsModuleEnabled
    if type(isRunning) ~= "function" then return false end
    local okRun, running = pcall(isRunning, "Tooltips")
    if not okRun or not running then return false end
    local modules = type(fui.db) == "table" and fui.db.modules
    local settings = type(modules) == "table" and modules.Tooltips
    return type(settings) == "table" and settings.anchor == "cursor"
end
ns.ForeverUITooltipAtCursor = ForeverUITooltipAtCursor -- the settings page explains it

-- Whether the tooltip is one to hide, and why (for /noh debug). It is for the unit under the
-- mouse in the 3D world: the game anchors those to UIParent, and ForeverUI keeps that owner
-- when it moves them to the cursor. The tooltip may not know its unit yet when it first
-- shows, so a unit under the mouse is enough.
local function TooltipVerdict(tooltip)
    if not (db and db.enabled) then return false, "left alone: NOH is off" end
    -- Stepping aside in an Ignored In place: ForeverUI's tooltip settings apply.
    if not IsActive() then return false, "left alone: NOH is stepping aside here" end
    if not ForeverUITooltipAtCursor() then return false, "left alone: ForeverUI's tooltips aren't at the cursor" end
    local okOwner, owner = pcall(tooltip.GetOwner, tooltip)
    if not okOwner or owner ~= UIParent then return false, "left alone: not a tooltip for the world" end
    local okUnit, _, unit = pcall(tooltip.GetUnit, tooltip)
    local hasUnit = okUnit and (IsSecret(unit) or unit ~= nil)
    if not hasUnit and Bool(UnitExists, "mouseover") ~= true then return false, "left alone: not for a unit" end
    if not MouseOverWorld() then return false, "left alone: the mouse isn't over the world" end
    return true, "hidden"
end

-- What NOH last decided about a world tooltip that was showing, for /noh debug.
local lastVerdict, lastVerdictTime

-- Hides ForeverUI's tooltip if it is one to hide. Called whenever it shows, whenever it is
-- filled with a unit, and from the polling loop: the game can refill a tooltip that is already
-- open (moving straight to another unit, or back onto one while its tooltip fades), and then
-- it never "shows", so no single moment catches every case.
local function CheckTooltip(tooltip)
    if tooltip ~= GameTooltip or not tooltip:IsShown() then return end
    local hide, reason = TooltipVerdict(tooltip)
    lastVerdict, lastVerdictTime = reason, GetTime()
    if hide then tooltip:Hide() end
end

-- /noh debug: what NOH last decided about ForeverUI's tooltip, and how long ago.
function ns.DescribeTooltip()
    if not lastVerdict then return "nothing checked yet" end
    return ("%s (%.1f s ago)"):format(lastVerdict, GetTime() - lastVerdictTime)
end

local function HookTooltip()
    -- Hooks rather than writing onto GameTooltip, to keep it free of taint.
    GameTooltip:HookScript("OnShow", CheckTooltip)
    local unitType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and unitType then
        pcall(TooltipDataProcessor.AddTooltipPostCall, unitType, CheckTooltip)
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = type(dst[k]) == "table" and dst[k] or {}
            CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

local function LoadSettings()
    local saved = NameplatesOnHoverDB or {}
    if saved.version ~= DB_VERSION then
        -- Settings from earlier versions that no longer exist.
        saved.showTarget, saved.manageCVars, saved.lastDebug = nil, nil, nil
        saved.version = DB_VERSION
    end
    -- A /noh dumpplate recording only needs to reach disk once; don't carry it around.
    saved.plateDump = nil
    -- /noh probe is gone (2026-12-19). Game settings one left switched on are still put back.
    saved.trackerRestore = saved.trackerRestore or saved.probeRestore
    saved.probeRestore, saved.probeResult = nil, nil
    -- Modifier-key overrides existed briefly; they are gone.
    saved.modifierShowsAll, saved.ignoreWithModifier = nil, nil
    -- The group line under the plate, and its setting, are gone.
    saved.showGroupLabels = nil
    -- Favourite glows, and their key bindings, are gone.
    saved.glowFavorites = nil
    -- The Glow tab's Compact and Configure views are gone: it has one, and an editor.
    saved.glowView = nil
    -- Which game settings NOH turned on used to be kept for one only. Friendly player nameplates count
    -- as NOH's while Always On is ticked: unticking it has always undone them.
    if type(saved.turnedOn) ~= "table" then
        saved.turnedOn = {}
        if saved.turnedOnShowAll then saved.turnedOn.nameplateShowAll = true end
        if saved.alwaysOn or saved.onlyGroups then saved.turnedOn.nameplateShowFriendlyPlayers = true end
    end
    saved.turnedOnShowAll = nil
    -- Until 2026-12-19 those were on exactly while NOH was.
    if saved.applied == nil then saved.applied = saved.enabled ~= false and next(saved.turnedOn) ~= nil end
    -- Ignored > Towns (anywhere resting) became Cities (the major ones).
    if saved.disableInCity == nil then saved.disableInCity = saved.disableInTown end
    saved.disableInTown = nil
    saved.disableInCombat = nil -- Ignored > Combat became a combat icon for each unit type
    -- One modifier key ("NONE", "SHIFT"...) became a set of them.
    if saved.modifier ~= nil then
        if type(saved.modifiers) ~= "table" then saved.modifiers = {} end
        if saved.modifier ~= "NONE" then saved.modifiers[saved.modifier] = true end
        saved.modifier = nil
    end
    -- Your own character was an option once; the game never reports it as hovered.
    if type(saved.categories) == "table" then saved.categories.self = nil end
    -- The first Always On (and the per-group reveal choices before it) changed the game's settings
    -- by itself. Today's is a new choice (alwaysOn), so the old one isn't carried over.
    if saved.onlyGroups then saved.alwaysOn = true end -- its name for part of 2026-12-19
    saved.onlyGroups = nil
    saved.revealAlways, saved.friendsMode, saved.revealModes = nil, nil, nil
    -- People Win / Places Win (Override Behavior) is gone: Ignored places always win.
    saved.peopleWin = nil
    saved.behindTrial = nil -- the counts of /noh behind, the trial I'd Hit That came from
    saved.experiments = nil -- the Testers box's Experimental Features, gone and never used
    -- Raid Subgroup ("raid") was merged into Party Members ("party") on 2026-12-18: Party
    -- Members is ticked if either was, and its sparkle is on if either one's was.
    for _, set in ipairs({ "relationships", "sparkles" }) do
        local values = saved[set]
        if type(values) == "table" then
            if values.raid then values.party = true end
            values.raid = nil
        end
    end
    if type(saved.sparkleOrder) == "table" then
        for i = #saved.sparkleOrder, 1, -1 do
            if saved.sparkleOrder[i] == "raid" then table.remove(saved.sparkleOrder, i) end
        end
    end
    NameplatesOnHoverDB = CopyDefaults(ns.DEFAULTS, saved)
    return NameplatesOnHoverDB
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("MODIFIER_STATE_CHANGED")
events:RegisterEvent("PLAYER_LOGIN") -- also on /reload: ns.SCALE
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_LOGOUT") -- also on /reload: ns.NoteLeftOff
events:RegisterEvent("CVAR_UPDATE") -- the colour-blind settings change the glow colours (ns.GlowColor)
-- The adjustable item-quality colours (used for the glows with colour-blind settings on); these
-- events may not exist on every client, so a failure to register is ignored.
pcall(events.RegisterEvent, events, "COLOR_OVERRIDE_UPDATED")
pcall(events.RegisterEvent, events, "COLOR_OVERRIDES_RESET")

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        events:UnregisterEvent("ADDON_LOADED")
        local ok, err = pcall(function()
            db = LoadSettings()
            ns.db = db
            if ns.CHANNEL == "release" and ns.IsTesterBuild() then -- the others started these as the file loaded
                CatchErrors()
                ns.WatchPlateSizes()
            end
            MovePendingErrors()
            TidySparkleOrder()
            ns.CheckRestorePoint()
            ns.CreateOptions()
            ns.CreateMinimapButton()
            HookTooltip()
            ns.RestoreOldSettings()
        end)
        if ok then
            ns.Say("|cff66ff66Loaded v" .. ns.VERSION .. "|r (" .. (db.enabled and "on" or "off")
                .. "). /noh for settings, /noh toggle to switch on or off.")
        else
            ns.Say("|cffff6666Failed to load v" .. ns.VERSION .. ":|r " .. tostring(err))
            if ns.IsTesterBuild() then pcall(KeepError, "load failed: " .. tostring(err)) end
        end
    elseif event == "COLOR_OVERRIDE_UPDATED" or event == "COLOR_OVERRIDES_RESET" then
        if db and ns.RefreshOptions then pcall(ns.RefreshOptions) end
    elseif event == "PLAYER_LOGIN" then
        -- Before there are nameplates, so the first names are meant to come out the right size straight away (set by
        -- the timer, they changed size a moment after a reload).
        if db then pcall(ns.SCALE.Update) end
    elseif event == "PLAYER_LOGOUT" then
        if db then pcall(ns.NoteLeftOff) pcall(ns.SCALE.PutBack) end
    elseif event == "CVAR_UPDATE" then
        -- Only the colour-blind and nameplate settings matter here: repaint the settings page (its sparkle
        -- buttons, and the Glow previews, which draw the plate as the game's settings say, at once);
        -- plates pick the new colours up on their next check.
        local name = type(arg1) == "string" and arg1:lower() or ""
        if (name:find("colorblind") or name:find("nameplate")) and db then ns.RefreshOptionsSoon() end
    else
        if event == "UPDATE_MOUSEOVER_UNIT" then mouseoverFromUI = false end
        if event == "PLAYER_ENTERING_WORLD" then
            ns.SettleSettings()
            -- A fresh login (arg1: isInitialLogin), not a reload or a loading screen: the crowd messages start
            -- over, so arriving in a crowd says so even within 5 minutes of the last.
            if arg1 == true and db then db.crowd, db.aside = nil, nil end -- and the Ignored In line too
        end
        if event == "PLAYER_REGEN_ENABLED" and db then
            ns.RestoreOldSettings()
            ns.SyncSettings()
        end
        ns.Refresh()
    end
end)

-- There is no event for the mouse leaving a unit, so poll while the game runs.
local elapsedSinceUpdate = 0
events:SetScript("OnUpdate", function(_, elapsed)
    elapsedSinceUpdate = elapsedSinceUpdate + elapsed
    if elapsedSinceUpdate >= UPDATE_INTERVAL then
        elapsedSinceUpdate = 0
        ns.Refresh()
        CheckTooltip(GameTooltip)
    end
end)

---------------------------------------------------------------------------
-- Recording the game's nameplate
---------------------------------------------------------------------------

-- /noh dumpplate: records how the game builds one of its own nameplates (frames, textures,
-- fonts, sizes, anchors) into NameplatesOnHoverDB.plateDump, written to disk on /reload. Used
-- to make the Blizzard-look hover plate match the real thing. Only reads; changes nothing.

local MAX_DEPTH = 5
local dumpFailures = 0 -- parts of the last recording that couldn't be read
local DumpPart

local function Safe(fn, ...)
    local ok, a, b, c, d, e = pcall(fn, ...)
    if ok then return a, b, c, d, e end
end

-- Any value as text for the recording. A secret value stays secret when turned into text, and a
-- secret line can't be joined into the report (or read at all), so secrets are written as "secret".
local function Str(value)
    if ns.IsSecret(value) then return "secret" end
    return tostring(value)
end

local function Num(value)
    if type(value) ~= "number" or ns.IsSecret(value) then return Str(value) end
    return ("%.2f"):format(value)
end

local function Name(object)
    if not object then return "nil" end
    return Str(Safe(object.GetDebugName, object) or Safe(object.GetName, object) or object)
end

local function Points(region)
    local out = {}
    -- The game keeps some plates' anchor count secret; a secret can't be a loop limit.
    local count = Safe(region.GetNumPoints, region)
    if type(count) ~= "number" or ns.IsSecret(count) then return "(anchors secret)" end
    for i = 1, count do
        local point, relativeTo, relativePoint, x, y = Safe(region.GetPoint, region, i)
        out[#out + 1] = ("%s>%s:%s(%s,%s)"):format(Str(point), Name(relativeTo),
            Str(relativePoint), Num(x), Num(y))
    end
    return table.concat(out, " ")
end

-- The names a frame gives its children and regions (its parentKeys), so the dump says
-- "healthBar" rather than just "a StatusBar".
local function KeysOf(frame)
    local keys = {}
    for key, value in pairs(frame) do
        if type(key) == "string" and type(value) == "table" and type(rawget(value, 0)) == "userdata" then
            keys[value] = key
        end
    end
    return keys
end

local function DumpRegion(lines, indent, key, region)
    local kind = Safe(region.GetObjectType, region) or "?"
    local base = ("%s%s [%s] shown=%s size=%sx%s layer=%s at %s"):format(indent, key or "-", kind,
        Str(Safe(region.IsShown, region)), Num(Safe(region.GetWidth, region)),
        Num(Safe(region.GetHeight, region)), Str(Safe(region.GetDrawLayer, region)), Points(region))
    if kind == "Texture" then
        local r, g, b, a = Safe(region.GetVertexColor, region)
        local l, t, rr, bb = Safe(region.GetTexCoord, region)
        base = base .. (" atlas=%s file=%s coords=%s,%s,%s,%s color=%s,%s,%s,%s blend=%s"):format(
            Str(Safe(region.GetAtlas, region)), Str(Safe(region.GetTexture, region)),
            Num(l), Num(t), Num(rr), Num(bb), Num(r), Num(g), Num(b), Num(a),
            Str(Safe(region.GetBlendMode, region)))
    elseif kind == "FontString" then
        local file, size, flags = Safe(region.GetFont, region)
        local r, g, b = Safe(region.GetTextColor, region)
        local text = Safe(region.GetText, region)
        base = base .. (" font=%s size=%s flags=%s color=%s,%s,%s fontObject=%s justify=%s text=%s"):format(
            Str(file), Num(size), Str(flags), Num(r), Num(g), Num(b),
            Name(Safe(region.GetFontObject, region)), Str(Safe(region.GetJustifyH, region)),
            ns.IsSecret(text) and "secret" or Str(text))
    end
    lines[#lines + 1] = base
end

-- One region or frame of the dump. A part that can't be read (a value the game keeps secret, say)
-- gets a line saying why instead of stopping the whole recording.
function DumpPart(lines, indent, dump, key, object, ...)
    local ok, err = pcall(dump, lines, indent, key, object, ...)
    if not ok then
        lines[#lines + 1] = ("%s%s (couldn't be read: %s)"):format(indent, Str(key or "-"), Str(err))
        dumpFailures = dumpFailures + 1
    end
end

local function DumpFrame(lines, indent, key, frame, depth)
    if Safe(frame.IsForbidden, frame) then
        lines[#lines + 1] = indent .. (key or "-") .. " (protected, can't be read)"
        return
    end
    local kind = Safe(frame.GetObjectType, frame) or "?"
    local line = ("%s%s [%s] %s shown=%s size=%sx%s scale=%s alpha=%s level=%s at %s"):format(indent,
        key or "-", kind, Name(frame), Str(Safe(frame.IsShown, frame)), Num(Safe(frame.GetWidth, frame)),
        Num(Safe(frame.GetHeight, frame)), Num(Safe(frame.GetScale, frame)), Num(Safe(frame.GetAlpha, frame)),
        Str(Safe(frame.GetFrameLevel, frame)), Points(frame))
    if kind == "StatusBar" then
        local texture = Safe(frame.GetStatusBarTexture, frame)
        local r, g, b = Safe(frame.GetStatusBarColor, frame)
        line = line .. (" barTexture=%s barAtlas=%s barColor=%s,%s,%s"):format(
            Str(texture and Safe(texture.GetTexture, texture)),
            Str(texture and Safe(texture.GetAtlas, texture)), Num(r), Num(g), Num(b))
    end
    lines[#lines + 1] = line
    if depth >= MAX_DEPTH then return end

    local okKeys, keys = pcall(KeysOf, frame)
    if not okKeys then keys = {} end
    local inner = indent .. "  "
    local okRegions, regions = pcall(function() return { frame:GetRegions() } end)
    for _, region in ipairs(okRegions and regions or {}) do
        DumpPart(lines, inner, DumpRegion, keys[region], region)
    end
    local okChildren, children = pcall(function() return { frame:GetChildren() } end)
    for _, child in ipairs(okChildren and children or {}) do
        DumpPart(lines, inner, DumpFrame, keys[child], child, depth + 1)
    end
end

-- Your target's plate if it has one, otherwise the first plate the game will let us read.
local function FindPlate()
    local plate = Safe(C_NamePlate.GetNamePlateForUnit, "target")
    if plate then return plate, "target" end
    for _, candidate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
        local frame = rawget(candidate, "UnitFrame")
        local unit = rawget(candidate, "namePlateUnitToken") or (frame and rawget(frame, "unit"))
        return candidate, unit or "player"
    end
end

function ns.DumpPlate()
    local plate, unit = FindPlate()
    if not plate then
        ns.Say("the game isn't drawing any nameplates right now, so there's nothing to read. Stand near"
            .. " a unit whose game nameplate is showing (an enemy usually works) and try again.")
        return
    end
    local okName, name = pcall(UnitName, unit)
    local lines = {
        date("%Y-%m-%d %H:%M:%S"),
        ("unit: %s (%s)"):format(unit, okName and not ns.IsSecret(name) and Str(name) or "?"),
        "UIParent scale: " .. Num(UIParent:GetEffectiveScale()),
    }
    dumpFailures = 0
    DumpPart(lines, "", DumpFrame, "nameplate", plate, 0)
    ns.db.plateDump = lines
    ns.Say(("recorded the nameplate of %s (%d lines%s). Open Report (/noh, Testers) includes it.")
        :format(okName and not ns.IsSecret(name) and Str(name) or unit, #lines,
            dumpFailures > 0 and (", " .. dumpFailures .. " parts couldn't be read") or ""))
end

---------------------------------------------------------------------------
-- The game settings NOH changes
---------------------------------------------------------------------------

local function ReadCVar(cvar)
    local ok, value = pcall(GetCVar, cvar)
    if ok and not IsSecret(value) then return value end
end

local function WriteCVar(cvar, value)
    local ok = pcall(SetCVar, cvar, value)
    return ok and ReadCVar(cvar) == value
end

-- Puts back the settings saved under db[key] before they were changed. They're saved in the DB
-- first, so a crash or a disconnect is undone on the next load. In combat the game refuses, so
-- it waits.
local function RestoreSaved(key)
    local saved = db and db[key]
    if type(saved) ~= "table" then return true end
    if InCombatLockdown() then return false end
    local done = true
    for cvar, value in pairs(saved) do
        if ReadCVar(cvar) == value or WriteCVar(cvar, value) then
            saved[cvar] = nil
        else
            done = false
        end
    end
    if done then db[key] = nil end
    return done
end

-- Until 2026-12-18 NOH switched Always Show Nameplates on for Groups, saving the player's own
-- values here, as /noh probe did until 2026-12-19. If either never got to put them back (a crash), this
-- does, once.
function ns.RestoreOldSettings() return RestoreSaved("trackerRestore") end

-- The game settings NOH's features need before there are nameplates to reveal, each with what needs
-- it: unit types under Reveal For, "group" (Group Focus), "hitThat" (I'd Hit That), or "any" of the types. sub: one of several that
-- together cover a type. minor: only for the game's minor units ("minus", such as many low-level
-- animals), so it being off doesn't mean the type is (ForeverUI turns it off). NOH turns them on by itself (Sync, below) and remembers which in
-- db.turnedOn, so it can put them back when it steps aside. Settings this client doesn't have read as
-- nil and are skipped.
local HOVER_SETTINGS = {
    { cvar = "nameplateShowAll", name = "Always Show Nameplates", any = true, group = true, npcGroup = true },
    { cvar = "nameplateShowFriendlyPlayers", name = "Friendly Player Nameplates", friendlyPlayer = true,
      friendlyPet = true, group = true },
    { cvar = "nameplateShowFriendlyPlayerPets", name = "nameplates for friendly pets and minions", friendlyPet = true, sub = true },
    { cvar = "nameplateShowFriendlyPlayerMinions", name = "nameplates for friendly pets and minions", friendlyPet = true, sub = true },
    { cvar = "nameplateShowFriendlyPlayerGuardians", name = "nameplates for friendly pets and minions", friendlyPet = true, sub = true },
    { cvar = "nameplateShowFriendlyNpcs", name = "nameplates for friendly NPCs", friendlyNPC = true },
    { cvar = "nameplateShowEnemies", name = "Enemy Unit Nameplate", neutralNPC = true, enemyPlayer = true,
      enemyPet = true, enemyNPC = true, npcGroup = true, hitThat = true },
    { cvar = "nameplateShowEnemyMinus", name = "nameplates for minor enemies", neutralNPC = true, enemyNPC = true, minor = true },
    { cvar = "nameplateShowEnemyPets", name = "nameplates for enemy pets and minions", enemyPet = true, sub = true },
    { cvar = "nameplateShowEnemyMinions", name = "nameplates for enemy pets and minions", enemyPet = true, sub = true },
    { cvar = "nameplateShowEnemyGuardians", name = "nameplates for enemy pets and minions", enemyPet = true, sub = true },
}

-- For Open Report: each setting's value now.
function ns.GameSettingsLine()
    local parts = {}
    for _, info in ipairs(HOVER_SETTINGS) do
        parts[#parts + 1] = info.cvar:gsub("^nameplateShow", "") .. " " .. tostring(ReadCVar(info.cvar))
    end
    for _, name in ipairs({ "FriendlyPlayerName", "FriendlyPetName", "EnemyPlayerName", "EnemyPetName", "NPC",
        "HostleNPC", "InteractiveNPC", "FriendlySpecialNPCName", "NonCombatCreatureName", "ForceHideMinus" }) do
        parts[#parts + 1] = "name " .. name .. " " .. tostring(ReadCVar("UnitName" .. name))
    end
    local _, instance = IsInInstance()
    parts[#parts + 1] = ("distance %s, players %s (in %s)"):format(tostring(ReadCVar("nameplateMaxDistance")),
        tostring(ReadCVar("nameplatePlayerMaxDistance")), InCity() and "a major city" or tostring(instance))
    parts[#parts + 1] = ns.PartyPlateLine()
    parts[#parts + 1] = Safe(ns.PartyTestLine) or "party test failed"
    parts[#parts + 1] = Safe(ns.CROWD.Describe) or "crowd check failed"
    return table.concat(parts, ", ")
end

-- npc: nil for any group, true for only the groups of NPCs, false for only the groups of people.
function ns.AnyGroupTicked(npc)
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if db.relationships[info.key] and (npc == nil or (info.npc or false) == npc) then return true end
    end
    return false
end

-- Whether the ticked groups need this game setting: groups of people need those marked group, groups of
-- NPCs those marked npcGroup.
function ns.GroupNeeds(info)
    return (info.group and ns.AnyGroupTicked(false)) or (info.npcGroup and ns.AnyGroupTicked(true)) or false
end

-- Always On only counts while a group is ticked (unticking the last one leaves it ticked: ns.SetGroup).
local function AlwaysOnWanted()
    return IsActive() and db.alwaysOn and ns.AnyGroupTicked()
end

-- db.applied: NOH has turned on what it needs since it last started working. Turning NOH off or an Ignored
--   context changes no game setting; turned off, this goes false so turning NOH on
--   again turns on what's missing.
-- db.leftOff: settings the player turned off; NOH leaves them until they tick the type again or click
--   Fix Now.
local SETTLE_TIME = 1    -- seconds after a loading screen before NOH touches or watches the settings:
                         -- the game may not know yet where you are, and ForeverUI writes its own
local settledAt          -- when that time is up; nil before the first loading screen ends
local checkAll = true    -- the next Sync turns on what's missing even if nothing else changed
local lastSettings = {}  -- each setting's value when last looked at
local toldRefused = {}

local function Settled()
    return settledAt ~= nil and GetTime() >= settledAt and not db.trackerRestore
end

-- Turns on those that wanted(info) picks and that are off, and remembers it did.
local function TurnOn(wanted)
    local refused = {}
    for _, info in ipairs(HOVER_SETTINGS) do
        if wanted(info) and not db.leftOff[info.cvar] and ReadCVar(info.cvar) == "0" then
            if WriteCVar(info.cvar, "1") then
                db.turnedOn[info.cvar] = true
            elseif not toldRefused[info.cvar] then
                toldRefused[info.cvar] = true
                refused[#refused + 1] = info.name
            end
        end
        lastSettings[info.cvar] = ReadCVar(info.cvar)
    end
    if #refused > 0 then
        ns.Say("|cffff6666the game didn't accept the change to " .. table.concat(refused, " and ")
            .. ".|r Try it in the game's own nameplate options.")
    end
end

-- Whether anything ticked needs the setting.
local function Needed(info)
    if ns.GroupNeeds(info) or (db.hitThat and info.hitThat) then return true end
    for _, category in ipairs(ns.CATEGORIES) do
        if db.categories[category.key] and (info.any or info[category.key]) then return true end
    end
    return false
end

-- Turns the settings NOH needs on when it starts working. Turned off or in an Ignored context it changes
-- nothing: NOH just doesn't work then. The game refuses
-- changes in combat, so then it waits; the timer below tries again.
local function Sync()
    if not Settled() or InCombatLockdown() then return end
    -- ForeverUI turns these on from its own rules at every login and reload, so the ones the player turned
    -- off are turned off again.
    if checkAll and db.enabled and ns.ForeverUINameplates() then
        for cvar in pairs(db.leftOff) do
            if ReadCVar(cvar) ~= "0" then WriteCVar(cvar, "0") end
            lastSettings[cvar] = ReadCVar(cvar)
        end
    end
    local want = IsActive()
    if not want and db.enabled then -- an Ignored context: the game's settings are left as they are
        checkAll = false
        return
    end
    if want == db.applied and not (want and checkAll) then
        checkAll = false
        return
    end
    checkAll = false
    db.applied = want
    if want then TurnOn(Needed) end
end

-- How far away nameplates appear, only while db.distanceByPlace is on (/noh distance; off by default): the game's default in major cities, dungeons and raids,
-- where the game's 40 nameplates run out, and the farthest everywhere else. The game has one setting for
-- players and one for everyone else. Turned off or in an Ignored context, NOH leaves them as they are. While ForeverUI draws
-- the nameplates, the one it sets itself is left alone; it doesn't know the one for players. Written only
-- when the place calls for a different one, so a change the player makes themselves lasts until then. Run
-- by the timer below.
local DISTANCE = {
    farthest = 100, -- the top of ForeverUI's slider
    ours = 100, -- from here up it's NOH's or ForeverUI's (the top of its slider), not the player's choice
    interval = 1,
    -- fallback: the game's default, if it won't say. kept: where the player's own is saved, by character.
    settings = {
        { cvar = "nameplateMaxDistance", fallback = 45, kept = "distanceWas", foreverUI = true },
        { cvar = "nameplatePlayerMaxDistance", fallback = 40, kept = "playerDistanceWas" },
    },
}
function DISTANCE.Default(info)
    local getDefault = (C_CVar and C_CVar.GetCVarDefault) or GetCVarDefault
    return tonumber(getDefault and Safe(getDefault, info.cvar)) or info.fallback
end

function DISTANCE.Restore()
    local me = PlainString(Safe(UnitGUID, "player"))
    for _, info in ipairs(DISTANCE.settings) do
        local was = me and db[info.kept][me]
        info.set = nil
        if was then
            db[info.kept][me] = nil
            local now = tonumber(ReadCVar(info.cvar))
            if now and (now >= DISTANCE.ours or now == DISTANCE.Default(info)) then
                pcall(SetCVar, info.cvar, tostring(was))
            end
        end
    end
end

function DISTANCE.Update()
    if GetTime() < (DISTANCE.nextCheck or 0) or not Settled() or InCombatLockdown() then return end
    DISTANCE.nextCheck = GetTime() + DISTANCE.interval
    local me = PlainString(Safe(UnitGUID, "player"))
    if not me then return end
    local foreverUI = ns.ForeverUIPlatesOn and Safe(ns.ForeverUIPlatesOn)
    if foreverUI then db.distanceWas[me] = nil end -- ForeverUI's to set, and to put back
    if not db.distanceByPlace then -- left to the game: the player's own put back, once, if NOH had changed it
        DISTANCE.Restore()
        return
    end
    if not IsActive() then return end -- turned off or an Ignored context: left as it is
    local _, instance = IsInInstance()
    local crowded = instance == "party" or instance == "raid" or InCity()
    for _, info in ipairs(DISTANCE.settings) do
        local now = tonumber(ReadCVar(info.cvar))
        local want = crowded and DISTANCE.Default(info) or DISTANCE.farthest
        if foreverUI and info.foreverUI then
            info.set = nil
        elseif now and want ~= info.set then
            -- Already that far: left over from ForeverUI, most likely, so the default counts as the
            -- player's.
            local kept = db[info.kept]
            kept[me] = kept[me] or (now < DISTANCE.ours and now or DISTANCE.Default(info))
            info.set = want
            if now ~= want then pcall(SetCVar, info.cvar, tostring(want)) end
        end
    end
end

-- /noh distance: distance by place on or off.
function ns.ToggleDistanceByPlace()
    db.distanceByPlace = not db.distanceByPlace
    for _, info in ipairs(DISTANCE.settings) do info.set = nil end
    DISTANCE.nextCheck = 0
    DISTANCE.Update()
    return db.distanceByPlace
end

-- Nameplates that shrink a hair with distance, so NOH can tell how far the camera is from a unit, which nothing else
-- gives add-ons: the game works a nameplate's scale out from the camera's distance (measured 2026-12-25, both sides of
-- an NPC, two zooms). Names over heads are sized by it (CameraYards in Card.lua). The biggest size stays
-- the player's own, reached at the camera; the smallest is SHRINK of it, at the farthest. A player whose own settings
-- already shrink them keeps those. The player's values are kept in db.scaleWas and put back when NOH is turned off and
-- at every logout and reload, so the game never saves NOH's. Ignored contexts leave them as they are.
ns.SCALE = { SHRINK = 0.98, MAX_TRIES = 5, tries = 0,
    cvars = { "nameplateMinScale", "nameplateMaxScaleDistance", "nameplateMinScaleDistance" } }
do
    local SCALE = ns.SCALE
    local function Same(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < 0.0005 end
    local function Ours(cvar) -- the value NOH gives it
        if cvar ~= "nameplateMinScale" then return 0 end
        local big = tonumber(ReadCVar("nameplateMaxScale"))
        return big and big * SCALE.SHRINK
    end

    -- False when some couldn't be put back yet. One the player has changed since stays as they set it.
    function SCALE.PutBack()
        local was = db and db.scaleWas
        if type(was) ~= "table" then return true end
        if InCombatLockdown() then return false end
        for cvar, value in pairs(was) do
            local wanted = tonumber(value)
            if Same(tonumber(ReadCVar(cvar)), Ours(cvar)) then pcall(SetCVar, cvar, value) end
            local now = tonumber(ReadCVar(cvar))
            if not wanted or Same(now, wanted) or not Same(now, Ours(cvar)) then was[cvar] = nil end
        end
        if next(was) then return false end
        db.scaleWas = nil
        return true
    end

    -- Run by the timer.
    function SCALE.Update()
        if InCombatLockdown() or (db.testAlone and db.testAlone.pending) then return end
        if not db.enabled then
            SCALE.tries = 0
            SCALE.PutBack()
            return
        end
        if not IsActive() or SCALE.tries >= SCALE.MAX_TRIES then return end
        local was, ours, known = db.scaleWas, true, true
        for _, cvar in ipairs(SCALE.cvars) do
            local now = tonumber(ReadCVar(cvar))
            if not now or not Ours(cvar) then return end -- this client doesn't have it
            if not Same(now, Ours(cvar)) then
                ours = false
                if type(was) ~= "table" or not Same(now, tonumber(was[cvar])) then known = false end
            end
        end
        if ours then return end
        if not known then -- the player's own, or changed since: their choice now
            db.scaleWas = nil
            if not Same(tonumber(ReadCVar("nameplateMinScale")), tonumber(ReadCVar("nameplateMaxScale"))) then return end
            was = {}
            for _, cvar in ipairs(SCALE.cvars) do was[cvar] = ReadCVar(cvar) end
            db.scaleWas = was
        end
        SCALE.tries = SCALE.tries + 1 -- so it can't go back and forth for ever with another add-on
        for _, cvar in ipairs(SCALE.cvars) do pcall(SetCVar, cvar, tostring(Ours(cvar))) end
        if ns.RereadScale then ns.RereadScale() end
    end
end

-- For Open Report: how far away the game really gives party members a nameplate, in yards. They're the
-- only units it tells add-ons the distance to.
-- Also the faintest the game has made a member's nameplate this session, to check it can tell NOH about walls.
local partyPlates = {}
function ns.PartyPlateLine()
    local why = not partyPlates.met and " (no party members this session)"
        or partyPlates.refused and not partyPlates.farthest and " (the game wouldn't give the distance)" or ""
    return ("party members in sight: farthest with a nameplate %s yards, nearest without one %s%s, faintest member %s"):format(
        tostring(partyPlates.farthest or "?"), tostring(partyPlates.without or "?"), why,
        tostring(partyPlates.faintest or "?"))
end
function ns.NotePartyPlates()
    for i = 1, 4 do
        local unit = "party" .. i
        local ok, squared, checked = pcall(UnitDistanceSquared, unit)
        if Bool(UnitExists, unit) == true then
            partyPlates.met = true
            if not ok or IsSecret(squared) or IsSecret(checked) or not checked then partyPlates.refused = true end
        end
        if ok and not IsSecret(squared) and not IsSecret(checked) and checked and Bool(UnitIsVisible, unit) == true then
            local yards = math.floor(math.sqrt(squared) + 0.5)
            if Safe(C_NamePlate.GetNamePlateForUnit, unit) then
                partyPlates.farthest = math.max(partyPlates.farthest or 0, yards)
            else
                partyPlates.without = math.min(partyPlates.without or math.huge, yards)
            end
        end
    end
end


-- The game has none of a type's nameplates on: the setting over all of them is off, or every one of
-- its sub-settings is.
local function TypeIsOff(key)
    local subs, subsOn = 0, 0
    for _, info in ipairs(HOVER_SETTINGS) do
        local value = info[key] and not info.minor and ReadCVar(info.cvar)
        if value and info.sub then
            subs = subs + 1
            if value ~= "0" then subsOn = subsOn + 1 end
        elseif value == "0" then
            return true
        end
    end
    return subs > 0 and subsOn == 0
end
-- For the settings page's asterisk on a ticked type whose nameplates are off in the game.
ns.TypeIsOff = TypeIsOff

-- A bulleted list, for tooltips.
function ns.Bullets(lines) return "• " .. table.concat(lines, "\n• ") end

local function List(names) -- "A", "A and B", "A, B and C"
    local count = #names
    return count > 1 and table.concat(names, ", ", 1, count - 1) .. " and " .. names[count] or names[1]
end

-- The ticked groups that need this game setting, by name.
local function GroupsNeeding(setting)
    local groups = {}
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if db.relationships[info.key] and (info.npc and setting.npcGroup or not info.npc and setting.group) then
            groups[#groups + 1] = info.label
        end
    end
    return groups
end

-- ", except for Friends, Guild and Party": the ticked groups whose members still show when hovered while the
-- setting over their type is off, or "". types: the keys of the types it's about. Pets are
-- never members, so they alone get none.
local function HoverExceptions(types)
    for _, info in ipairs(HOVER_SETTINGS) do
        for _, key in ipairs({ "friendlyPlayer", "neutralNPC", "enemyNPC" }) do
            if types[key] and info[key] and not info.minor then
                local groups = GroupsNeeding(info)
                if #groups > 0 then return ", except for " .. List(groups) end
            end
        end
    end
    return ""
end
function ns.HoverExceptions(key) return HoverExceptions({ [key] = true }) end

-- What one of the game's nameplate options being off stops NOH from doing, as text for the warning icon beside
-- it, or nil: it's on, nothing ticked needs it, or NOH isn't working here. Only what really
-- stops: hovering needs neither Always Show Nameplates (any) nor minor units' nameplates (minor), and pets and
-- minions only stop once all their options are off.
function ns.OptionProblem(cvar)
    if not db or not db.applied or not Settled() or not IsActive() or ReadCVar(cvar) ~= "0" then return nil end
    local setting
    for _, info in ipairs(HOVER_SETTINGS) do
        if info.cvar == cvar then setting = info end
    end
    if not setting or setting.minor then return nil end
    local groups, types, stopped, lines = GroupsNeeding(setting), {}, {}, {}
    if setting.any then
        -- Off, the game still makes nameplates in combat, and NOH's own at the cursor doesn't need one.
        return #groups > 0 and "While this is off, the game only shows nameplates in combat. Out of combat, Group Focus "
            .. "can't show nameplates over nearby " .. List(groups) .. ". Hovering doesn't need it." or nil
    end
    for _, info in ipairs(ns.CATEGORIES) do
        local stops = db.categories[info.key] and setting[info.key]
        if stops and setting.sub then
            for _, other in ipairs(HOVER_SETTINGS) do
                local value = other.sub and other[info.key] and ReadCVar(other.cvar)
                if value and value ~= "0" then stops = false end
            end
        end
        if stops then types[#types + 1], stopped[info.key] = info.label, true end
    end
    if #types > 0 then
        lines[#lines + 1] = "Hovering " .. List(types) .. " shows nothing" .. HoverExceptions(stopped) .. "."
    end
    if #groups > 0 then lines[#lines + 1] = "Group Focus can't show nameplates over nearby " .. List(groups) .. "." end
    if db.hitThat and setting.hitThat and ns.HitThatHasAbility() then lines[#lines + 1] = "I'd Hit That shows nothing." end
    if #lines == 1 then return "While this is off, " .. (lines[1]:gsub("^Hovering", "hovering")) end
    return #lines > 1 and "While this is off:\n" .. ns.Bullets(lines) or nil
end

-- What's missing that I'd Hit That needs, as text for the end of its section, or nil: nothing is, it's
-- off, or NOH isn't working here.
function ns.HitThatProblem()
    if not db or not db.hitThat or not db.applied or not Settled() or not IsActive() then return nil end
    local lines = {}
    for _, info in ipairs(HOVER_SETTINGS) do
        if info.hitThat and ReadCVar(info.cvar) == "0" then
            lines[#lines + 1] = "Enemy Unit Nameplate is turned off in the game's Options > Nameplates, so there's "
                .. "nowhere to show it. Turn it on there, or untick and tick Show the Target to have NOH turn it on."
        end
    end
    if not ns.HitThatHasAbility() then
        lines[#lines + 1] = "Your character doesn't know an ability that needs you behind the target, so nothing shows. "
            .. "Rogues have Backstab, Ambush and Garrote. Druids have Shred, Ravage and Pounce."
    end
    return #lines > 0 and table.concat(lines, "\n") or nil
end

-- Whether NOH draws the name over a unit whose nameplate it's hiding:
-- a nameplate takes the game's own name away, hidden or not, so without this the name seen far
-- off would vanish as the unit came near. Only where the type's nameplates are on in the game and the
-- game's Names settings would show this unit's name. Where they can't tell, no name.
do
local NAME_SETTINGS = { friendlyPlayer = "UnitNameFriendlyPlayerName", friendlyPet = "UnitNameFriendlyMinionName",
    enemyPlayer = "UnitNameEnemyPlayerName", enemyPet = "UnitNameEnemyMinionName" }
local CRITTER = 8 -- the game's number for that creature type
function ns.NameOverHidden(unit)
    local category = SafeClassify(unit)
    if not category or TypeIsOff(category) then return false end
    if NAME_SETTINGS[category] then return ReadCVar(NAME_SETTINGS[category]) == "1" end
    -- The rest are NPCs.
    if ReadCVar("UnitNameForceHideMinus") == "1" and PlainString(Safe(UnitClassification, unit)) == "minus" then
        return false
    end
    local ok, _, creature = pcall(UnitCreatureType, unit)
    if ok and not IsSecret(creature) and creature == CRITTER then
        return ReadCVar("UnitNameNonCombatCreatureName") == "1"
    end
    if ReadCVar("UnitNameNPC") == "1" then return true end
    if category == "enemyNPC" then return ReadCVar("UnitNameHostleNPC") == "1" end -- (the game's spelling)
    -- Which NPCs the Quest choice names, the game has no known way to ask.
    return ReadCVar("UnitNameInteractiveNPC") == "1" and Bool(UnitIsInteractable, unit) == true
end
end

-- Notices when the player (or another add-on) changes one of the settings during play: from then on
-- it's their choice, not NOH's. Reveal For stays as it is. Turned off, if Group Focus
-- needs it a chat message says so, once. Run by the timer, before Sync.
local function WatchSettings()
    if not Settled() or checkAll then return end
    local lost, flipped = {}, false
    for _, info in ipairs(HOVER_SETTINGS) do
        local cvar = info.cvar
        local value, last = ReadCVar(cvar), lastSettings[cvar]
        lastSettings[cvar] = value
        if value and last and (value == "0") ~= (last == "0") then
            ns.CROWD.NoteChange()
            db.turnedOn[cvar] = nil
            db.leftOff[cvar] = value == "0" or nil
            -- Reveal For stays as it is: the game's settings never change NOH's. A ticked type
            -- whose nameplates are off gets nothing at the cursor (ns.HoverWanted).
            flipped = true
            if value == "0" and IsActive() and ns.GroupNeeds(info) then lost[#lost + 1] = info.name end
        end
    end
    if flipped and ns.RefreshOptions then ns.RefreshOptions() end
    if #lost > 0 then
        ns.Say("|cffffd100the game's " .. table.concat(lost, " and ") .. (#lost > 1 and " are" or " is")
            .. " now off,|r so Group Focus can't show your groups' nameplates. To turn "
            .. (#lost > 1 and "them" or "it") .. " back on, type /noh and click Fix Now.")
    end
end

-- At logout and reload: every setting that's off, and that NOH didn't turn off and doesn't need, is the
-- player's choice, so it goes into db.leftOff. WatchSettings can miss a change, and ForeverUI turns these
-- on again at every login; Sync then turns them back off. Only while NOH is working, so a setting the
-- player had off before NOH was turned on still gets turned on when it is.
function ns.NoteLeftOff()
    if not Settled() or not db.applied or not IsActive() then return end
    for _, info in ipairs(HOVER_SETTINGS) do
        if ReadCVar(info.cvar) == "0" and not db.turnedOn[info.cvar] and not Needed(info) then
            db.leftOff[info.cvar] = true
        end
    end
end

-- What keeps Group Focus from working: the names of the settings it needs that are off. Empty while no
-- group is ticked, and while NOH has stepped aside (they're meant to be off then).
-- onlyAlwaysOn: only if Always On is ticked.
function ns.Conflicts(onlyAlwaysOn)
    local names = {}
    if not db or not db.applied or not Settled() or not IsActive() or not ns.AnyGroupTicked()
        or (onlyAlwaysOn and not db.alwaysOn) then
        return names
    end
    for _, info in ipairs(HOVER_SETTINGS) do
        if ns.GroupNeeds(info) and ReadCVar(info.cvar) == "0" then names[#names + 1] = info.name end
    end
    return names
end

-- ns.Conflicts as text, or nil if there are none: which groups can't show, and the settings that are off, as a
-- list if there are several (inline: always in the sentence). Hovering a member still shows theirs.
function ns.ConflictText(onlyAlwaysOn, inline)
    local names = ns.Conflicts(onlyAlwaysOn)
    if #names == 0 then return nil end
    local affected, groups, onlyShowAll = {}, {}, true
    for _, info in ipairs(HOVER_SETTINGS) do
        if ns.GroupNeeds(info) and ReadCVar(info.cvar) == "0" then
            if not info.any then onlyShowAll = false end
            for _, label in ipairs(GroupsNeeding(info)) do affected[label] = true end
        end
    end
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if affected[info.label] then groups[#groups + 1] = info.label end
    end
    -- With only Always Show Nameplates off, the game still makes them in combat.
    local text = "Group Focus can't show nameplates over nearby " .. List(groups)
        .. (onlyShowAll and " out of combat" or "") .. " while "
    if #names > 1 and not inline then return text .. "these are off in the game's options:\n" .. ns.Bullets(names) end
    return text .. List(names) .. (#names > 1 and " are" or " is") .. " off in the game's options."
end

-- The player asked for these after all, so NOH no longer leaves them off. Turned on now if NOH is
-- working; otherwise when it next does, or once combat (a key binding can ask during it) is over.
local function AskFor(wanted)
    db.trackerRestore = nil -- the player's new choice replaces anything still waiting to be put back
    for _, info in ipairs(HOVER_SETTINGS) do
        if wanted(info) then
            db.leftOff[info.cvar] = nil
            toldRefused[info.cvar] = nil
        end
    end
    if not db.applied or not IsActive() then return end
    if InCombatLockdown() then checkAll = true else TurnOn(wanted) end
end

local function GroupNeeds(info) return ns.GroupNeeds(info) end

-- The Fix Now button: turns on the game settings Group Focus needs. Reveal For was never unticked by
-- their going off, so there's nothing to tick again.
function ns.FixConflicts()
    if InCombatLockdown() then return end -- the page is locked then anyway
    AskFor(GroupNeeds)
    ns.MarkPlates()
end

-- A Reveal For checkbox. Ticking it turns the type's nameplates on in the game; unticking it leaves
-- the game's settings alone.
function ns.SetType(key, on)
    db.categories[key] = on and true or false
    ns.CROWD.NoteChange()
    if on then AskFor(function(info) return info.any or info[key] end) end
    ns.MarkPlates()
end

-- A type's combat icon. On: NOH works in combat for it.
function ns.SetCombat(key, on)
    db.combat[key] = on and true or false
    ns.CROWD.NoteChange()
    ns.MarkPlates()
end

-- The I'd Hit That checkbox. Ticking it turns enemies' nameplates on in the game; unticking it leaves them.
function ns.SetHitThat(on)
    db.hitThat = on and true or false
    if on then AskFor(function(info) return info.hitThat end) end
    ns.RefreshHitThat()
end

-- The Always On checkbox. Ticking it turns on the game settings it needs; unticking it leaves them.
function ns.SetAlwaysOn(on)
    db.alwaysOn = on and true or false
    ns.CROWD.NoteChange()
    if db.alwaysOn then AskFor(GroupNeeds) end
    ns.MarkPlates()
end

-- A group's checkbox. Unticking the last group leaves Always On as it is: it does
-- nothing while no group is ticked (AlwaysOnWanted) and works again with the next one, so ticking a
-- group then turns on the game settings it needs.
function ns.SetGroup(key, on)
    db.relationships[key] = on and true or false
    ns.CROWD.NoteChange()
    if on and db.alwaysOn then AskFor(GroupNeeds) end
    ns.MarkPlates()
end

-- The Group Focus key binding: unticks every group, and ticks the same ones again (all of them, if there's
-- nothing to go back to), with Always On as it was. Returns whether Group Focus is now on.
function ns.ToggleGroupFocus()
    local on = not ns.AnyGroupTicked()
    local were = on and db.groupsWere or { alwaysOn = db.alwaysOn }
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if on then
            db.relationships[info.key] = not db.groupsWere or were[info.key] == true
        else
            were[info.key] = db.relationships[info.key]
            db.relationships[info.key] = false
        end
    end
    db.groupsWere = not on and were or nil
    ns.SetAlwaysOn(on and were.alwaysOn)
    return on
end

ns.SyncSettings = Sync

-- After a loading screen (PLAYER_ENTERING_WORLD).
function ns.SettleSettings()
    settledAt = GetTime() + SETTLE_TIME
    lastSettings = {} -- whatever changed meanwhile wasn't a choice made during play
    checkAll = true
end

-- Dev builds: Test Alone (a toggle on the Testers tab). On: the other add-ons that are on for this character
-- are turned off (from the next reload), and the game's nameplate settings are snapshotted and set to the
-- game's defaults straight away. Off: the same add-ons are turned back on (from the next reload) and the
-- snapshot is put back, whatever was changed meanwhile, NOH's own settings included. The add-ons' own settings
-- aren't touched: turning an add-on off leaves them on disk. NOH's own record of what it changed in the
-- game's settings is snapshotted too, and starts over while testing, as on a new install (NOH then turns
-- on what it needs, as it would there). Kept in db.testAlone, so a reload or Defaults keeps it.
ns.TEST_ALONE = {
    -- The game's nameplate settings: every nameplate one in its list of settings, and everything on its
    -- Nameplates options page (names over heads, quest circles, soft target). Those this client doesn't
    -- have are skipped.
    cvars = {
         "nameplateAuraScale", "nameplateBottomInset", "nameplateCastBarDisplay",
         "nameplateCheckDistanceForTarget", "nameplateDebuffPadding", "nameplateEnemyNpcAuraDisplay",
         "nameplateEnemyPlayerAuraDisplay", "nameplateForceShowUnitName", "nameplateFriendlyPlayerAuraDisplay",
         "nameplateGameObjectMaxDistance", "nameplateInfoDisplay", "nameplateMaxAlpha",
         "nameplateMaxAlphaDistance", "nameplateMaxDistance", "nameplateMaxScale", "nameplateMaxScaleDistance",
         "nameplateMinAlpha", "nameplateMinAlphaDistance", "nameplateMinScale", "nameplateMinScaleDistance",
         "nameplateMotionSpeed", "nameplateNotSelectedAlpha", "nameplateOccludedAlphaMult",
         "nameplateOtherAtBase", "nameplateOverlapH", "nameplateOverlapV", "nameplatePlayerMaxDistance",
         "nameplatePlayRemovalAnimation", "nameplateSelectedAlpha", "nameplateSelectedScale",
         "nameplateShowAll", "nameplateShowAllPersonalAuras", "nameplateShowCastBars",
         "nameplateShowClassColor", "nameplateShowDebuffsOnFriendly", "nameplateShowEnemies",
         "nameplateShowEnemyGuardians", "nameplateShowEnemyMinions", "nameplateShowEnemyMinus",
         "nameplateShowEnemyPets", "nameplateShowEnemyTotems", "nameplateShowFriendlyClassColor",
         "nameplateShowFriendlyNpcs", "nameplateShowFriendlyPlayerGuardians",
         "nameplateShowFriendlyPlayerMinions", "nameplateShowFriendlyPlayerPets",
         "nameplateShowFriendlyPlayers", "nameplateShowFriendlyPlayerTotems", "nameplateShowFriendlyRealmName",
         "nameplateShowOffscreen", "nameplateShowOnlyNameForFriendlyPlayerUnits", "nameplateShowSelf",
         "nameplateSimplifiedScale", "nameplateSimplifiedTypes", "nameplateSize", "nameplateStackingTypes",
         "nameplateStyle", "nameplateTargetBehindMaxDistance", "nameplateTargetRadialPosition",
         "nameplateThreatDisplay", "nameplateTopInset", "nameplateUseClassColorForFriendlyPlayerUnitNames",
         "ShowQuestUnitCircles", "SoftTargetNameplateEnemy", "SoftTargetNameplateFriend",
         "SoftTargetNameplateInteract", "SoftTargetNameplateSize", "UnitNameEnemyMinionName",
         "UnitNameEnemyPlayerName", "UnitNameFriendlyMinionName", "UnitNameFriendlyPlayerName",
         "UnitNameFriendlySpecialNPCName", "UnitNameHostleNPC", "UnitNameInteractiveNPC",
         "UnitNameNonCombatCreatureName", "UnitNameNPC", "UnitNameOwn", "UnitSurnameOwn",
    },
    -- NOH's own record of the game's settings.
    kept = { "applied", "turnedOn", "leftOff", "distanceWas", "playerDistanceWas" },
    -- What the snapshot of every NOH setting (snapshot.noh) leaves out: itself, and passing state.
    notInSnapshot = { testAlone = true, reopenSettings = true, crowd = true, aside = true, plateDump = true },
}
local function DeepCopy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = DeepCopy(v) end
    return copy
end
ns.TEST_ALONE.DeepCopy = DeepCopy

-- Testing alone, or about to be (a reload away); not once Back to My Setup has been clicked.
function ns.TestingAlone() return db.testAlone ~= nil and db.testAlone.pending ~= "off" end

-- The add-on functions, old or new style.
function ns.TEST_ALONE.AddOns()
    local api = C_AddOns or {}
    -- The old enable-state function takes the character first; the new one, the add-on.
    local enableState = api.GetAddOnEnableState
        or (GetAddOnEnableState and function(name, character) return GetAddOnEnableState(character, name) end)
    return api.GetNumAddOns or GetNumAddOns, api.GetAddOnInfo or GetAddOnInfo,
        enableState, api.EnableAddOn or EnableAddOn, api.DisableAddOn or DisableAddOn,
        api.SaveAddOns or SaveAddOns
end

-- NOH settles its record after the game's settings were changed under it: what it watches is read
-- afresh, so the change isn't taken for the player's, and the distance is worked out again.
function ns.TEST_ALONE.Settle(fresh)
    for _, info in ipairs(HOVER_SETTINGS) do lastSettings[info.cvar] = ReadCVar(info.cvar) end
    for _, info in ipairs(DISTANCE.settings) do info.set = nil end
    DISTANCE.nextCheck = 0
    if fresh then checkAll = true end
    Sync()
    if ns.RefreshOptions then ns.RefreshOptions() end
end

-- The click, then the reload. Turning add-ons on or off takes effect at the reload.
-- Test Alone saves the game's nameplate settings and NOH's record of them now, as they are with every add-on
-- running; the defaults are set after the reload, by ns.TEST_ALONE.Finish (db.testAlone.pending), with the
-- other add-ons off.
-- Back to My Setup puts the saved settings back now, before the reload, so the add-ons it turns back on
-- find them as they left them when they load. Put back after they had loaded, some took the defaults they
-- found for the player's own changes: ForeverUI, for one, adopts a nameplate setting that differs from what
-- it last wrote (its Personal Resource Display), and its nameplates were seen to stop working.
-- Returns false and why, when it can't; otherwise the reload starts (ns.SetTestAlone's caller says so if
-- the game refuses it: it may, after settings have changed in the same click).
function ns.SetTestAlone(on)
    if ns.TestingAlone() == (on and true or false) then return true end
    if InCombatLockdown() then return false, "the game doesn't allow nameplate settings to change in combat." end
    local count, info, enableState, enable, disable, save = ns.TEST_ALONE.AddOns()
    -- This character only, named by its GUID, as the game's own add-on list does.
    local me = PlainString(Safe(UnitGUID, "player"))
    if not (count and info and enableState and enable and disable and me) then
        return false, "this game client doesn't let add-ons turn others on and off."
    end
    ns.SCALE.PutBack() -- so the player's own are what's saved, or what the saved ones replace
    if on then
        local snapshot = { character = me, addons = {}, pending = "on", cvars = {}, kept = {} }
        for _, cvar in ipairs(ns.TEST_ALONE.cvars) do snapshot.cvars[cvar] = ReadCVar(cvar) end
        for _, key in ipairs(ns.TEST_ALONE.kept) do snapshot.kept[key] = DeepCopy(db[key]) end
        -- Every NOH setting too, as it is now (the snapshot is sandboxed, and
        -- nothing done while testing, Defaults and Restore Previous included, changes it). Defaults and
        -- Restore Previous keep db.testAlone as it is (ns.KEPT_ON_RESET).
        snapshot.noh = {}
        for key, value in pairs(db) do
            if not ns.TEST_ALONE.notInSnapshot[key] then snapshot.noh[key] = DeepCopy(value) end
        end
        for i = 1, count() do
            local name = info(i)
            if name and name ~= ADDON_NAME and not name:find("^Blizzard_")
                and (tonumber(Safe(enableState, name, me)) or 0) > 0 then
                snapshot.addons[#snapshot.addons + 1] = name
            end
        end
        db.testAlone = snapshot
        for _, name in ipairs(snapshot.addons) do pcall(disable, name, me) end
    else
        local snapshot = db.testAlone
        -- (A snapshot from before 2026-12-21 named the character, not its GUID.)
        local character = snapshot.character and snapshot.character:find("^Player%-") and snapshot.character or me
        for _, name in ipairs(snapshot.addons or {}) do pcall(enable, name, character) end
        ns.TEST_ALONE.Restore(snapshot)
        db.testAlone = nil
        -- Every NOH setting back as it was when Test Alone was clicked, whatever was done since (a copy, so the
        -- snapshot itself is never touched). ns.db too, in case the game refuses the reload.
        if type(snapshot.noh) == "table" then
            local back = DeepCopy(snapshot.noh)
            NameplatesOnHoverDB, db, ns.db = back, back, back
        end
    end
    -- Written down now, as the game's add-on list does: without it the change doesn't last the reload.
    if save then pcall(save) end
    db.reopenSettings = true -- the settings open again after the reload (ns.TEST_ALONE.Finish)
    ReloadUI()
    return true
end

-- After the reload, once NOH has settled in and out of combat (the settings timer calls it): after Test Alone,
-- sets the game's nameplate settings to their defaults (they were saved before the reload); after either, opens
-- the settings again.
function ns.TEST_ALONE.Finish()
    if not Settled() or InCombatLockdown() then return end
    local snapshot = db.testAlone
    if not snapshot or not snapshot.pending then return ns.TEST_ALONE.Reopen() end
    if snapshot.pending == "on" then
        snapshot.pending = nil
        snapshot.cvars, snapshot.kept = snapshot.cvars or {}, snapshot.kept or {}
        local getDefault = (C_CVar and C_CVar.GetCVarDefault) or GetCVarDefault
        for cvar, value in pairs(snapshot.cvars) do
            local default = getDefault and PlainString(Safe(getDefault, cvar))
            if default and default ~= value then WriteCVar(cvar, default) end
        end
        -- NOH starts over, as on a new install.
        db.applied, db.turnedOn, db.leftOff = false, {}, {}
        db.autoUnticked = nil -- no longer used
        local guid = PlainString(Safe(UnitGUID, "player"))
        if guid then db.distanceWas[guid], db.playerDistanceWas[guid] = nil, nil end
        ns.TEST_ALONE.Settle(true)
        ns.Say(("testing alone: the game's nameplate settings are at their defaults and %d other "
            .. "add-on%s off. Click Back to My Setup to undo."):format(#snapshot.addons, #snapshot.addons == 1 and "" or "s"))
        ns.TEST_ALONE.Reopen()
        return
    end
    -- (Back to My Setup from before 2026-12-21, which put the settings back after the reload.)
    ns.TEST_ALONE.Restore(snapshot)
    db.testAlone = nil
    ns.TEST_ALONE.Settle(false)
    ns.TEST_ALONE.Reopen()
end

-- Puts back the saved nameplate settings, whatever was changed meanwhile, and NOH's record of them.
function ns.TEST_ALONE.Restore(snapshot)
    for cvar, value in pairs(snapshot.cvars or {}) do
        if ReadCVar(cvar) ~= value then WriteCVar(cvar, value) end
    end
    if not snapshot.kept then return end
    for _, key in ipairs(ns.TEST_ALONE.kept) do
        local value = snapshot.kept[key]
        if value == nil and type(db[key]) == "table" then value = {} end
        db[key] = value
    end
end

-- The settings were open when Test Alone or Back to My Setup reloaded: open them again.
function ns.TEST_ALONE.Reopen()
    if not db.reopenSettings then return end
    db.reopenSettings = nil
    if ns.ReopenSettings then ns.ReopenSettings() end
end

-- What a reset keeps: how the player's own game settings were before NOH changed them, so NOH can still put
-- them back. The settings themselves aren't touched: a fresh start turns on nearly the same ones.
ns.KEPT_ON_RESET = { "applied", "turnedOn", "distanceWas", "playerDistanceWas", "scaleWas", "trackerRestore", "testAlone", "tester" }

-- /noh tester (ns.TESTER_COMMAND): shows or hides the Testers box, which is made as NOH loads, so it reloads.
-- The settings open after the reload, on the Testers tab if it's now there. Returns false and why, when it can't.
function ns.ToggleTester()
    if db.testAlone then return false, "you're testing alone. Click Back to My Setup on the Testers tab first." end
    db.tester = not db.tester
    if db.tester then db.settingsTab = "testers" end
    db.reopenSettings = true -- ns.TEST_ALONE.Finish
    ReloadUI()
    return true
end
function ns.SettingsToKeep()
    local kept = {}
    for _, key in ipairs(ns.KEPT_ON_RESET) do kept[key] = db[key] end
    return kept
end

-- Restore Previous: Defaults and /noh reset keep the settings they replace in db.restorePoint,
-- and Restore Previous swaps those with the current ones, so a second click undoes it. Only NOH's own
-- settings: its record of the game's (the keys above and leftOff) stays as it is now.
function ns.RestorePoint(from)
    local skip = { leftOff = true, autoUnticked = true, restorePoint = true, restoreSeen = true, crowd = true, aside = true } -- (autoUnticked: no longer used)
    for _, key in ipairs(ns.KEPT_ON_RESET) do skip[key] = true end
    local point = {}
    for key, value in pairs(from) do
        if not skip[key] then point[key] = DeepCopy(value) end
    end
    return point
end

-- The saved settings after Restore Previous: the restore point, with NOH's record of the game's settings
-- as it is now, and the current settings as the next restore point. Nil if there's nothing to restore.
function ns.SwapRestorePoint()
    if type(db.restorePoint) ~= "table" then return nil end
    local back = ns.RestorePoint(db.restorePoint)
    for key, value in pairs(ns.SettingsToKeep()) do back[key] = value end
    back.leftOff = db.leftOff
    back.restorePoint = ns.RestorePoint(db)
    return back
end

-- The restore point is dropped once the player has kept the settings it would replace: at a load whose
-- settings are the same as at the load before. Defaults and Restore Previous
-- reload with db.restoreSeen unset, so the load right after them only notes the settings. Where windows sit,
-- the open tab, the recorded plate and logged errors don't count as settings.
function ns.CheckRestorePoint()
    if type(db.restorePoint) ~= "table" then
        db.restoreSeen = nil
        return
    end
    local ignore = { window = true, popout = true, settingsTab = true, plateSizes = true, testerErrors = true,
        version = true, restoreSeen = true, previewUnit = true }
    local function Write(value, out, top)
        if type(value) ~= "table" then
            out[#out + 1] = type(value) .. ":" .. tostring(value)
            return
        end
        local keys = {}
        for key in pairs(value) do
            if not (top and ignore[key]) and key ~= "angle" then keys[#keys + 1] = key end -- angle: the minimap button's place
        end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        out[#out + 1] = "{"
        for _, key in ipairs(keys) do
            out[#out + 1] = tostring(key) .. "="
            Write(value[key], out)
        end
        out[#out + 1] = "}"
    end
    local out = {}
    Write(ns.RestorePoint(db), out, true)
    local seen = table.concat(out, ",")
    if db.restoreSeen == seen then
        db.restorePoint, db.restoreSeen = nil, nil
    else
        db.restoreSeen = seen
    end
end

-- NOH hides this unit's nameplate until it's wanted: its type is ticked, unless it's fighting and the
-- type's combat icon is off. A unit the game won't classify is left alone.
local function HiddenByType(unit)
    local category = SafeClassify(unit)
    if not category or not db.categories[category] then return false end
    if db.combat[category] then return true end
    local fighting = Bool(UnitAffectingCombat, unit)
    if fighting == nil then fighting = InCombatLockdown() end -- the game won't say: go by you
    return not fighting
end

-- The game sets the alpha of its base plate frame itself every frame (setting it to 0 didn't hold: 37 of 40
-- plates still showed on 2026-12-17), so what's hidden is what's drawn inside it: the game's own plate
-- (UnitFrame) and ForeverUI's (foreverPlate). Their owners set their alpha too (ForeverUI fades plates), so a
-- hook on SetAlpha notes the alpha they wanted and puts it back to 0, and it's reapplied every frame as well.
local hiddenAlpha = {} -- a hidden frame -> the alpha its owner wants for it
local hookedAlpha = setmetatable({}, { __mode = "k" })
local settingZero = false
local function ZeroAlpha(frame)
    settingZero = true
    pcall(frame.SetAlpha, frame, 0)
    settingZero = false
end

-- Hooks can't be removed, so this does nothing unless the frame is hidden right now.
local function OnSetAlpha(frame, alpha)
    if settingZero or hiddenAlpha[frame] == nil then return end
    hiddenAlpha[frame] = alpha
    ZeroAlpha(frame)
end

local function HideFrame(frame)
    if not frame or Safe(frame.IsForbidden, frame) then return end
    if hiddenAlpha[frame] == nil then hiddenAlpha[frame] = Safe(frame.GetAlpha, frame) or 1 end
    if not hookedAlpha[frame] then
        hookedAlpha[frame] = true
        pcall(hooksecurefunc, frame, "SetAlpha", OnSetAlpha)
    end
    ZeroAlpha(frame)
end

local function UnhideFrame(frame)
    local alpha = frame and hiddenAlpha[frame]
    if alpha == nil then return end
    hiddenAlpha[frame] = nil
    pcall(frame.SetAlpha, frame, alpha)
end

local function PlateUnit(plate)
    local frame = rawget(plate, "UnitFrame")
    return rawget(plate, "namePlateUnitToken") or (frame and not (frame.IsForbidden and frame:IsForbidden())
        and rawget(frame, "unit"))
end
ns.PlateUnit = PlateUnit

local function IsFriendlyPlayer(unit)
    return unit and Bool(UnitIsPlayer, unit) == true and Bool(UnitIsFriend, "player", unit) == true
        and Bool(UnitIsUnit, unit, "player") ~= true
end

local function CanBeSeen(frame)
    if not frame or Safe(frame.IsForbidden, frame) then return false end
    local alpha = Safe(frame.GetEffectiveAlpha, frame)
    return Safe(frame.IsVisible, frame) and type(alpha) == "number" and not IsSecret(alpha) and alpha > 0
end

---------------------------------------------------------------------------
-- Glows on game plates
---------------------------------------------------------------------------

-- Any nameplate on screen, whoever put it there (the game or ForeverUI), glows if its unit is in
-- a ticked group whose glow is on. NOH only marks the plates it finds: it never brings plates
-- out or changes the game's nameplate settings by itself, and hides some only with Always On
-- (below). Friendly plates in dungeons and
-- raids are locked away from add-ons, so those can't be marked.

local MARK_INTERVAL = 0.1  -- seconds between checks of the plates on screen

-- The glows (ns.NewSparkle is in Card.lua) are NOH's own frames anchored to the plate (see
-- SparkleRegion for what they go round). Kept in sparkles, declared near the top.
local spareSparkles = {}

local function ReleaseSparkle(plate)
    local sparkle = sparkles[plate]
    if not sparkle then return end
    ns.IsolateForeverPlate(rawget(plate, "foreverPlate"), 0) -- its cast bar and title back home
    sparkles[plate] = nil
    ns.DropTextCopies(sparkle)
    sparkle:Hide()
    sparkle:ClearAllPoints()
    sparkle:SetParent(UIParent)
    for _, key in ipairs({ "foreverBounds", "barBounds" }) do -- see ForeverBounds
        local helper = sparkle[key]
        if helper then
            helper.part = nil
            helper:Hide() -- stops its OnUpdate
        end
    end
    spareSparkles[#spareSparkles + 1] = sparkle
end

-- The game plate's level box: found by its art (the atlas the recording showed). Remembered per
-- plate frame once found (the game reuses them); while not found, looked for again every few
-- seconds, in case the game builds it later.
local LEVEL_ATLAS = "UI-HUD-Nameplates-LevelIndicator"
local GAME_LEVEL_GAP = 7  -- between the game's bar and level box, as recorded

-- The other parts of a game plate the sparkle goes round: its auras above the name and its cast
-- bar under the health bar, under whichever names this client uses for them (not confirmed;
-- /noh dumpplate shows the real ones). Gaps in px, guessed.
local GAME_ABOVE = { -- containers: measured by the auras in them, left out while empty
    { "AurasFrame", 4, "content" }, { "BuffFrame", 4, "content" }, { "aurasFrame", 4, "content" },
}
local GAME_BELOW = { { "castBar", 3 }, { "CastBar", 3 } }

local function GameExtras(unitFrame)
    local extras = { above = {}, below = {} }
    for side, list in pairs({ above = GAME_ABOVE, below = GAME_BELOW }) do
        for _, candidate in ipairs(list) do
            local region = rawget(unitFrame, candidate[1])
            if type(region) == "table" and region.IsVisible then
                extras[side][#extras[side] + 1] = { region, candidate[2], candidate[3] }
                break -- one of each
            end
        end
    end
    return extras
end
local LEVEL_RETRY = 2     -- seconds before looking again for a level box that wasn't found
local levelBoxes = setmetatable({}, { __mode = "k" }) -- plate frame -> the box, or when it wasn't found

-- Every region or child of a frame (Safe keeps only the first five values).
local function AllOf(frame, method)
    local results = { pcall(frame[method], frame) }
    if not table.remove(results, 1) then return {} end
    return results
end

local function FindLevelBox(frame, depth)
    for _, region in ipairs(AllOf(frame, "GetRegions")) do
        local atlas = region.GetAtlas and Safe(region.GetAtlas, region)
        if atlas and not IsSecret(atlas) and atlas == LEVEL_ATLAS then return region end
    end
    if depth > 0 then
        for _, child in ipairs(AllOf(frame, "GetChildren")) do
            local found = FindLevelBox(child, depth - 1)
            if found then return found end
        end
    end
end

local function LevelBox(unitFrame)
    local known = levelBoxes[unitFrame]
    if type(known) == "number" and GetTime() - known < LEVEL_RETRY then return nil end
    if known and type(known) ~= "number" then return known end
    local found = FindLevelBox(unitFrame, 5)
    levelBoxes[unitFrame] = found or GetTime()
    return found
end

-- What the sparkle goes round: ForeverUI's plate box (its name is inside it), or the game's name,
-- auras, health bar, level box and cast bar together (ns.FitBounds, with a helper frame at the
-- plate's scale), or just the name's text when there's no bar (friendly players as names only), or
-- the plate's own frame if neither can be found. Also returns true when it's just the name.
local function BoundsHelper(sparkle, region) -- at region's scale
    local helper = sparkle.bounds
    if not helper then
        helper = CreateFrame("Frame", nil, UIParent)
        sparkle.bounds = helper
    end
    local scale = Safe(region.GetEffectiveScale, region)
    if type(scale) ~= "number" or IsSecret(scale) then scale = nil end
    helper:SetScale(scale and scale > 0 and scale / UIParent:GetEffectiveScale() or 1)
    return helper
end

-- A helper round a part of ForeverUI's plate, centred on it, extra px bigger on each side. The glow
-- isn't anchored to the part itself: ForeverUI enlarges your target's plate with SetScale, and the
-- glow stayed the size it was (seen in game, 2026-12-19). ForeverUI changes the size in one step,
-- so the helper glides to it, every frame. The part itself if its size can't be read.
local GLIDE_RATE = 18 -- per second: most of the way in about 0.15 s

local function ForeverSize(part, sides) -- in UIParent's units; sides: px added at each side, in the part's
    local width, height = Safe(part.GetWidth, part), Safe(part.GetHeight, part)
    local scale = Safe(part.GetEffectiveScale, part)
    if IsSecret(width) or IsSecret(height) or IsSecret(scale) or type(width) ~= "number"
        or type(height) ~= "number" or type(scale) ~= "number" or width <= 0 or height <= 0 or scale <= 0 then
        return nil
    end
    scale = scale / UIParent:GetEffectiveScale()
    return (width + 2 * (sides or 0)) * scale, height * scale
end

local function GlideBounds(helper, elapsed)
    local width, height = ForeverSize(helper.part, helper.sides)
    if not width then return end
    width, height = width + 2 * helper.extra, height + 2 * helper.extra
    local step = elapsed and helper.width and 1 - math.exp(-GLIDE_RATE * elapsed) or 1
    helper.width = step < 1 and helper.width + (width - helper.width) * step or width
    helper.height = step < 1 and helper.height + (height - helper.height) * step or height
    helper:SetSize(helper.width, helper.height)
end

-- sides: how far your target's arrows stick out at each side (ns.ForeverArrowReach).
local function ForeverBounds(sparkle, part, key, extra, sides)
    if not ForeverSize(part) then return part end
    local helper = sparkle[key]
    if not helper then
        helper = CreateFrame("Frame", nil, UIParent)
        helper:SetScript("OnUpdate", GlideBounds)
        sparkle[key] = helper
    end
    helper.extra, helper.sides = extra or 0, sides or 0
    if helper.part ~= part or not sparkle:IsShown() then -- newly glowing: the right size at once
        helper.part = part
        helper:ClearAllPoints()
        helper:SetPoint("CENTER", part, "CENTER")
        GlideBounds(helper)
    end
    helper:Show()
    return helper
end

local function SparkleRegion(plate, sparkle)
    local fuiPlate = rawget(plate, "foreverPlate")
    if fuiPlate and Safe(fuiPlate.IsShown, fuiPlate) then return fuiPlate end
    local unitFrame = rawget(plate, "UnitFrame")
    if unitFrame then
        local container = rawget(unitFrame, "HealthBarsContainer")
        local bar = rawget(unitFrame, "healthBar") or (container and rawget(container, "healthBar"))
        if bar and Safe(bar.IsShown, bar) then
            return ns.FitBounds(BoundsHelper(sparkle, bar), bar, rawget(unitFrame, "name"), LevelBox(unitFrame),
                GAME_LEVEL_GAP, GameExtras(unitFrame))
        end
        local name = rawget(unitFrame, "name")
        if name and Bool(name.IsVisible, name) == true then
            return ns.FitName(BoundsHelper(sparkle, name), name), true
        end
    end
    return plate
end

ns.NameplateRegion = SparkleRegion -- I'd Hit That goes beside it (HitThat.lua)

-- The plate's health bar alone, for the Flames look: ForeverUI's if its plate is shown, else the
-- game's; nil if neither is shown.
local function PlateHealthBar(plate)
    local fuiPlate = rawget(plate, "foreverPlate")
    if fuiPlate and Safe(fuiPlate.IsShown, fuiPlate) then return ns.ForeverHealthBar(fuiPlate) end
    local unitFrame = rawget(plate, "UnitFrame")
    local container = unitFrame and rawget(unitFrame, "HealthBarsContainer")
    local bar = unitFrame and (rawget(unitFrame, "healthBar") or (container and rawget(container, "healthBar")))
    if bar and Safe(bar.IsShown, bar) then return bar end
    return nil
end

-- Your target's nameplate is in front of every other nameplate and its glow. What's
-- drawn inside the plate (ForeverUI's frame, else the game's) is moved to a high frame level, and put
-- back when it's no longer your target.
local TARGET_LEVEL = 2000
local BELOW_TARGET = 1900 -- the highest another plate's glow goes
local raised -- { plate, frame, level it had }

local function LowerTarget()
    if not raised then return end
    local was = raised
    raised = nil
    pcall(was.frame.SetFrameLevel, was.frame, was.level)
end

-- plate: your target's, or nil for none.
local function RaiseTarget(plate)
    local frame
    if plate and db.enabled and not Safe(plate.IsForbidden, plate) then
        local fuiPlate = rawget(plate, "foreverPlate")
        frame = fuiPlate and Safe(fuiPlate.IsShown, fuiPlate) and fuiPlate or rawget(plate, "UnitFrame")
        if frame and Safe(frame.IsForbidden, frame) then frame = nil end
    end
    if raised and raised.frame ~= frame then LowerTarget() end
    if not frame then return end
    local level = Safe(frame.GetFrameLevel, frame)
    if IsSecret(level) or type(level) ~= "number" then return end
    if not raised then raised = { plate = plate, frame = frame, level = level } end
    if level ~= TARGET_LEVEL then pcall(frame.SetFrameLevel, frame, TARGET_LEVEL) end
end

-- Puts something NOH draws on a nameplate (a glow, a name, a guild name, a text copy) in the nameplate's own
-- strata, under every window and the chat boxes. They're made
-- under UIParent, in MEDIUM, over the chat's LOW. Where the plate's strata can't be read or set (add-ons may
-- not set WORLD), BACKGROUND, the lowest they can. Call it after SetParent. plate: the frame that's drawn, not
-- the game's base plate under it: ForeverUI's is in MEDIUM whatever its base is in (measured 2026-12-28), and a
-- glow in the base's strata was behind it, whatever its level.
function ns.LayerWith(frame, plate)
    local strata = Safe(plate.GetFrameStrata, plate)
    if IsSecret(strata) or type(strata) ~= "string" then strata = "BACKGROUND" end
    if frame:GetFrameStrata() == strata then return end
    pcall(frame.SetFrameStrata, frame, strata)
    if frame:GetFrameStrata() ~= strata then frame:SetFrameStrata("BACKGROUND") end
end

-- Each glow belongs to its own unit's nameplate and is drawn at that plate's depth, over its bars and art
-- and under all its text, so a plate in front of that one is in front of its
-- glow too. It's a child of the plate: as a child of UIParent it was drawn over every plate, whatever its
-- level. It keeps its own brightness rather than the plate's. Your target's goes up with its raised plate
-- (TARGET_LEVEL).
-- fuiPlate: ForeverUI's plate, if that's what is showing; else the game's is.
-- scale: the effective scale to draw at, whole, as the glow ignores its parent's.
local function LayerSparkle(sparkle, plate, fuiPlate, scale)
    if sparkle:GetParent() ~= plate then
        sparkle:SetParent(plate)
        sparkle:SetIgnoreParentAlpha(true)
        sparkle:SetIgnoreParentScale(true)
    end
    sparkle:SetScale(scale)
    local function Level(frame)
        local level = frame and frame.GetFrameLevel and Safe(frame.GetFrameLevel, frame)
        if type(level) == "number" and not IsSecret(level) then return level end
    end
    local unitFrame = rawget(plate, "UnitFrame")
    local base = Level(fuiPlate or unitFrame) or Level(plate) or 0
    ns.LayerWith(sparkle, fuiPlate or unitFrame or plate)
    local isTarget = raised and raised.plate == plate
    if not isTarget then base = math.min(BELOW_TARGET, base) end
    sparkle:SetFrameLevel(base + ns.GLOW_RISE)
    if fuiPlate then
        ns.DropTextCopies(sparkle)
        ns.LiftForeverText(fuiPlate)
    elseif unitFrame then
        ns.CopyGameText(sparkle, unitFrame, base)
    end
end

local function ShowSparkle(plate, colors, pad)
    local sparkle = sparkles[plate]
    if not sparkle then
        sparkle = table.remove(spareSparkles)
        if not sparkle then
            sparkle = ns.NewSparkle(UIParent)
        end
        sparkles[plate] = sparkle
    end
    local bar = PlateHealthBar(plate)
    local region, justName = SparkleRegion(plate, sparkle)
    if justName then pad = nil end -- no selection border to clear, so your target's hugs the name too
    local fuiPlate = rawget(plate, "foreverPlate")
    local fuiShown = fuiPlate and Safe(fuiPlate.IsShown, fuiPlate)
    -- The glow at the plate's own scale, as in the settings page's previews, where plate and glow
    -- share one: its gap and how far it reaches then keep the same size next to the plate. At
    -- UIParent's scale, Ping and Collapse reached much further out than in the previews.
    local scaleOf = fuiShown and fuiPlate or region
    local plateScale = Safe(scaleOf.GetEffectiveScale, scaleOf)
    if IsSecret(plateScale) or type(plateScale) ~= "number" or plateScale <= 0 then
        plateScale = UIParent:GetEffectiveScale()
    end
    if fuiShown then
        -- Your target's wider gap goes into the helper, so it glides too.
        local isTarget = plate == Safe(C_NamePlate.GetNamePlateForUnit, "target")
        local helper = ForeverBounds(sparkle, fuiPlate, "foreverBounds", (pad or ns.SPARK_PAD) - ns.SPARK_PAD,
            isTarget and ns.ForeverArrowReach(fuiPlate) or 0)
        local onPlate = helper == fuiPlate
        sparkle:Cover(helper, colors, onPlate and pad or nil, bar and ForeverBounds(sparkle, bar, "barBounds"))
    else
        sparkle:Cover(region, colors, pad, bar)
    end
    LayerSparkle(sparkle, plate, fuiShown and fuiPlate or nil, plateScale)
    -- An isolating glow pushes a ForeverUI plate's cast bar and title out of its way. (The game's
    -- own plates' parts are Blizzard frames: moving them would taint, so the glow wraps them.)
    if fuiShown then ns.IsolateForeverPlate(fuiPlate, ns.IsolatePush(nil, pad, colors)) end
end

-- For /noh debug: the strata and frame level of a glow, and of the parts of the plate it should be over.
function ns.DescribeLayers(sparkle, plate)
    if not sparkle or not sparkle:IsShown() then return "no glow" end
    local function Layer(frame)
        if type(frame) ~= "table" then return "none" end
        local strata, level = Safe(frame.GetFrameStrata, frame), Safe(frame.GetFrameLevel, frame)
        if IsSecret(strata) or IsSecret(level) then return "secret" end
        return tostring(strata) .. " " .. tostring(level)
    end
    return ("glow %s, plate %s, health bar %s"):format(Layer(sparkle), Layer(plate),
        Layer(plate and (rawget(plate, "health") or rawget(plate, "healthBar"))))
end

-- The highest frame level of any nameplate on screen but your target's, whose level NOH sets.
function ns.HighestPlateLevel()
    local highest
    for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
        if not (raised and raised.plate == plate) and not Safe(plate.IsForbidden, plate) then
            for _, frame in ipairs({ plate, rawget(plate, "foreverPlate") or false, rawget(plate, "UnitFrame") or false }) do
                local level = frame and Safe(frame.GetFrameLevel, frame)
                if not IsSecret(level) and type(level) == "number" then highest = math.max(highest or level, level) end
            end
        end
    end
    return tostring(highest or "unknown")
end

-- The same for the nameplate over a unit's head.
function ns.GlowLayersOf(unit)
    local plate = Safe(C_NamePlate.GetNamePlateForUnit, unit)
    if not plate then return "no nameplate" end
    local fuiPlate = rawget(plate, "foreverPlate")
    return ns.DescribeLayers(sparkles[plate],
        fuiPlate and Safe(fuiPlate.IsShown, fuiPlate) and fuiPlate or rawget(plate, "UnitFrame"))
end

-- For /noh debug: your target's glow and the ForeverUI plate it goes round, in screen units.
function ns.DescribeTargetGlow()
    local plate = Safe(C_NamePlate.GetNamePlateForUnit, "target")
    if not plate then return "your target has no nameplate" end
    local function Size(frame)
        if not frame then return "none" end
        local width, height = Safe(frame.GetWidth, frame), Safe(frame.GetHeight, frame)
        local scale = Safe(frame.GetEffectiveScale, frame)
        for _, value in ipairs({ width or false, height or false, scale or false }) do
            if IsSecret(value) then return "secret" end
            if type(value) ~= "number" then return "unknown" end
        end
        return ("%.0f x %.0f (scale %.2f)"):format(width * scale, height * scale, scale)
    end
    local sparkle = sparkles[plate]
    return ("glow %s, ForeverUI plate %s"):format(Size(sparkle), Size(rawget(plate, "foreverPlate")))
end

-- Nameplates NOH hides: the game's and ForeverUI's frames inside the plate are kept at alpha 0 (see
-- hiddenAlpha). Its name is hidden with it: in the game, a unit with a nameplate has no name over its
-- head, and NOH follows that.
local hiddenPlates = {}             -- plate -> true while its unit is hidden

-- NOH is working: turned off or in an Ignored context, it hides nothing.
local function HidingPossible()
    return IsActive()
end

-- Always On is hiding others: only while the game's Friendly Player Nameplates is on; off, there's
-- nothing of it to hide.
local function HidingWanted()
    return AlwaysOnWanted() and ReadCVar("nameplateShowFriendlyPlayers") ~= "0" and HidingPossible()
end

function ns.IsConcealed(plate) return hiddenPlates[plate] == true end

local function ConcealPlate(plate)
    hiddenPlates[plate] = true
    HideFrame(rawget(plate, "UnitFrame"))
    HideFrame(rawget(plate, "foreverPlate"))
end

-- Asks the frames rather than hiddenPlates: the game can move a hidden frame to another plate.
local function RevealPlate(plate)
    hiddenPlates[plate] = nil
    local frame = rawget(plate, "UnitFrame")
    -- ForeverUI keeps the game's own invisible, even where it shows nothing itself.
    if frame and hiddenAlpha[frame] ~= nil and rawget(plate, "foreverPlate") and ns.ForeverUINameplates() then
        hiddenAlpha[frame] = 0
    end
    UnhideFrame(frame)
    UnhideFrame(rawget(plate, "foreverPlate"))
end

-- Every frame: owners set alpha too (ForeverUI builds its plate a moment after the game's), so
-- hidden plates are hidden again.
local function KeepConcealed()
    for plate in pairs(hiddenPlates) do
        HideFrame(rawget(plate, "UnitFrame"))
        HideFrame(rawget(plate, "foreverPlate"))
    end
end

-- Nameplates kept at full opacity, however much the game or ForeverUI fades them: the one under the
-- mouse, any that show because of hovering, and members' with Always On. The game fades the base plate, so what's drawn inside
-- it stops following that; ForeverUI fades its own plate. Both are put back afterwards. Members' are a
-- little see-through behind a wall.
local BEHIND_WALL_ALPHA = 0.7
local solidFrames = {} -- plate -> the frame kept opaque
local solidAlpha = {}  -- that frame -> the alpha its owner wants for it
local solidLevel = {}  -- that frame -> the alpha NOH keeps it at
local settingSolid = false
local hookedSolid = setmetatable({}, { __mode = "k" })

local function SetSolid(frame)
    settingSolid = true
    pcall(frame.SetAlpha, frame, solidLevel[frame] or 1)
    settingSolid = false
end

local function ReleaseSolid(plate)
    local frame = solidFrames[plate]
    if not frame then return end
    local alpha = solidAlpha[frame]
    solidFrames[plate], solidAlpha[frame], solidLevel[frame] = nil, nil, nil
    if frame.SetIgnoreParentAlpha then pcall(frame.SetIgnoreParentAlpha, frame, false) end
    pcall(frame.SetAlpha, frame, alpha)
end

-- The game doesn't say when a unit is behind a wall, but it fades the base plate: to between
-- nameplateMinAlpha and nameplateMaxAlpha by distance, times nameplateOccludedAlphaMult behind a wall. So
-- anything well under the lowest without a wall is behind one. False if the game won't say, or if the
-- player's settings leave no difference to see.
function ns.BehindWall(plate)
    local alpha = Safe(plate.GetAlpha, plate)
    if IsSecret(alpha) then partyPlates.faintest = "secret" return false end
    if type(alpha) ~= "number" or alpha < 0.01 then return false end -- 0: the plate is only just appearing
    if type(partyPlates.faintest) ~= "string" then
        partyPlates.faintest = math.min(partyPlates.faintest or 1, math.floor(alpha * 100 + 0.5) / 100)
    end
    local clear = tonumber(ReadCVar("nameplateMinAlpha")) or 0.6
    local others = tonumber(ReadCVar("nameplateNotSelectedAlpha")) or -1
    if others >= 0 then clear = math.min(clear, others) end
    local walled = (tonumber(ReadCVar("nameplateMaxAlpha")) or 1)
        * (tonumber(ReadCVar("nameplateOccludedAlphaMult")) or 0.4)
    return walled < clear and alpha < (walled + clear) / 2
end

local function KeepSolid(plate, level)
    local fuiPlate = rawget(plate, "foreverPlate")
    -- While ForeverUI draws the plates, the game's own is meant to stay invisible, even where ForeverUI
    -- shows nothing (its Hide pets, say).
    local frame = fuiPlate and Safe(fuiPlate.IsShown, fuiPlate) and fuiPlate
        or not (fuiPlate and ns.ForeverUINameplates()) and rawget(plate, "UnitFrame") or nil
    if frame and Safe(frame.IsForbidden, frame) then frame = nil end
    if frame and frame == solidFrames[plate] then
        if solidLevel[frame] ~= level then
            solidLevel[frame] = level
            SetSolid(frame)
        end
        return
    end
    ReleaseSolid(plate)
    if not frame then return end
    if not hookedSolid[frame] then
        hookedSolid[frame] = true
        pcall(hooksecurefunc, frame, "SetAlpha", function(self, alpha)
            if settingSolid or solidAlpha[self] == nil then return end
            solidAlpha[self] = alpha
            SetSolid(self)
        end)
    end
    local ok, alpha = pcall(frame.GetAlpha, frame)
    if not ok then alpha = 1 end -- (a secret alpha can be put back, but not tested)
    solidFrames[plate], solidAlpha[frame], solidLevel[frame] = frame, alpha, level
    if frame.SetIgnoreParentAlpha then pcall(frame.SetIgnoreParentAlpha, frame, true) end
    SetSolid(frame)
end

-- ForeverUI hides some plates by its own rules (Only show my target, its lists, its plate limit).
-- Those rules don't apply to a nameplate that hovering, selecting or Always On shows, so while a plate is in
-- forced, ForeverUI is told to show it.
local forced = {} -- ForeverUI plate -> true
local wrappedModule
local function ForceForever(plate, on)
    local fuiPlate = rawget(plate, "foreverPlate")
    if not fuiPlate or (not on and not forced[fuiPlate]) then return end
    local module = ns.ForeverUINameplates()
    if not module then
        forced[fuiPlate] = nil
        return
    end
    if wrappedModule ~= module and type(module.ShouldShow) == "function" then
        wrappedModule = module
        local original = module.ShouldShow
        module.ShouldShow = function(unit, ...)
            for frame in pairs(forced) do
                if unit and rawget(frame, "unit") == unit then return true, "Nameplates on Hover" end
            end
            return original(unit, ...)
        end
    end
    local was = forced[fuiPlate]
    forced[fuiPlate] = on and true or nil
    -- Asked again if ForeverUI's plate limit has hidden it since.
    if rawget(fuiPlate, "unit") and (on ~= (was or false) or (on and Safe(fuiPlate.IsShown, fuiPlate) == false)) then
        pcall(module.Update, fuiPlate)
    end
end

local function RevealAll()
    for plate in pairs(hiddenPlates) do RevealPlate(plate) end
    while next(hiddenAlpha) do UnhideFrame((next(hiddenAlpha))) end
end

-- In a raid, the raid units in your own group of five, without you: party1-4 didn't seem to find their
-- nameplates there. Empty outside a raid. Kept for a second.
do
local raidUnits, raidAskedAt = {}, nil
function ns.RaidSubgroup()
    if raidAskedAt and GetTime() - raidAskedAt < 1 then return raidUnits end
    local units = {}
    raidUnits, raidAskedAt = units, GetTime()
    local mine = Bool(IsInRaid) == true and Safe(UnitInRaid, "player")
    if IsSecret(mine) or type(mine) ~= "number" then return units end
    local function Group(i)
        local _, _, group = Safe(GetRaidRosterInfo, i)
        return not IsSecret(group) and type(group) == "number" and group or nil
    end
    local own = Group(mine)
    for i = 1, own and 40 or 0 do
        if i ~= mine and Group(i) == own then units[#units + 1] = "raid" .. i end
    end
    return units
end
end

-- For Open Report: how many of your party each way of finding their nameplates finds.
function ns.PartyTestLine()
    local function Plates(units)
        local count = 0
        for _, unit in ipairs(units) do
            if Safe(C_NamePlate.GetNamePlateForUnit, unit) then count = count + 1 end
        end
        return count
    end
    local there, same, inSubgroup = 0, 0, 0
    for i = 1, 4 do
        if Bool(UnitExists, "party" .. i) == true then there = there + 1 end
    end
    for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
        local unit = not Safe(plate.IsForbidden, plate) and PlateUnit(plate)
        if unit and Bool(UnitInSubgroup, unit) == true then inSubgroup = inSubgroup + 1 end
        for i = 1, 4 do
            if unit and Bool(UnitIsUnit, unit, "party" .. i) == true then same = same + 1 end
        end
    end
    local raid = ns.RaidSubgroup()
    return ("party of %d (%s): nameplates found by party unit %d, by raid unit %d of %d, by same unit %d, by subgroup %d"):format(
        there, Bool(IsInRaid) and "raid" or "no raid", Plates({ "party1", "party2", "party3", "party4" }),
        Plates(raid), #raid, same, inSubgroup)
end

-- What's true for every plate right now. Plates are compared as frames: asking whether a plate's
-- unit is your target can come back secret.
-- subgroup: the plates of party1-4, your own five (Party Members); the UnitIsUnit test can't be
-- used on a plate's unit (it found nobody in run 5).
local function Situation()
    local now = {
        target = Safe(C_NamePlate.GetNamePlateForUnit, "target"),
        self = Safe(C_NamePlate.GetNamePlateForUnit, "player"),
        subgroup = {},
        hiding = HidingWanted(),
        active = IsActive(),
        canHide = HidingPossible(),
    }
    for i = 1, 4 do
        local plate = Safe(C_NamePlate.GetNamePlateForUnit, "party" .. i)
        if plate then now.subgroup[plate] = true end
    end
    for _, unit in ipairs(ns.RaidSubgroup()) do
        local plate = Safe(C_NamePlate.GetNamePlateForUnit, unit)
        if plate then now.subgroup[plate] = true end
    end
    return now
end

-- Something of the plate can be seen. ForeverUI can leave a unit with no plate at all (Only show
-- my target), and the game's can be nearly invisible behind a wall: nothing to glow round then.
-- An alpha the game keeps secret counts as seen.
local function PlateOnScreen(plate)
    for _, frame in ipairs({ rawget(plate, "foreverPlate") or false, rawget(plate, "UnitFrame") or false }) do
        if frame and not Safe(frame.IsForbidden, frame) and Bool(frame.IsVisible, frame) == true then
            local alpha = Safe(frame.GetEffectiveAlpha, frame)
            if IsSecret(alpha) or (type(alpha) == "number" and alpha >= SHOWN_ALPHA) then return true end
        end
    end
    return false
end

-- Decides whether a plate shows, and gives it the glow it should have, or takes it away. Never your own
-- plate. Plates picked by /noh glow count as a group member's, with the preview's glow.
-- A friendly unit whose nameplate the game has locked away from add-ons (dungeons and raids) while it's
-- on: NOH can't hide it, so it stays over the unit's head.
local function LockedFriend(unit, plate)
    if not plate then plate = Safe(C_NamePlate.GetNamePlateForUnit, unit, true) end -- true: locked ones too
    if plate and Safe(plate.IsForbidden, plate) == true then return true end
    if plate or Bool(UnitIsFriend, "player", unit) ~= true then return false end
    -- In case the game didn't name it: go by the settings.
    local _, kind = IsInInstance()
    if (kind ~= "party" and kind ~= "raid") or ReadCVar("nameplateShowAll") == "0" then return false end
    local category = SafeClassify(unit)
    for _, info in ipairs(HOVER_SETTINGS) do
        if category and info[category] and ReadCVar(info.cvar) ~= "0" then return true end
    end
    return false
end

-- Whether hovering the unit under the mouse can show its nameplate at the cursor at all: its type is ticked
-- under Reveal For with its nameplates on in the game, or it's a member of a ticked group. An unticked type is left to the
-- game: what shows over its head is the game's (or ForeverUI's), and hovering adds nothing 
-- (it used to show at the cursor when none was showing). A unit the game won't classify is hovered
-- as before, so hovering doesn't stop where the game withholds what a unit is.
function ns.HoverWanted(now)
    if next(now.groups) ~= nil then return true end
    local category = SafeClassify("mouseover")
    if category == nil then return true end
    -- Ticked, and its nameplates on in the game: turned off there, the type stays ticked
    -- but hovering it shows nothing.
    return db.categories[category] and not TypeIsOff(category) or false
end

-- A player of the other faction you can't attack: the game gives them no nameplate, whatever its settings
-- (seen in game 2026-12-28), so NOH doesn't make one up. What the game won't say counts as no.
function ns.GameGivesNone(unit)
    return SafeClassify(unit) == "enemyPlayer" and Bool(UnitCanAttack, "player", unit) == false
end

-- Whether the unit under the mouse gets its nameplate at the cursor: only if none
-- would be showing over its head without the hover. One that only shows because someone else in its group
-- was hovered a moment ago doesn't count as showing. now is what ReadHover has found so far.
function ns.BelongsAtCursor(now)
    if not now.reveal or Bool(UnitIsUnit, "mouseover", "player") == true then return false end
    local plate = now.plate
    if LockedFriend("mouseover", plate) then return false end
    local wanted = ns.HoverWanted(now)
    if not plate then return wanted and not ns.GameGivesNone("mouseover") end
    -- The selected unit's is always showing. Nor while NOH can't hide the one there.
    if plate == Safe(C_NamePlate.GetNamePlateForUnit, "target") or not HidingPossible() then return false end
    if HidingWanted() then
        if next(now.groups) or IsTestUnit("mouseover") then return false end -- Always On shows it
        local person = Bool(UnitIsPlayer, "mouseover") == true or Bool(UnitPlayerControlled, "mouseover") == true
        if person and Bool(UnitIsFriend, "player", "mouseover") == true then return true end
    end
    if not wanted then return false end -- left to the game
    if HiddenByType("mouseover") then return true end
    -- NOH isn't hiding it. ForeverUI may be, by its own rules.
    local fuiPlate = ns.ForeverUINameplates() and rawget(plate, "foreverPlate")
    return fuiPlate and not forced[fuiPlate] and Safe(fuiPlate.IsShown, fuiPlate) == false or false
end

local function MarkPlate(plate, now)
    if not plate or Safe(plate.IsForbidden, plate) then return end
    local unit = plate == now.target and "target" or PlateUnit(plate)
    local test = testSparkle and testPlates[plate]
    if not unit then
        ReleaseSolid(plate)
        ReleaseSparkle(plate)
        ns.HideGuildName(plate)
        ns.HidePlateName(plate)
        return
    end
    local own = plate == now.self
    local guildmate = now.active and not own and ns.WantsGuildName(unit)
    local isPlayer = Bool(UnitIsPlayer, unit) == true
    local wanted = test or (db.enabled and not own)
    local memberOf = {} -- asked again for the glow
    local function Member(key)
        if testSparkle then return false end -- only the test's picks, so their number is the one asked for
        -- Groups of people are for players, groups of NPCs for NPCs.
        if (RELATIONSHIP_BY_KEY[key].npc or false) == isPlayer then return false end
        if memberOf[key] == nil then
            memberOf[key] = (key == "party" and now.subgroup[plate]) or RELATIONSHIP_TESTS[key](unit)
        end
        return memberOf[key]
    end
    local member = test          -- in a ticked group
    local revealed = hover.plate == plate and hover.reveal -- hovering it, or someone in its group
    if wanted then
        for _, info in ipairs(ns.RELATIONSHIPS) do
            if db.relationships[info.key] and Member(info.key) then
                member = true
                revealed = revealed or hover.groups[info.key]
            end
        end
    end
    local always = now.hiding and member
    -- Shown at the cursor instead, so not here as well.
    local atCursor = hover.atCursor and hover.plate == plate and now.canHide and not own and plate ~= now.target
    local hide = atCursor
    local byHover = false -- showing only because of a hover
    if not hide and now.canHide and not own and plate ~= now.target and not always then
        local friendlyPerson = (isPlayer or Bool(UnitPlayerControlled, unit) == true)
            and Bool(UnitIsFriend, "player", unit) == true
        local hidden = (now.hiding and friendlyPerson) or HiddenByType(unit)
        if revealed then byHover = hidden and true or false else hide = hidden end
    end
    -- The selected unit always shows its nameplate, whatever its type and whether that's ticked.
    local selected = plate == now.target and now.active
    if not own then ForceForever(plate, (revealed or always or selected) and not atCursor and true or false) end
    if hide then
        ReleaseSolid(plate)
        ReleaseSparkle(plate)
        ns.HideGuildName(plate)
        ConcealPlate(plate)
        -- Its name stands in for it, except the hovered unit's, which is at the cursor.
        if not atCursor and ns.NameOverHidden(unit) then ns.ShowPlateName(plate, unit) else ns.HidePlateName(plate) end
        return
    end
    ns.HidePlateName(plate)
    RevealPlate(plate)
    ns.QuietForeverHover(plate, byHover)
    -- Full opacity while hovered or revealed by a hover, and through Always On except behind a wall.
    if not own and (revealed or hover.plate == plate) then
        KeepSolid(plate, 1)
    elseif not own and always then
        KeepSolid(plate, ns.BehindWall(plate) and BEHIND_WALL_ALPHA or 1)
    else
        ReleaseSolid(plate)
    end
    local colors = wanted and PlateOnScreen(plate) and ns.SparkleColors(unit, Member)
    -- Only your real target gets the wider gap: /noh glow's picks look like group members
    local pad = plate == now.target and ns.SPARK_TARGET_PAD or nil
    if colors then ShowSparkle(plate, colors, pad) else ReleaseSparkle(plate) end
    if guildmate then ns.PlateGuildName(plate, ns.GlowRoom(colors, pad)) else ns.HideGuildName(plate) end
end

-- For /noh debug: what decides whether friendly players show a nameplate, a name or nothing.
function ns.DescribeFriendlyPlates()
    local settings = {}
    for _, cvar in ipairs({ "nameplateShowAll", "nameplateShowFriendlyPlayers", "nameplateShowOnlyNameForFriendlyPlayerUnits",
        "UnitNameFriendlyPlayerName", "nameplateShowFriendlyNpcs" }) do
        settings[#settings + 1] = cvar .. " " .. tostring(ReadCVar(cvar))
    end
    local all, players, hidden, forever, game = 0, 0, 0, 0, 0
    local glowing, picks, groups, subgroup = 0, 0, {}, Situation().subgroup
    for _ in pairs(sparkles) do glowing = glowing + 1 end
    for _ in pairs(testPlates) do picks = picks + 1 end
    for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
        all = all + 1
        if not Safe(plate.IsForbidden, plate) and IsFriendlyPlayer(PlateUnit(plate)) then
            players = players + 1
            for _, info in ipairs(ns.RELATIONSHIPS) do
                if (info.key == "party" and subgroup[plate]) or RELATIONSHIP_TESTS[info.key](PlateUnit(plate)) then
                    groups[info.key] = (groups[info.key] or 0) + 1
                end
            end
            if hiddenPlates[plate] then hidden = hidden + 1 end
            if CanBeSeen(rawget(plate, "foreverPlate")) then forever = forever + 1 end
            if CanBeSeen(rawget(plate, "UnitFrame")) then game = game + 1 end
        end
    end
    return {
        "game settings: " .. table.concat(settings, ", "),
        ("Always On and Hide Others: %s (hiding others now: %s), turned on by NOH: %s (on now: %s), left off: %s"):format(
            tostring(db.alwaysOn), tostring(HidingWanted()), Describe(db.turnedOn, 1), tostring(db.applied),
            Describe(db.leftOff, 1)),
        ("nameplates: %d, friendly players %d (hidden by NOH %d; showing: ForeverUI %d, game %d)"):format(
            all, players, hidden, forever, game),
        ("glowing: %d, picked by /noh glow %d; nearby friends %d, guild %d, party %d"):format(
            glowing, picks, groups.friends or 0, groups.guild or 0, groups.party or 0),
    }
end

-- /noh glow 5 picks five friendly players with a plate on screen, at random, and keeps those five until
-- it's typed again: someone who leaves is never replaced, and glows again when they're
-- back. With fewer about, people who arrive are picked until there have been five. It remembers people,
-- not plates.
local TEST_COUNT = 5 -- when /noh glow is given no number
local testCount = TEST_COUNT
local testPeople, testPeopleCount = {}, 0 -- who was picked (see TestPerson) -> true, and how many so far

-- Who a plate is for: their GUID, or the plate itself if the game keeps that secret (then they're
-- forgotten when the plate goes).
local function TestPerson(plate, unit)
    local guid = Safe(UnitGUID, unit)
    if IsSecret(guid) or type(guid) ~= "string" then return plate end
    return guid
end

local function PickTestPlates()
    local picked, others = {}, {}
    if db.enabled and testSparkle then -- nothing glows while NOH is off
        for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
            local unit = not Safe(plate.IsForbidden, plate) and PlateUnit(plate)
            if unit and IsFriendlyPlayer(unit) then
                local person = TestPerson(plate, unit)
                if testPeople[person] then
                    picked[plate] = true
                elseif hiddenPlates[plate] or PlateOnScreen(plate) then
                    others[#others + 1] = { plate = plate, person = person }
                end
            end
        end
        while testPeopleCount < testCount and #others > 0 do
            local new = table.remove(others, math.random(#others))
            testPeopleCount = testPeopleCount + 1
            testPeople[new.person] = true
            picked[new.plate] = true
        end
    end
    testPlates = picked
end

local function MarkPlates()
    PickTestPlates()
    pcall(ns.Card.NotePlateSizes)
    local now, onScreen = Situation(), {}
    if not now.canHide then RevealAll() end
    RaiseTarget(now.target ~= now.self and now.target or nil)
    for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
        onScreen[plate] = true
        MarkPlate(plate, now)
    end
    -- Plates the game has taken away.
    for plate in pairs(sparkles) do
        if not onScreen[plate] then ReleaseSparkle(plate) end
    end
    ns.HideGuildNamesExcept(onScreen)
    ns.HidePlateNamesExcept(onScreen)
    for plate in pairs(hiddenPlates) do
        if not onScreen[plate] then hiddenPlates[plate] = nil end
    end
    for plate in pairs(solidFrames) do
        if not onScreen[plate] then ReleaseSolid(plate) end
    end
end

ns.MarkPlates = MarkPlates

-- ForeverUI and the game's Classic-style nameplates light up the one under the mouse, but the game sends
-- no event when the mouse leaves a unit, so the light can stay on. Once the mouse has left a plate,
-- ForeverUI is asked to look at its own again, and the game's light is put out.
local lit -- the plate last under the mouse
function ns.ClearHighlight()
    local under = Safe(C_NamePlate.GetNamePlateForUnit, "mouseover")
    if under == lit then return end
    local plate = lit
    lit = under
    if not plate or Safe(plate.IsForbidden, plate) then return end
    local module, fuiPlate = ns.ForeverUINameplates(), rawget(plate, "foreverPlate")
    if module and fuiPlate then
        local unit = rawget(fuiPlate, "unit")
        if unit and type(module.Marks) == "function" then pcall(module.Marks, fuiPlate, unit) end
        return
    end
    local frame = rawget(plate, "UnitFrame")
    if not frame or Safe(frame.IsForbidden, frame) then return end
    local light = rawget(frame, "selectionHighlight") -- the target's stays on
    if light and plate ~= Safe(C_NamePlate.GetNamePlateForUnit, "target") then pcall(light.Hide, light) end
    local options = rawget(frame, "optionTable")
    if options and options.nameMouseoverColor and CompactUnitFrame_UpdateName then
        pcall(CompactUnitFrame_UpdateName, frame) -- its name turns yellow under the mouse
    end
end

-- Turns /noh glow on or off. With a number it turns on (or stays on) with a fresh pick of that
-- many; 0 turns it off. Returns whether it is now on, how many players it picked, and how many it
-- is after.
function ns.ToggleTestSparkle(number)
    if number then testSparkle = number > 0 else testSparkle = not testSparkle end
    testCount = number or TEST_COUNT
    testPlates, testPeople, testPeopleCount = {}, {}, 0
    if db then MarkPlates() end
    local count = 0
    for _ in pairs(testPlates) do count = count + 1 end
    return testSparkle, count, testCount
end

-- The events mark a plate as soon as it appears, and clear it before the game hands it to someone
-- else; the check on a timer catches everything else (your target, groups, fading, settings).
local marker = CreateFrame("Frame")
marker:RegisterEvent("NAME_PLATE_UNIT_ADDED")
marker:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
marker:RegisterEvent("PLAYER_TARGET_CHANGED") -- so the glow follows the plate's new size at once
marker:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_TARGET_CHANGED" then
        if db then
            ns.Refresh() -- selecting the hovered unit puts its nameplate back over its head
            MarkPlates()
        end
        return
    end
    local plate = db and Safe(C_NamePlate.GetNamePlateForUnit, unit)
    if not plate then return end
    if event == "NAME_PLATE_UNIT_ADDED" then
        if hover.atCursor then ns.Refresh() end -- it may be the hovered unit's
        MarkPlate(plate, Situation())
    else
        if hover.plate == plate then hover = NO_HOVER end
        if raised and raised.plate == plate then LowerTarget() end
        ReleaseSolid(plate)
        local fuiPlate = rawget(plate, "foreverPlate")
        if fuiPlate then forced[fuiPlate] = nil end
        testPlates[plate] = nil -- the next unit to get this plate wasn't picked
        testPeople[plate] = nil -- only there if the game kept their GUID secret
        ReleaseSparkle(plate)
        ns.HideGuildName(plate)
        ns.HidePlateName(plate)
        -- Its frames stay hidden (OnSetAlpha) until the game hands them to someone, and
        -- MarkPlate decides again.
        hiddenPlates[plate] = nil
    end
end)

-- Crowds: where the game is at its limit of 40 nameplates, some units get none and keep
-- their name, whatever the settings say, with or without NOH. A chat line says so on arriving, and again
-- the first time in a visit a setting that decides which nameplates show is changed; the settings page
-- says so while there. The state lives in db.crowd, so a reload doesn't repeat the message:
--   inside: in such an area; center: where (UnitPosition, or the zone's names where that's withheld);
--   leftAt: when the last one was left (GetTime); toldChange: the change message has been shown since the
--   arrival message last was (crowds within 5 minutes of each other count as one);
--   seenAt: the last check, to tell a stale state (a client restart resets GetTime) from a reload.
ns.CROWD = {
    LIMIT = 40,   -- the game's nameplates at most
    RANGE = 60,   -- yards from where it was reached before the area is left, about how far nameplates reach
    QUIET = 300,  -- seconds out of every crowded area before the arrival message can show again
    CHECK = 1,    -- seconds between checks
    ARRIVAL = "there are more units around you than the game has nameplates for. wow makes 40 at most, so "
        .. "some units won't get one and keep their name instead, whatever your settings say. NOH just makes it easier to notice.",
    CHANGE = "with this many units around, the game can't give every one a nameplate (40 at most), so that "
        .. "change may not seem to apply to all of them. That's the game, with or without NOH.",
    NOTE = "There are more units nearby than the game's 40 nameplates, so some won't get one and keep "
        .. "their name instead. The game does this without NOH too.",
}
do
    local crowd = ns.CROWD
    local lastCheck = 0

    local function Where()
        local ok, y, x, _, instance = pcall(UnitPosition, "player")
        if ok and type(y) == "number" and type(x) == "number" and not IsSecret(y) and not IsSecret(x) then
            return { x = x, y = y, instance = instance }
        end
        local zoneOk, zone = pcall(GetRealZoneText)
        local subOk, sub = pcall(GetSubZoneText)
        return { zone = tostring(zoneOk and zone or "") .. "/" .. tostring(subOk and sub or "") }
    end

    local function Away(here, center)
        if here.zone or center.zone then return here.zone ~= center.zone end
        if here.instance ~= center.instance then return true end
        local dx, dy = here.x - center.x, here.y - center.y
        return dx * dx + dy * dy > crowd.RANGE * crowd.RANGE
    end

    local function AtLimit()
        local plates = Safe(C_NamePlate.GetNamePlates)
        return type(plates) == "table" and #plates >= crowd.LIMIT
    end

    local function Changed()
        if ns.RefreshOptions then ns.RefreshOptions() end
    end

    local function Leave(state, now)
        state.inside, state.center = false, nil -- toldChange stays: crowds count as one
        state.leftAt = now -- each leave starts the quiet time over
        Changed()
    end

    function crowd.Check()
        local now = GetTime()
        if now - lastCheck < crowd.CHECK then return end
        lastCheck = now
        db.crowd = type(db.crowd) == "table" and db.crowd or {}
        local state = db.crowd
        if state.seenAt and (now < state.seenAt or now - state.seenAt > crowd.QUIET) then
            wipe(state) -- left over from before a client restart, or from long ago
        end
        state.seenAt = now
        if state.leftAt and now < state.leftAt then state.leftAt = nil end
        -- NOH turned off or stepping aside: the area isn't left by that, so
        -- turning NOH back on, or unticking Ignored In, there brings the page's line straight back. Moving
        -- away meanwhile is noticed once NOH is working again.
        if not IsActive() then return end
        if not Settled() then return end -- just after a loading screen: wait, without leaving
        local here = Where()
        if state.inside then
            if Away(here, state.center) then
                -- Still at the limit: the same crowd, carried along. Otherwise it's been left.
                if AtLimit() then state.center = here else Leave(state, now) end
            end
            return
        end
        if not AtLimit() then return end
        state.inside, state.center = true, here
        -- After the quiet time, both messages can show again; sooner, it's the same conglomerate of crowds.
        if not state.leftAt or now - state.leftAt > crowd.QUIET then
            state.toldChange = nil
            ns.Say(ns.WARNING_RED_CODE .. crowd.ARRIVAL .. "|r")
        end
        state.leftAt = nil
        Changed()
    end

    -- A setting that decides which nameplates show was changed, in NOH or the game: said once, then not again
    -- until the arrival message can show again.
    function crowd.NoteChange()
        local state = db and db.crowd
        if type(state) ~= "table" or not state.inside or state.toldChange or not IsActive() then return end
        state.toldChange = true
        ns.Say(ns.WARNING_RED_CODE .. crowd.CHANGE .. "|r")
    end

    -- For Open Report and /noh crowd: how many nameplates the game has now, and the crowd state.
    function crowd.Describe()
        local plates = Safe(C_NamePlate.GetNamePlates)
        local count = type(plates) == "table" and #plates or "?"
        local state = type(db.crowd) == "table" and db.crowd or {}
        local now = GetTime()
        return ("nameplates now %s of %d, crowd: %s%s"):format(tostring(count), crowd.LIMIT,
            state.inside and "inside" or "outside",
            state.leftAt and (", left %ds ago"):format(now - state.leftAt) or "")
    end

    -- The settings page's line, or nil.
    function crowd.Note()
        local state = db and db.crowd
        if type(state) == "table" and state.inside and IsActive() then return crowd.NOTE end
    end
end

-- A chat line on arriving in a place ticked under Ignored In, in the warning red:
-- once on arriving (a fresh login counts), not on a reload, and not again on coming back within a minute,
-- so walking along a city's edge doesn't repeat it. State in db.aside: place (where it was said: "city",
-- "dungeon" or "raid"), seenAt (the last check, GetTime), leftAt (place -> when it was left).
ns.ASIDE_SAY = { CHECK = 1, AGAIN = 60 }
do
    local say = ns.ASIDE_SAY
    local lastCheck = 0
    function say.Check()
        local now = GetTime()
        if now - lastCheck < say.CHECK or not Settled() then return end
        lastCheck = now
        db.aside = type(db.aside) == "table" and db.aside or {}
        local state = db.aside
        if state.seenAt and (now < state.seenAt or now - state.seenAt > 300) then wipe(state) end
        state.seenAt = now
        state.leftAt = type(state.leftAt) == "table" and state.leftAt or {}
        local why = ns.SteppingAside()
        local place = why ~= "off" and why or nil
        if place == state.place then return end
        if state.place then state.leftAt[state.place] = now end
        state.place = place
        local left = place and state.leftAt[place]
        if place and not (left and now >= left and now - left < say.AGAIN) then
            local text = ns.SteppingAsideText()
            if text then ns.Say(ns.WARNING_RED_CODE .. text .. "|r") end
        end
    end
end

local sinceMark = 0
marker:SetScript("OnUpdate", function(_, elapsed)
    KeepConcealed()
    sinceMark = sinceMark + elapsed
    if sinceMark < MARK_INTERVAL or not db then return end
    sinceMark = 0
    ns.TEST_ALONE.Finish() -- first, so WatchSettings doesn't take its changes for the player's
    WatchSettings()
    Sync()
    ns.CROWD.Check()
    ns.ASIDE_SAY.Check()
    DISTANCE.Update()
    ns.SCALE.Update()
    if ns.RefreshMinimapWarning then ns.RefreshMinimapWarning() end
    if ns.WatchGameOptions then ns.WatchGameOptions() end
    MarkPlates()
end)
