local _, ns = ...

-- I'd Hit That: a straw target, a traffic light, an archer's paper target or a duck (db.hitThatStyle) beside your
-- target's nameplate. The straw target's plain back shows while NOH can follow the fight, and it turns its red and
-- white bullseye to you while you're behind the unit. The light goes green, the paper unrolls, and the duck, which
-- is hidden behind a board, slides all the way out.
-- Which way a unit faces can't be read, but it faces whoever it's attacking. You're in melee range and facing it, so
-- it's guessed to be MOB_YARDS straight ahead of you. Seen from there, you're behind it if the one it's attacking is on
-- the other side. Without a victim in your party whose place the game gives (it gives none in dungeons and raids),
-- there's nothing to go by, so nothing shows.

local IsSecret, Bool = ns.IsSecret, ns.Bool

local MOB_YARDS = 4 -- a guess
local BEHIND_DEGREES = 100 -- how far round from its victim you must be; 90 is exactly side on
local EVERY = 0.1
local LINGER = 1 -- seconds it stays, back or off, once NOH can't follow the fight, so it doesn't blink
local SPELL_RETRY = 5 -- seconds before looking again for an ability from BEHIND_SPELLS when none was found
local DISC_SIZE = 32
local DISC_GAP = 4
local DISC_LEVEL = 2100 -- over your target's nameplate and its texts, which Core.lua raises to 2000 (TARGET_LEVEL)
local TURN_SECONDS = 0.3 -- from one side to the other
local ROLL_SECONDS = 0.2 -- the paper target, up or out
local SLIDE_SECONDS = 0.15 -- the duck, out or back (twice as fast)
-- Pictures of it turning, from its back to its front, drawn by tester/scripts/bullseye.mjs: 32 for each side of the
-- nameplate, one side's under the other's, in the order of ns.HIT_THAT_SIDES. It's angled in from
-- the left and right, and down from the top and the bottom, and rests at the same angle on its back and its front.
local PICTURE = "Interface\\AddOns\\NameplatesOnHover\\Media\\Bullseye.tga"
local COLUMNS, FRAMES = 8, 32
-- The paper target unrolling, from rolled up to open, drawn by tester/scripts/archer.mjs: the same for every side.
local ARCHER_PICTURE = "Interface\\AddOns\\NameplatesOnHover\\Media\\Archer.tga"
local ARCHER_FRAMES = 16 -- COLUMNS to a row, too
-- The style that changes at once: off on the left, on on the right, drawn by tester/scripts/trafficlight.mjs.
local STILL_PICTURES = {
    LIGHT = "Interface\\AddOns\\NameplatesOnHover\\Media\\TrafficLight.tga",
}
-- The duck, facing left, drawn by tester/scripts/duck.mjs. It slides out from behind a wooden board (booth.mjs), like the
-- ducks of a fairground shooting gallery. The board is its own, as a nameplate can have icons, bare text or nothing
-- at that edge to hide it. Only the part past the board is drawn.
local DUCK_PICTURE = "Interface\\AddOns\\NameplatesOnHover\\Media\\Duck.tga"
local BOOTH_PICTURE = "Interface\\AddOns\\NameplatesOnHover\\Media\\Booth.tga"
local BOOTH_FROM, BOOTH_TO = 2 / 16, 14 / 16 -- the board's rows in its picture
local BOOTH_SIZE = 6 -- its thickness; it's as long as DISC_SIZE
local DUCK_SIZE = 28 -- so all of it out, with 2 px still behind the board, the two fill DISC_SIZE
local UNITS = { "party1", "party2", "party3", "party4", "pet", "partypet1", "partypet2", "partypet3", "partypet4" }

-- Where it can go: its own point, the nameplate's, and which way it's moved away. In the order of the
-- pictures in Bullseye.tga.
ns.HIT_THAT_SIDES = {
    { key = "LEFT", point = "RIGHT", to = "LEFT", x = -1, y = 0 },
    { key = "RIGHT", point = "LEFT", to = "RIGHT", x = 1, y = 0 },
    { key = "TOP", point = "BOTTOM", to = "TOP", x = 0, y = 1 },
    { key = "BOTTOM", point = "TOP", to = "BOTTOM", x = 0, y = -1 },
}
-- The one chosen, and its place in that list.
function ns.HitThatSide()
    for i, side in ipairs(ns.HIT_THAT_SIDES) do
        if side.key == ns.db.hitThatSide then return side, i end
    end
    return ns.HIT_THAT_SIDES[1], 1
end

