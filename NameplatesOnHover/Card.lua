local _, ns = ...

-- The glows round group members' nameplates, measuring the plates they go round, the sample plates on the
-- settings page, the guild's name under its members' plates, and the nameplate at the cursor.
--
-- Sizes and names can be "secret" on Forever: they may be handed straight to a widget but not compared
-- or calculated with. So every value goes to its widget inside a pcall and is only calculated with when
-- plain.

local IsSecret = ns.IsSecret

local function PlainNumber(value)
    if type(value) == "number" and not IsSecret(value) then return value end
end

local function SetText(fontString, value)
    if not pcall(fontString.SetText, fontString, value) then
        fontString:SetText("")
    end
end

-- A unit's name as the game shows it over its head and on its nameplate: the first name, then the surname for a
-- player who has one (UnitName gives it second on Forever; NameUtil.FormatUnitNameForDisplay in the game's code).
function ns.DisplayName(unit)
    local ok, first, surname = pcall(UnitName, unit)
    if not ok then return "" end
    if IsSecret(surname) or (type(surname) == "string" and surname ~= "") then
        local joined, full = pcall(function() return first .. " " .. surname end)
        if joined then return full end
    end
    return first
end

local function CVarOn(name)
    local ok, value = pcall(GetCVar, name)
    return ok and value == "1"
end

local function ClassColor(unit)
    local ok, _, classFile = pcall(UnitClass, unit)
    if not ok or type(classFile) ~= "string" or IsSecret(classFile) then return nil end
    local color = (C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(classFile))
        or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile])
    if color then return color.r, color.g, color.b end
end

---------------------------------------------------------------------------
-- Glow: sparks circling a plate's edge, or ping waves growing out from it, in the groups' colours
---------------------------------------------------------------------------

-- The glow round a plate, in one of several looks. Used on the game's and ForeverUI's
-- plates (Core.lua) and in the previews on the settings page. ns.SparkleColors picks the colours,
-- one for each group the unit is in with its sparkle on, and every look shares them out equally.
-- The look (db.sparkleStyle), speed (db.sparkleSpeed) and intensity (db.sparkleIntensity) are chosen in the settings page's Glow box.
--   * Sparks (Stars, Dots): one ring circling the edge, all one way, each spark twinkling on its
--     own beat, like the sparkle on a pet's autocast button; the sparks take the colours in turn.
--   * Ping: like sonar, outlines of the plate that start as a solid line at its edge and grow
--     outwards, fading as they go; several overlap, evenly spaced, the colours taking turns.
local SPARK_COUNT = 40     -- sparks in the ring (as many as four rings of ten had)
local SPARK_ALPHA = 0.9
local SPARK_PAD = 5        -- px outside the covered region
ns.SPARK_PAD = SPARK_PAD
ns.SPARK_TARGET_PAD = 10  -- px outside your target's game plate, clear of its selection border
local PING_WAVES = 8      -- waves at a time, however many colours; each new wave takes the next colour
local PING_DISTANCE = 24   -- px a wave grows outwards before it has faded away
local PING_LINE = 1        -- px, the line's thickness
local PING_FEATHER = 1     -- px of soft fade on each side of the line (see NewWave)
local PING_RINGS_BELOW = 3  -- px: lines thinner than this are drawn as fixed rings lit in turn (see StartRings)
local PING_SPLIT_GAMMA = 0.8 -- brightness curve for a line shared between two rings (see LightRings)
local PING_SPEED = 0.6     -- a wave takes this share of the sparks' lap time
local PING_FADE_IN = 0.12  -- share of a wave's life spent fading in (while it already grows)
local PING_CYCLE = 1.8     -- a wave's cycle is this many times its life; the rest is a pause before it starts again

-- Fire: fireballs spinning round the plate in 3D, like a weapon's fire enchant round
-- its blade: it runs along the plate and back while circling it over the top, to the front, under
-- the bottom and round the back, bigger and brighter in front, smaller and dimmer behind, with a
-- fading trail.
local FIRE_TEXTURE = "Interface\\GLUES\\Models\\UI_Draenei\\GenericGlow64" -- a soft round glow
local FIRE_SIZE = 14         -- px, a fireball's glow from the side (bigger in front, smaller behind)
local FIRE_CORE = 0.45       -- its hot centre's size, as a share of the glow
local FIRE_DEPTH = 0.4       -- how much bigger in front, and smaller behind (0.4: 40%)
local FIRE_TURNS = 3         -- turns round the plate for each run along it and back
local FIRE_RUN = 1.5         -- a run along the plate and back takes this many of the sparks' lap times
local FIRE_TRAIL_LENGTH = 0.06 -- the trail's length, as a share of a run
local FIRE_TRAIL_SPACING = 2   -- px between trail copies, about (more copies on bigger plates)
local FIRE_TRAIL_MIN, FIRE_TRAIL_MAX = 6, 40 -- trail copies at the least and most
local FIRE_BALLS = 6           -- fireballs, however many colours
local FIRE_PLANES = 3          -- slants they circle at (FIRE_TILTS for 3), two fireballs to each

-- Flames: a small upside-down fire under the plate (see FlamesUpdate).
local FLAME_HEIGHT = 62      -- px the flames hang below the plate in the middle, at most
local FLAME_TAPER = 1      -- how quickly they shrink towards the ends (higher: sooner)
local FLAME_SIZE = 14         -- px, an ember at the middle as it starts
local FLAME_SPACING = 1.5    -- px of plate for each ember
local FLAME_MIN, FLAME_MAX = 26, 120 -- embers at the least and most
local FLAME_SPEED = 0.1      -- an ember lives this share of the sparks' lap time
local FLAME_WAVER = 1.5      -- px it sways sideways as it drifts
local FLAME_FAN = 0.3        -- share of the plate's width the embers fan out (or in) by at the top, per step of spread
local FLAME_TALL = 0.5       -- how much of the spread step goes into their height too (0.7 to 1.5 times as tall)
local function FlameHeightScale(spread) return 1 + (spread - 1) * FLAME_TALL end
local FLAME_HOT = 0        -- how near white it starts
local FLAME_ABOVE = true     -- true: an upright fire rising from the bar's top; false: hanging from its bottom

-- The looks to choose from. Sparks: texture, and sizes repeating round the ring. isolate: keep the
-- plate's cast bar and title clear of the glow (see ns.IsolatePush). intensity: what the
-- Intensity slider changes, if not how see-through the glow is (see INTENSITY_SCALES).
ns.SPARKLE_STYLES = {
    { key = "stars", label = "Stars", texture = "Interface\\Cooldown\\star4",
      sizes = { 10, 7, 10, 7, 7, 10, 7, 10, 10, 7 }, isolate = true, backwards = true }, -- round the other way
    { key = "dots", label = "Dots", texture = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",
      -- Marching ants: all one size, steady (no twinkle), and fewer, so further apart.
      sizes = { 3 }, steady = true, count = 36, isolate = true },
    { key = "ping", label = "Ping", ping = true, isolate = true, intensity = "line" },
    -- The ping run backwards: waves close in from outside and vanish at the plate's edge.
    -- Shown as Implode (was Collapse, renamed so Dots sorts first; the key stays so saved choices keep working).
    { key = "collapse", label = "Implode", ping = true, reverse = true, isolate = true, intensity = "line" },
    { key = "fire", label = "Orbs", fire = true, intensity = "size" }, -- shown as Orbs (was Fire; the key stays so saved choices keep working)
    -- Intensity also dims it below the default (intensityAlpha, per setting 1 to 5).
    { key = "flames", label = "Emit", -- shown as Emit (was Flames; the key stays so saved choices keep working)
      flames = true, intensity = "spread", intensityAlpha = { 0.4, 0.7, 1, 1, 1 } },
    -- A light sweeping side to side just above the plate, with a fading trail (see RiderUpdate).
    { key = "rider", label = "Rider", rider = true },
    -- Little stars blinking in and out round the plate, each a new one (see SparklesUpdate).
    { key = "sparkles", label = "Sparkles", sparkles = true, isolate = true, intensity = "count" },
    -- Four more (to try): see ENGINES below.
    { key = "comet", label = "Comet", engine = "comet", isolate = true },
    -- Intensity: its glow, the line stays solid. It doesn't move, so Speed does nothing (ignores: greyed on its card).
    { key = "halo", label = "Halo", engine = "halo", isolate = true, intensity = "glow", ignores = { speed = true } },
    { key = "fireflies", label = "Fireflies", engine = "fireflies", isolate = true, intensity = "count" }, -- Intensity: how many
    { key = "brackets", label = "Brackets", engine = "brackets", isolate = true },
}

-- Rider: one light running back and forth along a faint track just above the plate, easing into
-- each end like a pendulum, its trail bunching up as it turns. Each sweep takes the next colour.
local RIDER_GAP = 3          -- px between the plate's top and the light's bottom (more round your target)
local RIDER_WIDTH = 18       -- px, the light's glow across
local RIDER_HEIGHT = 7       -- px, and up and down
local RIDER_CORE = 0.45      -- its bright centre's size, as a share of the glow
local RIDER_TRAIL = 12       -- copies behind it
local RIDER_TRAIL_STEP = 0.012 -- share of a there-and-back between copies
local RIDER_SPEED = 0.2      -- a there-and-back takes this share of the sparks' lap time
local RIDER_TRACK_ALPHA = 0.18 -- the faint line it runs along, at its brightest
local RIDER_TRACK_FADE = 0.3   -- share of the line at each end that fades out to nothing