-- What it looks like, in the settings page's order.
ns.HIT_THAT_STYLES = { { key = "LIGHT", label = "Traffic Light" }, { key = "STRAW", label = "Straw Target" },
    { key = "ARCHER", label = "Archer" }, { key = "DUCK", label = "Duck" } }
function ns.HitThatStyle()
    for _, style in ipairs(ns.HIT_THAT_STYLES) do
        if style.key == ns.db.hitThatStyle then return style.key end
    end
    return ns.HIT_THAT_STYLES[1].key
end

local disc
local behindNow, turned = false, 0 -- turned: 0 on its back, 1 on its front, between while turning
local newTarget = false -- another unit was selected: it starts on its back
local followedAt -- when NOH last could follow the fight, for this target
local playing, playFront = false, false -- /noh disc: on any unit you select, turned by hand
local broken = false
local driver = CreateFrame("Frame")
driver:Hide()

local function Number(value)
    return not IsSecret(value) and type(value) == "number" and value or nil
end

local function At(unit)
    local ok, x, y = pcall(UnitPosition, unit)
    if ok then return Number(x), Number(y) end
end

local function ID(unit)
    local ok, id = pcall(UnitGUID, unit)
    return ok and not IsSecret(id) and type(id) == "string" and id or nil
end

-- Every ability of every class that has to be used from behind the target, all ranks (each has its own ID): all those
-- a player can learn whose description says so in the spell data of game version 1.60.1.71619. Two classes have any.
-- All reach 5 yards. (Left out: Shadowstrike, which takes you behind the target itself.)
local BEHIND_SPELLS = {
    -- Rogue
    53, 2589, 2590, 2591, 8721, 11279, 11280, 11281, 25300, -- Backstab
    8676, 8724, 8725, 11267, 11268, 11269, -- Ambush
    703, 8631, 8632, 8633, 11289, 11290, -- Garrote
    -- Druid
    5221, 6800, 8992, 9829, 9830, -- Shred
    6785, 6787, 9866, 9867, -- Ravage
    9005, 9823, 9827, -- Pounce
}
local function Knows(spell)
    local book = C_SpellBook
    return Bool(book and (book.IsSpellKnownOrInSpellBook or book.IsSpellKnown) or IsPlayerSpell, spell) == true
end

-- Those your character knows, also used to ask whether the target is in reach. Nil if there are none.
local behindSpells, lookAgainAt = nil, 0
local function BehindSpells()
    if lookAgainAt and GetTime() >= lookAgainAt then
        local found = {}
        for _, spell in ipairs(BEHIND_SPELLS) do
            if Knows(spell) then found[#found + 1] = spell end
        end
        behindSpells = found[1] and found or nil
        lookAgainAt = not behindSpells and GetTime() + SPELL_RETRY or nil -- found: until the spellbook changes
    end
    return behindSpells
end
-- By the first ability the game gives a plain answer for.
local function InReach()
    for _, spell in ipairs(BehindSpells() or {}) do
        local ok, near = pcall(C_Spell.IsSpellInRange, spell, "target")
        if ok and not IsSecret(near) and near ~= nil then return near end
    end
    return false
end
function ns.HitThatHasAbility() return BehindSpells() ~= nil end

-- A texture filling frame, for ns.PaintHitThat to paint, here and on the settings page.
function ns.NewHitThatPicture(frame)
    local picture = frame:CreateTexture(nil, "OVERLAY")
    picture:SetAllPoints()
    picture.booth = frame:CreateTexture(nil, "OVERLAY", nil, 1) -- over the duck
    picture.booth:SetTexture(BOOTH_PICTURE, "CLAMP", "CLAMP", "TRILINEAR")
    picture.booth:Hide()
    return picture
end

-- The board along the edge nearest the nameplate, and the part of the duck that's out past it: its beak first at the
-- left and the right (where it faces right), its head at the top, its bottom at the bottom.
local function PaintDuck(picture, out, side)
    local across = side.x ~= 0
    local frame, booth, under = picture:GetParent(), picture.booth, DISC_SIZE - DUCK_SIZE
    booth:ClearAllPoints()
    booth:SetPoint(side.point, frame, side.point)
    booth:SetSize(across and BOOTH_SIZE or DISC_SIZE, across and DISC_SIZE or BOOTH_SIZE)
    if across then -- upright: its left end at the top
        booth:SetTexCoord(0, BOOTH_FROM, 1, BOOTH_FROM, 0, BOOTH_TO, 1, BOOTH_TO)
    else
        booth:SetTexCoord(0, 1, BOOTH_FROM, BOOTH_TO)
    end
    picture:SetTexture(DUCK_PICTURE, "CLAMP", "CLAMP", "TRILINEAR")
    picture:ClearAllPoints()
    picture:SetPoint(side.point, frame, side.point, side.x * under, side.y * under)
    picture:SetSize(across and DUCK_SIZE * out or DUCK_SIZE, across and DUCK_SIZE or DUCK_SIZE * out)
    if side.key == "LEFT" then
        picture:SetTexCoord(0, out, 0, 1)
    elseif side.key == "RIGHT" then
        picture:SetTexCoord(out, 0, 0, 1)
    elseif side.key == "TOP" then
        picture:SetTexCoord(0, 1, 0, out)
    else
        picture:SetTexCoord(0, 1, 1 - out, 1)
    end
end

-- Shows the chosen style, for the chosen side, for how far it has turned: 0 on its back or off, 1 on its front or on.
-- style: another one than the chosen, as on the left of the nameplate, for the settings page's pictures of them all.
function ns.PaintHitThat(picture, howFar, style)
    local side, place = ns.HitThatSide()
    if style then side, place = ns.HIT_THAT_SIDES[1], 1 end
    style = style or ns.HitThatStyle()
    picture.booth:SetShown(style == "DUCK")
    picture:SetShown(style ~= "DUCK" or howFar > 0) -- none of the duck while it's off: with no width, it would show whole
    if style == "DUCK" then return PaintDuck(picture, howFar, side) end
    picture:ClearAllPoints()
    picture:SetAllPoints()
    local still = STILL_PICTURES[style]
    local archer = style == "ARCHER"
    picture:SetTexture(still or archer and ARCHER_PICTURE or PICTURE, "CLAMP", "CLAMP", "TRILINEAR")
    if still then
        local left = howFar >= 0.5 and 0.5 or 0
        picture:SetTexCoord(left, left + 0.5, 0, 1)
        return
    end
    local frames = archer and ARCHER_FRAMES or FRAMES
    local index = (archer and 0 or place - 1) * frames + math.floor(howFar * (frames - 1) + 0.5)
    local column, row = index % COLUMNS, math.floor(index / COLUMNS)
    local rows = (archer and 1 or #ns.HIT_THAT_SIDES) * frames / COLUMNS
    picture:SetTexCoord(column / COLUMNS, (column + 1) / COLUMNS, row / rows, (row + 1) / rows)
end

-- How far it has turned, or slid, elapsed seconds later, on its way to goal (0 or 1). The traffic light changes at once.
function ns.TurnHitThat(howFar, goal, elapsed)
    local style = ns.HitThatStyle()
    if STILL_PICTURES[style] then return goal end
    local step = elapsed / (style == "DUCK" and SLIDE_SECONDS or style == "ARCHER" and ROLL_SECONDS or TURN_SECONDS)
    return goal > howFar and math.min(howFar + step, goal) or math.max(howFar - step, goal)
end

local function PaintDisc()
    disc.style, disc.paintedSide = ns.HitThatStyle(), ns.HitThatSide()
    ns.PaintHitThat(disc.picture, turned)
end

local function TurnDisc(elapsed)
    if not disc or not disc:IsShown() then return end
    local goal = behindNow and 1 or 0
    if turned == goal then return end
    turned = ns.TurnHitThat(turned, goal, elapsed)
    PaintDisc()
end

local function HideDisc()
    behindNow = false
    if disc then disc:Hide() end
end

local function Size(region, method)
    local ok, size = pcall(region[method], region)
    return ok and Number(size) or nil
end

local function Shows(region) return region ~= nil and Bool(region.IsShown, region) == true end

-- How far what else sits at that side of ForeverUI's nameplate sticks out, in the nameplate's units.
local function ForeverRoom(plate, forever, side)
    local function Text(key, gap)
        local text = rawget(forever, key)
        return Shows(text) and gap + (Size(text, "GetStringWidth") or 30) or 0
    end
    if side == "TOP" then -- your debuffs, borrowed from the game's nameplate
        local auras = rawget(plate, "UnitFrame") and rawget(plate.UnitFrame, "AurasFrame")
        local list = auras and rawget(auras, "DebuffListFrame")
        local height = list and Bool(list.IsVisible, list) == true and ns.ContentHeight(list, 2)
        return height and 4 + height or 0
    elseif side == "BOTTOM" then
        -- Under the cast bar while there's one, and under the line below the nameplate.
        local cast, title = rawget(forever, "cast"), rawget(forever, "title")
        local room = Shows(cast) and 4 + (Size(cast, "GetHeight") or 16) + ns.ForeverPush(forever) or 0
        return math.max(room, Shows(title) and 1 + (Size(title, "GetStringHeight") or 10) or 0)
    end
    local ok, arrow = pcall(ns.ForeverArrowReach, forever)
    local room = ok and Number(arrow) or 0
    if side == "RIGHT" then return math.max(room, Text("quest", 4), Text("threatPct", 3)) end
    return math.max(room, Shows(rawget(forever, "raidMark")) and 25 or 0)
end

-- The same for the game's nameplate, past its name, bars (its cast bar too), level and debuffs, which ns.NameplateRegion goes round.
local function GameRoom(plate, side)
    local unitFrame = rawget(plate, "UnitFrame")
    if not unitFrame then return 0 end
    local auras = rawget(unitFrame, "AurasFrame")
    local function Icons(key)
        local list = auras and rawget(auras, key)
        if not list or Bool(list.IsVisible, list) ~= true or not ns.ContentHeight(list, 2) then return 0 end
        return 5 + (Size(list, "GetWidth") or 25)
    end
    if side == "LEFT" then -- in a row: the raid mark, the elite or rare mark, the unit's own buffs
        return (Shows(rawget(unitFrame, "RaidTargetFrame")) and 22 or 0)
            + (Shows(rawget(unitFrame, "ClassificationFrame")) and 20 or 0) + Icons("BuffListFrame")
    elseif side == "RIGHT" then
        return Icons("CrowdControlListFrame") + Icons("LossOfControlFrame")
    end
    return 0
end

-- The same place beside a sample nameplate (ns.NewPreviewPlate) with the same parent, for the settings page. side: one of
-- ns.HIT_THAT_SIDES, the chosen one if left out.
ns.HIT_THAT_SIZE = DISC_SIZE
function ns.PlaceHitThatSample(frame, sample, side)
    side = side or ns.HitThatSide()
    local scale = Size(sample, "GetScale") or 1 -- ForeverUI's is enlarged, the disc isn't, as in Beside
    local gap = DISC_GAP + (rawget(sample, "health") and ForeverRoom(sample, sample, side.key) * scale or 0)
    frame:ClearAllPoints()
    frame:SetPoint(side.point, sample, side.to, side.x * gap, side.y * gap)
end

-- What the disc goes beside, and how far off.
local function Beside(plate, side)
    local forever = rawget(plate, "foreverPlate")
    local part = Shows(forever) and forever or ns.NameplateRegion(plate, disc)
    local room = part == forever and ForeverRoom(plate, forever, side) or part ~= plate and GameRoom(plate, side) or 0
    -- ForeverUI enlarges your target's nameplate; the disc keeps its own size.
    local theirs, ours = Size(part, "GetEffectiveScale"), Size(disc, "GetEffectiveScale")
    if theirs and ours and ours > 0 then room = room * theirs / ours end
    return part, DISC_GAP + room
end

-- Part of the nameplate, the way NOH's own labels are. On another unit it starts on its back (then returns true).
local function Attach(plate)
    if not disc then
        disc = CreateFrame("Frame", nil, UIParent)
        disc:SetSize(DISC_SIZE, DISC_SIZE)
        disc:EnableMouse(false)
        disc:Hide()
        disc.picture = ns.NewHitThatPicture(disc)
    end
    local new = disc:GetParent() ~= plate
    if new then
        disc:SetParent(plate)
        disc:SetFrameLevel(DISC_LEVEL)
    end
    local fuiPlate = rawget(plate, "foreverPlate")
    ns.LayerWith(disc, fuiPlate and fuiPlate:IsShown() and fuiPlate or rawget(plate, "UnitFrame") or plate)
    local side = ns.HitThatSide()
    local beside, gap = Beside(plate, side.key)
    if new or disc.beside ~= beside or disc.gap ~= gap or disc.side ~= side then
        disc.beside, disc.gap, disc.side = beside, gap, side
        disc:ClearAllPoints()
        disc:SetPoint(side.point, beside, side.to, side.x * gap, side.y * gap)
    end
    local starting = new or newTarget or not disc:IsShown()
    newTarget = false
    if starting then turned = 0 end
    if starting or disc.style ~= ns.HitThatStyle() or disc.paintedSide ~= side then PaintDisc() end
    disc:Show()
    return starting
end

local function TargetPlate()
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, "target")
    return ok and not IsSecret(plate) and plate or nil
end

-- Who your target is attacking: "player", one of UNITS, or nil if it's none of them or the game won't say. By ID, as
-- UnitIsUnit gives nothing for party members.
local function Victim()
    local id = ID("targettarget")
    if not id then return nil end
    if id == ID("player") then return "player" end
    for _, unit in ipairs(UNITS) do
        if id == ID(unit) then return unit end
    end
end

-- Whether NOH can follow the fight, and whether you're behind your target.
local function Read()
    -- The unit's fight, not yours: the bullseye has to show while you're still walking up to it.
    if Bool(UnitAffectingCombat, "target") == false then return false end
    local victim = Victim()
    if not victim then return false end
    local x, y = At("player")
    local ok, facing = pcall(GetPlayerFacing)
    facing = ok and Number(facing) or nil
    if not (x and y and facing) then return false end
    if victim == "player" then -- alone, there's nobody it could turn to
        return Bool(IsInGroup) == true or Bool(UnitExists, "pet") == true, false
    end
    local theirX, theirY = At(victim)
    if not (theirX and theirY) then return false end
    if not InReach() then return true, false end
    -- Facing 0 is north, turning towards west; UnitPosition gives north first, then west.
    local aheadX, aheadY = math.cos(facing), math.sin(facing)
    local fromX, fromY = theirX - (x + MOB_YARDS * aheadX), theirY - (y + MOB_YARDS * aheadY)
    local away = math.sqrt(fromX * fromX + fromY * fromY)
    if away <= 0.5 then return true, false end
    -- The angle at the unit between you and its victim.
    local cosine = -(fromX * aheadX + fromY * aheadY) / away
    return true, cosine < math.cos(math.rad(BEHIND_DEGREES))
end

local function Look()
    local plate
    if BehindSpells() and not ns.SteppingAside() and Bool(UnitExists, "target") == true and Bool(UnitCanAttack, "player", "target") == true
        and Bool(UnitIsDead, "target") ~= true then
        plate = TargetPlate()
    end
    if not plate then return HideDisc() end
    local following, behind = Read()
    if following then
        followedAt = GetTime()
    elseif not followedAt or GetTime() - followedAt > LINGER then
        return HideDisc()
    end
    Attach(plate)
    behindNow = following and behind or false
end

-- The disc on whatever is selected, for playing with its look. True if it has a nameplate to be on.
local function Play()
    local plate = TargetPlate()
    if not plate then
        HideDisc()
        return false
    end
    if Attach(plate) then playFront = false end
    behindNow = playFront
    return true
end

-- Starts or stops it, after a change to its setting and after a loading screen.
function ns.RefreshHitThat()
    local on = not broken and ns.db ~= nil and (ns.db.hitThat or playing) or false
    driver:SetShown(on)
    if not on then HideDisc() end
end

local waited = 0
driver:SetScript("OnUpdate", function(_, elapsed)
    TurnDisc(elapsed)
    waited = waited + elapsed
    if waited < EVERY then return end
    waited = 0
    local ok, err = pcall(playing and Play or Look)
    if not ok then
        broken, playing = true, false -- until the next reload
        ns.RefreshHitThat()
        err = IsSecret(err) and "(secret)" or tostring(err)
        ns.KeepError("I'd Hit That failed: " .. err)
        ns.Say("|cffff6666I'd Hit That ran into a problem and stopped.|r Type /reload to start it again.")
    end
end)

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "SPELLS_CHANGED" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_TARGET_CHANGED" then
        newTarget, followedAt = true, nil
        waited = EVERY -- look at once
    else
        lookAgainAt = 0
        if event == "PLAYER_ENTERING_WORLD" then ns.RefreshHitThat() end
    end
end)

-- Dev builds only. /noh disc puts the disc on any unit you select, or takes it away; /noh disc turn turns it over, as
-- often as you like. I'd Hit That waits meanwhile.
if ns.CHANNEL == "dev" then
    function ns.PlayWithDisc(options)
        if options ~= "" and options ~= "turn" then
            ns.Say("use /noh disc to turn the disc on or off, and /noh disc turn to turn it over.")
            return
        end
        if playing and options == "" then
            playing = false
            HideDisc()
            ns.RefreshHitThat()
            ns.Say("disc off.")
            return
        end
        local starting = not playing
        if starting then
            HideDisc()
            playing, playFront = true, false
            ns.RefreshHitThat()
        end
        local there = Play()
        if options == "turn" and there then
            playFront = not playFront
            behindNow = playFront
        end
        if not there then
            ns.Say("disc on. Select a unit with a nameplate to see it.")
        elseif starting then
            ns.Say("disc on, for any unit you select. /noh disc turn turns it over, /noh disc turns it off.")
        end
    end
end