-- Sparkles: little stars that blink in and out round the plate, each one new, in a new place:
-- none is shown twice. As many at a time as fit the plate's size (one for every
-- SPARKLES_SPACING px round it), each lasting a little while (SPARKLES_LIFE of the Speed
-- slider's lap, give or take), the colours taking turns.
local SPARKLES_TEXTURE = "Interface\\Cooldown\\star4"
local SPARKLES_SPACING = 22     -- px of the ring for each star showing at once
local SPARKLES_MIN, SPARKLES_MAX = 4, 72
local SPARKLES_LIFE = 0.11      -- a star lasts this share of the lap (about 0.9 s at Speed 3)
local SPARKLES_LIFE_SPREAD = 0.5 -- give or take this share of that
local SPARKLES_SIZE_MIN, SPARKLES_SIZE_MAX = 7, 13 -- px, at its brightest
local SPARKLES_JITTER = 4       -- px it may land off the ring, in or out
local STYLE_BY_KEY = {}
for _, style in ipairs(ns.SPARKLE_STYLES) do STYLE_BY_KEY[style.key] = style end
ns.DEFAULT_SPARKLE_STYLE = "dots"

-- Seconds per lap for each speed on the settings page's slider, 1 (slow) to 5 (fast).
local SPEED_PERIODS = { 16, 11, 8, 5.5, 3.5 }
ns.DEFAULT_SPARKLE_SPEED = 3

-- How see-through the glow is for each Intensity on the slider, 1 (faint) to 5 (full).
local INTENSITY_ALPHAS = { 0.3, 0.5, 0.7, 0.85, 1 }
ns.DEFAULT_SPARKLE_INTENSITY = 5

-- Speed and Intensity are kept for each look (db.sparkleSpeeds[key], db.sparkleIntensities[key]),
-- falling back to the one value all looks shared before (db.sparkleSpeed, db.sparkleIntensity),
-- then the default. kind: "speed" or "intensity". Returns a whole number from 1 to 5.
local GLOW_SETTINGS = {
    speed = { "sparkleSpeeds", "sparkleSpeed", ns.DEFAULT_SPARKLE_SPEED },
    intensity = { "sparkleIntensities", "sparkleIntensity", ns.DEFAULT_SPARKLE_INTENSITY },
}
-- Looks whose Intensity means something else (style.intensity) change that by a multiplier from
-- these, picked by the slider, and stay fully opaque. 3, the middle, is the look as it was
-- designed, and their default; the shared value from before doesn't apply to them.
local INTENSITY_SCALES = {
    line = { 1 / 3, 2 / 3, 1, 4 / 3, 5 / 3 }, -- Ping and Collapse: the line's whole width, fades included: 1 to 5 px
    size = { 0.6, 0.8, 1, 1.25, 1.5 },   -- Fire: the fireballs' size
    spread = { 0.4, 0.7, 1, 1.5, 2 },    -- Flames: how far they spread sideways as they rise
    count = { 0.4, 0.7, 1, 1.4, 1.8 },   -- Sparkles and Fireflies: how many at once
    glow = { 0.15, 0.4, 0.65, 0.85, 1 },   -- Halo: how strong and wide the glow along its line is
}
local INTENSITY_SCALE_DEFAULT = 3

function ns.GetGlowSetting(kind, styleKey)
    local info, db = GLOW_SETTINGS[kind], ns.db
    local value = db and type(db[info[1]]) == "table" and tonumber(db[info[1]][styleKey])
    local style = STYLE_BY_KEY[styleKey]
    if kind == "intensity" and style and style.intensity then
        value = value or INTENSITY_SCALE_DEFAULT
    end
    value = value or (db and tonumber(db[info[2]])) or info[3]
    return math.min(5, math.max(1, math.floor(value + 0.5)))
end

-- The multiplier a look's Intensity gives its own measure (style.intensity), 1 for the others.
local function IntensityScale(styleKey)
    local style = STYLE_BY_KEY[styleKey]
    local scales = style and style.intensity and INTENSITY_SCALES[style.intensity]
    return scales and scales[ns.GetGlowSetting("intensity", styleKey)] or 1
end

-- How far Ping and Collapse waves travel by Intensity, 1 to 5 (and so how far apart the lines
-- sit): closer for thin lines, further for thick ones, but less than the width changes.
local PING_DISTANCE_SCALES = { 0.6, 0.8, 1, 1.2, 1.4 }
local function PingDistanceScale(styleKey)
    return PING_DISTANCE_SCALES[ns.GetGlowSetting("intensity", styleKey)] or 1
end

-- Whether a look's Speed or Intensity (kind) changes anything: false for one it ignores (style.ignores).
function ns.GlowSettingUsed(kind, styleKey)
    local style = STYLE_BY_KEY[styleKey]
    return not (style and style.ignores and style.ignores[kind])
end

function ns.SetGlowSetting(kind, styleKey, value)
    local info, db = GLOW_SETTINGS[kind], ns.db
    if not db or not styleKey then return end
    if type(db[info[1]]) ~= "table" then db[info[1]] = {} end
    db[info[1]][styleKey] = value
end

-- How see-through the glow is: by the Intensity slider, unless the look uses it for something
-- else (then fully opaque).
local function Intensity(styleKey)
    local style = STYLE_BY_KEY[styleKey]
    if style and style.intensityAlpha then
        return style.intensityAlpha[ns.GetGlowSetting("intensity", styleKey)] or 1
    end
    if style and style.intensity then return 1 end
    return INTENSITY_ALPHAS[ns.GetGlowSetting("intensity", styleKey)]
end

local function Period(styleKey)
    return SPEED_PERIODS[ns.GetGlowSetting("speed", styleKey)]
end

-- A point on the edge of a width x height box, t from 0 to 1 starting at the bottom left and
-- going up the left side.
local function PlaceOnEdge(width, height, t)
    local d = (t % 1) * 2 * (width + height)
    if d < height then return 0, d end
    d = d - height
    if d < width then return d, height end
    d = d - width
    if d < height then return width, height - d end
    return width - (d - height), 0
end

-- The next colour in turn for a wave that is starting, from the colours last given to Cover.
local function NextColor(self)
    self.colorTurn = self.colorTurn % #self.colors + 1
    return self.colors[self.colorTurn]
end

-- Every picture a glow draws is made here. The game normally loads a picture's file in the
-- background the first time it's needed and draws nothing until it's ready, so a glow picked for the
-- first time could take seconds to show. This asks for it to be loaded at once instead.
function ns.GlowTexture(parent, sublevel)
    local texture = parent:CreateTexture(nil, "OVERLAY", nil, sublevel or 0)
    if texture.SetBlockingLoadsRequested then pcall(texture.SetBlockingLoadsRequested, texture, true) end
    return texture
end

local PaintWave, LayoutWave, PixelSize, StartRings, LightRings, FinishRings, HideRings -- below

-- Where a fireball is at t (a share of its run, plus its own offset) on a width x height box:
-- x along the plate, easing round at the ends; y round it; depth 1 in front, -1 behind.
-- tilt: the slant of its circle round the plate, in radians (0: straight up and down). A slanted
-- circle sways sideways too, so the run along the plate is kept that far in from the ends.
local function FirePoint(width, height, t, offset, tilt)
    local radius = height / 2
    local sway = radius * math.abs(math.sin(tilt))
    local run = (t + offset) % 1
    local x = sway + (1 - math.cos(2 * math.pi * run)) / 2 * math.max(0, width - 2 * sway)
    local angle = 2 * math.pi * (FIRE_TURNS * t + offset)
    local round = math.sin(angle) * radius
    return x + round * math.sin(tilt), radius + round * math.cos(tilt), math.cos(angle)
end

-- Each colour's fireballs circle at their own slant, in degrees, spread evenly either side of
-- upright like the rings of an atom: one colour upright, two crossing, three a fan, and so on.
local FIRE_TILTS = {
    { 0 },
    { -30, 30 },
    { -40, 0, 40 },
    { -45, -15, 15, 45 },
}
local function FireTilt(color, colors)
    local tilts = FIRE_TILTS[colors]
    local degrees = tilts and tilts[color] or (-45 + 90 * (color - 1) / math.max(1, colors - 1))
    return math.rad(degrees)
end

-- How many trail copies a fireball gets on a box this size: enough to keep them about
-- FIRE_TRAIL_SPACING px apart along the same length of trail (FIRE_TRAIL_LENGTH of a run), so a
-- big plate's fireballs, which move further in the same time, get more copies, not wider gaps.
local function TrailCopies(width, height)
    local path = 2 * width + 2 * math.pi * (height / 2) * FIRE_TURNS -- px in one run, roughly
    local copies = math.ceil(FIRE_TRAIL_LENGTH * path / FIRE_TRAIL_SPACING)
    return math.max(FIRE_TRAIL_MIN, math.min(FIRE_TRAIL_MAX, copies))
end

-- A glow texture for a fireball, in its colour.
local function NewFirePart(self, ball, sublevel)
    local part = ns.GlowTexture(self, sublevel)
    part:SetTexture(FIRE_TEXTURE)
    part:SetBlendMode("ADD")
    if ball.color then part:SetVertexColor(ball.color[1], ball.color[2], ball.color[3]) end
    part:Hide()
    return part
end

local function FireUpdate(self, elapsed)
    self.lap = (self.lap + elapsed / (Period(self.style.key) * FIRE_RUN)) % 1
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    if not width or not height then return end
    local copies = TrailCopies(width, height)
    local gap = FIRE_TRAIL_LENGTH / copies
    -- Many copies overlap more, so each is dimmer, keeping the trail about as bright.
    local trailAlpha = math.min(1, math.sqrt(FIRE_TRAIL_MIN / copies))
    local fireSize = FIRE_SIZE * IntensityScale(self.style.key) -- Intensity: the fireballs' size
    for _, ball in ipairs(self.activeBalls) do
        -- A flame's flicker: two quick waves out of step.
        local flicker = 0.85 + 0.15 * math.sin(self.clock * 23 + ball.phase) * math.sin(self.clock * 7)
        for k = 1, math.max(copies + 1, #ball.parts) do
            local part = ball.parts[k]
            if k <= copies + 1 then
                if not part then
                    part = NewFirePart(self, ball, k == 1 and 2 or 1)
                    ball.parts[k] = part
                end
                local x, y, depth = FirePoint(width, height, self.lap - (k - 1) * gap, ball.offset, ball.tilt)
                local near = (depth + 1) / 2                -- 0 behind, 1 in front
                local fade = 1 - (k - 1) / (copies + 1)    -- the trail thins and fades
                local size = fireSize * (1 + FIRE_DEPTH * depth) * (0.4 + 0.6 * fade)
                local alpha = (0.25 + 0.75 * near) * fade * flicker
                part:SetSize(size, size)
                part:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
                part:SetAlpha(k == 1 and alpha or alpha * trailAlpha)
                part:Show()
                if k == 1 then
                    local core = size * FIRE_CORE * flicker
                    ball.core:SetSize(core, core)
                    ball.core:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
                    ball.core:SetAlpha(alpha)
                end
            elseif part then
                part:Hide()
            end
        end
    end
end

-- One fireball: its glow, and its trail (made as needed), in its colour, and a hot centre near
-- white.
local function NewFireball(self)
    local ball = { parts = {}, phase = math.random() * 2 * math.pi }
    ball.core = NewFirePart(self, ball, 3)
    return ball
end

local function ShowFireball(ball, color, shown)
    if color then ball.color = color end
    for _, part in ipairs(ball.parts) do
        if color then part:SetVertexColor(color[1], color[2], color[3]) end
        if not shown then part:Hide() end -- FireUpdate shows the ones in use
    end
    if color then
        -- The centre burns hotter: most of the way to white.
        ball.core:SetVertexColor(color[1] + (1 - color[1]) * 0.6, color[2] + (1 - color[2]) * 0.6,
            color[3] + (1 - color[3]) * 0.6)
    end
    ball.core:SetShown(shown)
end

-- Flames: a small fire hanging upside down under the plate, like a fireplace's flames turned over:
-- tallest in the middle and tapering to nothing at the ends. Embers start at the plate's bottom
-- edge, hot (near white), and drift down, shrinking, wavering and fading into their colour.
local function FlameShape(u) -- 0 at the ends, 1 in the middle
    return math.sin(math.pi * u) ^ FLAME_TAPER
end

-- A new ember's place along the plate, more of them towards the middle.
local function NewEmber(ember)
    ember.u = 0.5 + (math.random() + math.random() - 1) * 0.5
    ember.phase = math.random() * 2 * math.pi
    ember.reach = 0.7 + 0.3 * math.random() -- how far down this one gets, of the most there
end

local function FlamesUpdate(self, elapsed)
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    if not width or not height then return end
    local colors = self.colors
    if not colors or #colors == 0 then return end
    local count = math.max(FLAME_MIN, math.min(FLAME_MAX, math.floor(width / FLAME_SPACING)))
    local step = elapsed / (Period(self.style.key) * FLAME_SPEED)
    -- Intensity: how far they spread sideways as they rise (fanning out from the middle, and swaying).
    local spread = IntensityScale(self.style.key)
    local tall = FlameHeightScale(spread) -- and how tall they rise
    local pad = self.pad or SPARK_PAD
    -- Where the embers start: the covered region's top edge (rising) or bottom edge (hanging).
    local start, direction = pad, -1
    if FLAME_ABOVE then start, direction = height - pad, 1 end
    for i = 1, math.max(count, #self.embers) do
        local ember = self.embers[i]
        if i <= count then
            if not ember then
                ember = ns.GlowTexture(self)
                ember:SetTexture(FIRE_TEXTURE)
                ember:SetBlendMode("ADD")
                NewEmber(ember)
                ember.life = (i - 1) / count -- spread out, so they don't all start together
                self.embers[i] = ember
            end
            ember.life = ember.life + step
            if ember.life >= 1 then
                ember.life = ember.life % 1
                NewEmber(ember)
            end
            local life, shape = ember.life, FlameShape(ember.u)
            local color = colors[(i - 1) % #colors + 1]
            -- Hot at the plate, its own colour further down.
            local hot = (1 - life) ^ 2 * FLAME_HOT
            ember:SetVertexColor(color[1] + (1 - color[1]) * hot, color[2] + (1 - color[2]) * hot,
                color[3] + (1 - color[3]) * hot)
            local x = ember.u * width + (ember.u - 0.5) * width * (spread - 1) * FLAME_FAN * life
                + math.sin(self.clock * 6 + ember.phase) * FLAME_WAVER * spread * life
            local y = start + direction * life * FLAME_HEIGHT * tall * shape * ember.reach
            local size = FLAME_SIZE * (0.45 + 0.55 * shape) * (1 - 0.6 * life)
            ember:SetSize(size, size)
            ember:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
            ember:SetAlpha(math.min(1, life / 0.15) * (1 - life) * (0.5 + 0.5 * shape))
            ember:Show()
        elseif ember then
            ember:Hide()
        end
    end
end

-- Marching sparks (Stars, Dots) are equally far apart everywhere: the settings page's previews, the
-- cursor plate, game plates, bare names. The gap is the one the look's full count has round a
-- standard plate, so a ring takes as many as fit its own size: fewer round a name, more round a
-- bigger plate. Measured in the ring's own units, like the sparks, so its scale doesn't matter.
local SPARK_STANDARD_RING = 394 -- px round the preview's Blizzard plate (149 x 28), with SPARK_PAD
local SPARK_MAX = 160         -- sparks a ring may grow to
local SPARK_GLIDE = 10        -- per second: how fast sparks spread out or close up when the count changes
local SPARK_HYSTERESIS = 0.75 -- in colour sets: how far off the count must be before it changes

-- Shows count sparks spread evenly round the ring, the colours (self.colors) taking turns; hides
-- the rest. Makes more sparks if the ring has too few.
local function LaySparks(self, count)
    local colors = self.colors or {}
    local n = math.max(1, #colors)
    for i = #self.sparks + 1, count do
        local spark = ns.GlowTexture(self)
        spark:SetBlendMode("ADD")
        spark.phase = math.random() * 2 * math.pi
        local style = self.style
        if style and style.texture then
            spark:SetTexture(style.texture)
            local size = style.sizes[(i - 1) % #style.sizes + 1]
            spark:SetSize(size, size)
        end
        self.sparks[i] = spark
    end
    wipe(self.active)
    for i, spark in ipairs(self.sparks) do
        if i <= count and colors[1] then
            local color = colors[(i - 1) % n + 1]
            spark.offset = (i - 1) / count
            spark:SetVertexColor(color[1], color[2], color[3])
            if not spark:IsShown() then spark.at, spark.fade = nil, 0 end -- joins in place, fading in
            spark:Show()
            self.active[#self.active + 1] = spark
        else
            spark:Hide()
        end
    end
end

local function MatchSpacing(self, width, height)
    local perimeter = 2 * (width + height)
    if perimeter <= 0 or not self.style then return end
    local current = #self.active
    local n = math.max(1, self.colors and #self.colors or 1)
    local exact = perimeter * (self.style.count or SPARK_COUNT) / SPARK_STANDARD_RING
    if current > 0 and math.abs(exact - current) < n * SPARK_HYSTERESIS then return end
    local want = math.min(SPARK_MAX, math.max(n, math.floor(exact + 0.5)))
    want = math.max(n, want - want % n)
    if want ~= current then LaySparks(self, want) end
end

-- Rider's track, light and trail, made on first use.
local function RiderParts(self)
    if self.rider then return self.rider end
    local rider = { trail = {}, track = {} }
    -- The track in three pieces: fading in at the left end, solid, fading out at the right.
    for i = 1, 3 do
        local piece = ns.GlowTexture(self, 0)
        piece:SetTexture("Interface\\Buttons\\WHITE8X8")
        piece:SetBlendMode("ADD")
        rider.track[i] = piece
    end
    for k = 1, RIDER_TRAIL + 1 do
        local part = ns.GlowTexture(self, k == 1 and 2 or 1)
        part:SetTexture(FIRE_TEXTURE)
        part:SetBlendMode("ADD")
        rider.trail[k] = part
    end
    rider.core = ns.GlowTexture(self, 3)
    rider.core:SetTexture(FIRE_TEXTURE)
    rider.core:SetBlendMode("ADD")
    self.rider = rider
    return rider
end

local function ShowRider(self, shown)
    if not shown and not self.rider then return end
    local rider = RiderParts(self)
    for _, piece in ipairs(rider.track) do piece:SetShown(shown) end
    rider.core:SetShown(shown)
    for _, part in ipairs(rider.trail) do part:SetShown(shown) end
end

-- The track takes the light's colour of the moment, fading out at both ends.
local function PaintTrack(rider, r, g, b)
    local left, middle, right = rider.track[1], rider.track[2], rider.track[3]
    middle:SetVertexColor(r, g, b, RIDER_TRACK_ALPHA)
    local clear = CreateColor(r, g, b, 0)
    local solid = CreateColor(r, g, b, RIDER_TRACK_ALPHA)
    -- No gradients in this client: the ends just stay solid.
    if not pcall(left.SetGradient, left, "HORIZONTAL", clear, solid) then
        left:SetVertexColor(r, g, b, RIDER_TRACK_ALPHA)
    end
    if not pcall(right.SetGradient, right, "HORIZONTAL", solid, clear) then
        right:SetVertexColor(r, g, b, RIDER_TRACK_ALPHA)
    end
end

-- Where the light is along the track (0 left, 1 right) at a point in its there-and-back (t),
-- slowing into each end.
local function RiderPosition(t)
    return (1 - math.cos(2 * math.pi * (t % 1))) / 2
end

-- The light's colour at a moment, counted in sweeps (one end to the other) since it started.
-- Each sweep has its colour, the colours taking turns; round each turn it blends smoothly from
-- one into the next over RIDER_BLEND of a sweep, centred on the turn, so it changes as it slows
-- and turns. Each copy in the trail takes the colour of its own moment, so the old colour trails
-- behind the new one.
local RIDER_BLEND = 0.5
local function RiderColor(colors, sweeps)
    local n = #colors
    local function At(i) return colors[i % n + 1] end
    if n == 1 then return colors[1][1], colors[1][2], colors[1][3] end
    local turn = math.floor(sweeps + 0.5) -- the nearest turn
    local d = sweeps - turn
    if math.abs(d) >= RIDER_BLEND / 2 then
        local c = At(math.floor(sweeps))
        return c[1], c[2], c[3]
    end
    local t = (d + RIDER_BLEND / 2) / RIDER_BLEND
    t = t * t * (3 - 2 * t) -- eased in and out
    local a, b = At(turn - 1), At(turn)
    return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t
end

local function RiderUpdate(self, elapsed)
    -- Counted in sweeps, two to a there-and-back, so the colour knows which sweep it's in; the
    -- position only needs where in the there-and-back it is.
    self.riderSweeps = ((self.riderSweeps or self.lap * 2)
        + 2 * elapsed / (Period(self.style.key) * RIDER_SPEED)) % 1e6
    self.lap = (self.riderSweeps / 2) % 1
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    local colors = self.colors
    if not width or not height or not colors or not colors[1] then return end
    local rider = RiderParts(self)
    -- The frame covers the plate plus pad all round; the track runs along the plate's top, a
    -- little above it (further round your target, clear of its selection border).
    local pad = self.pad or SPARK_PAD
    local left, run = pad, math.max(0, width - 2 * pad)
    local y = height - pad + RIDER_GAP + (pad - SPARK_PAD) + RIDER_HEIGHT / 2
    local fade = math.max(1, run * RIDER_TRACK_FADE)
    local solid = math.max(1, run - 2 * fade)
    local x = left
    for i, piece in ipairs(rider.track) do
        local length = i == 2 and solid or fade
        piece:ClearAllPoints()
        piece:SetPoint("LEFT", self, "BOTTOMLEFT", x, y)
        piece:SetSize(length, 1)
        x = x + length
    end
    for k, part in ipairs(rider.trail) do
        local back = (k - 1) * RIDER_TRAIL_STEP -- in there-and-backs
        local x = left + run * RiderPosition(self.lap - back)
        local fade = (1 - (k - 1) / (RIDER_TRAIL + 1)) ^ 1.5
        local r, g, b = RiderColor(colors, self.riderSweeps - 2 * back)
        part:SetVertexColor(r, g, b)
        part:SetSize(RIDER_WIDTH * (0.5 + 0.5 * fade), RIDER_HEIGHT * (0.6 + 0.4 * fade))
        part:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
        part:SetAlpha(fade)
        if k == 1 then
            PaintTrack(rider, r, g, b)
            -- The centre: the colour, most of the way to white.
            rider.core:SetVertexColor(0.6 + 0.4 * r, 0.6 + 0.4 * g, 0.6 + 0.4 * b)
            rider.core:SetSize(RIDER_WIDTH * RIDER_CORE, RIDER_HEIGHT * RIDER_CORE)
            rider.core:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
        end
    end
end

-- One Sparkles star: a four-pointed star in its colour with a near-white glint at its heart, like
-- a magic wand's sparkle.
local function NewTwinkle(self)
    local star = ns.GlowTexture(self, 1)
    star:SetTexture(SPARKLES_TEXTURE)
    star:SetBlendMode("ADD")
    local glint = ns.GlowTexture(self, 2)
    glint:SetTexture(SPARKLES_TEXTURE)
    glint:SetBlendMode("ADD")
    star:Hide()
    glint:Hide()
    return { star = star, glint = glint }
end

-- Starts a star afresh: a new place round the ring (and a little in or out), size, turn,
-- lifetime and colour. age: how far into its life it starts (so the first ones don't all start
-- together).
local function SpawnTwinkle(self, twinkle, width, height, age)
    local x, y = PlaceOnEdge(width, height, math.random())
    twinkle.x = x + (math.random() * 2 - 1) * SPARKLES_JITTER
    twinkle.y = y + (math.random() * 2 - 1) * SPARKLES_JITTER
    twinkle.size = SPARKLES_SIZE_MIN + math.random() * (SPARKLES_SIZE_MAX - SPARKLES_SIZE_MIN)
    twinkle.turn = math.random() * math.pi / 2        -- a four-pointed star repeats every quarter turn
    twinkle.spin = (math.random() < 0.5 and -1 or 1) * (0.6 + math.random() * 0.6) -- radians over its life
    local life = Period(self.style.key) * SPARKLES_LIFE
    twinkle.life = life * (1 + (math.random() * 2 - 1) * SPARKLES_LIFE_SPREAD)
    twinkle.age = (age or 0) * twinkle.life
    local color = NextColor(self)
    twinkle.star:SetVertexColor(color[1], color[2], color[3])
    twinkle.glint:SetVertexColor(0.75 + 0.25 * color[1], 0.75 + 0.25 * color[2], 0.75 + 0.25 * color[3])
end

local function ShowSparkles(self, shown)
    for _, twinkle in ipairs(self.twinkles or {}) do
        if not shown then
            twinkle.star:Hide()
            twinkle.glint:Hide()
            twinkle.age = nil -- respawned when shown again
        end
    end
end

local function SparklesUpdate(self, elapsed)
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    if not width or not height or not self.colors or not self.colors[1] then return end
    self.twinkles = self.twinkles or {}
    -- Intensity: how many at once.
    local count = math.floor(2 * (width + height) / SPARKLES_SPACING * IntensityScale(self.style.key) + 0.5)
    count = math.max(SPARKLES_MIN, math.min(SPARKLES_MAX, count))
    for i = 1, math.max(count, #self.twinkles) do
        local twinkle = self.twinkles[i]
        if i <= count then
            if not twinkle then
                twinkle = NewTwinkle(self)
                self.twinkles[i] = twinkle
            end
            if not twinkle.age then
                SpawnTwinkle(self, twinkle, width, height, math.random())
            else
                twinkle.age = twinkle.age + elapsed
                if twinkle.age >= twinkle.life then SpawnTwinkle(self, twinkle, width, height) end
            end
            -- Pops in quickly, then shrinks and fades away more slowly, turning a little.
            local t = twinkle.age / twinkle.life
            local grow = t < 0.25 and (t / 0.25) or (1 - (t - 0.25) / 0.75)
            grow = grow * grow * (3 - 2 * grow) -- eased
            local size = twinkle.size * (0.2 + 0.8 * grow)
            local rotation = twinkle.turn + twinkle.spin * t
            twinkle.star:SetSize(size, size)
            twinkle.star:SetPoint("CENTER", self, "BOTTOMLEFT", twinkle.x, twinkle.y)
            if twinkle.star.SetRotation then twinkle.star:SetRotation(rotation) end
            twinkle.star:SetAlpha(grow)
            twinkle.star:Show()
            twinkle.glint:SetSize(size * 0.45, size * 0.45)
            twinkle.glint:SetPoint("CENTER", self, "BOTTOMLEFT", twinkle.x, twinkle.y)
            if twinkle.glint.SetRotation then -- crossed with the star: an eight-pointed glint
                twinkle.glint:SetRotation(rotation + math.pi / 4)
            end
            twinkle.glint:SetAlpha(grow * grow)
            twinkle.glint:Show()
        elseif twinkle then
            twinkle.star:Hide()
            twinkle.glint:Hide()
            twinkle.age = nil
        end
    end
end


---------------------------------------------------------------------------
-- More looks (four more for variety). Each is an engine: Update draws
-- it every frame, Show(self, false) hides its parts when another look takes over, Reach says how far
-- past the covered region it draws (see ns.SparkleReach). A look names its engine in style.engine.
---------------------------------------------------------------------------

local ENGINES = {}
do
local SOFT_TEXTURE = FIRE_TEXTURE -- a soft round glow

local function FrameSize(self)
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    if not width or not height or width <= 0 or height <= 0 then return nil end
    return width, height
end

-- A pool of soft glow textures on self, kept in self[key]; Part(i) gives the i-th, made on first use.
local function Pool(self, key, sublevel, texture)
    local pool = self[key]
    if not pool then
        pool = {}
        self[key] = pool
    end
    return function(i)
        local part = pool[i]
        if not part then
            part = ns.GlowTexture(self, sublevel)
            part:SetTexture(texture or SOFT_TEXTURE)
            part:SetBlendMode("ADD")
            pool[i] = part
        end
        return part
    end, pool
end

local function HidePool(pool, from)
    for i = from or 1, #(pool or {}) do pool[i]:Hide() end
end

-- Comet: one bright head for each colour, evenly spaced, racing round the edge with a long fading tail.
local COMET_SIZE = 12        -- px, the head's glow
local COMET_TAIL = 18        -- copies in the tail
local COMET_TAIL_STEP = 4    -- px round the edge between them
local COMET_MAX = 4          -- heads at most, however many colours
ENGINES.comet = {
    Update = function(self, elapsed)
        self.lap = (self.lap + elapsed / (Period(self.style.key) * 0.6)) % 1
        local width, height = FrameSize(self)
        local colors = self.colors
        if not width or not colors or not colors[1] then return end
        local perimeter = 2 * (width + height)
        local Part, pool = Pool(self, "cometParts", 1)
        local Core, cores = Pool(self, "cometCores", 2)
        local heads = math.min(COMET_MAX, #colors)
        local used = 0
        for h = 1, heads do
            local color = colors[h]
            for k = 0, COMET_TAIL do
                used = used + 1
                local part = Part(used)
                local t = self.lap + (h - 1) / heads - k * COMET_TAIL_STEP / perimeter
                local x, y = PlaceOnEdge(width, height, t)
                local fade = (1 - k / (COMET_TAIL + 1)) ^ 1.6
                local size = COMET_SIZE * (0.35 + 0.65 * fade)
                part:SetVertexColor(color[1], color[2], color[3])
                part:SetSize(size, size)
                part:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
                part:SetAlpha(fade)
                part:Show()
                if k == 0 then
                    local core = Core(h)
                    core:SetVertexColor(0.65 + 0.35 * color[1], 0.65 + 0.35 * color[2], 0.65 + 0.35 * color[3])
                    core:SetSize(size * 0.45, size * 0.45)
                    core:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
                    core:Show()
                end
            end
        end
        HidePool(pool, used + 1)
        HidePool(cores, heads + 1)
    end,
    Show = function(self, shown)
        if shown then return end
        HidePool(self.cometParts)
        HidePool(self.cometCores)
    end,
    Reach = function() return SPARK_PAD + COMET_SIZE / 2 end,
}

-- Halo: a solid line one screen pixel thick all round the plate, with a soft glow along it whose strength
-- the Intensity sets (it was a breathing soft light). With more than one
-- colour, each takes an equal stretch of the edge, line and glow alike.
local HALO_GLOW_SIZE = 8     -- px, each soft spot of the glow at Intensity 1; HALO_GLOW_GROW more at 5
local HALO_GLOW_GROW = 8
local HALO_GLOW_ALPHA = 0.6  -- the glow's brightness at the strongest
local HALO_SPACING = 4       -- px round the edge between glow spots
local HALO_MAX = 160         -- spots at most
-- Lays the line from t0 to t1 round the edge (0 to 1, as PlaceOnEdge), in pieces split at the corners.
local function HaloLine(self, Piece, used, width, height, t0, t1, color, thickness)
    local perimeter = 2 * (width + height)
    -- Where each side starts and ends, as shares of the perimeter (PlaceOnEdge's order).
    local sides = {
        { 0, height / perimeter },
        { height / perimeter, (height + width) / perimeter },
        { (height + width) / perimeter, (2 * height + width) / perimeter },
        { (2 * height + width) / perimeter, 1 },
    }
    for s, side in ipairs(sides) do
        local a, b = math.max(t0, side[1]), math.min(t1, side[2])
        if b > a then
            local x0, y0 = PlaceOnEdge(width, height, a)
            local x1, y1 = PlaceOnEdge(width, height, b - 1e-9)
            if s == 4 and b >= 1 then x1, y1 = 0, 0 end
            used = used + 1
            local piece = Piece(used)
            piece:ClearAllPoints()
            if s == 1 or s == 3 then -- up or down a side
                piece:SetSize(thickness, math.max(thickness, math.abs(y1 - y0)))
                piece:SetPoint("BOTTOM", self, "BOTTOMLEFT", x0 + (s == 1 and thickness / 2 or -thickness / 2), math.min(y0, y1))
            else -- along the top or bottom
                piece:SetSize(math.max(thickness, math.abs(x1 - x0)), thickness)
                piece:SetPoint("LEFT", self, "BOTTOMLEFT", math.min(x0, x1), y0 + (s == 2 and -thickness / 2 or thickness / 2))
            end
            piece:SetVertexColor(color[1], color[2], color[3], 1)
            piece:Show()
        end
    end
    return used
end
ENGINES.halo = {
    Update = function(self, elapsed)
        local width, height = FrameSize(self)
        local colors = self.colors
        if not width or not colors or not colors[1] then return end
        local n = #colors
        -- The line: one piece per side for each colour's stretch, a screen pixel thick, on the pixel grid.
        local thickness = PixelSize(self) or 1
        local Piece, pieces = Pool(self, "haloLine", 3, "Interface\\Buttons\\WHITE8X8")
        local used = 0
        for c = 1, n do
            used = HaloLine(self, Piece, used, width, height, (c - 1) / n, c / n, colors[c], thickness)
        end
        for i = 1, used do
            local piece = pieces[i]
            if piece.SetSnapToPixelGrid and not piece.snapped then
                piece:SetSnapToPixelGrid(true)
                piece:SetTexelSnappingBias(0)
                piece.snapped = true
            end
        end
        HidePool(pieces, used + 1)
        -- The glow: soft spots along the line, as strong and wide as the Intensity says.
        local strength = IntensityScale(self.style.key)
        local size = HALO_GLOW_SIZE + HALO_GLOW_GROW * strength
        local perimeter = 2 * (width + height)
        local count = math.max(8, math.min(HALO_MAX, math.floor(perimeter / HALO_SPACING)))
        local Part, pool = Pool(self, "haloParts", 1)
        for i = 1, count do
            local t = (i - 0.5) / count
            local x, y = PlaceOnEdge(width, height, t)
            local color = colors[math.min(n, math.floor(t * n) + 1)]
            local part = Part(i)
            part:SetVertexColor(color[1], color[2], color[3])
            part:SetSize(size, size)
            part:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
            part:SetAlpha(HALO_GLOW_ALPHA * strength)
            part:Show()
        end
        HidePool(pool, count + 1)
    end,
    Show = function(self, shown)
        if shown then return end
        HidePool(self.haloParts)
        HidePool(self.haloLine)
    end,
    Reach = function() return SPARK_PAD + (HALO_GLOW_SIZE + HALO_GLOW_GROW) / 2 end,
}

-- Fireflies: soft little lights that drift lazily about near the plate, each fading in, wandering a
-- little way and fading out, then starting again somewhere new. The colours take turns.
local FIREFLY_SPACING = 30   -- px of the edge for each one showing at once
local FIREFLY_MIN, FIREFLY_MAX = 3, 60
local FIREFLY_SIZE_MIN, FIREFLY_SIZE_MAX = 6, 10 -- px
local FIREFLY_JITTER = 6     -- px it may start off the edge, in or out
local FIREFLY_DRIFT = 10     -- px it wanders over its life, at most
local FIREFLY_LIFE = 0.3     -- a life is this share of the lap, give or take half
local function SpawnFirefly(self, fly, width, height, age)
    local x, y = PlaceOnEdge(width, height, math.random())
    fly.x = x + (math.random() * 2 - 1) * FIREFLY_JITTER
    fly.y = y + (math.random() * 2 - 1) * FIREFLY_JITTER
    local angle = math.random() * 2 * math.pi
    local drift = FIREFLY_DRIFT * (0.4 + 0.6 * math.random())
    fly.dx, fly.dy = math.cos(angle) * drift, math.sin(angle) * drift
    fly.wobble = math.random() * 2 * math.pi
    fly.size = FIREFLY_SIZE_MIN + math.random() * (FIREFLY_SIZE_MAX - FIREFLY_SIZE_MIN)
    fly.life = Period(self.style.key) * FIREFLY_LIFE * (0.5 + math.random())
    fly.age = (age or 0) * fly.life
    local color = NextColor(self)
    fly.glow:SetVertexColor(color[1], color[2], color[3])
    fly.core:SetVertexColor(0.7 + 0.3 * color[1], 0.7 + 0.3 * color[2], 0.7 + 0.3 * color[3])
end
ENGINES.fireflies = {
    Update = function(self, elapsed)
        local width, height = FrameSize(self)
        if not width or not self.colors or not self.colors[1] then return end
        self.fireflies = self.fireflies or {}
        local count = math.floor(2 * (width + height) / FIREFLY_SPACING * IntensityScale(self.style.key) + 0.5) -- Intensity: how many
        count = math.max(FIREFLY_MIN, math.min(FIREFLY_MAX, count))
        for i = 1, math.max(count, #self.fireflies) do
            local fly = self.fireflies[i]
            if i <= count then
                if not fly then
                    fly = { glow = ns.GlowTexture(self, 1), core = ns.GlowTexture(self, 2) }
                    for _, part in ipairs({ fly.glow, fly.core }) do
                        part:SetTexture(SOFT_TEXTURE)
                        part:SetBlendMode("ADD")
                    end
                    self.fireflies[i] = fly
                end
                if not fly.age then
                    SpawnFirefly(self, fly, width, height, math.random())
                else
                    fly.age = fly.age + elapsed
                    if fly.age >= fly.life then SpawnFirefly(self, fly, width, height) end
                end
                local t = fly.age / fly.life
                local alpha = math.sin(math.pi * t) -- fades in and out
                local sway = math.sin(fly.wobble + t * 2 * math.pi) * 2
                local x = fly.x + fly.dx * t + sway
                local y = fly.y + fly.dy * t
                fly.glow:SetSize(fly.size, fly.size)
                fly.glow:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
                fly.glow:SetAlpha(alpha)
                fly.glow:Show()
                fly.core:SetSize(fly.size * 0.4, fly.size * 0.4)
                fly.core:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
                fly.core:SetAlpha(alpha)
                fly.core:Show()
            elseif fly then
                fly.glow:Hide()
                fly.core:Hide()
                fly.age = nil
            end
        end
    end,
    Show = function(self, shown)
        if shown then return end
        for _, fly in ipairs(self.fireflies or {}) do
            fly.glow:Hide()
            fly.core:Hide()
            fly.age = nil
        end
    end,
    Reach = function() return SPARK_PAD + FIREFLY_JITTER + FIREFLY_DRIFT + FIREFLY_SIZE_MAX / 2 end,
}

-- Brackets: a targeting reticle, an L at each corner, gently pushing out and back in as it breathes, with
-- a soft light in each corner. The corners take the colours in turn.
local BRACKET_LENGTH = 9     -- px, each arm
local BRACKET_THICKNESS = 2  -- px
local BRACKET_PUSH = 3       -- px it moves out at its furthest
local BRACKET_CORNERS = { { 0, 0, 1, 1 }, { 0, 1, 1, -1 }, { 1, 1, -1, -1 }, { 1, 0, -1, 1 } } -- x, y, inwards x, y
ENGINES.brackets = {
    Update = function(self, elapsed)
        local width, height = FrameSize(self)
        local colors = self.colors
        if not width or not colors or not colors[1] then return end
        self.lap = (self.lap + elapsed / (Period(self.style.key) * 0.25)) % 1
        local wave = 0.5 - 0.5 * math.cos(2 * math.pi * self.lap)
        local push = BRACKET_PUSH * wave
        local Arm = Pool(self, "bracketArms", 2, "Interface\\Buttons\\WHITE8X8")
        local Light = Pool(self, "bracketLights", 1)
        local length = math.min(BRACKET_LENGTH, width / 3, height / 2)
        for c, corner in ipairs(BRACKET_CORNERS) do
            local color = colors[(c - 1) % #colors + 1]
            local cx, cy = corner[1] * width - corner[3] * push, corner[2] * height - corner[4] * push
            local across, up = Arm(c * 2 - 1), Arm(c * 2)
            across:ClearAllPoints()
            across:SetSize(length, BRACKET_THICKNESS)
            across:SetPoint("CENTER", self, "BOTTOMLEFT", cx + corner[3] * length / 2, cy + corner[4] * BRACKET_THICKNESS / 2)
            up:ClearAllPoints()
            up:SetSize(BRACKET_THICKNESS, length)
            up:SetPoint("CENTER", self, "BOTTOMLEFT", cx + corner[3] * BRACKET_THICKNESS / 2, cy + corner[4] * length / 2)
            for _, arm in ipairs({ across, up }) do
                arm:SetVertexColor(color[1], color[2], color[3])
                arm:SetAlpha(0.75 + 0.25 * wave)
                arm:Show()
            end
            local light = Light(c)
            light:SetVertexColor(color[1], color[2], color[3])
            light:SetSize(length * 1.6, length * 1.6)
            light:SetPoint("CENTER", self, "BOTTOMLEFT", cx, cy)
            light:SetAlpha(0.25 + 0.35 * wave)
            light:Show()
        end
    end,
    Show = function(self, shown)
        if shown then return end
        HidePool(self.bracketArms)
        HidePool(self.bracketLights)
    end,
    Reach = function() return SPARK_PAD + BRACKET_PUSH + BRACKET_LENGTH * 0.8 end,
}
end -- (a block of its own: Card.lua is near Lua's limit of 200 locals in one function)
local function SparkleUpdate(self, elapsed)
    self.clock = self.clock + elapsed
    -- The Intensity slider, read each frame so moving it shows at once; alphaScale: the settings
    -- page's previews dim while NOH is off.
    self:SetAlpha(Intensity(self.style and self.style.key) * (self.alphaScale or 1))
    if self.style.fire then return FireUpdate(self, elapsed) end
    if self.style.flames then return FlamesUpdate(self, elapsed) end
    if self.style.rider then return RiderUpdate(self, elapsed) end
    if self.style.sparkles then return SparklesUpdate(self, elapsed) end
    if self.style.engine then return ENGINES[self.style.engine].Update(self, elapsed) end
    if self.style.ping then
        -- Each wave grows from the edge outwards and fades, then starts again at the edge.
        self.lap = (self.lap + elapsed / (Period(self.style.key) * PING_SPEED * PING_CYCLE)) % 1
        -- Intensity: the line's thickness.
        local scale = IntensityScale(self.style.key)
        local line = (PING_LINE + 2 * PING_FEATHER) * scale
        local reach = PING_DISTANCE * PingDistanceScale(self.style.key)
        -- Thin lines (under PING_RINGS_BELOW px) aren't moved at all: fixed rings, one screen
        -- pixel apart, light up as each wave passes over them (see StartRings).
        local rings = line < PING_RINGS_BELOW and StartRings(self, reach)
        if not rings then HideRings(self) end
        for _, wave in ipairs(self.activeWaves) do
            -- Again if the width changed.
            if wave.line ~= line then LayoutWave(wave, line) end
            local cycle = (self.lap + wave.offset) % 1
            -- Starting again: it takes the next colour, so added or removed colours come in and go
            -- out with new waves.
            if wave.cycle and cycle < wave.cycle then PaintWave(wave, NextColor(self)) end
            wave.cycle = cycle
            local progress = cycle * PING_CYCLE
            if progress >= 1 then progress = 1 end -- waiting to start again: faded out at its widest
            -- Collapse plays the same wave backwards in time: it fades in far out, brightens as it
            -- closes in, and fades out quickly at the edge.
            if self.style.reverse then progress = 1 - progress end
            -- Intensity: thinner lines travel less far, so they sit closer together (always
            -- PING_WAVES of them; none come or go).
            local grow = progress * reach
            -- A quick fade in as it starts growing, then a slow fade out.
            local alpha = math.min(1, progress / PING_FADE_IN) * (1 - progress) ^ 1.5
            if rings then
                wave:SetAlpha(0)
                LightRings(self, grow, line, alpha, wave.color)
            else
                wave:ClearAllPoints()
                wave:SetPoint("TOPLEFT", self, "TOPLEFT", -grow, grow)
                wave:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", grow, -grow)
                wave:SetAlpha(alpha)
            end
        end
        if rings then FinishRings(self) end
        return
    end
    -- Moved on by the speed of the moment, so changing the speed doesn't make the ring jump.
    self.lap = (self.lap + elapsed / Period(self.style.key)) % 1
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    if not width or not height then return end
    MatchSpacing(self, width, height)
    -- When the count changes (the ring grew or shrank), the sparks glide to their new places and new
    -- ones fade in, rather than the whole ring jumping. A ring that has just appeared starts in place.
    local step = self.settled and 1 - math.exp(-SPARK_GLIDE * elapsed) or 1
    self.settled = true
    for _, spark in ipairs(self.active) do
        spark.at = spark.at and spark.at + (spark.offset - spark.at) * step or spark.offset
        spark.fade = (spark.fade or 1) + (1 - (spark.fade or 1)) * step
        local x, y = PlaceOnEdge(width, height, (spark.at + (self.style.backwards and -self.lap or self.lap)) % 1)
        spark:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
        if self.style.steady then
            spark:SetAlpha(SPARK_ALPHA * spark.fade)
        else
            spark:SetAlpha(SPARK_ALPHA * spark.fade * (0.55 + 0.45 * math.sin(self.clock * 5 + spark.phase)))
        end
    end
end

-- Gives every spark the look's texture and sizes, if the look has changed.
-- colors: the glow's, which say what kind of unit it's for, and so its look (ns.GlowStyleFor).
local function ApplyStyle(self, colors)
    local key = self.fixedStyle or (ns.db and ns.GlowStyleFor(ns.GlowKind(colors))) or ns.DEFAULT_SPARKLE_STYLE
    local style = STYLE_BY_KEY[key] or STYLE_BY_KEY[ns.DEFAULT_SPARKLE_STYLE]
    if self.style == style then return end
    self.style = style
    if style.ping or style.fire or style.flames or style.rider or style.sparkles or style.engine then return end
    for i, spark in ipairs(self.sparks) do
        spark:SetTexture(style.texture)
        local size = style.sizes[(i - 1) % #style.sizes + 1]
        spark:SetSize(size, size)
    end
end

-- One ping wave: an outline drawn inside its own frame's edge. Each side is a solid line with a
-- soft 1 px fade on either side, and none of it snaps to the pixel grid: a hard 1 px line jumps
-- from pixel to pixel as the wave grows by fractions of one, and comes and goes at UI scales
-- under 1, which flickers. The fades blend the line smoothly across pixels instead.
local PING_SIDES = {
    -- side, the two corners it runs between, the gradient's direction, and whether the
    -- gradient's first colour (bottom or left) is on the outside.
    { "TOP", "TOPLEFT", "TOPRIGHT", "VERTICAL", false },
    { "BOTTOM", "BOTTOMLEFT", "BOTTOMRIGHT", "VERTICAL", true },
    { "LEFT", "TOPLEFT", "BOTTOMLEFT", "HORIZONTAL", true },
    { "RIGHT", "TOPRIGHT", "BOTTOMRIGHT", "HORIZONTAL", false },
}

-- The size of one screen pixel in frame's units, or nil if it can't be read.
function PixelSize(frame)
    local okScreen, _, physicalHeight = pcall(GetPhysicalScreenSize)
    local okScale, scale = pcall(frame.GetEffectiveScale, frame)
    physicalHeight, scale = okScreen and PlainNumber(physicalHeight), okScale and PlainNumber(scale)
    if not physicalHeight or physicalHeight <= 0 or not scale or scale <= 0 then return nil end
    return 768 / (physicalHeight * scale)
end
ns.PixelSize = PixelSize -- the settings page's rounded boxes use it too

-- Thin lines as fixed rings. A line under PING_RINGS_BELOW px can't move smoothly: the game draws
-- a pixel only if a shape covers its centre, so a thin moving line either flickers or, snapped,
-- steps a pixel at a time (very visible at slow speeds). Instead, rings one screen pixel thick
-- and one apart sit round the plate, snapped to the pixel grid, and never move; each frame every
-- wave lights the rings it covers by how much of each it covers (its brightness shared between
-- two rings as it crosses from one to the next). Brightness changes smoothly, so the waves glide.

-- Ring k: one pixel (p) thick, its outer edge k - 1 pixels outside the glow's frame.
local function PlaceRing(self, ring, k, p)
    local d = (k - 1) * p -- ring 1 is the frame's own edge, like a wave that hasn't grown yet
    ring:ClearAllPoints()
    ring:SetPoint("TOPLEFT", self, "TOPLEFT", -d, d)
    ring:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", d, -d)
    local top, bottom, left, right = unpack(ring.strips)
    top:ClearAllPoints()
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(p)
    bottom:ClearAllPoints()
    bottom:SetPoint("BOTTOMLEFT")
    bottom:SetPoint("BOTTOMRIGHT")
    bottom:SetHeight(p)
    left:ClearAllPoints()
    left:SetPoint("TOPLEFT", 0, -p)
    left:SetPoint("BOTTOMLEFT", 0, p)
    left:SetWidth(p)
    right:ClearAllPoints()
    right:SetPoint("TOPRIGHT", 0, -p)
    right:SetPoint("BOTTOMRIGHT", 0, p)
    right:SetWidth(p)
end

local function NewRing(self)
    local ring = CreateFrame("Frame", nil, self)
    ring.strips = {}
    for i = 1, 4 do
        local strip = ns.GlowTexture(ring)
        strip:SetTexture("Interface\\Buttons\\WHITE8X8")
        if strip.SetSnapToPixelGrid then
            strip:SetSnapToPixelGrid(true)
            strip:SetTexelSnappingBias(0)
        end
        ring.strips[i] = strip
    end
    ring:Hide()
    return ring
end

-- Readies the rings for a wave reach px long, all dark; returns false (draw moving lines
-- instead) if the screen's pixel size can't be read.
function StartRings(self, reach)
    local p = PixelSize(self)
    if not p then return false end
    self.rings = self.rings or {}
    self.ringLight, self.ringBest, self.ringTint = self.ringLight or {}, self.ringBest or {}, self.ringTint or {}
    -- Enough to cover the furthest a wave gets, plus one for a line part over the last.
    local count = math.ceil(reach / p) + 2
    local moved = self.ringPixel ~= p
    self.ringPixel, self.ringCount = p, count
    for k = 1, count do
        local ring = self.rings[k]
        if not ring then
            ring = NewRing(self)
            self.rings[k] = ring
            PlaceRing(self, ring, k, p)
        elseif moved then
            PlaceRing(self, ring, k, p)
        end
        self.ringLight[k], self.ringBest[k] = 0, 0
    end
    return true
end

-- Lights the rings a wave covers: its line runs from grow - line to grow px outside the frame;
-- ring k covers (k - 2) * p to (k - 1) * p.
function LightRings(self, grow, line, alpha, color)
    if alpha <= 0 or not color then return end
    local p, count = self.ringPixel, self.ringCount
    local inner, outer = grow - line, grow
    local first = math.max(1, math.floor(inner / p) + 2)
    local last = math.min(count, math.ceil(outer / p) + 1)
    for k = first, last do
        local cover = (math.min(outer, (k - 1) * p) - math.max(inner, (k - 2) * p)) / p
        if cover > 0 then
            -- A little over half each when shared, as two half-lit pixels look dimmer than one.
            local light = math.min(1, cover) ^ PING_SPLIT_GAMMA * alpha
            self.ringLight[k] = self.ringLight[k] + light
            if light > self.ringBest[k] then self.ringBest[k], self.ringTint[k] = light, color end
        end
    end
end

-- Shows each ring at the brightness the waves gave it, in the colour of the brightest; hides the
-- dark ones and any past the count.
function FinishRings(self)
    for k, ring in ipairs(self.rings) do
        local light = k <= self.ringCount and math.min(1, self.ringLight[k]) or 0
        if light > 0.004 then
            local color = self.ringTint[k]
            if ring.color ~= color then
                ring.color = color
                for _, strip in ipairs(ring.strips) do strip:SetVertexColor(color[1], color[2], color[3], 1) end
            end
            ring:SetAlpha(light)
            ring:Show()
        else
            ring:Hide()
        end
    end
end

function HideRings(self)
    if not self.rings then return end
    for _, ring in ipairs(self.rings) do ring:Hide() end
end

-- Places a wave's strips for a line total px wide in all: a solid core with a soft fade either
-- side (PING_FEATHER).
function LayoutWave(wave, total)
    wave.line = total
    local feather = math.min(PING_FEATHER, total / 2)
    local widths = { feather, math.max(0, total - 2 * feather), feather }
    for _, strip in ipairs(wave.strips) do
        local offset = 0
        for k = 1, strip.part - 1 do offset = offset + widths[k] end
        local width = widths[strip.part]
        -- Each part is a ring of its own, offset in from the wave's edge on all four sides, so
        -- the sides meet squarely at the corners: the top and bottom run the ring's full width,
        -- and the left and right fit between them, neither poking out nor leaving a gap.
        local left = strip.cornerA:find("LEFT") and 1 or -1  -- inwards across
        local top = strip.cornerA:find("TOP") and -1 or 1    -- inwards down or up
        local endA, endB = 0, 0
        if not strip.across then endA, endB = -(offset + width), offset + width end
        local xA = left * offset
        local yA = strip.across and top * offset or endA
        local xB = strip.across and -offset or left * offset
        local yB = strip.across and top * offset or endB
        strip:ClearAllPoints()
        strip:SetPoint(strip.cornerA, wave, strip.cornerA, xA, yA)
        strip:SetPoint(strip.cornerB, wave, strip.cornerB, xB, yB)
        -- A core of no width (a line 2 px or thinner) is hidden: a zero size can draw oddly.
        strip:SetShown(width > 0.01)
        if strip.across then strip:SetHeight(math.max(0.01, width)) else strip:SetWidth(math.max(0.01, width)) end
    end
end

local function NewWave(self)
    local wave = CreateFrame("Frame", nil, self)
    wave.strips = {}
    for _, side in ipairs(PING_SIDES) do
        local sideName, cornerA, cornerB, orientation, outsideFirst = unpack(side)
        -- From the outside in: the outer fade, the line, the inner fade.
        for part, kind in ipairs({ "out", "line", "in" }) do
            local strip = ns.GlowTexture(wave)
            strip:SetTexture("Interface\\Buttons\\WHITE8X8")
            if strip.SetSnapToPixelGrid then
                strip:SetSnapToPixelGrid(false)
                strip:SetTexelSnappingBias(0)
            end
            strip.part, strip.cornerA, strip.cornerB = part, cornerA, cornerB
            strip.side = sideName
            strip.across = orientation == "VERTICAL" -- top and bottom run across the full width
            strip.orientation = orientation
            -- Which end of the gradient is clear: the outside one for the outer fade, the inside
            -- one for the inner fade; neither for the line.
            if kind == "out" then strip.clearFirst = outsideFirst
            elseif kind == "in" then strip.clearFirst = not outsideFirst end
            wave.strips[#wave.strips + 1] = strip
        end
    end
    LayoutWave(wave, PING_LINE + 2 * PING_FEATHER)
    wave:Hide()
    return wave
end

-- Colours a wave's strips, if the colour has changed.
function PaintWave(wave, color)
    if wave.color == color then return end
    wave.color = color
    local r, g, b = color[1], color[2], color[3]
    local solid, clear = CreateColor(r, g, b, 1), CreateColor(r, g, b, 0)
    for _, strip in ipairs(wave.strips) do
        if strip.clearFirst == nil then
            strip:SetVertexColor(r, g, b, 1)
        elseif strip.clearFirst then
            strip:SetGradient(strip.orientation, clear, solid)
        else
            strip:SetGradient(strip.orientation, solid, clear)
        end
    end
end

-- Puts the glow round region in colors ({ { r, g, b }, ... }), shared out equally: the ring uses
-- the most sparks up to SPARK_COUNT that divide evenly (39 for three colours); the ping, always
-- PING_WAVES waves, each taking the next colour as it starts. pad: px outside region (SPARK_PAD unless given).
local function SparkleCover(self, region, colors, pad, bar)
    pad = pad or SPARK_PAD
    if not self:IsShown() then self.settled = false end -- see SparkleUpdate
    ApplyStyle(self, colors)
    -- Flames hang under the health bar alone (bar), not the name, level, auras or cast bar.
    if self.style.flames then region, pad = bar or region, 0 end
    self.pad = pad
    -- levelWith: the frame the glow's plate is a child of, a level under it (the settings page's previews and
    -- the plate at the cursor), checked on every cover in case the levels moved.
    if self.levelWith then self:SetFrameLevel(self.levelWith:GetFrameLevel() + 1 + ns.GLOW_RISE) end
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", region, "TOPLEFT", -pad, pad)
    self:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", pad, -pad)
    local n = math.max(1, #colors)
    local ping, fire, flames, rider = self.style.ping, self.style.fire, self.style.flames, self.style.rider
    local sparkCount = math.min(SPARK_COUNT, self.style.count or SPARK_COUNT)
    local count = ping and PING_WAVES or sparkCount - sparkCount % n
    -- A different set of colours from last time (a sparkle switched on or off): every wave is
    -- coloured again at once, rather than waiting for the old colours to fade out.
    local changed = not self.colors or #self.colors ~= #colors
    for i = 1, #colors do
        if changed then break end
        changed = self.colors[i] ~= colors[i]
    end
    if changed then self.colors, self.colorTurn = { unpack(colors) }, 0 end
    wipe(self.activeWaves)
    -- The ring keeps the count it has (SparkleUpdate sets it from its size), unless the colours changed and it no longer shares out evenly.
    if not ping and not fire and not flames and #self.active > 0
            and #self.active % n == 0 then
        count = #self.active
    end
    LaySparks(self, (ping or fire or flames or rider or self.style.sparkles or self.style.engine) and 0 or count)
    for key, engine in pairs(ENGINES) do engine.Show(self, self.style.engine == key) end
    ShowRider(self, rider and true or false)
    ShowSparkles(self, self.style.sparkles and true or false)
    if not ping then HideRings(self) end
    local fresh = {} -- new waves, still to be coloured
    for i = 1, math.max(ping and count or 0, #self.waves) do
        local wave = self.waves[i]
        if ping and i <= count then
            if not wave then
                wave = NewWave(self)
                self.waves[i] = wave
            end
            wave.offset = (i - 1) / count
            if changed or not wave.color then fresh[#fresh + 1] = wave end
            wave:Show()
            self.activeWaves[#self.activeWaves + 1] = wave
        elseif wave then
            wave:Hide()
        end
    end
    -- Coloured in turn (new waves, or all of them when the colours changed) from the furthest out (the next to start again) to the nearest, so the
    -- colours keep their order as the waves come round.
    table.sort(fresh, function(a, b) return (self.lap + a.offset) % 1 > (self.lap + b.offset) % 1 end)
    for _, wave in ipairs(fresh) do PaintWave(wave, NextColor(self)) end
    -- Fire: FIRE_BALLS fireballs, spaced evenly round the run, on FIRE_PLANES slants in turn, the
    -- colours shared out evenly among them in turn.
    wipe(self.activeBalls)
    local balls = fire and FIRE_BALLS or 0
    for i = 1, math.max(balls, #self.balls) do
        local ball = self.balls[i]
        if i <= balls then
            if not ball then
                ball = NewFireball(self)
                self.balls[i] = ball
            end
            ball.offset = (i - 1) / balls
            ball.tilt = FireTilt((i - 1) % FIRE_PLANES + 1, FIRE_PLANES)
            ShowFireball(ball, colors[(i - 1) % n + 1], true)
            self.activeBalls[#self.activeBalls + 1] = ball
        elseif ball then
            ShowFireball(ball, nil, false)
        end
    end
    if not flames then
        for _, ember in ipairs(self.embers) do ember:Hide() end -- FlamesUpdate shows the ones in use
    end
    self:Show()
end

-- ForeverUI's plate's health bar, by the names it might have (none confirmed); else the plate
-- itself, which is mostly its bar.
function ns.ForeverHealthBar(fuiPlate)
    for _, key in ipairs({ "health", "healthBar", "HealthBar", "bar", "Health" }) do
        local bar = rawget(fuiPlate, key)
        if type(bar) == "table" and bar.GetObjectType then return bar end
    end
    return fuiPlate
end

-- How far ForeverUI's target arrows (its "Arrows either side of my target") stick out past each side
-- of its plate, in the plate's units; 0 with them off. It shows them on every plate, at alpha 0 on
-- all but your target's, so ask only about your target's plate.
local ARROW_GAP = 2 -- px between the health bar and an arrow, as ForeverUI places them
function ns.ForeverArrowReach(fuiPlate)
    local arrows = rawget(fuiPlate, "fuiArrows")
    local arrow, bar = type(arrows) == "table" and arrows[1], rawget(fuiPlate, "health")
    if not arrow or not bar then return 0 end
    local ok, reach = pcall(function()
        if not arrow:IsShown() then return 0 end
        -- They hang off the bar, which sits a little inside the plate.
        return arrow:GetWidth() + ARROW_GAP - (fuiPlate:GetWidth() - bar:GetWidth()) / 2
    end)
    reach = ok and PlainNumber(reach)
    return reach and math.max(0, reach) or 0
end

-- How far past the covered region a look draws at most, in px (with the usual pad): the ping's
-- waves at their furthest, or half the biggest spark. designed: at the look's default Intensity
-- (3, the look as designed) rather than its current one; the settings page sizes its previews by
-- that, so they keep one size and a glow turned up past it is clipped.
function ns.SparkleReach(styleKey, designed)
    local style = STYLE_BY_KEY[styleKey]
    if not style then return SPARK_PAD end
    local scale = designed and 1 or IntensityScale(style.key)
    local pingScale = designed and 1 or PingDistanceScale(style.key)
    if style.ping then return SPARK_PAD + PING_DISTANCE * pingScale end
    if style.fire then return SPARK_PAD + FIRE_SIZE * scale * (1 + FIRE_DEPTH) / 2 end
    if style.flames then
        return SPARK_PAD + FLAME_HEIGHT * FlameHeightScale(scale) + FLAME_SIZE / 2
    end
    if style.rider then return math.max(SPARK_PAD, RIDER_GAP + RIDER_HEIGHT) end
    if style.sparkles then return SPARK_PAD + SPARKLES_JITTER + SPARKLES_SIZE_MAX / 2 end
    if style.engine then return ENGINES[style.engine].Reach(style, scale) end
    local biggest = 0
    for _, size in ipairs(style.sizes or {}) do biggest = math.max(biggest, size) end
    return SPARK_PAD + biggest / 2
end

-- Isolating looks (isolate = true) keep the plate's cast bar and title clear of the glow: those
-- are pushed further away by how far the glow reaches past the plate. ns.IsolatePush gives that
-- distance for a look (the chosen one unless given; pad: the glow's gap from the plate, if not
-- the usual), 0 for a look that doesn't isolate.
-- colors: the glow's, for the look of its kind of unit when styleKey isn't given.
function ns.IsolatePush(styleKey, pad, colors)
    local style = STYLE_BY_KEY[styleKey or (ns.db and ns.GlowStyleFor(ns.GlowKind(colors)))
        or ns.DEFAULT_SPARKLE_STYLE]
    if not style or not style.isolate then return 0 end
    return ns.SparkleReach(style.key) + ((pad or SPARK_PAD) - SPARK_PAD)
end

-- Moves a ForeverUI plate's cast bar and title push px further below it (0: back where ForeverUI
-- puts them; it anchors them once, when it builds the plate), and the whole plate up by as much, so
-- its lowest part stays as far above the unit as it was. The plate stays up while
-- nothing hangs under it too: the glow fills that space, and it would jump with every cast. ForeverUI
-- places the plate again whenever it changes hands, so this is checked on every call.
-- keepPlace: leave the plate itself where it is. Not a Blizzard frame, so no taint.
local foreverPush = setmetatable({}, { __mode = "k" })
local foreverRaise = setmetatable({}, { __mode = "k" }) -- plate -> { base = ForeverUI's offset, set = ours }
local guildRaise = setmetatable({}, { __mode = "k" }) -- plate -> how much more for the guild's name (below)
local function RaiseForeverPlate(plate, by)
    by = by + (guildRaise[plate] or 0)
    local was = foreverRaise[plate]
    if by == 0 and not was then return end
    local ok, point, relative, relativePoint, x, y = pcall(plate.GetPoint, plate, 1)
    x, y = ok and PlainNumber(x), ok and PlainNumber(y)
    if not x or not y or IsSecret(point) or IsSecret(relativePoint) or not point then return end
    local base = was and math.abs(y - was.set) < 0.01 and was.base or y
    local wanted = base + by
    if math.abs(wanted - y) >= 0.01 and not pcall(plate.SetPoint, plate, point, relative, relativePoint, x, wanted) then
        return
    end
    foreverRaise[plate] = by ~= 0 and { base = base, set = wanted } or nil
end

-- How far that plate's cast bar is pushed down now.
function ns.ForeverPush(plate) return foreverPush[plate] or 0 end

function ns.IsolateForeverPlate(plate, push, keepPlace)
    push = push or 0
    if not plate then return end
    if not keepPlace then RaiseForeverPlate(plate, push) end
    if (foreverPush[plate] or 0) == push then return end
    foreverPush[plate] = push
    local castBar, title = rawget(plate, "cast"), rawget(plate, "title")
    if castBar and castBar.SetPoint then
        castBar:ClearAllPoints()
        castBar:SetPoint("TOPLEFT", plate, "BOTTOMLEFT", 0, -4 - push)
    end
    if title and title.SetPoint then
        title:ClearAllPoints()
        title:SetPoint("TOP", plate, "BOTTOM", 0, -1 - push)
    end
end

-- fixedStyle: a look's key, to always use that one (the settings page's previews); otherwise it
-- follows the chosen look.
function ns.NewSparkle(parent, fixedStyle)
    local frame = CreateFrame("Frame", nil, parent)
    frame:EnableMouse(false)
    frame.clock = math.random() * 10 -- so plates side by side don't sparkle in step
    frame.lap = math.random()
    frame.colorTurn = 0
    frame.fixedStyle = fixedStyle
    frame.sparks, frame.active = {}, {}
    frame.waves, frame.activeWaves = {}, {}
    frame.balls, frame.activeBalls = {}, {}
    frame.embers = {}
    for i = 1, SPARK_COUNT do
        local spark = ns.GlowTexture(frame)
        spark:SetBlendMode("ADD")
        spark.phase = math.random() * 2 * math.pi
        spark:Hide()
        frame.sparks[i] = spark
    end
    frame.Cover = SparkleCover
    frame:SetScript("OnUpdate", SparkleUpdate)
    frame:Hide()
    return frame
end

-- What's drawn over what, in frame levels over the nameplate: its bars and art, then the glow, then all
-- its text. The rings of Ping and Collapse are frames inside
-- the glow, a level over it, so text starts a level over those.
ns.GLOW_RISE, ns.TEXT_RISE = 2, 4
do
local layers = setmetatable({}, { __mode = "k" }) -- what a text was drawn on -> NOH's text layer on it

-- Moves a text onto a layer of its own at level. The layer is a child of owner, what the text was drawn on,
-- so it still shows, hides and fades with that. Only for NOH's and ForeverUI's texts, never the game's (taint).
function ns.LiftText(owner, text, level)
    if type(owner) ~= "table" or type(text) ~= "table" or not text.SetParent then return end
    local layer = layers[owner]
    if not layer then
        layer = CreateFrame("Frame", nil, owner)
        layer:SetAllPoints(owner)
        layer:EnableMouse(false)
        layers[owner] = layer
    end
    if layer:GetFrameLevel() ~= level then layer:SetFrameLevel(level) end
    if text:GetParent() ~= layer then text:SetParent(layer) end
end

-- Every text of a ForeverUI plate. Asked again each time, as some are only made when first needed.
function ns.LiftForeverText(plate)
    pcall(function()
        local level = plate:GetFrameLevel() + ns.TEXT_RISE
        for _, key in ipairs({ "name", "level", "title", "quest", "threatPct" }) do
            ns.LiftText(plate, rawget(plate, key), level)
        end
        ns.LiftText(rawget(plate, "health"), rawget(plate, "percent"), level)
        local cast = rawget(plate, "cast")
        if not cast then return end
        for _, key in ipairs({ "text", "timer", "fuiTarget" }) do ns.LiftText(cast, rawget(cast, key), level) end
        for _, key in ipairs({ "kickHeal", "kickImportant" }) do -- KICK, on a badge of its own: badge and all
            local tag = rawget(cast, key)
            local inner = tag and rawget(tag, "inner")
            if inner and inner:GetFrameLevel() ~= level then inner:SetFrameLevel(level) end
        end
    end)
end

-- The game's own texts can't be moved, so a glowing plate of the game's gets copies of them over the glow,
-- each exactly over the original. Those already over the glow (its cast bar's, usually) need none.
local GAME_TEXTS = { -- where it is in the unit frame, and the font it starts from
    { { "name" }, "SystemFont_NamePlate" },
    { { "HealthBarsContainer", "healthBar", "Text" }, "SystemFont_NamePlate" },
    { { "HealthBarsContainer", "healthBar", "LeftText" }, "SystemFont_NamePlate" },
    { { "HealthBarsContainer", "healthBar", "RightText" }, "SystemFont_NamePlate" },
    { { "LevelFrame", "LevelText" }, "SystemFont_NamePlateLevel" },
    { { "PlayerLevelDiffFrame", "playerLevelDiffText" }, "SystemFont_NamePlateLevel" },
    { { "CastBarsContainer", "castBar", "Text" }, "SystemFont_NamePlateCastBar" },
    { { "CastBarsContainer", "castBar", "CastTargetNameText" }, "SystemFont_NamePlateCastBar" },
}

local function DropCopy(copy)
    copy:Hide()
    copy:ClearAllPoints()
    copy:SetParent(UIParent)
    copy.source = nil
end

function ns.DropTextCopies(sparkle)
    for _, copy in pairs(sparkle.textCopies or {}) do
        if copy.source then DropCopy(copy) end
    end
end

-- unitFrame: the game's plate the glow is on; level: the plate's own.
function ns.CopyGameText(sparkle, unitFrame, level)
    sparkle.textCopies = sparkle.textCopies or {}
    for i, entry in ipairs(GAME_TEXTS) do
        local owner, source = nil, unitFrame
        for _, key in ipairs(entry[1]) do
            owner, source = source, type(source) == "table" and rawget(source, key) or nil
        end
        local copy = sparkle.textCopies[i]
        local wanted = type(source) == "table" and source.GetText and ns.Bool(source.IsVisible, source) == true
        if wanted then
            local ok, ownLevel = pcall(owner.GetFrameLevel, owner)
            ownLevel = ok and PlainNumber(ownLevel)
            wanted = not ownLevel or ownLevel < level + ns.TEXT_RISE
        end
        if wanted then
            if not copy then
                copy = CreateFrame("Frame", nil, UIParent)
                copy:EnableMouse(false)
                copy.text = copy:CreateFontString(nil, "OVERLAY")
                copy.text:SetFontObject(rawget(_G, entry[2]) or GameFontNormalSmall)
                copy.text:SetWordWrap(false)
                sparkle.textCopies[i] = copy
            end
            if copy.source ~= source then
                copy.source = source
                copy:SetParent(owner)
                copy:ClearAllPoints()
                copy:SetAllPoints(owner)
                copy.text:ClearAllPoints()
                copy.text:SetAllPoints(source)
            end
            ns.LayerWith(copy, unitFrame)
            if copy:GetFrameLevel() ~= level + ns.TEXT_RISE then copy:SetFrameLevel(level + ns.TEXT_RISE) end
            local text = copy.text
            -- Handed straight over, as any of them can be secret.
            pcall(function() text:SetFont(source:GetFont()) end)
            pcall(function() text:SetTextScale(source:GetTextScale()) end)
            pcall(function() text:SetJustifyH(source:GetJustifyH()) end)
            pcall(function() text:SetTextColor(source:GetTextColor()) end)
            pcall(function() text:SetAlpha(source:GetAlpha()) end)
            if not pcall(function() text:SetText(source:GetText()) end) then text:SetText("") end
            copy:Show()
        elseif copy and copy.source then
            DropCopy(copy)
        end
    end
end
end

---------------------------------------------------------------------------
-- ForeverUI's look
---------------------------------------------------------------------------

local function ForeverUINameplates()
    local fui = rawget(_G, "ForeverUI")
    if type(fui) ~= "table" or type(fui.GetModule) ~= "function" then return nil end
    local isRunning = fui.ModuleRunning or fui.IsModuleEnabled
    if not isRunning then return nil end
    local okRun, running = pcall(isRunning, "Nameplates")
    if not okRun or not running then return nil end
    local okGet, module = pcall(fui.GetModule, "Nameplates")
    if okGet and type(module) == "table" and type(module.Build) == "function"
        and type(module.Update) == "function" then
        return module
    end
end

ns.ForeverUINameplates = ForeverUINameplates -- Core.lua reveals the plates ForeverUI's rules hide

-- ForeverUI can light up the plate under the mouse (its "Light up the plate under the mouse", a texture it keeps
-- in plate.fuiHover). On a plate that only shows because it's hovered, and on the one at the cursor, that
-- light is kept off: the plate appearing is enough, and it brightened it for nothing.
-- ForeverUI sets it in module.Marks, so that's hooked, once.
local quietHover = setmetatable({}, { __mode = "k" }) -- ForeverUI plate -> true while its light stays off
local marksHooked
local function QuietLight(fui)
    local light = quietHover[fui] and rawget(fui, "fuiHover")
    if light and light.SetAlpha then pcall(light.SetAlpha, light, 0) end
end
local function HookMarks(module)
    if marksHooked or type(module) ~= "table" or type(module.Marks) ~= "function" then return end
    marksHooked = true
    pcall(hooksecurefunc, module, "Marks", function(fui) QuietLight(fui) end)
end
function ns.QuietForeverHover(plate, on)
    local fui = rawget(plate, "foreverPlate")
    if not fui then return end
    HookMarks(ForeverUINameplates())
    quietHover[fui] = on and true or nil
    QuietLight(fui)
end

-- Whether ForeverUI's nameplates are running (the settings page watches it for its previews).
function ns.ForeverUIPlatesOn() return ForeverUINameplates() ~= nil end

local function ScaleSetting(cvar)
    local ok, value = pcall(GetCVar, cvar)
    value = ok and PlainNumber(tonumber(value))
    return value and value > 0 and value or 1
end
local function FullPlateScale() -- relative to UIParent
    return ScaleSetting("nameplateGlobalScale") * ScaleSetting("nameplateMaxScale")
end

---------------------------------------------------------------------------
-- Blizzard's look
---------------------------------------------------------------------------

-- Sizes and art from a recording of the game's own nameplate on this client (/noh dumpplate), for the
-- sample plates and as fallbacks when a plate can't be measured.

local BAR_WIDTH, BAR_HEIGHT = 124.43, 10.24
local BAR_BG_WIDTH, BAR_BG_HEIGHT = 132.26, 19.27
local LEVEL_WIDTH, LEVEL_HEIGHT = 22.28, 15.06
local LEVEL_GAP = 2 -- between the bar and the level box (the recording had 7)
-- The light blue of the game's party frames, only for the settings page's sample if the game gives no colour. Its
-- nameplates' bars and names over heads use another blue (ns.ColorBySelection, NameColor).
local FRIENDLY_PLAYER_COLOR = { 0.667, 0.667, 1 }

-- The colour the game's own nameplates give a unit's bar when nothing else decides it, friendly players' too
-- (CompactUnitFrame_UpdateHealthColor in the game's code). Its Classic style uses a plainer set. False if it can't.
local CLASSIC_STYLE, LEGACY_STYLE = "6", "5" -- Enum.NamePlateStyle.Classic and Legacy
function ns.ColorBySelection(bar, unit)
    local ok, style = pcall(GetCVar, "nameplateStyle")
    local extended = not (ok and style == CLASSIC_STYLE)
    return (pcall(function() bar:SetStatusBarColor(UnitSelectionColor(unit, extended)) end))
end

local function Font(fontString, objectName, fallback)
    fontString:SetFontObject(rawget(_G, objectName) or fallback)
end

-- An atlas from the game's own nameplate art, or a plain colour if this client lacks it.
local function Art(texture, atlas, r, g, b, a)
    if not (texture.SetAtlas and pcall(texture.SetAtlas, texture, atlas)) or not texture:GetAtlas() then
        texture:SetColorTexture(r, g, b, a)
    end
end

-- The background's built-in inner shadow read too strong, too big and too deep at full size
-- and strength, so it's drawn smaller and fainter than the recording.
local BG_SHRINK = 4    -- px off its width and height
local BG_ALPHA = 0.55
-- The sparkle goes round the whole of a Blizzard-style plate: its name, health bar and level box,
-- and whatever else is showing above or below them (auras, cast bar, the spell's name). They
-- aren't one frame, so helper (a plain frame) is sized and placed round them, measured in the
-- bar's own units: from the bottom of the lowest part to the top of the highest, and from the
-- bar's left to the level box's right, wider wherever a part is wider (parts are centred over the
-- bar). Anything the game won't measure (secret) falls back to the sizes recorded from a real plate.
--   bar, name, level: the regions (name and level may be nil); levelGap: px between bar and level.
--   extras: optional { above = { { region, gap[, "content"] }, ... }, below = { ... } }, stacked
--   outwards from the name (above) or the bar (below) in that order; hidden ones are skipped.
--   "content": a container measured by what's in it (ContentHeight), and left out while empty.
local NAME_GAP = 6 -- between the name and the bar, as in the recording

local function Measure(region, method)
    if not region then return nil end
    local ok, value = pcall(region[method], region)
    return ok and PlainNumber(value) or nil
end

local function IsDrawn(region)
    if not region then return false end
    local ok, shown = pcall(region.IsVisible, region)
    return ok and not IsSecret(shown) and shown == true
end

-- For a container such as the auras: the height of what's actually in it (its tallest visible
-- piece with a picture, an aura's icon, so one row), or nil when nothing in it is showing. The
-- container itself keeps its full size even when empty, which left a big gap above the name.
local function ContentHeight(frame, depth)
    local tallest
    local okKids, kids = pcall(function() return { frame:GetChildren() } end)
    for _, child in ipairs(okKids and kids or {}) do
        if IsDrawn(child) then
            local okRegions, regions = pcall(function() return { child:GetRegions() } end)
            for _, region in ipairs(okRegions and regions or {}) do
                if region.GetTexture and IsDrawn(region) then
                    local okTexture, texture = pcall(region.GetTexture, region)
                    if okTexture and (IsSecret(texture) or texture ~= nil) then
                        local height = Measure(child, "GetHeight")
                        if height and height > 0 then tallest = math.max(tallest or 0, height) end
                        break
                    end
                end
            end
            if depth > 0 then
                local inner = ContentHeight(child, depth - 1)
                if inner then tallest = math.max(tallest or 0, inner) end
            end
        end
    end
    return tallest
end

ns.ContentHeight = ContentHeight

-- A part's width and height: a font string by its text, anything else by its frame.
local function SizeOf(region)
    local isText = region.GetStringWidth ~= nil
    return Measure(region, isText and "GetStringWidth" or "GetWidth") or 0,
        Measure(region, isText and "GetStringHeight" or "GetHeight") or 0
end

function ns.FitBounds(helper, bar, name, level, levelGap, extras)
    local barWidth = Measure(bar, "GetWidth") or BAR_WIDTH
    local barHeight = Measure(bar, "GetHeight") or BAR_HEIGHT
    local left, right, top, bottom = 0, barWidth, barHeight, 0
    local function Widen(width)
        if width > barWidth then
            left = math.min(left, -(width - barWidth) / 2)
            right = math.max(right, (barWidth + width) / 2)
        end
    end
    if IsDrawn(level) then
        right = right + levelGap + (Measure(level, "GetWidth") or LEVEL_WIDTH)
    end
    if IsDrawn(name) then
        top = top + NAME_GAP + (Measure(name, "GetStringHeight") or 12)
        Widen(Measure(name, "GetStringWidth") or 0)
    end
    for _, part in ipairs(extras and extras.above or {}) do
        if part[3] == "content" then
            -- A container (the auras): only as tall as what's in it, and only if anything is.
            local height = IsDrawn(part[1]) and ContentHeight(part[1], 2)
            if height then top = top + part[2] + height end
        elseif IsDrawn(part[1]) then
            local width, height = SizeOf(part[1])
            top = top + part[2] + height
            Widen(width)
        end
    end
    for _, part in ipairs(extras and extras.below or {}) do
        if IsDrawn(part[1]) then
            local width, height = SizeOf(part[1])
            bottom = bottom - part[2] - height
            Widen(width)
        end
    end
    helper:ClearAllPoints()
    helper:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", left, bottom)
    helper:SetSize(right - left, top - bottom)
    return helper
end

-- Names only: just the name's text. The name's own box won't do: it's as wide as the missing health
-- bar, with the text centred in it. If the game won't measure the text, that box is used after all.
-- helper must be at the name's scale.
function ns.FitName(helper, name)
    local width, height = Measure(name, "GetStringWidth"), Measure(name, "GetStringHeight")
    if not (width and height and width > 0 and height > 0) then return name end
    local box = Measure(name, "GetWidth")
    if box and box > 0 then width = math.min(width, box) end -- a long name is cut off at its box
    helper:ClearAllPoints()
    helper:SetPoint("CENTER", name, "CENTER")
    helper:SetSize(width, height)
    return helper
end

local function PlateKind(unit)
    return (ns.Bool(UnitIsFriend, "player", unit) == true and "friendly" or "other")
        .. (ns.Bool(UnitIsPlayer, unit) == true and "Player" or "NPC")
end

local function Positive(object, method)
    local ok, value = pcall(function() return object[method](object) end)
    value = ok and PlainNumber(value)
    return value and value > 0 and value or nil
end

-- For Open Report: the game's full plate scale, and each plate on screen's, as shares of the
-- normal interface scale. Your target's is marked, with the game's own setting for its size, as the
-- game's scale and ForeverUI's multiply.
function ns.PlateScaleLines()
    local lines = { ("full %.2f (nameplateGlobalScale %s, nameplateMaxScale %s, nameplateMinScale %s)"):format(
        FullPlateScale(), ScaleSetting("nameplateGlobalScale"), ScaleSetting("nameplateMaxScale"),
        ScaleSetting("nameplateMinScale")) }
    local okSelected, selected = pcall(GetCVar, "nameplateSelectedScale")
    lines[#lines + 1] = "nameplateSelectedScale " .. tostring(okSelected and PlainNumber(tonumber(selected)) or "not found")
    local module = ForeverUINameplates()
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local frame = not (plate.IsForbidden and plate:IsForbidden()) and rawget(plate, "UnitFrame")
        local unit = frame and ns.PlateUnit(plate)
        local scale = Positive(plate, "GetEffectiveScale")
        if unit and scale then
            local line = ("%s %.2f"):format(PlateKind(unit), scale / UIParent:GetEffectiveScale())
            if ns.Bool(UnitIsUnit, unit, "target") == true then line = line .. " (target)" end
            local okForever, forever = pcall(function() return module.ScaleFor(unit) end)
            forever = okForever and PlainNumber(forever)
            if forever then line = line .. (", ForeverUI x%.2f"):format(forever) end
            lines[#lines + 1] = line
        end
    end
    return lines
end

---------------------------------------------------------------------------
-- Sample plates for the settings page's Glow previews
---------------------------------------------------------------------------

-- A small plate for your own character in the look the hover plate uses right now: ForeverUI's
-- when its nameplates run, else the game's (the same art as the Blizzard look above). Returns an
-- object; sample:Refresh() picks the look and returns what the glow
-- wraps, the health bar alone (for Flames), and the plate's width and height.
local SAMPLE_NAME_HEIGHT = 12 -- px, about the nameplate font's height

-- ForeverUI repaints its own previews whenever one of its settings changes (module:Refresh calls
-- RefreshPreview), and turning its nameplates on or off goes through OnEnable and OnDisable: after any
-- of those, the settings page repaints, so the Glow previews follow at once.
-- Hooked once, the first time a preview finds ForeverUI, even with its nameplates off.
local function WatchForeverUI()
    if ns.foreverPreviewHooked then return end
    local fui = rawget(_G, "ForeverUI")
    if type(fui) ~= "table" or type(fui.GetModule) ~= "function" then return end
    local ok, module = pcall(fui.GetModule, "Nameplates")
    if not ok or type(module) ~= "table" then return end
    ns.foreverPreviewHooked = true
    for _, name in ipairs({ "RefreshPreview", "OnEnable", "OnDisable" }) do
        if type(module[name]) == "function" then
            pcall(hooksecurefunc, module, name, function() ns.RefreshOptionsSoon() end)
        end
    end
end

-- How big your target's nameplate is, near you: as a share of the normal interface scale, with the game's own
-- enlarging of it; and what ForeverUI enlarges its own by on top of that.
function ns.SelectedPlateScale() return FullPlateScale() * ScaleSetting("nameplateSelectedScale") end
local function ForeverSelectedScale()
    local addOn = rawget(_G, "ForeverUI")
    local modules = type(addOn) == "table" and type(addOn.db) == "table" and addOn.db.modules
    local settings = type(modules) == "table" and type(modules.Nameplates) == "table" and modules.Nameplates or {}
    return math.max(tonumber(settings.enemyScale) or 1, tonumber(settings.targetScale) or 1.15) -- as its ScaleFor
end

-- sample.selected: ForeverUI's at the size it gives your target; the caller scales by ns.SelectedPlateScale.
function ns.NewPreviewPlate(parent)
    local sample = {}

    -- The game's look: your name over a health bar, your level in its box to the right.
    local blizz = CreateFrame("Frame", nil, parent)
    blizz:SetSize(BAR_WIDTH + LEVEL_GAP + LEVEL_WIDTH, SAMPLE_NAME_HEIGHT + 6 + BAR_HEIGHT)
    blizz:SetPoint("CENTER")
    local bar = CreateFrame("StatusBar", nil, blizz)
    bar:SetSize(BAR_WIDTH, BAR_HEIGHT)
    bar:SetPoint("BOTTOMLEFT")
    if not pcall(bar.SetStatusBarTexture, bar, "UI-HUD-CoolDownManager-Bar") then
        bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    end
    local barArt = bar:GetStatusBarTexture()
    if barArt and barArt.SetAtlas then pcall(barArt.SetAtlas, barArt, "UI-HUD-CoolDownManager-Bar") end
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)
    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetSize(BAR_BG_WIDTH - BG_SHRINK, BAR_BG_HEIGHT - BG_SHRINK)
    barBg:SetPoint("CENTER")
    Art(barBg, "UI-HUD-CoolDownManager-Bar-BG", 0, 0, 0, 0.8)
    barBg:SetAlpha(BG_ALPHA)
    local sampleName = blizz:CreateFontString(nil, "OVERLAY")
    Font(sampleName, "SystemFont_NamePlate_Outlined", "GameFontNormalSmall")
    sampleName:SetPoint("BOTTOM", bar, "TOP", 0, 6)
    sampleName:SetWordWrap(false)
    local level = CreateFrame("Frame", nil, blizz)
    level:SetSize(LEVEL_WIDTH, LEVEL_HEIGHT)
    level:SetPoint("LEFT", bar, "RIGHT", LEVEL_GAP, 0)
    local levelArt = level:CreateTexture(nil, "BACKGROUND")
    levelArt:SetAllPoints()
    Art(levelArt, "UI-HUD-Nameplates-LevelIndicator", 0, 0, 0, 0.8)
    local sampleLevel = level:CreateFontString(nil, "OVERLAY")
    Font(sampleLevel, "SystemFont_NamePlateLevel", "GameFontNormalSmall")
    sampleLevel:SetPoint("CENTER")
    sampleLevel:SetTextColor(1, 0.82, 0)
    ns.LiftText(blizz, sampleName, blizz:GetFrameLevel() + ns.TEXT_RISE)
    ns.LiftText(level, sampleLevel, blizz:GetFrameLevel() + ns.TEXT_RISE)

    local fui -- ForeverUI's own plate, built on first use

    -- The kind of unit it shows (sample.kind, else the Glow tab's Unit menu, ns.PreviewUnit): a friendly player named
    -- Elowen, or an enemy named Gorvath the Ruined (boss), Mawfang (rare) or Duskfur Prowler (enemy, a regular one, for I'd Hit That): made-up names 
    -- (they were Friend, Boss and Rare Boss).
    local FRIEND_NAME = "Elowen"
    local ENEMY_NAMES = { boss = "Gorvath the Ruined", rare = "Mawfang", enemy = "Duskfur Prowler" }
    local HOSTILE_COLOR = { 1, 0, 0 } -- the game's colour for hostile units
    function sample:Refresh()
        WatchForeverUI()
        local kind = sample.kind or (ns.PreviewUnit and ns.PreviewUnit()) or "friendly"
        local enemyName = ENEMY_NAMES[kind]
        local okMine, myLevel = pcall(UnitLevel, "player")
        myLevel = okMine and type(myLevel) == "number" and not IsSecret(myLevel) and tostring(myLevel) or ""
        local shownLevel = kind == "boss" and "??" or myLevel
        local module = ForeverUINameplates()
        if module then
            if not fui then
                local ok, plate = pcall(module.Build, parent)
                if ok and plate then
                    fui = plate
                    fui:ClearAllPoints()
                    fui:SetPoint("CENTER")
                end
            end
            if fui and type(module.PaintPreview) == "function" then
                -- ForeverUI's own preview painter (what its settings page uses): made-up numbers,
                -- no unit, its normal size. Feeding it a real unit instead went through its
                -- nameplate rules and scale.
                -- The name as ForeverUI's real plates show it: its Shorten long
                -- names and Name length (General tab), as its NameText does; and on one line, never wrapped.
                local shownName = enemyName or FRIEND_NAME
                local fuiAddOn = rawget(_G, "ForeverUI")
                local fuiModules = type(fuiAddOn) == "table" and type(fuiAddOn.db) == "table" and fuiAddOn.db.modules
                local fuiSettings = type(fuiModules) == "table" and type(fuiModules.Nameplates) == "table"
                    and fuiModules.Nameplates or {}
                local nameLength = tonumber(fuiSettings.nameLength) or 18
                if fuiSettings.truncateNames and #shownName > nameLength then
                    shownName = shownName:sub(1, nameLength) .. "..."
                end
                local fuiName = rawget(fui, "name")
                if fuiName and fuiName.SetWordWrap then fuiName:SetWordWrap(false) end
                local ok = pcall(module.PaintPreview, fui, {
                    name = shownName,
                    level = shownLevel,
                    percent = 100, colour = enemyName and "enemyColor" or "friendlyColor",
                    note = enemyName and "hostile" or "friendly",
                    scale = self.selected and ForeverSelectedScale() or nil,
                })
                ns.LiftForeverText(fui)
                if ok and enemyName then -- an enemy: as ForeverUI paints it
                    fui:SetAlpha(1)
                    fui:Show()
                    blizz:Hide()
                    local width, height = PlainNumber(fui:GetWidth()), PlainNumber(fui:GetHeight())
                    return fui, ns.ForeverHealthBar(fui), width or blizz:GetWidth(), height or blizz:GetHeight()
                end
                if ok then
                    -- ForeverUI's preview painter ignores its Friendly Players overrides; the sample is a friendly
                    -- player (you), so they're applied here as its real plates apply them:
                    -- the bar in your class colour or its friendly colour (its BarColor), and with
                    -- Name only, no bar or cast bar and the name in that colour. Its Size isn't applied: the
                    -- cards are measured at the plate's normal size.
                    local health = rawget(fui, "health")
                    local okColor, r, g, b = pcall(module.BarColor, "player")
                    r, g, b = PlainNumber(r), PlainNumber(g), PlainNumber(b)
                    local colored = okColor and r and g and b
                    if colored and health then health:SetStatusBarColor(r, g, b) end
                    local fuiAddOn = rawget(_G, "ForeverUI")
                    local modules = type(fuiAddOn) == "table" and type(fuiAddOn.db) == "table" and fuiAddOn.db.modules
                    local settings = type(modules) == "table" and modules.Nameplates
                    local nameOnly = type(settings) == "table" and settings.friendlyNameOnly == true
                    if nameOnly then
                        if health then health:Hide() end
                        local cast, name = rawget(fui, "cast"), rawget(fui, "name")
                        if cast then cast:Hide() end
                        if name and colored then name:SetTextColor(r, g, b) end
                    end
                    fui:SetAlpha(1)
                    fui:Show()
                    blizz:Hide()
                    local width, height = PlainNumber(fui:GetWidth()), PlainNumber(fui:GetHeight())
                    return fui, not nameOnly and ns.ForeverHealthBar(fui) or nil,
                        width or blizz:GetWidth(), height or blizz:GetHeight()
                end
                fui:Hide()
            elseif fui then
                fui:Hide()
            end
        end
        -- ForeverUI's nameplates switched off (or never on): its plate, if built, must go too.
        if fui and not module then fui:Hide() end
        -- The game's look, in your own colours: the name white, or in your class colour if the
        -- game colours friendly players' names by class; the bar in your class colour if the
        -- game colours friendly players' bars by class, else the colour its nameplates give you.
        SetText(sampleName, enemyName or FRIEND_NAME)
        local r, g, b = ClassColor("player")
        if r and not enemyName and CVarOn("nameplateUseClassColorForFriendlyPlayerUnitNames") then
            sampleName:SetTextColor(r, g, b)
        else
            sampleName:SetTextColor(1, 1, 1)
        end
        if enemyName then
            bar:SetStatusBarColor(unpack(HOSTILE_COLOR))
        elseif r and CVarOn("nameplateShowFriendlyClassColor") then
            bar:SetStatusBarColor(r, g, b)
        elseif not ns.ColorBySelection(bar, "player") then
            bar:SetStatusBarColor(unpack(FRIENDLY_PLAYER_COLOR))
        end
        SetText(sampleLevel, shownLevel)
        blizz:Show()
        return blizz, bar, blizz:GetWidth(), blizz:GetHeight()
    end

    return sample
end

---------------------------------------------------------------------------
-- The guild's name under its members' nameplates
---------------------------------------------------------------------------

-- Neither the game nor ForeverUI writes a player's guild on a nameplate. It's always your own guild, so the
-- name is your character's, which the game never hides. Each label is a child of what draws the plate, so it
-- takes on its size and opacity and goes when it goes.
do

local labels, spare = {}, {} -- labels: plate (or the one at the cursor) -> its label
local GAP = 1         -- px under the part above it, like ForeverUI's own line there
local GAME_GAP = 3    -- the game's bar has a border round it
local SPELL_ROOM = 11 -- px for the spell's name under the game's cast bar
local CAST_GAP, CAST_HEIGHT = 4, 12 -- ForeverUI's cast bar: how far under the plate, and its height if it won't say

local function Shown(region)
    return type(region) == "table" and region.IsShown ~= nil and ns.Bool(region.IsShown, region) == true
end

local function GuildName()
    local ok, guild = pcall(GetGuildInfo, "player")
    return ok and not IsSecret(guild) and type(guild) == "string" and guild ~= "" and guild or nil
end

function ns.WantsGuildName(unit)
    return ns.db.guildName and ns.Bool(UnitIsInMyGuild, unit) == true and ns.Bool(UnitIsPlayer, unit) == true
        and ns.Bool(UnitIsUnit, unit, "player") ~= true and GuildName() ~= nil
end

-- The room a glow needs under the plate, if there is one.
function ns.GlowRoom(colors, pad)
    return colors and math.max(ns.IsolatePush(nil, pad, colors), pad or SPARK_PAD) or 0
end

-- Moves a ForeverUI plate up so that nothing under it, its cast bar included, hangs over the unit.
-- Always by the same amount, so the plate doesn't jump with every cast.
local function MakeRoom(fui, height)
    if guildRaise[fui] == height then return end
    guildRaise[fui] = height
    RaiseForeverPlate(fui, foreverPush[fui] or 0)
end

function ns.HideGuildName(key)
    local label = labels[key]
    if not label then return end
    labels[key] = nil
    local fui = type(key) == "table" and rawget(key, "foreverPlate")
    if fui then MakeRoom(fui, nil) end
    label:Hide()
    label:ClearAllPoints()
    label:SetParent(UIParent)
    spare[#spare + 1] = label
end

function ns.HideGuildNamesExcept(plates)
    for key in pairs(labels) do
        if type(key) == "table" and not plates[key] then ns.HideGuildName(key) end
    end
end

local function FontOf(text)
    if type(text) ~= "table" or not text.GetFont then return nil end
    local ok, file, size, flags = pcall(text.GetFont, text)
    size = ok and PlainNumber(size)
    if size and size > 0 and not IsSecret(file) and file then return file, size, flags end
end

-- parent: what draws the plate. Hangs drop px under anchor, in the font of the plate's own line under it
-- (line) or, if it has none, of its name. Returns the font's size.
local function Show(key, parent, anchor, drop, name, line)
    local label = labels[key]
    if not label then
        label = table.remove(spare)
        if not label then
            label = CreateFrame("Frame", nil, UIParent)
            label:SetSize(1, 1)
            label:EnableMouse(false)
            label.text = label:CreateFontString(nil, "OVERLAY")
            Font(label.text, "SystemFont_NamePlate_Outlined", "GameFontNormalSmall")
            label.text:SetPoint("TOP")
            label.text:SetWordWrap(false)
        end
        labels[key] = label
    end
    if label:GetParent() ~= parent then label:SetParent(parent) end
    ns.LayerWith(label, parent)
    local file, size, flags = FontOf(line)
    if not file then file, size, flags = FontOf(name) end
    if file and (label.file ~= file or label.size ~= size or label.flags ~= flags) then
        label.file, label.size, label.flags = file, size, flags
        pcall(label.text.SetFont, label.text, file, size, flags)
    end
    label.text:SetText("<" .. (GuildName() or "") .. ">")
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if info.key == "guild" then -- the color of the group's glow
            local color = ns.GlowColor(info)
            label.text:SetTextColor(color[1], color[2], color[3])
        end
    end
    label:ClearAllPoints()
    label:SetPoint("TOP", anchor, "BOTTOM", 0, -drop)
    pcall(function() label:SetFrameLevel(parent:GetFrameLevel() + ns.TEXT_RISE) end) -- over the glow
    label:Show()
    return size or 10
end

-- On a ForeverUI plate: under its cast bar while that's showing. None where it has a line of its own there.
function ns.ForeverGuildName(key, plate, room)
    local title, castBar = rawget(plate, "title"), rawget(plate, "cast")
    if Shown(title) then return ns.HideGuildName(key) end
    local ok, height = pcall(function() return castBar:GetHeight() end)
    local casting = CAST_GAP + (ok and PlainNumber(height) or CAST_HEIGHT) + GAP -- to just under the cast bar
    local drop = GAP + room
    -- Only an isolating glow moves the cast bar; the others go round the plate alone, above it.
    if Shown(castBar) then drop = casting + (foreverPush[plate] or 0) end
    local size = Show(key, plate, plate, drop, rawget(plate, "name"), title)
    if key ~= "cursor" then MakeRoom(plate, casting + size + 2) end
end

-- On any plate over a head, the game's or ForeverUI's. room: what its glow needs (ns.GlowRoom).
function ns.PlateGuildName(plate, room)
    local fui = rawget(plate, "foreverPlate")
    if Shown(fui) then return ns.ForeverGuildName(plate, fui, room) end
    local frame = rawget(plate, "UnitFrame")
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return ns.HideGuildName(plate) end
    local container, name = rawget(frame, "HealthBarsContainer"), rawget(frame, "name")
    local bar = rawget(frame, "healthBar") or (container and rawget(container, "healthBar"))
    local castBar = rawget(frame, "castBar") or rawget(frame, "CastBar")
    if Shown(bar) and Shown(castBar) then
        Show(plate, frame, castBar, SPELL_ROOM + room, name)
    elseif Shown(bar) or Shown(name) then -- just the name, with Only Show Names on
        Show(plate, frame, Shown(bar) and bar or name, GAME_GAP + room, name)
    else
        ns.HideGuildName(plate)
    end
end

ns.ShowGuildNameUnder = Show -- for the game's look at the cursor

-- The name over a unit whose nameplate NOH is hiding (Core.lua decides, ns.NameOverHidden).
-- A child of the base plate, which the game keeps over the unit and fades itself, so the name goes where the
-- plate goes, fades as it would, and goes when it does. Placed and sized like the plate's own name, in the
-- colour the game gives names over heads.
local names, spareNames = {}, {} -- plate -> its name

function ns.HidePlateName(plate)
    local label = names[plate]
    if not label then return end
    names[plate] = nil
    label.yards, label.targetYards, label.pixels, label.scaledAt, label.scaledFor = nil, nil, nil, nil, nil
    label.away, label.camera, label.past, label.waiting, label.watched = nil, nil, nil, nil, nil
    label.scaleBefore, label.elapsedBefore, label.glidingSince, label.headed, label.agree = nil, nil, nil, nil, nil
    label.goodCamera, label.goodPast, label.headedSum, label.cameraOff, label.cameraBefore = nil, nil, nil, nil, nil
    label:Hide()
    label:ClearAllPoints()
    label:SetParent(UIParent)
    spareNames[#spareNames + 1] = label
end

function ns.HidePlateNamesExcept(plates)
    for plate in pairs(names) do
        if not plates[plate] then ns.HidePlateName(plate) end
    end
end

-- The plate's own name, ForeverUI's while it draws the plates. Hidden plates are hidden by their alpha, so
-- it's still laid out where it would show.
local function OwnName(plate)
    local fui = ns.ForeverUINameplates() and rawget(plate, "foreverPlate")
    if fui then
        local name = Shown(fui) and rawget(fui, "name")
        return Shown(name) and name or nil
    end
    local frame = rawget(plate, "UnitFrame")
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return nil end
    local name = rawget(frame, "name")
    return Shown(name) and name or nil
end

local function NameColor(label, unit)
    local text = label.text
    if ns.Bool(UnitIsPlayer, unit) == true and ns.Bool(UnitIsFriend, "player", unit) == true then
        local r, g, b = ClassColor(unit)
        if r and CVarOn("nameplateUseClassColorForFriendlyPlayerUnitNames") then return text:SetTextColor(r, g, b) end
    end
    -- Friendly players too: the same blue as their nameplate's bar (ns.ColorBySelection), not the party frames' light blue.
    if not pcall(function() text:SetTextColor(UnitSelectionColor(unit, true)) end) then text:SetTextColor(1, 1, 1) end
end

-- The game's names over heads are in the 3D world: their size on screen is set by how far the camera is from
-- the unit, so they grow as you come near and shrink as the camera pulls back. Measured from screenshots (2026-12-25, 16 pairs from known spots, zooms 8 and 31): the game's letters are NAME_K / (distance +
-- camera zoom) screen pixels high (em size) at 1440 screen pixels high, with the distance in yards, within about 4%.
-- That's with the unit ahead of you and the camera behind you; what counts is how far the camera is from the unit. 5
-- yards past an NPC at zoom 10.6 they were 74 px, what the rule gives for the 5.4 yards between it and the camera.
local NAME_K = 296
-- How far the camera is from the unit: CameraYards reads it off the nameplate. Where that can't tell, it's the camera
-- zoom and a guess at how far the unit is from you, eased so the name glides:
--  - Range checks, out of combat only (in combat the game's interaction ranges are blocked, and the items'
--    weren't tried): within about 10 yards, then RANGE_ITEMS' steps. Where the items don't answer, within 28 or not.
--  - Further, or in combat: where nameplates take over (42, measured).
local NEAR_YARDS, MID_YARDS, FAR_YARDS = 6, 19, 42
-- Items whose use range answers for friendly NPCs, nearest first, each with the middle of its step. Seen to change
-- between (yards): 16 and 22, 22 and 28, 28 and 34, 34 and 38.
local RANGE_ITEMS = { { 1251, 13.5 }, { 21519, 20.5 }, { 1180, 27.5 }, { 18904, 33.5 } }
local ItemInRange = C_Item and C_Item.IsItemInRange
if C_Item and C_Item.RequestLoadItemDataByID then -- the game answers for an item only once it's loaded
    for _, item in ipairs(RANGE_ITEMS) do pcall(C_Item.RequestLoadItemDataByID, item[1]) end
end
local EASE = 3 -- per second, how fast the estimate moves to a new one
-- Letter sizes are kept to steps this big (screen px): the game draws text at whole pixel sizes anyway, and every
-- change of scale makes it draw the letters again, which made the name lag as you moved.
local PIXEL_STEP = 0.5
-- A new nameplate, or one that was your target, doesn't have its right scale at once: the game moves it there, by the
-- same share of what's left each moment (GLIDE per second, from a recording just after a reload, 2026-12-25). Where it's
-- headed can be worked out from two frames, so the name waits, unseen, for GLIDE_AGREE such answers in a row that agree,
-- a few frames, and never longer than GLIDE_WAIT seconds.
-- Once shown it keeps that size to the end of the glide: following each answer made it jiggle.
-- Only one more than GLIDE_OFF away (a share of the distance) changes it. What's left of the difference then goes a bit
-- at a time as the distance changes, so nothing moves while you stand still.
local GLIDE, GLIDE_AGREE, GLIDE_WAIT, GLIDE_OFF = 16, 3, 0.4, 0.12
-- Under this many screen pixels the letters are drawn without smoothing, so they stay bright: smoothed, small
-- letters looked faint next to the game's far away.
local CRISP_BELOW = 9
-- How far above the base plate's bottom edge the name's middle sits, in letter heights, so it rises and sinks
-- with the size like the game's (it sat a little low at 0).
local NAME_RISE_EMS = 1.3 -- 0.6, then the height of a capital X (about 0.7 of a letter height) higher

local function CVarNumber(cvar)
    local ok, value = pcall(GetCVar, cvar)
    return ok and PlainNumber(tonumber(value)) or nil
end

-- How far the camera is from the unit, in yards, from the plate's scale: the game shrinks a plate evenly from the
-- biggest at nameplateMaxScaleDistance from the camera to the smallest at SCALE_YARDS less nameplateMinScaleDistance
-- (measured 2026-12-25 on friendly NPCs). Core.lua sets those so it works everywhere (ns.SCALE). Second result: past
-- which end it is, where all that's known is that it's that near ("near") or that far ("far"). Nil where it can't tell.
local SCALE_YARDS = 45.6
local scaleRange, scaleRangeAt = {}, 0
function ns.RereadScale() scaleRangeAt = 0 end -- Core.lua just changed the settings
local function CameraYards(effective) -- the plate's effective scale
    local range = scaleRange
    if GetTime() - scaleRangeAt > 0.5 then -- (every name asks, every frame)
        scaleRangeAt = GetTime()
        local wasSmall, wasFar = range.rawSmall, range.rawFar
        range.big, range.small = CVarNumber("nameplateMaxScale"), CVarNumber("nameplateMinScale")
        local global = CVarNumber("nameplateGlobalScale") or 1
        range.near, range.far = CVarNumber("nameplateMaxScaleDistance"), CVarNumber("nameplateMinScaleDistance")
        range.ok = range.big and range.small and range.near and range.far and global > 0
            and range.big - range.small > 0.01 and SCALE_YARDS - range.far - range.near > 5
        range.rawSmall, range.rawFar = range.small, range.far
        -- Just changed (NOH does it at login): nameplates take a moment to get to their new scale.
        -- Not the first time they're read: those nameplates came after the settings.
        if wasSmall and (range.small ~= wasSmall or range.far ~= wasFar) then range.changedAt = GetTime() end
        if range.ok then
            range.big, range.small, range.far = range.big * global, range.small * global, SCALE_YARDS - range.far
        end
    end
    if not range.ok then return nil end
    local ok, scale = pcall(function() return effective / UIParent:GetEffectiveScale() end)
    scale = ok and PlainNumber(scale)
    if not scale then return nil end
    local t = (range.big - scale) / (range.big - range.small) -- 0 at the biggest, 1 at the smallest
    if t < -0.02 or t > 1.02 then return nil end -- bigger or smaller than distance makes it: your target, or just appearing
    if t > 0.995 then return range.far, "far" end
    if t < 0.005 and range.near > 1 then return range.near, "near" end
    return range.near + math.max(0, t) * (range.far - range.near)
end

-- How far the camera is from a name's unit, watching its nameplate's scale from frame to frame. Third result: true while
-- the name should wait. Nil where the nameplate can't tell.
local function WatchCamera(label, elapsed)
    if elapsed <= 0 and label.watched then return label.camera, label.past, label.waiting end -- asked again in one frame
    local ok, scale = pcall(label.plate.GetEffectiveScale, label.plate)
    scale = ok and PlainNumber(scale)
    local camera, past = CameraYards(scale or 0)
    if not scaleRange.ok or not scale then return nil end
    local now = GetTime()
    if not label.watched or (scaleRange.changedAt or 0) > label.watched then label.glidingSince, label.agree = now, 0 end
    label.watched = now
    if not camera and not label.glidingSince then label.glidingSince, label.agree = now, 0 end
    local before, beforeElapsed = label.scaleBefore, label.elapsedBefore
    label.scaleBefore, label.elapsedBefore = scale, elapsed
    if not label.glidingSince then
        local off = label.cameraOff
        if off and camera and not past then
            local moved = math.abs(camera - (label.cameraBefore or camera)) / 2
            off = off > 0 and math.max(0, off - moved) or math.min(0, off + moved)
            if off == 0 or math.abs(off) > GLIDE_OFF * camera then off = nil end
            label.cameraOff, label.cameraBefore = off, camera
            return camera + (off or 0)
        end
        label.cameraOff = nil
        return camera, past
    end
    -- The scale moves by the frame before's time, not this one's.
    local headed, headedPast
    if before and beforeElapsed and beforeElapsed > 0 then
        local left = math.exp(-GLIDE * beforeElapsed)
        headed, headedPast = CameraYards(scale + (scale - before) * left / (1 - left))
    end
    local last = label.headed
    label.headed = headed
    label.agree = headed and last and math.abs(headed - last) < math.max(0.5, 0.1 * last) and label.agree + 1 or 0
    label.headedSum = label.agree > 0 and label.headedSum + headed or headed or 0
    if label.agree >= GLIDE_AGREE then
        local good = label.goodCamera
        if not good or math.abs(headed - good) > GLIDE_OFF * good then
            good = label.headedSum / (label.agree + 1) -- the middle of those that agree
            label.goodCamera, label.goodPast, label.headedSum, label.agree = good, headedPast, headed, 0
        end
    end
    local good = label.goodCamera
    local waited = now - label.glidingSince >= (good and 2 * GLIDE_WAIT or GLIDE_WAIT) -- (as you walk it never quite gets there)
    if camera and (waited or good and headed and math.abs(headed - camera) < 0.1) then -- it's there
        label.glidingSince = nil
        if good and not past and not label.goodPast then label.cameraOff, label.cameraBefore = good - camera, camera end
        label.goodCamera = nil
        if label.cameraOff and math.abs(label.cameraOff) <= GLIDE_OFF * camera then return good end
        label.cameraOff = nil
        return camera, past
    end
    if good and not waited then return good, label.goodPast end
    return nil, nil, not waited
end

local function GuessYards(unit)
    if not InCombatLockdown() then
        if ns.Bool(CheckInteractDistance, unit, 3) == true then return NEAR_YARDS end
        if ItemInRange then
            local answered = true
            for _, item in ipairs(RANGE_ITEMS) do
                local ok, inside = pcall(ItemInRange, item[1], unit)
                -- No answer (not loaded yet, or not for this kind of unit) isn't a no.
                if not ok or IsSecret(inside) or inside == nil then answered = false break end
                if inside == true or inside == 1 then return item[2] end
            end
            if answered then return FAR_YARDS end
        end
        if ns.Bool(CheckInteractDistance, unit, 4) == true then return MID_YARDS end
    end
    return FAR_YARDS
end

-- Scales the label so its letters are as big on screen as the game's would be.
local function SizeLikeGame(label, elapsed)
    local target = label.targetYards or FAR_YARDS
    label.yards = label.yards and label.yards + (target - label.yards) * math.min(1, (elapsed or 0) * EASE) or target
    local okZoom, zoom = pcall(GetCameraZoom)
    zoom = okZoom and PlainNumber(zoom) or 0
    local okScreen, _, height = pcall(GetPhysicalScreenSize)
    height = okScreen and PlainNumber(height) or 1440
    local away = label.yards + zoom
    local camera, past, waiting = WatchCamera(label, elapsed or 0)
    if waiting ~= label.waiting then label:SetAlpha(waiting and 0 or 1) end
    label.past, label.waiting = past, waiting
    if camera then
        away = past == "far" and math.max(camera, away) or past == "near" and math.min(camera, away) or camera
    end
    label.away, label.camera = away, camera
    local pixels = math.max(2, NAME_K * height / 1440 / math.max(1, away))
    local step = math.max(PIXEL_STEP, math.floor(pixels * 0.02 / PIXEL_STEP) * PIXEL_STEP) -- big letters: bigger steps
    pixels = math.floor(pixels / step + 0.5) * step
    local flags = pixels < CRISP_BELOW and "MONOCHROME" or ""
    if label.file and flags ~= label.flags then
        label.flags = flags
        pcall(label.text.SetFont, label.text, label.file, label.size, flags)
        pcall(label.title.SetFont, label.title, label.file, label.size, flags)
    end
    local okPlate, plateScale = pcall(label.plate.GetEffectiveScale, label.plate)
    plateScale = okPlate and PlainNumber(plateScale)
    if label.ownScale then plateScale = 1 end -- its nameplate's scale doesn't reach it
    -- Only when something changed: each new scale makes the game draw the letters again.
    -- The font's size counts too: just after a reload the plate's own name isn't there yet, so a label starts with the
    -- game's size and changes to ForeverUI's, and at the old scale its letters came out the wrong size.
    -- The nameplate's own scale changes a hair with every step you take: under half a percent isn't worth it.
    local steady = plateScale == label.scaledAt or (plateScale and label.scaledAt
        and math.abs(plateScale - label.scaledAt) < 0.005 * label.scaledAt)
    if pixels == label.pixels and steady and label.scaledFor == label.plate and label.size == label.scaledSize then return end
    label.pixels, label.scaledAt, label.scaledFor, label.scaledSize = pixels, plateScale, label.plate, label.size
    if not plateScale or plateScale <= 0 or not label.size or label.size <= 0 or height <= 0 then return end
    -- One font point is (effective scale * height / 768) screen pixels.
    label:SetScale(pixels * 768 / (height * label.size) / plateScale)
end
-- An NPC's title (<Baker>), which the game shows under its name: the second line of its tooltip, unless that's
-- the level line. Players' guilds aren't drawn. Kept by GUID; nil if the game keeps it secret.
local titles = {} -- GUID -> title, or false for none
local function NpcTitle(unit)
    if ns.Bool(UnitIsPlayer, unit) == true then return nil end
    local okGuid, guid = pcall(UnitGUID, unit)
    local key = okGuid and type(guid) == "string" and not IsSecret(guid) and guid or nil
    if key and titles[key] ~= nil then return titles[key] or nil end
    local title = false
    local ok, data = pcall(C_TooltipInfo.GetUnit, unit)
    local line = ok and type(data) == "table" and type(data.lines) == "table" and data.lines[2]
    local text = type(line) == "table" and line.leftText
    if type(text) == "string" and not IsSecret(text) and text ~= "" then
        local level = rawget(_G, "LEVEL")
        if not (type(level) == "string" and text:find(level, 1, true)) then title = "<" .. text .. ">" end
    elseif IsSecret(text) then
        return nil -- don't remember: it may be readable later
    end
    if key then titles[key] = title end
    return title or nil
end

-- What changes every frame: the name's size.
local function UpdateName(label, elapsed)
    SizeLikeGame(label, elapsed)
end

function ns.ShowPlateName(plate, unit)
    local label = names[plate]
    if not label then
        label = table.remove(spareNames)
        if not label then
            label = CreateFrame("Frame", nil, UIParent)
            label:SetSize(1, 1)
            label:EnableMouse(false)
            label:SetIgnoreParentAlpha(true)
            -- Or the letters would wobble as the nameplate glides to its scale and as you walk.
            label.ownScale = pcall(label.SetIgnoreParentScale, label, true)
            label.text = label:CreateFontString(nil, "OVERLAY")
            label.title = label:CreateFontString(nil, "OVERLAY")
            for _, text in ipairs({ label.text, label.title }) do
                Font(text, "SystemFont_NamePlate_Outlined", "GameFontNormalSmall")
                text:SetWordWrap(false)
            end
            label.text:SetPoint("CENTER")
            label.title:SetPoint("TOP", label.text, "BOTTOM", 0, -1)
            for _, text in ipairs({ label.text, label.title }) do
                text:SetShadowColor(0, 0, 0, 1)
                text:SetShadowOffset(1, -1)
            end
        end
        names[plate] = label
    end
    if label:GetParent() ~= plate then label:SetParent(plate) end
    ns.LayerWith(label, plate)
    local own = OwnName(plate)
    local file, size, flags = FontOf(own)
    if not file then -- the size the game's nameplate names start from, not the label's (already made smaller)
        local object = rawget(_G, "SystemFont_NamePlate_Outlined") or GameFontNormalSmall
        local ok, f, s = pcall(object.GetFont, object)
        if ok and f then file, size = f, PlainNumber(s) end
    end
    flags = label.flags or "" -- SizeLikeGame chooses: crisp when small
    -- In the face the game draws names over heads in (UNIT_NAME_FONT, which the game sets per language).
    local unitFont = rawget(_G, "UNIT_NAME_FONT")
    if type(unitFont) == "string" and unitFont ~= "" then file = unitFont end
    if file and (label.file ~= file or label.size ~= size or label.flags ~= flags) then
        label.file, label.size, label.flags = file, size, flags
        pcall(label.text.SetFont, label.text, file, size, flags)
        pcall(label.title.SetFont, label.title, file, size, flags)
    end
    label.targetYards = GuessYards(unit)
    -- At full strength like the game's names, not the base plate's: it fades a new plate in, which left a gap
    -- after the game's name went. Walls don't hide it: the game can't tell a building from a pole in the way.
    label:SetAlpha(label.waiting and 0 or 1) -- (waiting: WatchCamera)
    SetText(label.text, ns.DisplayName(unit))
    local title = NpcTitle(unit)
    label.title:SetText(title or "")
    label.title:SetShown(title ~= nil)
    NameColor(label, unit)
    pcall(function() label.title:SetTextColor(label.text:GetTextColor()) end)
    label:ClearAllPoints()
    -- Add-ons can't read where a unit is on screen, only where its nameplate is. The game puts the base plate's
    -- bottom edge at the point over the unit's head, where its own names over heads are drawn too, so the
    -- name's middle goes there, centred across the plate. At the plate's own name it sat well above
    -- the game's name, and that name's box can be off to one side.
    label:SetPoint("CENTER", plate, "BOTTOM", 0, (label.size or 0) * NAME_RISE_EMS)
    label.plate = plate
    label:SetScript("OnUpdate", UpdateName)
    UpdateName(label, 0)
    label:Show()
end

end

---------------------------------------------------------------------------
-- The nameplate at the cursor
---------------------------------------------------------------------------

-- The hovered unit's nameplate follows the cursor, so NOH draws it itself: with ForeverUI's own code
-- while its nameplates are on, else in the game's look. One that's already showing stays over its unit's
-- head, like everyone else's, and is the game's or ForeverUI's. Core.lua decides when (ns.BelongsAtCursor).
do

local function Missing(value) -- a plain nil, asked without comparing (comparing a secret throws)
    return not IsSecret(value) and value == nil
end

local holder = CreateFrame("Frame", "NameplatesOnHoverCard", UIParent)
-- Under every window and the chat boxes (LOW and up), but over every
-- nameplate over a head and its glow, your target's raised one too (TARGET_LEVEL in Core.lua, 2000). Set before
-- anything is made in it, so its parts take their levels from this one.
holder:SetFrameStrata("BACKGROUND")
holder:SetFrameLevel(5000)
holder:SetSize(1, 1)
holder:EnableMouse(false)
holder:Hide()

local cursorGap = 22
local function FollowCursor(self)
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    self:ClearAllPoints()
    self:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", x / scale, y / scale + cursorGap)
end
holder:SetScript("OnUpdate", FollowCursor)

local cursorSparkle = ns.NewSparkle(holder)
cursorSparkle.levelWith = holder -- ShowFor says which look's

local fuiPlate

local function always() return true, "Nameplates on Hover" end

-- The size the game gives this unit's plate while it isn't selected, relative to UIParent, so nothing
-- jumps when the plate over the head takes over from the one at the cursor. The game
-- shrinks plates with distance: the unit's own plate says how much, even hidden. Without one the unit is
-- far away, so it's the smallest. Kept between the two, as the game draws minor units' simplified plates
-- far smaller, and selected ones larger.
local function CursorScale(unit)
    local full = FullPlateScale()
    local smallest = math.min(full, ScaleSetting("nameplateGlobalScale") * ScaleSetting("nameplateMinScale"))
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    local scale = ok and plate and Positive(plate, "GetEffectiveScale")
    if not scale then return smallest end
    return math.max(smallest, math.min(full, scale / UIParent:GetEffectiveScale()))
end

-- ForeverUI's plates over heads sit on the game's plate frames and take on their scale, so this one
-- sits on a frame at the scale the game's would have.
local fuiHolder = CreateFrame("Frame", nil, holder)
fuiHolder:SetPoint("BOTTOM")
fuiHolder:SetSize(1, 1)

-- Draws the hovered unit with ForeverUI's own code. Its "who gets a plate" rules are about the
-- plates over heads, so they are skipped for this one: you asked for it by hovering.
local function ShowForeverUI(unit)
    local module = ForeverUINameplates()
    if not module then return false end
    if not fuiPlate then
        local ok, plate = pcall(module.Build, fuiHolder)
        if not ok or not plate then return false end
        fuiPlate = plate
        plate:SetPoint("BOTTOM", fuiHolder, "BOTTOM")
    end
    fuiHolder:SetScale(CursorScale(unit))
    fuiPlate.unit = unit
    HookMarks(module)
    quietHover[fuiPlate] = true -- the one at the cursor is only ever there because of the hover
    local original = module.ShouldShow
    module.ShouldShow = always
    local ok, shown = pcall(module.Update, fuiPlate)
    module.ShouldShow = original
    if not ok or not shown then
        fuiPlate:Hide()
        return false
    end
    QuietLight(fuiPlate)
    ns.LiftForeverText(fuiPlate)
    fuiPlate:SetAlpha(1) -- not faded like a plate that isn't your target
    fuiPlate:Show()
    return true
end


local CAST_HEIGHT = 4.82


local blizzard = CreateFrame("Frame", nil, holder)
blizzard:SetPoint("BOTTOM", holder, "BOTTOM")
blizzard:Hide()

-- Name, centred above the bar.
local name = blizzard:CreateFontString(nil, "OVERLAY")
Font(name, "SystemFont_NamePlate_Outlined", "GameFontNormalSmall")
name:SetPoint("TOP", 0, 0)
name:SetJustifyH("CENTER")
name:SetWordWrap(false)

-- Health bar, on its background frame.
local health = CreateFrame("StatusBar", nil, blizzard)
health:SetSize(BAR_WIDTH, BAR_HEIGHT)
health:SetPoint("TOP", name, "BOTTOM", 0, -6)
if not pcall(health.SetStatusBarTexture, health, "UI-HUD-CoolDownManager-Bar") then
    health:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
end
local barTexture = health:GetStatusBarTexture()
if barTexture and barTexture.SetAtlas then pcall(barTexture.SetAtlas, barTexture, "UI-HUD-CoolDownManager-Bar") end
local healthBg = health:CreateTexture(nil, "BACKGROUND")
healthBg:SetSize(BAR_BG_WIDTH - BG_SHRINK, BAR_BG_HEIGHT - BG_SHRINK)
healthBg:SetPoint("CENTER")
Art(healthBg, "UI-HUD-CoolDownManager-Bar-BG", 0, 0, 0, 0.8)
healthBg:SetAlpha(BG_ALPHA)

-- Level, in its small box to the right of the bar.
local levelFrame = CreateFrame("Frame", nil, blizzard)
levelFrame:SetSize(LEVEL_WIDTH, LEVEL_HEIGHT)
levelFrame:SetPoint("LEFT", health, "RIGHT", LEVEL_GAP, 0)
local levelIcon = levelFrame:CreateTexture(nil, "BACKGROUND")
levelIcon:SetAllPoints()
Art(levelIcon, "UI-HUD-Nameplates-LevelIndicator", 0, 0, 0, 0.8)
local levelText = levelFrame:CreateFontString(nil, "OVERLAY")
Font(levelText, "SystemFont_NamePlateLevel", "GameFontNormalSmall")
levelText:SetPoint("CENTER")
levelText:SetTextColor(1, 0.82, 0) -- the game writes it in gold
local levelSkull = levelFrame:CreateTexture(nil, "OVERLAY")
levelSkull:SetSize(12.65, 12.65)
levelSkull:SetPoint("CENTER")
Art(levelSkull, "UI-HUD-Nameplates-LevelIndicator-Skull", 1, 0, 0, 1)
levelSkull:Hide()

-- Cast bar under the health bar, the spell's name under that.
local cast = CreateFrame("StatusBar", nil, blizzard)
cast:SetSize(BAR_WIDTH, CAST_HEIGHT)
cast:SetPoint("TOP", health, "BOTTOM", 0, -7)
local castPush = 0 -- px the cast bar sits further down, clear of an isolating glow
if not pcall(cast.SetStatusBarTexture, cast, "UI-CastingBar-Full-Standard") then
    cast:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    cast:SetStatusBarColor(1, 0.7, 0)
end
local castTexture = cast:GetStatusBarTexture()
if castTexture and castTexture.SetAtlas then pcall(castTexture.SetAtlas, castTexture, "UI-CastingBar-Full-Standard") end
local castBg = cast:CreateTexture(nil, "BACKGROUND")
castBg:SetAllPoints()
Art(castBg, "UI-CastingBar-Background", 0, 0, 0, 0.8)
cast.text = cast:CreateFontString(nil, "OVERLAY")
Font(cast.text, "SystemFont_NamePlateCastBar", "GameFontHighlightSmall")
cast.text:SetPoint("TOP", cast, "BOTTOM", 0, -1)
cast:Hide()
ns.LiftText(blizzard, name, blizzard:GetFrameLevel() + ns.TEXT_RISE)
ns.LiftText(levelFrame, levelText, blizzard:GetFrameLevel() + ns.TEXT_RISE)
ns.LiftText(cast, cast.text, blizzard:GetFrameLevel() + ns.TEXT_RISE)

-- Round the cursor plate's Blizzard look; in its scale, since it's a child of it. Its cast bar
-- hangs 7 px under the bar, the spell's name 1 px under that.
local cursorBounds = CreateFrame("Frame", nil, blizzard)
local CURSOR_EXTRAS = { below = { { cast, 7 }, { cast.text, 1 } } }

local function UpdateCast(unit)
    local reverse = false
    local ok, spell, _, _, startMS, endMS = pcall(UnitCastingInfo, unit)
    if not ok or Missing(spell) then
        reverse = true
        ok, spell, _, _, startMS, endMS = pcall(UnitChannelInfo, unit)
    end
    local start, finish = PlainNumber(startMS), PlainNumber(endMS)
    if not ok or IsSecret(spell) or spell == nil or not start or not finish or finish <= start then
        -- No cast, or one the game keeps secret (we can't time it): no cast bar.
        cast:Hide()
        return
    end
    local now = GetTime() * 1000
    cast:SetMinMaxValues(start, finish)
    cast:SetValue(reverse and (finish - (now - start)) or now)
    SetText(cast.text, spell)
    cast:Show()
end

-- The level box, shown at any level, yours too, as the game does (NameplateLevelFrameMixin:ShouldDisplay in its
-- Forever code), with a skull for "??".
local function UpdateLevel(unit)
    local okLevel, level = pcall(UnitLevel, unit)
    level = okLevel and PlainNumber(level)
    if not level then
        levelFrame:Hide()
    elseif level <= 0 then
        levelText:SetText("")
        levelSkull:Show()
        levelFrame:Show()
    else
        levelSkull:Hide()
        levelText:SetText(level)
        levelFrame:Show()
    end
end


-- The size the game draws its own plates at, measured from real ones: the bar's width and height,
-- and the name's font size, all before scaling (the scale is CursorScale's). The game can size
-- friends, enemies, players and NPCs differently, so each kind keeps its own, in db.plateSizes, so
-- hovering matches even when no game plate is on screen.
local SIZE_CHECK = 1 -- seconds between looks at the plates on screen
local lastSizeCheck
-- A plate drawn smaller than this share of full size is simplified, or still growing as it
-- appears. Its sizes are rounded to too few pixels to go by, so it isn't measured.
local SMALLEST_MEASURED = 0.7

-- One plate's size, or nil if it has no bar showing, is drawn tiny, or the game won't say. A plate
-- NOH has made invisible (Always On) still has its size.
local function MeasurePlate(plate)
    local frame = rawget(plate, "UnitFrame")
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return nil end
    local container = rawget(frame, "HealthBarsContainer")
    local bar = rawget(frame, "healthBar") or (container and rawget(container, "healthBar"))
    if not bar or ns.Bool(bar.IsShown, bar) ~= true then return nil end
    local scale = Positive(bar, "GetEffectiveScale")
    local size = { width = Positive(bar, "GetWidth"), height = Positive(bar, "GetHeight") }
    if not (scale and size.width and size.height) then return nil end
    if scale < SMALLEST_MEASURED * FullPlateScale() * UIParent:GetEffectiveScale() then return nil end
    local gameName = rawget(frame, "name")
    if gameName then
        local ok, _, fontSize = pcall(gameName.GetFont, gameName)
        fontSize = ok and PlainNumber(fontSize)
        local nameScale = Positive(gameName, "GetEffectiveScale")
        if fontSize and fontSize > 0 then
            size.font = fontSize * (Positive(gameName, "GetTextScale") or 1) * (nameScale or scale) / scale
        end
    end
    return size
end

-- Remembers the size of each kind of plate on screen: the widest of its kind. Called from
-- Core.lua's check of the plates.
local function NotePlateSizes()
    local now = GetTime()
    if not ns.db or (lastSizeCheck and now - lastSizeCheck < SIZE_CHECK) then return end
    lastSizeCheck = now
    local sizes = type(ns.db.plateSizes) == "table" and ns.db.plateSizes or {}
    ns.db.plateSizes = sizes
    local found = {}
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local frame = not (plate.IsForbidden and plate:IsForbidden()) and rawget(plate, "UnitFrame")
        local unit = frame and (rawget(plate, "namePlateUnitToken")
            or not (frame.IsForbidden and frame:IsForbidden()) and rawget(frame, "unit"))
        local size = unit and MeasurePlate(plate)
        if size then
            local kind = PlateKind(unit)
            if not found[kind] or size.width > found[kind].width then found[kind] = size end
        end
    end
    for kind, size in pairs(found) do sizes[kind] = size end
end

-- The size for this unit's plate: its own game plate's if it has one (invisible or not), else the
-- last seen of its kind, else of the nearest kind; nil if none was ever seen.
local KIND_ORDER = {
    friendlyPlayer = { "friendlyPlayer", "friendlyNPC", "otherPlayer", "otherNPC" },
    friendlyNPC = { "friendlyNPC", "friendlyPlayer", "otherNPC", "otherPlayer" },
    otherPlayer = { "otherPlayer", "otherNPC", "friendlyPlayer", "friendlyNPC" },
    otherNPC = { "otherNPC", "otherPlayer", "friendlyNPC", "friendlyPlayer" },
}
local function PlateSize(unit)
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    local size = ok and plate and not (plate.IsForbidden and plate:IsForbidden()) and MeasurePlate(plate)
    if size then return size end
    local sizes = ns.db and ns.db.plateSizes
    if type(sizes) ~= "table" then return nil end
    for _, kind in ipairs(KIND_ORDER[PlateKind(unit)]) do
        if type(sizes[kind]) == "table" then return sizes[kind] end
    end
end

-- Sizes the cursor plate to match; the recorded sizes if there's nothing to match.
local function FitToGame(unit)
    local size = PlateSize(unit) or {}
    local width, height = size.width or BAR_WIDTH, size.height or BAR_HEIGHT
    blizzard:SetScale(CursorScale(unit))
    health:SetSize(width, height)
    healthBg:SetSize(width + BAR_BG_WIDTH - BAR_WIDTH - BG_SHRINK, height + BAR_BG_HEIGHT - BAR_HEIGHT - BG_SHRINK)
    cast:SetWidth(width)
    Font(name, "SystemFont_NamePlate_Outlined", "GameFontNormalSmall")
    if size.font then
        local file, _, flags = name:GetFont()
        if file then pcall(name.SetFont, name, file, size.font, flags) end
    end
    return width, height
end


local function ShowBlizzard(unit)
    local barWidth, barHeight = FitToGame(unit)

    local isPlayer = ns.Bool(UnitIsPlayer, unit) == true
    local isFriend = ns.Bool(UnitIsFriend, "player", unit) == true
    local classR, classG, classB
    if isPlayer then classR, classG, classB = ClassColor(unit) end

    SetText(name, ns.DisplayName(unit))

    -- "Names only" for friendly players, if the game is set to it.
    local nameOnly = isPlayer and isFriend and CVarOn("nameplateShowOnlyNameForFriendlyPlayerUnits")
    -- The name's colour, in the game's order (CompactUnitFrame_UpdateName): grey for a dead NPC or a mob someone else
    -- tagged, class colour for friendly players if it is set to that (with or without a bar), by friend/foe in its
    -- Legacy style, otherwise white.
    local okThreat, _, threat = pcall(UnitDetailedThreatSituation, "player", unit)
    local fighting = not isFriend and okThreat and PlainNumber(threat) ~= nil
    local dead = not isPlayer and ns.Bool(UnitIsDead, unit) == true
    local tagged = not isPlayer and ns.Bool(UnitPlayerControlled, unit) == false
        and ns.Bool(UnitIsTapDenied, unit) == true
    local okStyle, style = pcall(GetCVar, "nameplateStyle")
    if dead or tagged then
        name:SetTextColor(0.5, 0.5, 0.5)
    elseif isFriend and classR and CVarOn("nameplateUseClassColorForFriendlyPlayerUnitNames") then
        name:SetTextColor(classR, classG, classB)
    elseif okStyle and style == LEGACY_STYLE then
        if fighting then
            name:SetTextColor(1, 0, 0)
        elseif not pcall(function() name:SetTextColor(UnitSelectionColor(unit, true)) end) then
            name:SetTextColor(1, 1, 1)
        end
    else
        name:SetTextColor(1, 1, 1)
    end
    local classColoredBar = classR and CVarOn(isFriend and "nameplateShowFriendlyClassColor" or "nameplateShowClassColor")
    health:SetShown(not nameOnly)

    if not nameOnly then
        local okMax, maximum = pcall(UnitHealthMax, unit)
        local okCur, current = pcall(UnitHealth, unit)
        if okMax and okCur then
            if not pcall(health.SetMinMaxValues, health, 0, maximum) then
                pcall(health.SetMinMaxValues, health, 0, 100)
            end
            pcall(health.SetValue, health, current)
        end
        -- The game's colours, in its order (CompactUnitFrame_UpdateHealthColor): grey for a player who's offline or a
        -- dead NPC, class colour if it is set to that for this side, light grey for a mob someone else tagged, red for
        -- one fighting you, otherwise friend/foe. (Its colours by threat, an option of its own, aren't followed.)
        if ns.Bool(UnitIsConnected, unit) == false or dead then
            health:SetStatusBarColor(0.5, 0.5, 0.5)
        elseif classColoredBar then
            health:SetStatusBarColor(classR, classG, classB)
        elseif tagged then
            health:SetStatusBarColor(0.9, 0.9, 0.9)
        elseif fighting then
            health:SetStatusBarColor(1, 0, 0)
        elseif not ns.ColorBySelection(health, unit) then
            health:SetStatusBarColor(0.6, 0.6, 0.6)
        end
        UpdateLevel(unit)
        UpdateCast(unit)
    else
        levelFrame:Hide()
        cast:Hide()
    end

    local width = barWidth + BAR_BG_WIDTH - BAR_WIDTH + LEVEL_WIDTH * 2 + 14
    -- Wider than the plate for a long name, which would be cut short otherwise.
    local okWide, wide = pcall(name.GetUnboundedStringWidth, name)
    name:SetWidth(math.max(width, okWide and PlainNumber(wide) and math.ceil(wide) + 2 or 0))
    local total = name:GetStringHeight()
    if not nameOnly then
        total = total + 6 + barHeight + (BAR_BG_HEIGHT - BAR_HEIGHT) / 2
        if cast:IsShown() then total = total + 7 + castPush + CAST_HEIGHT + 1 + cast.text:GetStringHeight() end
    end
    blizzard:SetSize(width, total)
    blizzard:Show()
    return total
end


ns.Card = { NotePlateSizes = NotePlateSizes, Scale = CursorScale }

function ns.Card.ShowFor(unit)
    -- An isolating glow pushes the cast bar (and ForeverUI's title) down out of its way. The plate's
    -- lowest part keeps its distance from the cursor.
    local colors = ns.SparkleColors(unit)
    castPush = colors and ns.IsolatePush(nil, nil, colors) or 0
    cast:ClearAllPoints()
    cast:SetPoint("TOP", health, "BOTTOM", 0, -7 - castPush)
    local region, bar
    local guildmate, room = ns.WantsGuildName(unit), ns.GlowRoom(colors)
    if not guildmate then ns.HideGuildName("cursor") end
    if ShowForeverUI(unit) then
        blizzard:Hide()
        cursorSparkle.levelWith = fuiHolder
        ns.IsolateForeverPlate(fuiPlate, castPush, true)
        cursorGap = 48 + castPush -- its cast bar hangs under the plate
        region, bar = fuiPlate, ns.ForeverHealthBar(fuiPlate)
        if guildmate then ns.ForeverGuildName("cursor", fuiPlate, room) end
    else
        if fuiPlate then fuiPlate:Hide() end
        cursorSparkle.levelWith = holder
        ShowBlizzard(unit)
        cursorGap = 22
        if health:IsShown() then
            region = ns.FitBounds(cursorBounds, health, name, levelFrame, LEVEL_GAP, castPush == 0 and CURSOR_EXTRAS or nil)
            bar = health
        else
            region = ns.FitName(cursorBounds, name)
            bar = region
        end
        if guildmate then
            ns.ShowGuildNameUnder("cursor", blizzard, blizzard, 2 + room, name)
            cursorGap = cursorGap + 12 + room -- the label clears the cursor
        end
    end
    if colors then cursorSparkle:Cover(region, colors, nil, bar) else cursorSparkle:Hide() end
    if not holder:IsShown() then
        FollowCursor(holder)
        holder:Show()
    end
end

-- For /noh debug (ns.DescribeLayers).
function ns.Card.GlowLayers()
    return ns.DescribeLayers(cursorSparkle, fuiPlate and fuiPlate:IsShown() and fuiPlate or blizzard)
end

function ns.Card.Hide()
    if holder:IsShown() then holder:Hide() end
end

end
