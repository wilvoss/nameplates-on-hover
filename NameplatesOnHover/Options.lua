--[[  ]]local ADDON_NAME, ns = ...

-- A hand-built settings page (a "canvas" in the game's Settings panel), so the on/off switch
-- can sit on its own at the top with its state spelled out.

-- A value, or what the function in its place returns (nil included). Written as "type(x) == "function" and
-- x() or x", a function returning nil gave back the function itself, and SetText refused it (a Lua error on
-- every hover, 2026-12-21).
function ns.Resolve(value)
    if type(value) == "function" then return value() end
    return value
end

-- NOH's gold, in place of the game's yellow everywhere on its own interface: the title, section titles,
-- labels, red buttons' text, tabs and stars. GOLD_FONT and GOLD_FONT_SMALL are the game's normal
-- fonts in it, by name (CreateFontString wants a name); GoldFont makes the same of any other.
local GOLD = { 0xE3 / 255, 0xC8 / 255, 0x80 / 255 } -- #E3C880
local madeFonts = { count = 0 }
-- A copy of fontObject in color, with its drop shadow at shadowAlpha if given; by name.
local function ColorFont(fontObject, color, shadowAlpha)
    if type(fontObject) == "string" then fontObject = rawget(_G, fontObject) end
    if not fontObject then return nil end
    local key = tostring(fontObject) .. color[1] .. color[2] .. color[3] .. tostring(shadowAlpha)
    if not madeFonts[key] then
        madeFonts.count = madeFonts.count + 1
        local name = "NameplatesOnHoverFont" .. madeFonts.count
        local font = CreateFont(name)
        font:CopyFontObject(fontObject)
        font:SetTextColor(color[1], color[2], color[3])
        if shadowAlpha then
            local r, g, b = font:GetShadowColor()
            font:SetShadowColor(r or 0, g or 0, b or 0, shadowAlpha)
        end
        madeFonts[key] = name
    end
    return madeFonts[key]
end
local function GoldFont(fontObject) return ColorFont(fontObject, GOLD) end
local GOLD_FONT, GOLD_FONT_SMALL = GoldFont("GameFontNormal"), GoldFont("GameFontNormalSmall")
-- The secondary (desaturated red) buttons' text: GameFontHighlight's and GameFontDisable's colours.
local SECONDARY_TEXT, SECONDARY_DISABLED_TEXT = { 1, 1, 1 }, { 0.5, 0.5, 0.5 }

local WIDTH = 560          -- widest the boxes' contents get in the Options window
local POPOUT_WIDTH = 1200  -- and in the pop-out window, which they fill as it is resized
local MIN_WIDTH = 260      -- narrowest
local TWO_COLUMNS_MIN = 480 -- below this, columns stack into one
-- Spacing is kept tight so the whole page fits the Options window without scrolling.
local GAP = 2               -- between rows
local BOX_PAD = 12
local BOX_PAD_X = 18        -- inside a box's left and right edges (50% more than BOX_PAD)
-- A yellow warning triangle (the game's own is orange), on the settings page and the minimap button.
local WARNING_TEXTURE = "Interface\\AddOns\\NameplatesOnHover\\Media\\Warning"
local BUTTON_HEIGHT = 28    -- every red button, with a little room above and below its text
local POP_BUTTON_WIDTH = 90 -- Pop Out / Dock, and Fix Now to match
-- Under the bottom buttons, as much room as above the page's title (8 + 8, was 6).
local FOOTER_BOTTOM = 16
local FOOTER_HEIGHT = BUTTON_HEIGHT + 8 + FOOTER_BOTTOM -- under the scrolling area: the version and the buttons beside it
local FOOTER_GAP = 8        -- between those buttons
local PLAIN_PAD = 4         -- above and below the rows of a box with no border
local BOX_GAP = 10
local BOX_BG_INSET = 3      -- the box background stops this far inside the border's outer edge
local NOTICE_WIDTH = 300 -- px, the Fix Now box
local PAGE_LEFT = 12         -- left edge of the title, the boxes and the modifier row
local COLUMN_GAP = 20
local STACKED_GAP = 18      -- between columns stacked one under the other
local LINE_HEIGHT = 1.2     -- all wrapping text: lines this many times the font's size apart

local panel, content, scroll
local page   -- everything on the settings page; sits in the Options window or in its own (pop-out)
local window -- the pop-out window, made on first use
local docked -- what the Options page shows while the settings are popped out
local fixed            -- the top of the page, which doesn't scroll
local header           -- the title, description and version at the top of the page
local boxes = {}       -- each box: a frame plus its rows, top to bottom
-- The page's tabs, in order, each showing the boxes made under it (box.tab). Testers only in tester
-- builds. building: the tab new boxes go to; buttons: the game's own tab buttons, by key.
local tabs = {
    list = {
        { key = "hover", label = "Hover" },
        { key = "groups", label = "Groups" },
        { key = "glow", label = "Glow" },
        { key = "experimental", label = "Targeting" },
        { key = "about", label = "About" },
        { key = "testers", label = "Testers", testers = true },
    },
    buttons = {},
    fonts = {}, -- each tab's own font, before NOH recolours it
    UNCHOSEN_TEXT = { 0.78, 0.78, 0.78 }, -- NOH's gold, greyed (its brightness)
    UNCHOSEN_ART_ALPHA = 0.65, -- the unchosen tabs' art, so its shading is softer
    offsets = {}, -- each tab's scroll position, while the game runs
    HEIGHT = 24, -- the game's top tab: 32 px art at 75%
    GAP = 2,     -- px between tabs
    CHOSEN_GLOW_ALPHA = 0.25, -- the chosen tab's glow: the game's, in NOH's gold, very faint
    CHOSEN_TEXT_DROP = 3, -- px the chosen tab's text sits lower than the measured gap gives
    PANEL_PAD = 24,  -- px inside the tab content area, all round its sections (twice the page's left margin)
    EDGE = 4,        -- px: the scrolling area stops this far inside the area's top and bottom, clear of its border
    SECTION_GAP = 20, -- px between the sections inside it
    -- px from the bottom of a section title (or the Modifier Keys label) to the top of its description:
    -- what Modifier Keys has (its label centred in a 28 px row, about 12 px high, then GAP).
    TITLE_TO_NOTE = 10,
    CHECK_LABEL_GAP = 4, -- px from a checkbox to its label, everywhere (Reveal For's; InlineToggle had 2)
    -- px more room at the right of the docked page, so the gap from the content to the Options window's
    -- right border looks the same as the one from the category list's divider on the left 
    -- (measured from a screenshot: 48 against 31 screen pixels at about 1.45 a unit).
    DOCKED_RIGHT_EXTRA = 12,
    TAB_INDENT = 6,  -- px from the area's left edge to the first tab
    HEADER_SHIFT = 3, -- px the title, description, notes and version sit right of the area's left edge, so they
                      -- look in line with it
    MINIMAP_GAP = 16, -- px at least between the last tab and the Minimap Button checkbox
    FAVORITES_GAP = 14, -- px between the tab content area and the Favorites panel under it (room for the placard's top half)
    FAVORITES_TOP_PAD = 16, -- px inside the Favorites panel above its boxes (the placard's lower half sits in it)
    -- px, the pop-out's first width (wider if four small boxes need it).
    WINDOW_FIRST_WIDTH = 760,
    KIND_NAME_DROP = 10, -- px the kinds' names there sit below halfway between their plate and their box's bottom
    PLACARD_HEIGHT = 20, -- px, the Manage Group Glows placard straddling the panel's top edge
    -- The soft shadows inside the area's top and bottom edges while there's more to scroll to that
    -- way: rows a pixel high, from the edge inwards, fading and tapering in from both ends.
    SHADOW = { rows = 6, alpha = 0.45, taper = 24, taperStep = 10 },
}
local refreshers = {}

-- Items side by side on one line (the modifier keys, the Ignored In places), each at its own width with
-- the same gap after it (for a while they sat in slots of the widest one's
-- width). The first starts firstGap after point (a "LEFT" anchor on anchorTo, at anchorPoint), the rest
-- spacing after the one before. Returns how wide they are together.
function tabs.LineUp(items, anchorTo, anchorPoint, firstGap, spacing)
    local x = firstGap
    for i, item in ipairs(items) do
        item:ClearAllPoints()
        item:SetPoint("LEFT", anchorTo, anchorPoint, x, 0)
        x = x + item:GetWidth() + (i < #items and spacing or 0)
    end
    return x - firstGap
end

-- No scroll bar shows: the page scrolls with the mouse wheel. The
-- template's bar is kept, as the scroll frame is left exactly as the template makes it, but
-- invisible and unclickable. ScrollTo scrolls through it, or the scroll frame if it is missing.
local function ScrollTo(offset)
    local range = tonumber(scroll:GetVerticalScrollRange()) or 0
    offset = math.max(0, math.min(range, offset))
    local gameBar = rawget(scroll, "ScrollBar")
    if gameBar and gameBar.SetValue then gameBar:SetValue(offset) else scroll:SetVerticalScroll(offset) end
end

local function HideScrollBar()
    local gameBar = rawget(scroll, "ScrollBar")
    if not gameBar then return end
    gameBar:SetAlpha(0)
    gameBar:EnableMouse(false)
    for _, key in ipairs({ "ScrollUpButton", "ScrollDownButton" }) do
        local button = rawget(gameBar, key)
        if button then button:EnableMouse(false) end
    end
end

-- Names shown in the game's Keybindings (Bindings.xml), where NOH has a section of its own.
BINDING_HEADER_NAMEPLATEONHOVER = "Nameplates on Hover"
BINDING_NAME_NAMEPLATEONHOVER_TOGGLE = "Turn on / off"
BINDING_NAME_NAMEPLATEONHOVER_GROUPFOCUS = "Group Focus on / off"
BINDING_NAME_NAMEPLATEONHOVER_ALWAYSON = "Always On and Hide Others on / off"
BINDING_NAME_NAMEPLATEONHOVER_HITTHAT = "I'd Hit That on / off"
BINDING_NAME_NAMEPLATEONHOVER_SETTINGS = "Open or close settings"

-- Whether this build has the tab; the shown tab is the last one used, or the first if that one's missing.
function tabs.Available(info) return not info.testers or ns.IsTesterBuild() end
function tabs.Selected()
    local want = ns.db and ns.db.settingsTab
    for _, info in ipairs(tabs.list) do
        if info.key == want and tabs.Available(info) then return want end
    end
    return tabs.list[1].key
end

local function RefreshPage()
    if not page or not page:IsVisible() then return end
    for _, refresh in ipairs(refreshers) do
        refresh()
    end
    -- Fit the page to the space it has: docked in the Options window it fills its space 
    -- (it stopped at WIDTH before); in the pop-out window it fills the window up to POPOUT_WIDTH,
    -- as it is resized. Narrow enough that the two-column parts drop to one column instead of being squeezed.
    local popout = ns.db and ns.db.popout
    -- From the fixed top's width: the scrolling area is sized from the page, so it can't be the measure.
    local available = fixed:GetWidth()
    if not available or available <= 0 then available = PAGE_LEFT + WIDTH + BOX_PAD * 2 + 4 end
    local widest = popout and POPOUT_WIDTH or (available - PAGE_LEFT - 4 - BOX_PAD * 2 - tabs.DOCKED_RIGHT_EXTRA)
    local width = math.max(MIN_WIDTH, math.min(widest, available - PAGE_LEFT - 4 - BOX_PAD * 2))
    -- The sections' width: inside the tab content area's padding.
    local inner = width + BOX_PAD * 2 - 2 * tabs.PANEL_PAD
    local twoColumns = inner >= TWO_COLUMNS_MIN

    -- Stacks rows down a frame from the given offsets at the given width; returns the height.
    local function Stack(rows, parent, x, top, rowWidth)
        local inner = top
        for _, row in ipairs(rows) do
            row:SetWidth(rowWidth)
            if row.OnWidth then row.OnWidth(rowWidth) end
            if row.columns then
                local first, second = row.columns[1], row.columns[2]
                if twoColumns then
                    -- Side by side, the row as tall as the taller column.
                    local columnWidth = (rowWidth - COLUMN_GAP) / 2
                    first.frame:ClearAllPoints()
                    first.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
                    second.frame:ClearAllPoints()
                    second.frame:SetPoint("TOPLEFT", row, "TOPLEFT", columnWidth + COLUMN_GAP, 0)
                    first.frame:SetWidth(columnWidth)
                    second.frame:SetWidth(columnWidth)
                    row:SetHeight(math.max(Stack(first.rows, first.frame, 0, 0, columnWidth),
                        Stack(second.rows, second.frame, 0, 0, columnWidth)))
                    if row.separator then
                        row.separator:ClearAllPoints()
                        row.separator:SetPoint("TOP", row, "TOPLEFT", columnWidth + COLUMN_GAP / 2, 0)
                        row.separator:SetSize(1, row:GetHeight())
                    end
                else
                    -- One column: the second under the first.
                    local firstHeight = Stack(first.rows, first.frame, 0, 0, rowWidth)
                    local secondHeight = Stack(second.rows, second.frame, 0, 0, rowWidth)
                    first.frame:ClearAllPoints()
                    first.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
                    second.frame:ClearAllPoints()
                    second.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -(firstHeight + STACKED_GAP))
                    first.frame:SetWidth(rowWidth)
                    second.frame:SetWidth(rowWidth)
                    row:SetHeight(firstHeight + STACKED_GAP + secondHeight)
                    if row.separator then
                        row.separator:ClearAllPoints()
                        row.separator:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -(firstHeight + STACKED_GAP / 2))
                        row.separator:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -(firstHeight + STACKED_GAP / 2))
                        row.separator:SetHeight(1)
                    end
                end
            end
            if row:IsShown() then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", parent, "TOPLEFT", x, inner)
                inner = inner - row:GetHeight() - GAP
            end
        end
        return -(inner - top) - GAP
    end

    -- The fixed top: title and description, then its boxes. The scrolling area: the rest.
    local boxWidth = width + BOX_PAD * 2
    -- The title and description (with its ForeverUI note) stop short of the Pop Out / Dock button
    -- at the top right, wrapping if they need to, so the button stays clear.
    local popRoom = header.popButton and (header.popButton:GetWidth() + 12) or 0
    local textWidth = boxWidth - header.indent - 8 - popRoom - tabs.HEADER_SHIFT
    local title = header.on.text
    header.TitleFont(ns.db.popout)
    title:SetWidth(textWidth)
    header.on:SetSize(header.indent + math.min(title:GetStringWidth(), textWidth), title:GetStringHeight())
    header.description:SetWidth(textWidth)
    local yTitle = -8
    -- The warning icon just after the title's text, its middle level with the title's.
    header.warning:ClearAllPoints()
    header.warning:SetPoint("LEFT", title, "LEFT", math.min(title:GetStringWidth(), textWidth) + 6, 0)
    header.on:ClearAllPoints()
    header.on:SetPoint("TOPLEFT", fixed, "TOPLEFT", PAGE_LEFT + tabs.HEADER_SHIFT, yTitle)
    local yFixed = yTitle - (header.on:GetHeight() + 8 + header.description:GetStringHeight() + 4)
    if header.conflict:IsShown() then
        header.conflict:ClearAllPoints()
        -- Centered over the boxes; narrower only if they are.
        local noticeWidth = math.min(boxWidth, NOTICE_WIDTH)
        header.conflict:SetPoint("TOPLEFT", fixed, "TOPLEFT", PAGE_LEFT + (boxWidth - noticeWidth) / 2, yFixed - 6)
        yFixed = yFixed - 6 - header.conflict.Fit(noticeWidth) - 4
    end
    local yScroll = -(tabs.PANEL_PAD - tabs.EDGE) -- the top padding scrolls with the sections
    -- Places a box at the given spot and width; returns its height.
    local function PlaceBox(box, x, y, frameWidth)
        box.frame:ClearAllPoints()
        box.frame:SetPoint("TOPLEFT", box.container, "TOPLEFT", x, y)
        box.frame:SetWidth(frameWidth)
        local padY = box.section and 0 or box.plain and PLAIN_PAD or BOX_PAD
        local padX = box.padX or ((box.plain or box.section) and 0 or BOX_PAD_X)
        -- As much room under the rows as to their left.
        local padBottom = box.section and 0 or box.plain and PLAIN_PAD or BOX_PAD_X
        local height = Stack(box.rows, box.frame, padX, -padY, frameWidth - padX * 2)
            + padY + padBottom
        box.frame:SetHeight(height)
        return height
    end
    local favoritesHeight -- the Favorites panel's inside, while it shows
    for _, box in ipairs(boxes) do
        -- wanted: a box that only shows at times (Favorites).
        local wanted = (not box.wanted or box.wanted()) and (not box.tab or box.tab == tabs.Selected())
        box.frame:SetShown(wanted)
        if wanted and box.container == tabs.favorites then
            -- In its own panel under the tabs' (below), with the same padding as a tab's sections.
            favoritesHeight = PlaceBox(box, tabs.PANEL_PAD, -tabs.FAVORITES_TOP_PAD, inner)
        -- The right box of a pair is placed along with its left.
        elseif wanted and not box.pairedWith then
            local inFixed = box.container == fixed
            local y = (inFixed and yFixed or yScroll) + (box.tuck or 0)
            -- A line above it (AddDivider), as far from the section above as from this one.
            if box.divider and not inFixed then y = y - 1 - tabs.SECTION_GAP end
            local left, full = PAGE_LEFT, boxWidth
            if not inFixed then left, full = 0, inner end -- the scrolling area is inside the padding
            local height
            if box.partner and twoColumns then
                -- Side by side, both as tall as the taller.
                local half = (full - BOX_GAP) / 2
                height = math.max(PlaceBox(box, left, y, half),
                    PlaceBox(box.partner, left + half + BOX_GAP, y, half))
                box.frame:SetHeight(height)
                box.partner.frame:SetHeight(height)
            elseif box.partner then
                -- One under the other.
                y = y - PlaceBox(box, left, y, full) - BOX_GAP
                height = PlaceBox(box.partner, left, y, full)
            else
                height = PlaceBox(box, left, y, full)
            end
            y = y - height - (box.section and tabs.SECTION_GAP or BOX_GAP)
            if inFixed then yFixed = y else yScroll = y end
        end
    end
    -- The tabs, last in the fixed top, left to right from the boxes' left edge, just above them.
    if tabs.bar then
        local tabTop = yFixed + BOX_GAP - 6 - 16 -- 16 px of room above the tabs
        tabs.bar:ClearAllPoints()
        tabs.bar:SetPoint("TOPLEFT", fixed, "TOPLEFT", PAGE_LEFT + tabs.TAB_INDENT, tabTop)
        tabs.bar:SetSize(boxWidth, tabs.HEIGHT)
        yFixed = tabTop - tabs.HEIGHT + BOX_GAP - 4
        -- The Minimap Button checkbox at the right end of the tabs' row, as far in from the area's right edge
        -- as the first tab is from its left, its box level with the tabs' middle. Where the tabs leave no
        -- room for it (a narrow window), it goes back to the bottom bar, left of the buttons.
        local toggle = header.minimapToggle
        if toggle then
            toggle:ClearAllPoints()
            local room = boxWidth - 2 * tabs.TAB_INDENT - (tabs.rowWidth or 0) - tabs.MINIMAP_GAP
            if toggle:GetWidth() <= room then
                toggle:SetPoint("RIGHT", fixed, "TOPLEFT", PAGE_LEFT + boxWidth - tabs.TAB_INDENT,
                    tabTop - tabs.HEIGHT / 2 - 1)
            else
                local leftmost -- of the buttons shown (Restore Previous may not be)
                for _, button in ipairs(header.footer) do
                    if button:IsShown() then leftmost = button end
                end
                toggle:SetPoint("RIGHT", leftmost, "LEFT", -FOOTER_GAP, -1)
            end
        end
        -- The Favorites panel: just above the buttons at the bottom, styled like the tab content
        -- area, as tall as the favourites need. It doesn't scroll.
        tabs.favorites:ClearAllPoints()
        tabs.favorites:SetShown(favoritesHeight ~= nil)
        if favoritesHeight then
            tabs.favorites:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 4 + PAGE_LEFT, FOOTER_HEIGHT - 4)
            tabs.favorites:SetSize(boxWidth, favoritesHeight + tabs.FAVORITES_TOP_PAD + tabs.PANEL_PAD)
        end
        -- The tab content area: from under the tabs to just above the Favorites panel, or the
        -- buttons at the bottom. The scrolling area sits inside it, PANEL_PAD in from every edge
        -- (CreateOptions).
        tabs.panel:ClearAllPoints()
        tabs.panel:SetPoint("TOPLEFT", fixed, "TOPLEFT", PAGE_LEFT, yFixed - BOX_GAP + 4)
        if favoritesHeight then
            tabs.panel:SetPoint("BOTTOMLEFT", tabs.favorites, "TOPLEFT", 0, tabs.FAVORITES_GAP)
        else
            tabs.panel:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 4 + PAGE_LEFT, FOOTER_HEIGHT - 4)
        end
        tabs.panel:SetWidth(boxWidth)
    end
    fixed:SetHeight(-yFixed - BOX_GAP + 4)
    -- The Pop Out / Dock button, top right, in line with the boxes' right edge.
    if header.popButton then
        header.popButton:ClearAllPoints()
        header.popButton:SetPoint("TOPRIGHT", fixed, "TOPLEFT", PAGE_LEFT + boxWidth, -8)
        header.popButton:SetText(ns.db.popout and "Dock" or "Pop Out")
    end
    -- The buttons at the bottom, from the same right edge leftwards. Each is nudged onto whole screen
    -- pixels: the silver-gray buttons once here, drawn in nine pieces, showed a dark line under the top
    -- edge between pixels.
    local right = 4 + PAGE_LEFT + boxWidth
    local _, screenHeight = GetPhysicalScreenSize()
    for _, button in ipairs(header.footer) do
        if button:IsShown() then -- Restore Previous is hidden while there's nothing to restore
            button:ClearAllPoints()
            button:SetPoint("BOTTOMRIGHT", page, "BOTTOMLEFT", right, FOOTER_BOTTOM)
            local pixel = screenHeight and screenHeight > 0 and 768 / (screenHeight * button:GetEffectiveScale())
            local buttonRight, buttonBottom = button:GetRight(), button:GetBottom()
            if pixel and buttonRight and buttonBottom then
                local dx = math.floor(buttonRight / pixel + 0.5) * pixel - buttonRight
                local dy = math.floor(buttonBottom / pixel + 0.5) * pixel - buttonBottom
                button:SetPoint("BOTTOMRIGHT", page, "BOTTOMLEFT", right + dx, FOOTER_BOTTOM + dy)
            end
            right = right - button:GetWidth() - FOOTER_GAP
        end
    end
    -- And the bottom padding under the last section.
    content:SetSize(inner, -yScroll - tabs.SECTION_GAP + tabs.PANEL_PAD - tabs.EDGE)
    if tabs.Remeasure then tabs.Remeasure() end
    ns.LimitWindowWidth()
end
ns.RefreshOptions = RefreshPage

---------------------------------------------------------------------------
-- Boxes
---------------------------------------------------------------------------

-- The boxes copy the border of the Options window's own category list (on the left), with a
-- fully opaque background. That list's look isn't published anywhere add-ons can name it, so
-- it is copied from the live frame the first time the page opens; a plain border is the
-- fallback if the list can't be found.
local function CategoryList()
    local settingsPanel = rawget(_G, "SettingsPanel")
    return settingsPanel and rawget(settingsPanel, "CategoryList") or nil
end

-- edges: an optional list that gets the border's own pieces (not its background or middle).
local function CopyBorder(frame, edges)
    local list = CategoryList()
    if not list then return false end
    local copied = false
    edges = edges or {}

    -- A nine-slice border (the usual way Blizzard draws framed panels).
    local nine = rawget(list, "NineSlice")
    local layoutType = nine and rawget(nine, "layoutType")
    if layoutType and NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
        local ours = CreateFrame("Frame", nil, frame, "NineSlicePanelTemplate")
        ours:SetAllPoints()
        if pcall(NineSliceUtil.ApplyLayoutByName, ours, layoutType) then
            copied = true
            local center = rawget(ours, "Center")
            for _, piece in ipairs({ ours:GetRegions() }) do
                if piece ~= center and piece:IsObjectType("Texture") then edges[#edges + 1] = piece end
            end
        else
            ours:Hide()
        end
    end

    -- Textures drawn straight on the list and anchored only to it (its background and edges).
    for _, region in ipairs({ list:GetRegions() }) do
        local points = region:IsObjectType("Texture") and region:GetNumPoints() or 0
        local anchoredToList = points > 0
        for i = 1, points do
            local _, relativeTo = region:GetPoint(i)
            if relativeTo ~= list then anchoredToList = false end
        end
        local atlas = anchoredToList and region.GetAtlas and region:GetAtlas()
        local file = anchoredToList and not atlas and region:GetTexture()
        if atlas or file then
            local copy = frame:CreateTexture(nil, region:GetDrawLayer())
            if atlas then copy:SetAtlas(atlas) else copy:SetTexture(file) end
            copy:SetTexCoord(region:GetTexCoord())
            for i = 1, points do
                local point, _, relativePoint, x, yOffset = region:GetPoint(i)
                copy:SetPoint(point, frame, relativePoint, x, yOffset)
            end
            local r, g, b = region:GetVertexColor()
            copy:SetVertexColor(r, g, b, 1) -- opaque, whatever the original's alpha
            if region:GetDrawLayer() ~= "BACKGROUND" then edges[#edges + 1] = copy end
            copied = true
        end
    end
    return copied
end

-- framed: the border in the muted bronze of the game's window and tab frames (the tab content area and
-- Favorite Glows; NOH's gold was too bright): the game's border greyed and tinted.
local FRAME_BORDER = { 0.6, 0.5, 0.32 }
local function StyleBox(frame, framed)
    if frame.styled then return end
    frame.styled = true
    -- The opaque background, under whatever border is copied on top. Inset so it stays inside
    -- the border: the border art has empty space around its outer edge.
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetPoint("TOPLEFT", BOX_BG_INSET, -BOX_BG_INSET)
    bg:SetPoint("BOTTOMRIGHT", -BOX_BG_INSET, BOX_BG_INSET)
    bg:SetColorTexture(0.06, 0.06, 0.07, 1)
    local edges = {}
    local ok, copied = pcall(CopyBorder, frame, edges)
    if not ok or not copied then
        -- Fallback: a plain thin border.
        local edge = CreateFrame("Frame", nil, frame, "BackdropTemplate")
        edge:SetAllPoints()
        edge:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
        if framed then
            edge:SetBackdropBorderColor(FRAME_BORDER[1], FRAME_BORDER[2], FRAME_BORDER[3], 1)
        else
            edge:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
        end
        return
    end
    if not framed then return end
    for _, piece in ipairs(edges) do
        piece:SetDesaturated(true)
        piece:SetVertexColor(FRAME_BORDER[1], FRAME_BORDER[2], FRAME_BORDER[3], 1)
    end
end

local currentBox

-- plain: same spacing as a box, but no background or border, and no padding at the sides.
-- Afterwards, padX on the box sets its side padding and tuck moves it up by that much.
-- container: where the box goes, the scrolling area unless given (the fixed top).
local function StartBox(plain, container)
    container = container or content
    local frame = CreateFrame("Frame", nil, container)
    frame:SetWidth(WIDTH + BOX_PAD * 2)
    currentBox = { frame = frame, rows = {}, plain = plain, container = container,
        tab = container == content and tabs.building or nil,
        -- A section of a tab: laid out like the game's own, with no box of its own, its rows at
        -- the tab content area's padding.
        section = container == content }
    boxes[#boxes + 1] = currentBox
end

-- A 1 px line across the top of the section just started, halfway between it and the one above
-- (RefreshPage leaves SECTION_GAP on each side).
local function AddDivider()
    local line = currentBox.frame:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", currentBox.frame, "TOPLEFT", 0, tabs.SECTION_GAP)
    line:SetPoint("BOTTOMRIGHT", currentBox.frame, "TOPRIGHT", 0, tabs.SECTION_GAP)
    line:SetColorTexture(0.3, 0.3, 0.32, 0.5) -- soft grey, half as strong (bronze was tried and undone)
    currentBox.divider = line
end

-- Like StartBox, but this box sits to the right of the one before it: side by side when there
-- is room, one under the other when there isn't (RefreshPage decides).
local function StartPartnerBox()
    local left = currentBox
    StartBox()
    left.partner = currentBox
    currentBox.pairedWith = left
end

-- While set, new rows go into this column instead of straight into the box.
local currentColumn

local function AddRow(height)
    local target = currentColumn or currentBox
    local row = CreateFrame("Frame", nil, target.frame)
    row:SetSize(target.width or WIDTH, height)
    target.rows[#target.rows + 1] = row
    return row
end

-- Two columns in the current box: side by side when there is room, one under the other when
-- there isn't (RefreshPage decides). Call the returned function with 1 or 2 to send the rows
-- that follow into that column, and with nil to go back to full width. Also returns the row: give it a
-- separator texture (row.separator) to draw a line between the columns, down the gap or, stacked, across.
local function AddColumns()
    local row = AddRow(10)
    local width = (WIDTH - COLUMN_GAP) / 2
    row.columns = {}
    for i = 1, 2 do
        local frame = CreateFrame("Frame", nil, row)
        frame:SetSize(width, 10)
        row.columns[i] = { frame = frame, rows = {}, width = width }
    end
    return function(i) currentColumn = i and row.columns[i] or nil end, row
end

-- The settings are locked in combat. ns.inCombat is kept by the watcher at the end of CreateOptions:
-- the game says combat is starting just before InCombatLockdown turns true.
local function Locked()
    return ns.inCombat or InCombatLockdown()
end

-- Everything under the description is greyed out and unclickable while the add-on is off, or in combat.
local function PageEnabled()
    return ns.db.enabled and not Locked()
end

-- The Glow box is greyed out and unclickable too while no group is ticked with its sparkle on: its
-- previews then show the plate with no glow, in its own colours.
local function GlowEnabled()
    return PageEnabled() and ns.PreviewSparkleColors() ~= nil
end

-- Returns a function that greys the text out (false) or gives it back its own colour (true).
local function Greyable(fs)
    local r, g, b = fs:GetTextColor()
    return function(enabled)
        if enabled then fs:SetTextColor(r, g, b) else fs:SetTextColor(0.5, 0.5, 0.5) end
    end
end

-- NOH's own tooltip: a plain frame with the game tooltip's border and background, a white title
-- and blue body text. It's built by hand rather than from the game's tooltip, because that one
-- lays out its own lines and size and so ignored the width and the gap under the title. It
-- stays put just above the control it's for, starting a little to the left of it. Every tooltip has the same width.
local BODY_FONT = "GameTooltipText" -- the body text's font object
local BODY_GAP = 4                  -- between the title and the body (the game's 2, plus 2)
local TOOLTIP_PAD = 10              -- inside the border, as in the game's tooltip
local TOOLTIP_GAP = 4               -- between the tooltip and the control under it
local TOOLTIP_REACH = 8             -- how far it starts to the left of the control's left edge
-- The blue for text: a lighter shade of #2074B0, the brightest blue in the silver-gray button's hover glow.
local BLUE = { 0x5C / 255, 0xA8 / 255, 0xDE / 255 } -- #5CA8DE
local BLUE_CODE = "|cff5ca8de"
-- The old Modifier Keys tooltip (removed 2026-12-18): what every NOH tooltip's width is measured by.
local MEASURE_TITLE = "Modifier Keys"
local MEASURE_TEXT = "Hold the selected keys to see nameplates on hover. With none selected, "
    .. "hovering is enough."
local ownTooltip
local standardWidth

-- The width the game's own tooltip gives that text, plus 4 px, then 20% wider.
-- Measured once, with a hidden game tooltip.
local function StandardWidth()
    if standardWidth then return standardWidth end
    local measure = CreateFrame("GameTooltip", nil, UIParent, "GameTooltipTemplate")
    measure:SetOwner(UIParent, "ANCHOR_NONE")
    measure:SetText(MEASURE_TITLE)
    measure:AddLine(MEASURE_TEXT, 1, 1, 1, true)
    measure:Show()
    local width = measure:GetWidth()
    measure:Hide()
    standardWidth = (((width and width > 50) and width or 260) + 4) * 1.2
    return standardWidth
end

-- The border and background, copied from the game's tooltip so it looks the same (including
-- any restyling by another add-on) but with a fully opaque background; the classic tooltip
-- look if that can't be copied.
local function StyleTooltip(frame)
    local nine = rawget(GameTooltip, "NineSlice")
    local layoutType = nine and rawget(nine, "layoutType")
    if layoutType and NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
        local ours = CreateFrame("Frame", nil, frame, "NineSlicePanelTemplate")
        ours:SetAllPoints()
        ours:SetFrameLevel(frame:GetFrameLevel())
        if pcall(NineSliceUtil.ApplyLayoutByName, ours, layoutType) then
            local center = rawget(nine, "Center")
            if center and ours.SetCenterColor then
                local r, g, b = center:GetVertexColor()
                ours:SetCenterColor(r, g, b, 1) -- fully opaque
            end
            return
        end
        ours:Hide()
    end
    local edge = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    edge:SetAllPoints()
    edge:SetFrameLevel(frame:GetFrameLevel())
    edge:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    edge:SetBackdropColor(0.09, 0.09, 0.19, 1) -- fully opaque
end

-- Puts text under the tooltip's title and returns its height. Each item of a bulleted list (ns.Bullets) is two
-- texts, the bullet and what it says, so a long item's other lines start where its first does 
-- (the game's own indent for wrapped lines doesn't line up with it). Everything between lists is one text.
function ns.LayTooltipBody(tooltip, text, width)
    local BULLET, BULLET_GAP = "• ", 4 -- px from the bullet to its words
    local used, height, lineGap = 0, 0, 0
    local function Part(words, x)
        used = used + 1
        local part = tooltip.parts[used]
        if not part then
            part = tooltip.textLayer:CreateFontString(nil, "OVERLAY", BODY_FONT)
            part:SetJustifyH("LEFT")
            part:SetWordWrap(true)
            part:SetTextColor(BLUE[1], BLUE[2], BLUE[3])
            -- 2 points smaller than the game's tooltip text.
            local file, size, flags = part:GetFont()
            if file and size then
                size = size - 2
                part:SetFont(file, size, flags)
            end
            part.lineGap = (size or 12) * (LINE_HEIGHT - 1)
            part:SetSpacing(part.lineGap)
            tooltip.parts[used] = part
        end
        part:SetWidth(0) -- as wide as its words, to be measured
        part:SetText(words)
        part:ClearAllPoints()
        part:SetPoint("TOPLEFT", tooltip.head, "BOTTOMLEFT", x, -BODY_GAP - height)
        part:Show()
        lineGap = part.lineGap
        return part
    end
    local function Add(words, bulleted)
        if height > 0 then height = height + lineGap end
        local indent = bulleted and Part("•", 0):GetStringWidth() + BULLET_GAP or 0
        local part = Part(words, indent)
        part:SetWidth(width - indent)
        height = height + part:GetStringHeight()
    end
    local plain
    for line in (text .. "\n"):gmatch("(.-)\n") do
        if line:sub(1, #BULLET) == BULLET then
            if plain then Add(plain) end
            plain = nil
            Add(line:sub(#BULLET + 1), true)
        else
            plain = plain and plain .. "\n" .. line or line
        end
    end
    if plain then Add(plain) end
    for i = used + 1, #tooltip.parts do tooltip.parts[i]:Hide() end
    return height
end

local function ShowTooltip(owner, title, text)
    if not ownTooltip then
        ownTooltip = CreateFrame("Frame", nil, UIParent)
        ownTooltip:SetFrameStrata("TOOLTIP")
        ownTooltip:SetClampedToScreen(true)
        StyleTooltip(ownTooltip)
        -- The text sits on its own layer above the border and background.
        local textLayer = CreateFrame("Frame", nil, ownTooltip)
        textLayer:SetAllPoints()
        textLayer:SetFrameLevel(ownTooltip:GetFrameLevel() + 5)
        local head = textLayer:CreateFontString(nil, "OVERLAY", "GameTooltipHeaderText")
        head:SetPoint("TOPLEFT", TOOLTIP_PAD, -TOOLTIP_PAD)
        head:SetJustifyH("LEFT")
        head:SetTextColor(1, 1, 1)
        ownTooltip.head, ownTooltip.textLayer, ownTooltip.parts = head, textLayer, {}
    end
    local head = ownTooltip.head
    local width = StandardWidth()
    head:SetWidth(width - TOOLTIP_PAD * 2)
    head:SetText(title)
    ownTooltip:SetSize(width, TOOLTIP_PAD + head:GetStringHeight() + BODY_GAP
        + ns.LayTooltipBody(ownTooltip, text or "", width - TOOLTIP_PAD * 2) + TOOLTIP_PAD)

    ownTooltip:ClearAllPoints()
    -- Under the control instead if there's no room for it above.
    local top = (owner:GetTop() or 0) * owner:GetEffectiveScale()
    local needed = (ownTooltip:GetHeight() + TOOLTIP_GAP) * ownTooltip:GetEffectiveScale()
    if top + needed <= UIParent:GetTop() * UIParent:GetEffectiveScale() then
        ownTooltip:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", -TOOLTIP_REACH, TOOLTIP_GAP)
    else
        ownTooltip:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", -TOOLTIP_REACH, -TOOLTIP_GAP)
    end
    ownTooltip:Show()
end

local function HideTooltip()
    if ownTooltip then ownTooltip:Hide() end
end

local function Text(parent, font, r, g, b)
    local fs = parent:CreateFontString(nil, "ARTWORK", font)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetWordWrap(true)
    local _, size = fs:GetFont()
    fs:SetSpacing((size or 12) * (LINE_HEIGHT - 1))
    if r then fs:SetTextColor(r, g, b) end
    return fs
end

-- The game's standard red button, with its text centered in it from top to bottom: the template is made
-- for a lower button, and can leave the text off center in a taller one.
-- secondary: the secondary look, the red button exactly as NOH draws it but fully desaturated 
-- (it was the game's silver-gray UIMenuButtonStretchTemplate), with white text.
local function RedButton(parent, secondary)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetHeight(BUTTON_HEIGHT)
    button:SetText(" ") -- so its text exists
    local text = button:GetFontString()
    if text then
        text:ClearAllPoints()
        text:SetPoint("CENTER", button, "CENTER", 0, 0)
        text:SetJustifyV("MIDDLE")
    end
    button:SetPushedTextOffset(0, 0) -- no button's text moves while pressed
    if secondary then
        -- White text from the same font as the red one's gold, so the shadow is the same, and greyed at
        -- that size too.
        local white = ColorFont("GameFontNormal", SECONDARY_TEXT)
        button:SetNormalFontObject(white)
        button:SetHighlightFontObject(white)
        button:SetDisabledFontObject(ColorFont("GameFontNormal", SECONDARY_DISABLED_TEXT))
    else
        button:SetNormalFontObject(GOLD_FONT)
    end
    -- It doesn't move when pressed: the game swaps in pressed art that is drawn a
    -- pixel down and right. Instead it keeps its own art, darkened while pressed. The art is three
    -- pieces (the game's UIPanelButton_OnMouseDown swaps them to the Down file). The secondary one's
    -- pieces and hover glow are desaturated again whenever the game may have swapped their art.
    local pieces = { "Left", "Middle", "Right" }
    local PRESSED = 0.7 -- how bright its art is while pressed (a guess, to judge in game)
    local function Shade(brightness)
        for _, key in ipairs(pieces) do
            local piece = rawget(button, key)
            if piece then
                piece:SetVertexColor(brightness, brightness, brightness)
                if secondary then piece:SetDesaturated(true) end
            end
        end
        local glow = secondary and button:GetHighlightTexture()
        if glow then glow:SetDesaturated(true) end
    end
    Shade(1)
    -- These replace the game's handlers, so it never gets its Down art. Its OnShow, OnEnable and
    -- OnDisable still set the Up or Disabled art, as they should.
    button:SetScript("OnMouseDown", function(self) if self:IsEnabled() then Shade(PRESSED) end end)
    button:SetScript("OnMouseUp", function() Shade(1) end)
    button:HookScript("OnShow", function() Shade(1) end)
    button:HookScript("OnEnable", function() Shade(1) end)
    button:HookScript("OnDisable", function() Shade(1) end)
    return button
end

---------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------

-- A checkbox's tick in NOH's gold: the game's yellow tick, greyed so it takes the colour.
-- The greyed tick of a disabled checkbox is left alone.
local function GoldTick(box)
    local tick = box:GetCheckedTexture()
    if not tick then return end
    tick:SetDesaturated(true)
    tick:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
end

-- A checkbox with its label, and an optional line of smaller text under it.
-- available: optional function; while it returns false the checkbox is greyed out and
-- unclickable, but still shows its own tick.
local function AddCheckbox(label, note, get, set, font, tooltip, available)
    local row = AddRow(28)
    local box = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    box:SetSize(26, 26)
    box:SetPoint("TOPLEFT")
    if box.Text then box.Text:SetText("") end
    GoldTick(box)

    -- Wraps when the row is narrow (a column), and the row grows to fit.
    local text = Text(row, font or "GameFontHighlight")
    text:SetPoint("LEFT", box, "RIGHT", tabs.CHECK_LABEL_GAP, 0)
    text:SetWidth(row:GetWidth() - 32)
    text:SetText(label)

    local small = Text(row, "GameFontHighlightSmall", 0.7, 0.7, 0.7)
    small:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 30, 0)
    small:SetWidth(row:GetWidth() - 40)

    local function ShowNote()
        local message = ns.Resolve(note)
        small:SetText(message or "")
        local top = math.max(28, text:GetStringHeight() + 10)
        row:SetHeight(message and message ~= "" and (top + small:GetStringHeight() + 2) or top)
    end

    box:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        ns.Refresh()
        RefreshPage()
    end)

    local SetTextEnabled = Greyable(text)
    refreshers[#refreshers + 1] = function()
        local enabled = PageEnabled() and (not available or available())
        box:SetChecked(get())
        box:SetEnabled(enabled)
        SetTextEnabled(enabled)
        ShowNote()
    end
    box:SetMotionScriptsWhileDisabled(true) -- the tooltip still shows while greyed out
    ShowNote()
    -- Only the checkbox and the label's text count as the toggle, not the empty space after it.
    local emptyRight = 0
    row.OnWidth = function(width)
        text:SetWidth(width - 32 - (row.reserved or 0)) -- reserved: for a button at the right edge
        small:SetWidth(width - 40)
        ShowNote()
        emptyRight = math.max(0, width - 30 - text:GetStringWidth())
        row:SetHitRectInsets(0, emptyRight, 0, 0)
    end

    -- The checkbox and its label act as one toggle: clicking the label clicks the box, hovering
    -- either lights the box, and the optional tooltip shows for both.
    -- tooltip: text, or a function returning it (or nil for none, then).
    local function Enter()
        if box:IsEnabled() then box:LockHighlight() end
        local tip = ns.Resolve(tooltip)
        if tip then ShowTooltip(row, label, tip) end
    end
    -- Moving between the label and the checkbox stays inside the toggle: no flicker.
    local function Leave()
        if row:IsMouseOver(0, 0, 0, -emptyRight) then return end
        box:UnlockHighlight()
        if tooltip then HideTooltip() end
    end
    row:EnableMouse(true)
    row:SetScript("OnEnter", Enter)
    row:SetScript("OnLeave", Leave)
    row:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" and box:IsEnabled() then box:Click() end
    end)
    box:SetScript("OnEnter", Enter)
    box:SetScript("OnLeave", Leave)

    row.box = box
    row.text = text
    return row
end

-- enabled: what decides whether it is greyed out, if not PageEnabled.
local function AddHeader(label, description, enabled)
    enabled = enabled or PageEnabled
    -- Room for the title and the space under it: 4 px, or with a description, as much as Modifier Keys
    -- leaves between its label and its description (tabs.TITLE_TO_NOTE). The title
    -- stays where it was; only the space under it grows. (Was 24 high: less above it.)
    local below = description and (tabs.TITLE_TO_NOTE - GAP) or 4
    local row = AddRow(14 + below)
    local text = Text(row, GOLD_FONT)
    -- 1 point bigger than the game's normal font.
    local fontFile, fontSize, fontFlags = text:GetFont()
    if fontFile and fontSize then text:SetFont(fontFile, fontSize + 1, fontFlags) end
    text:SetPoint("BOTTOMLEFT", 0, below)
    text:SetText(label)
    local SetTextEnabled = Greyable(text)
    refreshers[#refreshers + 1] = function() SetTextEnabled(enabled()) end

    -- A short description under the title: smaller, and soft grey, not bright white.
    -- description: text, or a function returning it (updated whenever the page refreshes).
    if description then
        local noteRow = AddRow(14)
        local note = Text(noteRow, "GameFontHighlightSmall", 0.7, 0.7, 0.7)
        note:SetPoint("TOPLEFT", 0, 0)
        local function Describe()
            note:SetText(ns.Resolve(description) or "")
        end
        Describe()
        noteRow.OnWidth = function(width)
            note:SetWidth(width)
            noteRow:SetHeight(note:GetStringHeight() + 8) -- 8 px of space below it
        end
        local SetNoteEnabled = Greyable(note)
        refreshers[#refreshers + 1] = function()
            Describe()
            SetNoteEnabled(enabled())
        end
    end
    row.text = text
    return row
end

-- Which kind of unit the Glow tab's previews show, with the glows of its groups, and whose look clicking one
-- chooses; picked by clicking a box in Current Unit Glows: Friendly (Friends, Guild and Party), Boss or
-- Rare. Kept in db.previewUnit. The game's own menu button where the client has it, else a button that steps
-- through the three.
ns.PREVIEW_UNITS = { { key = "friendly", label = "Friendly" }, { key = "boss", label = "Boss" },
    { key = "rare", label = "Rare" } }
function ns.PreviewUnit()
    local key = ns.db.previewUnit
    for _, unit in ipairs(ns.PREVIEW_UNITS) do
        if unit.key == key then return key end
    end
    return "friendly"
end
-- Goes on to the next kind, and after the last back to the first.
function ns.NextPreviewUnit()
    local units = ns.PREVIEW_UNITS
    for i, unit in ipairs(units) do
        if unit.key == ns.PreviewUnit() then
            ns.db.previewUnit = units[i % #units + 1].key
            return
        end
    end
end

-- A small checkbox and label that sit in a line with others; clicking either toggles it.
-- radio: a round button (one of a set) instead of a checkbox. font: the label's, if not the usual.
local function InlineToggle(parent, label, get, set, radio, font)
    local toggle = CreateFrame("Frame", nil, parent)
    local box = CreateFrame("CheckButton", nil, toggle,
        radio and "UIRadioButtonTemplate" or "UICheckButtonTemplate")
    local size = radio and 16 or 26
    box:SetSize(size, size)
    -- Laid out exactly like AddCheckbox's (Reveal For): the box at the top left of a 28 px high toggle and
    -- the label CHECK_LABEL_GAP after it, so a checkbox in the same place on another tab has its label in the
    -- same place too. Placed by its middle, the toggle sits where an AddCheckbox row would.
    if radio then box:SetPoint("LEFT", 5, 0) else box:SetPoint("TOPLEFT", 0, 0) end
    if box.Text then box.Text:SetText("") end
    if box.text then box.text:SetText("") end
    if not radio then GoldTick(box) end
    local text = Text(toggle, font or "GameFontHighlight")
    text:SetPoint("LEFT", box, "RIGHT", radio and 7 or tabs.CHECK_LABEL_GAP, 0)
    text:SetText(label)
    toggle:SetSize(26 + tabs.CHECK_LABEL_GAP + text:GetStringWidth() + 2, 28)

    box:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        ns.Refresh()
        RefreshPage()
    end)
    local function Leave()
        if not toggle:IsMouseOver() then box:UnlockHighlight() end
    end
    toggle:EnableMouse(true)
    toggle:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" and box:IsEnabled() then box:Click() end
    end)
    local function Enter()
        if box:IsEnabled() then box:LockHighlight() end
    end
    toggle:SetScript("OnEnter", Enter)
    toggle:SetScript("OnLeave", Leave)
    box:SetScript("OnEnter", Enter)
    box:SetScript("OnLeave", Leave)

    -- Greyed out and unclickable when disabled.
    function toggle.SetToggleEnabled(enabled)
        box:SetEnabled(enabled)
        if not enabled then box:UnlockHighlight() end
        if enabled then text:SetTextColor(1, 1, 1) else text:SetTextColor(0.5, 0.5, 0.5) end
    end

    refreshers[#refreshers + 1] = function() box:SetChecked(get()) end
    toggle.box = box
    toggle.text = text
    return toggle
end

-- A section's rows: a title and a short description, then toggles one under the other 
-- (they were in a line, wrapping). items: { label, get, set } each. Greyed out with the page.
local function AddToggleSection(title, description, items)
    AddHeader(title, description)
    local LINE = 28
    local row, toggles = AddRow(LINE * #items), {}
    for i, item in ipairs(items) do
        local toggle = InlineToggle(row, item[1], item[2], item[3])
        toggle:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -LINE * (i - 1))
        toggles[i] = toggle
    end
    refreshers[#refreshers + 1] = function()
        for _, toggle in ipairs(toggles) do toggle.SetToggleEnabled(PageEnabled()) end
    end
end

-- A group's sparkle switch: a little cluster of stars (like the sparkles emoji, which the game's
-- fonts can't draw) at the far right of the group's row, greyed out and unclickable while the
-- group is unticked. In the
-- group's sparkle colour while on. While off they look pressed into the page: very dark, shading
-- lighter towards the bottom of each star (lit from below, inside the star only), so they can't be
-- mistaken for a pale colour like the party blue.
local STAR_ATLAS = "PetJournal-FavoritesIcon"
local STAR_OFF = { top = 0.03, bottom = 0.22 }       -- grey levels, shaded top to bottom
local STAR_DISABLED = { top = 0.02, bottom = 0.1 }   -- the whole page greyed out
local STAR_OFF_HOVER = 0.1                           -- added to both while the mouse is over it
local STARS = {
    -- size, x, y from the cluster's bottom left
    { 18, 0, 0 },
    { 11, 13, 11 },
    { 9, 15, 0 },
}

local function Star(parent, size, x, y, layer)
    local star = parent:CreateTexture(nil, layer or "ARTWORK")
    star:SetSize(size, size)
    star:SetPoint("BOTTOMLEFT", x, y)
    -- Smoothed: TRILINEAR filtering samples from scaled-down copies of the
    -- art, as the combat icons do, so the small stars aren't jagged; and they aren't snapped to whole screen
    -- pixels, which roughens edges drawn smaller than the art.
    if not (star.SetAtlas and pcall(star.SetAtlas, star, STAR_ATLAS, false, "TRILINEAR")) or not star:GetAtlas() then
        star:SetTexture("Interface\\Common\\ReputationStar", "CLAMP", "CLAMP", "TRILINEAR")
        star:SetTexCoord(0, 0.5, 0, 0.5)
    end
    if star.SetSnapToPixelGrid then
        star:SetSnapToPixelGrid(false)
        star:SetTexelSnappingBias(0)
    end
    star:SetDesaturated(true) -- coloured by SetVertexColor
    return star
end

-- How the glow switches' tooltips name each group, after "member of".
local GLOW_GROUP_NAMES = { friends = "Friends", guild = "your guild", party = "your party" }
-- The groups of NPCs say what they are instead (on, off).
local GLOW_NPC_TEXT = { boss = { "Apply a highlight to each boss.", "Don't highlight bosses." },
    rare = { "Apply a highlight to each rare.", "Don't highlight rares." } }

local function AddSparkleToggle(row, info)
    local db = ns.db
    local button = CreateFrame("Button", nil, row)
    button:SetSize(24, 22)
    button:SetPoint("RIGHT", row, "TOPRIGHT", -2, -13) -- level with the checkbox (callers may move it)
    button:SetMotionScriptsWhileDisabled(true)
    local stars = {}
    for _, s in ipairs(STARS) do stars[#stars + 1] = Star(button, s[1], s[2], s[3]) end

    local function Paint()
        local ticked = db.relationships[info.key] and true or false
        local on = ticked and db.sparkles[info.key] and PageEnabled()
        local usable = ticked and PageEnabled()
        local hovered = usable and button:IsMouseOver()
        if on then
            local bright = hovered and 1.15 or 1
            local color = ns.GlowColor(info)
            local r, g, b = color[1] * bright, color[2] * bright, color[3] * bright
            for _, star in ipairs(stars) do
                star:SetVertexColor(math.min(1, r), math.min(1, g), math.min(1, b))
            end
        else
            local shade = usable and STAR_OFF or STAR_DISABLED
            local lift = hovered and STAR_OFF_HOVER or 0
            local bottom, top = shade.bottom + lift, shade.top + lift
            for _, star in ipairs(stars) do
                if not pcall(star.SetGradient, star, "VERTICAL", CreateColor(bottom, bottom, bottom, 1),
                        CreateColor(top, top, top, 1)) then
                    local middle = (bottom + top) / 2 -- no gradients on this client: flat dark
                    star:SetVertexColor(middle, middle, middle)
                end
            end
        end
    end
    local function Explain() -- no tooltip while disabled
        if not button:IsEnabled() then return end
        local npc = GLOW_NPC_TEXT[info.key]
        ShowTooltip(button, "Nameplate Glow", npc and npc[db.sparkles[info.key] and 1 or 2]
            or (db.sparkles[info.key] and "Apply a highlight to each member of "
            or "Don't highlight members of ") .. (GLOW_GROUP_NAMES[info.key] or info.label) .. ".")
    end
    button:SetScript("OnClick", function()
        ns.SetSparkle(info.key, not db.sparkles[info.key])
        ns.Refresh()
        RefreshPage()
        Explain() -- it says what's chosen now
    end)
    button:SetScript("OnEnter", function()
        Paint()
        Explain()
    end)
    button:SetScript("OnLeave", function()
        Paint()
        HideTooltip()
    end)
    refreshers[#refreshers + 1] = function()
        -- Unticked groups keep their switch, greyed out and unclickable (not hidden).
        button:SetEnabled(PageEnabled() and db.relationships[info.key] and true or false)
        if not button:IsEnabled() and button:IsMouseOver() then HideTooltip() end
        Paint()
    end
    Paint()
    return button
end

-- A unit type's combat icon, at the far right of its row: two crossed swords while NOH works in combat
-- for that type, with a red NO symbol over them while it doesn't. Dimmed and unclickable while the type is
-- unticked, still showing its own setting.
local COMBAT_ICON = 26 -- px
local NO_TEXTURE = "Interface\\AddOns\\NameplatesOnHover\\Media\\No" -- a plain circle and diagonal, white, with smooth edges
-- The brightest red in the game's standard button (UI-Panel-Button-Up): 165, 8, 8.
local NO_RED = { 165 / 255, 8 / 255, 8 / 255 }
local function AddCombatToggle(row, info)
    local db = ns.db
    row.reserved = COMBAT_ICON + 8
    local button = CreateFrame("Button", nil, row)
    button:SetSize(COMBAT_ICON + 2, COMBAT_ICON + 2)
    button:SetPoint("RIGHT", row, "TOPRIGHT", -2, -13) -- level with the checkbox
    button:SetMotionScriptsWhileDisabled(true)
    local swords = button:CreateTexture(nil, "ARTWORK")
    swords:SetSize(COMBAT_ICON, COMBAT_ICON)
    swords:SetPoint("CENTER", 1.2, 0.8) -- turned, the art is off centre: a pommel stuck out of the NO circle
    -- Both pictures are drawn much smaller than their art, so they are smoothed (anti-aliased):
    -- TRILINEAR filtering samples from scaled-down copies of the art instead of
    -- skipping pixels of the full-size one, which left jagged edges; and neither is snapped to the
    -- pixel grid, so the turned swords and the circle are drawn where they fall.
    swords:SetTexture("Interface\\CharacterFrame\\UI-StateIcon", "CLAMP", "CLAMP", "TRILINEAR") -- the game's own in-combat icon
    swords:SetTexCoord(0.5, 1, 0, 0.49)
    swords:SetRotation(math.rad(-22)) -- clockwise
    local no = button:CreateTexture(nil, "OVERLAY")
    no:SetAllPoints()
    no:SetTexture(NO_TEXTURE, "CLAMP", "CLAMP", "TRILINEAR")
    for _, picture in ipairs({ swords, no }) do
        if picture.SetSnapToPixelGrid then
            picture:SetSnapToPixelGrid(false)
            picture:SetTexelSnappingBias(0)
        end
    end

    local function Paint()
        local on = db.combat[info.key]
        local usable = button:IsEnabled()
        local hovered = usable and button:IsMouseOver()
        no:SetShown(not on)
        if usable then no:SetVertexColor(NO_RED[1], NO_RED[2], NO_RED[3]) else no:SetVertexColor(0.5, 0.5, 0.5) end
        swords:SetDesaturated(not on or not usable)
        button:SetAlpha(usable and 1 or 0.35)
        swords:SetAlpha((hovered or not usable) and 1 or 0.85) -- only the swords, so the red stays true
    end
    local function Explain() -- no tooltip while disabled
        if not button:IsEnabled() then return end
        local on = db.combat[info.key]
        ShowTooltip(button, on and "Reveal While in Combat" or "But Don't Reveal in Combat", (on and "Use" or "Don't use") .. " NOH for "
            .. info.label .. " in combat.")
    end
    button:SetScript("OnClick", function()
        ns.SetCombat(info.key, not db.combat[info.key])
        RefreshPage()
        Explain() -- it says what's chosen now
    end)
    button:SetScript("OnEnter", function()
        Paint()
        Explain()
    end)
    button:SetScript("OnLeave", function()
        Paint()
        HideTooltip()
    end)
    refreshers[#refreshers + 1] = function()
        button:SetEnabled(PageEnabled() and db.categories[info.key] and true or false)
        if not button:IsEnabled() and button:IsMouseOver() then HideTooltip() end
        Paint()
    end
    Paint()
end

-- At the top of the page, under the description, a box with a dark red outline: why it's there, in
-- white beside a warning icon, and the Fix Now button under that, at the right. Shown only while a
-- game nameplate setting that's off keeps Group Focus from working
-- (ns.Conflicts); RefreshPage places it and makes room for it.
local NOTICE_GAP = 8 -- px between the button and the text
local NOTICE_ICON = 20    -- px, in a column of its own to the left of the text
local NOTICE_ICON_GAP = 8 -- px between the two
local function AddConflictNotice()
    local notice = CreateFrame("Frame", nil, fixed, "BackdropTemplate")
    notice:Hide()
    notice:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = BOX_BG_INSET, right = BOX_BG_INSET, top = BOX_BG_INSET, bottom = BOX_BG_INSET },
    })
    notice:SetBackdropColor(0.102, 0.053, 0.06, 1) -- the other boxes' near-black with a little red
    notice:SetBackdropBorderColor(0.75, 0.04, 0.04, 1) -- the border art is gray, so it comes out darker
    local button = RedButton(notice)
    button:SetText("Fix Now")
    button:SetSize(POP_BUTTON_WIDTH, BUTTON_HEIGHT)
    button:SetPoint("BOTTOMRIGHT", -BOX_PAD, BOX_PAD)
    local why = Text(notice, "GameFontHighlightSmall", 1, 1, 1)
    why:SetPoint("TOPLEFT", BOX_PAD + NOTICE_ICON + NOTICE_ICON_GAP, -BOX_PAD)
    local icon = notice:CreateTexture(nil, "ARTWORK")
    icon:SetSize(NOTICE_ICON, NOTICE_ICON)
    icon:SetPoint("TOPLEFT", BOX_PAD, -BOX_PAD)
    icon:SetTexture(WARNING_TEXTURE)
    ns.AddWarningGlow(notice, icon, NOTICE_ICON)
    button:SetScript("OnClick", function()
        ns.FixConflicts()
        RefreshPage()
    end)
    refreshers[#refreshers + 1] = function()
        local names = ns.Conflicts()
        notice:SetShown(#names > 0)
        button:SetEnabled(not Locked())
        if #names == 0 then return end
        why:SetText(ns.ConflictText(nil, true))
    end
    -- Fits it to the width; returns its height.
    function notice.Fit(width)
        why:SetWidth(width - BOX_PAD * 2 - NOTICE_ICON - NOTICE_ICON_GAP)
        local height = BOX_PAD * 2 + button:GetHeight() + NOTICE_GAP + math.max(NOTICE_ICON, why:GetStringHeight())
        notice:SetSize(width, height)
        return height
    end
    return notice
end

-- The Always On checkbox (checkRow, its row) while those settings keep it from working: its label is
-- red, and its tooltip says why.
local function AddConflictWarning(checkRow)
    local function Explain()
        local names = ns.Conflicts(true)
        if #names == 0 then return end
        local several = #names > 1
        ShowTooltip(checkRow, several and "Game Settings Are Off" or "A Game Setting Is Off", ns.ConflictText(true)
            .. (several and "\n" or " ") .. "Click Fix Now at the top of the page to turn " .. (several and "them" or "it") .. " on.")
    end
    -- After the checkbox's own tooltip, replacing it.
    for _, frame in ipairs({ checkRow, checkRow.box }) do frame:HookScript("OnEnter", Explain) end
    local had = false
    refreshers[#refreshers + 1] = function()
        local conflict = #ns.Conflicts(true) > 0
        -- Began or ended under the mouse (a click on the checkbox): the tooltip follows.
        if conflict ~= had and (checkRow.box:IsMouseOver() or checkRow.text:IsMouseOver()) then
            checkRow:GetScript("OnEnter")(checkRow)
            Explain() -- GetScript may leave out the hook above
        end
        had = conflict
        -- The game's warning red. The checkbox's own refresher, run just before, sets the usual colour.
        if conflict then checkRow.text:SetTextColor(1, 0.125, 0.125) end
    end
end

-- Each Glow preview card's own controls, under its sample: its look's Speed and Intensity, from 1
-- to 5, side by side on one line. Each is a small gold label, then
-- the chosen number between a left and a right arrow (after a slider that didn't
-- work well); an arrow is greyed at the end it can't go past. The two are centred in the card, the arrows and
-- number of each in a small rounded box of their own, with the label outside it, to its left 
-- (the box first held the label too, and a thin upright line between them was taken out). Every look keeps its own (see
-- ns.GetGlowSetting in Card.lua); a click changes that look at once.
local GLOW_SLIDERS = {
    { label = "Speed", kind = "speed" },
    { label = "Intensity", kind = "intensity" },
}
local GLOW_SETTING_MIN, GLOW_SETTING_MAX = 1, 5
local CARD_SLIDER_ROW = 22   -- px, the controls' line
local CARD_SLIDER_PAD = 4    -- px round the controls inside the card (halved from 8)
local CARD_EDGE_PAD = 4      -- px of extra room at the card's top and bottom edges
local CARD_SLIDERS_HEIGHT = CARD_SLIDER_PAD * 2 + CARD_SLIDER_ROW + CARD_EDGE_PAD
local CARD_INSET = 12         -- px in from the card's left and right edges for its name and controls
local CARD_SLIDER_GAP = 12    -- px between Speed's box and Intensity's label
local CARD_NUMBER_WIDTH = 14  -- px for the number between the arrows (one digit)
local CARD_ARROW_SIZE = 22    -- px, each arrow button (the game's spellbook page arrows)
local CARD_HOLD_DELAY = 0.4   -- s an arrow is held before it starts repeating
local CARD_HOLD_REPEAT = 0.15 -- s between steps while it's held
-- Each control's box: px between its edges and the arrows (little, as the arrows' art has empty space round it),
-- and px between the label and the box; its fill and outline, like an unchosen card's but a touch stronger.
local CARD_CONTROL_PAD, CARD_LABEL_GAP = 2, 4
local CARD_CONTROL_FILL = { 1, 1, 1, 0.04 }
local CARD_CONTROL_EDGE = { 1, 1, 1, 0.12 }
-- A rounded rectangle filling a frame (defined further down, with the cards' own).
local AddRoundedRect

-- One of the arrows: the game's spellbook page arrows, which have their own pressed and greyed art.
local function CardArrow(card, direction)
    local arrow = CreateFrame("Button", nil, card)
    arrow:SetSize(CARD_ARROW_SIZE, CARD_ARROW_SIZE)
    local art = "Interface\\Buttons\\UI-SpellbookIcon-" .. direction .. "Page-"
    arrow:SetNormalTexture(art .. "Up")
    arrow:SetPushedTexture(art .. "Down")
    arrow:SetDisabledTexture(art .. "Disabled")
    arrow:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    return arrow
end

-- Adds the controls to card, for the look styleKey, at its bottom. Returns a function to fit them
-- to the card's width.
local function AddCardSliders(card, styleKey)
    local boxes = {}
    local y = CARD_SLIDERS_HEIGHT - CARD_SLIDER_PAD - CARD_SLIDER_ROW / 2
    for i, info in ipairs(GLOW_SLIDERS) do
        -- Its box, which the arrows and number sit in (so it draws under them).
        local box = CreateFrame("Frame", nil, card)
        box:SetSize(CARD_CONTROL_PAD * 2 + CARD_ARROW_SIZE * 2 + CARD_NUMBER_WIDTH, CARD_SLIDER_ROW)
        local rect = AddRoundedRect(box)
        rect:PaintFill(CARD_CONTROL_FILL[1], CARD_CONTROL_FILL[2], CARD_CONTROL_FILL[3], CARD_CONTROL_FILL[4])
        rect:PaintEdge(CARD_CONTROL_EDGE[1], CARD_CONTROL_EDGE[2], CARD_CONTROL_EDGE[3], CARD_CONTROL_EDGE[4])
        local label = Text(card, GOLD_FONT_SMALL)
        label:SetWordWrap(false)
        label:SetText(info.label)
        label:SetPoint("RIGHT", box, "LEFT", -CARD_LABEL_GAP, 0)
        local SetLabelEnabled = Greyable(label)
        box.label = label

        local less = CardArrow(box, "Prev")
        less:SetPoint("LEFT", box, "LEFT", CARD_CONTROL_PAD, 0)
        local number = Text(box, "GameFontHighlightSmall")
        number:SetWidth(CARD_NUMBER_WIDTH)
        number:SetJustifyH("CENTER")
        number:SetWordWrap(false)
        number:SetPoint("LEFT", less, "RIGHT", 0, 0)
        local more = CardArrow(box, "Next")
        more:SetPoint("LEFT", number, "RIGHT", 0, 0)

        -- Shows the look's value, and greys whatever can't be used.
        local function Show()
            -- Greyed too where the look ignores it (Halo's Speed).
            local enabled = GlowEnabled() and ns.GlowSettingUsed(info.kind, styleKey)
            local value = ns.GetGlowSetting(info.kind, styleKey)
            number:SetText(value)
            less:SetEnabled(enabled and value > GLOW_SETTING_MIN)
            more:SetEnabled(enabled and value < GLOW_SETTING_MAX)
            SetLabelEnabled(enabled)
            if enabled then number:SetTextColor(1, 1, 1) else number:SetTextColor(0.5, 0.5, 0.5) end
        end
        local function Step(by)
            local value = ns.GetGlowSetting(info.kind, styleKey) + by
            if value < GLOW_SETTING_MIN or value > GLOW_SETTING_MAX then return end
            -- The cards don't re-fit: they're sized for each look at its default Intensity,
            -- and a glow turned up past that is clipped.
            ns.SetGlowSetting(info.kind, styleKey, value)
            Show()
        end
        -- A press steps once; held, it keeps stepping until let go, or the end.
        for arrow, by in pairs({ [less] = -1, [more] = 1 }) do
            local wait
            local function Stop() arrow:SetScript("OnUpdate", nil) end
            arrow:SetScript("OnMouseDown", function(self, button)
                if button ~= "LeftButton" or not self:IsEnabled() then return end
                Step(by)
                wait = CARD_HOLD_DELAY
                self:SetScript("OnUpdate", function(_, elapsed)
                    wait = wait - elapsed
                    if wait > 0 then return end
                    wait = CARD_HOLD_REPEAT
                    if arrow:IsEnabled() then Step(by) else Stop() end
                end)
            end)
            arrow:SetScript("OnMouseUp", Stop)
            arrow:HookScript("OnHide", Stop)
            arrow:HookScript("OnDisable", Stop)
        end
        refreshers[#refreshers + 1] = Show
        boxes[i] = box
    end
    -- Centres the two controls, each a label and its box, in a card width wide.
    return function(width)
        local labels, total = {}, CARD_SLIDER_GAP
        for i, box in ipairs(boxes) do
            labels[i] = math.ceil(box.label:GetStringWidth()) + CARD_LABEL_GAP
            total = total + labels[i] + box:GetWidth()
        end
        local x = math.floor((width - total) / 2 + 0.5)
        for i, box in ipairs(boxes) do
            box:ClearAllPoints()
            box:SetPoint("LEFT", card, "BOTTOMLEFT", x + labels[i], y)
            x = x + labels[i] + box:GetWidth() + CARD_SLIDER_GAP
        end
    end
end

-- The colours the previews sparkle in (see ns.PreviewSparkleColors in Core.lua). With no group ticked
-- with its sparkle on, nil: the previews show the plate exactly as it would be, with no glow and its own
-- colours (it was a grey sparkle on greyscale plates).
local function PreviewColors()
    return ns.PreviewSparkleColors(ns.PreviewUnit())
end

-- The Glow box's looks, side by side: each a sample plate for your own character, in the look the
-- hover plate uses now (ForeverUI's or the game's, ns.NewPreviewPlate in Card.lua), with that
-- look's sparkle running round it. Clicking a sample picks it; the chosen one has a gold border
-- and a lighter background, and the others light up a little under the mouse.
local PREVIEW_NARROWEST = 0.75 -- a card can shrink to this share of its full width, losing padding at
                               -- its sides (the sample plate keeps its width)
local PREVIEW_MARGIN = 6 -- px between a sample's glow at its widest and its card's edge
local PREVIEW_GAP = 18 -- px between cards (was 12)

-- How big a card is round a plateWidth x plateHeight sample: room at the sides for the look that
-- reaches furthest, and half that above and below (to fit more on screen; a
-- wide glow can run into the name or the sliders). Also returns how far that look reaches.
local function PreviewCardSize(plateWidth, plateHeight)
    local reach = 0
    for _, style in ipairs(ns.SPARKLE_STYLES) do reach = math.max(reach, ns.SparkleReach(style.key, true)) end
    local edge = 2 * (reach + PREVIEW_MARGIN)
    return plateWidth + edge, plateHeight + edge / 2, reach
end
-- The chosen glow's border: NOH's gold, like the title and section titles (was the
-- blue #2074B0 of the silver-gray button's hover glow).
local CHOSEN_BORDER = GOLD
-- Every other glow's border (cards, favourites and the empty favourite): white, just a little
-- lighter than the cards' own background (white at 0.03 to 0.08).
local UNCHOSEN_BORDER = { 1, 1, 1, 0.1 }
-- The cards' corner radius, in the page's units (about 4 px). Square for a while, as the old
-- stepped corners didn't draw their outline a steady 1 px; rounded again, smoothed.
local CARD_RADIUS = 4

-- A rounded rectangle filling frame, with a 1 px outline that follows the corners. Everything is
-- measured in whole screen pixels from the frame's edges, so the outline is always exactly one
-- pixel wide, and each pixel round a corner is drawn on its own at the share of it the curve covers
-- (anti-aliased). The pixels change with the UI's scale: they are re-measured when the frame shows
-- or changes size, and whenever it is painted. Returns an object: rect:PaintFill(r, g, b, a) and
-- rect:PaintEdge(r, g, b, a) colour it.
do
    -- Per radius r in pixels: the pixels of one corner, counted from it, with how much of each the
    -- fill (inside radius r of the point r, r) and the outline (between r - 1 and r) cover; 4 x 4
    -- samples a pixel.
    local corners = {}
    local function CornerPixels(r)
        if corners[r] then return corners[r] end
        local fill, edge = {}, {}
        for y = 0, r - 1 do
            for x = 0, r - 1 do
                local inFill, inEdge = 0, 0
                for sy = 0, 3 do
                    for sx = 0, 3 do
                        local dx, dy = r - (x + (sx + 0.5) / 4), r - (y + (sy + 0.5) / 4)
                        local d = math.sqrt(dx * dx + dy * dy)
                        if d <= r then
                            inFill = inFill + 1
                            if d >= r - 1 then inEdge = inEdge + 1 end
                        end
                    end
                end
                if inFill > 0 then fill[#fill + 1] = { x, y, inFill / 16 } end
                if inEdge > 0 then edge[#edge + 1] = { x, y, inEdge / 16 } end
            end
        end
        corners[r] = { fill = fill, edge = edge }
        return corners[r]
    end
    -- A square corner, for a box sitting flush in another's corner: every pixel filled, the outline
    -- running straight along both sides.
    local squares = {}
    local function SquarePixels(r)
        if squares[r] then return squares[r] end
        local fill, edge = {}, {}
        for y = 0, r - 1 do
            for x = 0, r - 1 do
                fill[#fill + 1] = { x, y, 1 }
                if x == 0 or y == 0 then edge[#edge + 1] = { x, y, 1 } end
            end
        end
        squares[r] = { fill = fill, edge = edge }
        return squares[r]
    end
    -- Each corner: its anchor point and which way is inwards.
    local CORNERS = { { "TOPLEFT", 1, -1 }, { "TOPRIGHT", -1, -1 }, { "BOTTOMLEFT", 1, 1 }, { "BOTTOMRIGHT", -1, 1 } }

    -- square: optional, a set of corners ("TOPLEFT" and so on) to leave square.
    function AddRoundedRect(frame, square) -- (declared with the card controls' settings, which use it too)
        local rect = { fill = {}, edge = {}, built = {}, fillColor = { 1, 1, 1, 0 }, edgeColor = { 1, 1, 1, 0 } }
        local function New(layer)
            local texture = frame:CreateTexture(nil, layer)
            texture:SetColorTexture(1, 1, 1, 1)
            if texture.SetSnapToPixelGrid then -- as the glows' 1 px rings, which draw reliably
                texture:SetSnapToPixelGrid(true)
                texture:SetTexelSnappingBias(0)
            end
            return texture
        end
        -- The straight parts: the fill's middle and its bands between the corners; the four sides.
        for k = 1, 3 do rect.fill[k] = { texture = New("BACKGROUND"), cover = 1 } end
        for k = 1, 4 do rect.edge[k] = { texture = New("BORDER"), cover = 1 } end

        local function Apply(list, color)
            for _, part in ipairs(list) do
                part.texture:SetColorTexture(color[1], color[2], color[3], color[4] * part.cover)
            end
        end
        local laidOut -- the pixel size it was laid out for
        function rect.Layout()
            local px = ns.PixelSize and ns.PixelSize(frame)
            if not px then px = 1 end
            if px == laidOut then return end
            laidOut = px
            local r = math.max(2, math.floor(CARD_RADIUS / px + 0.5))
            local R = r * px
            local f, e = rect.fill, rect.edge
            for _, part in ipairs(f) do part.texture:ClearAllPoints() end
            for _, part in ipairs(e) do part.texture:ClearAllPoints() end
            f[1].texture:SetPoint("TOPLEFT", 0, -R)
            f[1].texture:SetPoint("BOTTOMRIGHT", 0, R)
            f[2].texture:SetPoint("TOPLEFT", R, 0)
            f[2].texture:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -R, -R)
            f[3].texture:SetPoint("BOTTOMLEFT", R, 0)
            f[3].texture:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -R, R)
            e[1].texture:SetPoint("TOPLEFT", R, 0)
            e[1].texture:SetPoint("TOPRIGHT", -R, 0)
            e[1].texture:SetHeight(px)
            e[2].texture:SetPoint("BOTTOMLEFT", R, 0)
            e[2].texture:SetPoint("BOTTOMRIGHT", -R, 0)
            e[2].texture:SetHeight(px)
            e[3].texture:SetPoint("TOPLEFT", 0, -R)
            e[3].texture:SetPoint("BOTTOMLEFT", 0, R)
            e[3].texture:SetWidth(px)
            e[4].texture:SetPoint("TOPRIGHT", 0, -R)
            e[4].texture:SetPoint("BOTTOMRIGHT", 0, R)
            e[4].texture:SetWidth(px)
            -- The corners' pixels: made once for each radius met, the others hidden.
            for radius, set in pairs(rect.built) do
                for _, part in ipairs(set) do part.texture:SetShown(radius == r) end
            end
            if not rect.built[r] then
                local set = {}
                for _, corner in ipairs(CORNERS) do
                    local pixels = (square and square[corner[1]]) and SquarePixels(r) or CornerPixels(r)
                    for _, which in ipairs({ "fill", "edge" }) do
                        for _, p in ipairs(pixels[which]) do
                            local texture = New(which == "fill" and "BACKGROUND" or "BORDER")
                            texture:SetSize(px, px)
                            texture:SetPoint(corner[1], corner[2] * p[1] * px, corner[3] * p[2] * px)
                            local part = { texture = texture, cover = p[3], x = p[1], y = p[2], corner = corner, kind = which }
                            set[#set + 1] = part
                        end
                    end
                end
                rect.built[r] = set
            else
                for _, part in ipairs(rect.built[r]) do
                    part.texture:ClearAllPoints()
                    part.texture:SetSize(px, px)
                    part.texture:SetPoint(part.corner[1], part.corner[2] * part.x * px, part.corner[3] * part.y * px)
                end
            end
            rect.current = rect.built[r]
            Apply(f, rect.fillColor)
            Apply(e, rect.edgeColor)
            for _, part in ipairs(rect.current) do
                part.texture:Show()
                local color = part.kind == "fill" and rect.fillColor or rect.edgeColor
                part.texture:SetColorTexture(color[1], color[2], color[3], color[4] * part.cover)
            end
        end
        local function Paint(kind, r, g, b, a)
            local color = kind == "fill" and rect.fillColor or rect.edgeColor
            color[1], color[2], color[3], color[4] = r, g, b, a or 1
            rect.Layout()
            Apply(rect[kind], color)
            for _, part in ipairs(rect.current or {}) do
                if part.kind == kind then part.texture:SetColorTexture(r, g, b, (a or 1) * part.cover) end
            end
        end
        function rect:PaintFill(r, g, b, a) Paint("fill", r, g, b, a) end
        function rect:PaintEdge(r, g, b, a) Paint("edge", r, g, b, a) end
        frame:HookScript("OnShow", rect.Layout)
        frame:HookScript("OnSizeChanged", rect.Layout)
        return rect
    end
end

-- The small boxes (Current Unit Glows, and the Compact view's), sized as the favourites were before they were
-- removed (2026-12-22). FIRST_WIDTH_BOXES of them side by side set the pop-out's first width.
local FIRST_WIDTH_BOXES = 4
-- The Current Unit Glows panel with no background, border or shadow: tried 2026-12-22, and it doesn't work;
-- false (as now) styles it like the tab content area.
local CURRENT_GLOWS_PLAIN = false
local CURRENT_GLOWS_SHARE = 0.9 -- of the panel's content width, filled by the three Current Unit Glows boxes together
local CURRENT_GLOWS_SELECTED_GROW = 1.15 -- the kind shown on the Glow tab: its preview this much bigger
local CURRENT_GLOWS_GROW_RATE = 12 -- how fast it eases up and down (per second; higher is quicker)
local CURRENT_GLOWS_GAP = 18 -- px between the Current Unit Glows boxes (the small boxes elsewhere: FAVORITE_GAP)
local FAVORITE_SCALE = 0.5        -- a small box's height, as a share of a card's
local FAVORITE_TOP = 6            -- px above a Current Unit Glows box's preview (where a favourite's star was)
local FAVORITE_PREVIEW_SCALE = 0.6 -- the preview inside a small box, as a share of a card's
local FAVORITE_GAP = 6            -- px between small boxes
local FAVORITE_MARGIN = 4         -- px (before scaling) between a small box's glow and its edge
local FAVORITE_MIN_WIDTH = 60     -- px at the least

-- The cards' order: alphabetical by name while SORT_GLOWS_BY_NAME is on;
-- false puts them back in ns.SPARKLE_STYLES' order (Card.lua).
local SORT_GLOWS_BY_NAME = true
local function PickerStyles()
    local styles = {}
    for _, style in ipairs(ns.SPARKLE_STYLES) do styles[#styles + 1] = style end
    if SORT_GLOWS_BY_NAME then
        table.sort(styles, function(a, b) return a.label:lower() < b.label:lower() end)
    end
    return styles
end

-- Draws a preview without colour, for the kinds not shown on the Glow tab.
do
    -- A colour's grey, as bright as the colour looks; least: no darker than this.
    local function GreyOf(r, g, b, least)
        return math.max(least or 0, 0.3 * r + 0.59 * g + 0.11 * b)
    end

    -- A glow's colours as greys, light enough to glow (a pure red's own grey is very dark). The same tables
    -- each time, as a glow starts over when it's given other ones.
    local greys = setmetatable({}, { __mode = "k" })
    function ns.GreyGlowColors(colors)
        local list = {}
        for i, color in ipairs(colors) do
            if not greys[color] then
                local grey = GreyOf(color[1], color[2], color[3], 0.6)
                greys[color] = { grey, grey, grey }
            end
            list[i] = greys[color]
        end
        return list
    end

    -- Greys every picture and text in frame and the frames in it, but not in skip. Returns a function that
    -- gives them all their colours back.
    function ns.GreyFrame(frame, skip)
        local undo = {}
        local function Walk(parent)
            for _, region in ipairs({ parent:GetRegions() }) do
                local kind = region:GetObjectType()
                if kind == "Texture" then
                    local r, g, b, a = region:GetVertexColor()
                    local desaturated = region:IsDesaturated()
                    undo[#undo + 1] = function()
                        region:SetDesaturated(desaturated)
                        region:SetVertexColor(r, g, b, a)
                    end
                    local grey = GreyOf(r, g, b)
                    region:SetDesaturated(true)
                    region:SetVertexColor(grey, grey, grey, a)
                elseif kind == "FontString" then
                    local r, g, b, a = region:GetTextColor()
                    undo[#undo + 1] = function() region:SetTextColor(r, g, b, a) end
                    local grey = GreyOf(r, g, b)
                    region:SetTextColor(grey, grey, grey, a)
                end
            end
            for _, child in ipairs({ parent:GetChildren() }) do
                if child ~= skip then Walk(child) end
            end
        end
        pcall(Walk, frame) -- part of the plate is ForeverUI's: if anything in it can't be read, the rest keeps its colour
        return function()
            for _, Restore in ipairs(undo) do pcall(Restore) end
        end
    end
end

-- The panel under the tabs on the Groups and Glow tabs: Manage Group Glows on the Glow tab, Current Glows on the
-- Groups tab, where none is selected (it
-- replaced Favorite Glows; titled Current Unit Glows until 2026-12-22). One box for each kind of unit, its
-- plate with a made-up name (Card.lua), in the look chosen for that kind and its groups' colours, the kind's
-- name under it, centred under a centred title.
-- Clicking one opens the Glow tab showing that kind; there, the kind shown is in colour with its name gold,
-- and the others are grey. Hover and
-- Testers have no panel there.
local function AddFavoritesBox()
    local db = ns.db
    local plateWidth, plateHeight = 150, 28 -- the sample's size, until it has been drawn
    StartBox(nil, tabs.favorites)
    currentBox.section = true
    currentBox.wanted = function()
        local tab = tabs.Selected()
        return tab == "glow" or tab == "groups"
    end
    -- The title on a little placard straddling the panel's top edge, centred, so the panel needs no row for
    -- it (to give the tabs more room): the panel's background, a border in its
    -- bronze, gold text.
    local placard = CreateFrame("Frame", nil, tabs.favorites)
    placard:SetFrameLevel(tabs.favorites:GetFrameLevel() + 20)
    placard:SetHeight(tabs.PLACARD_HEIGHT)
    placard:SetPoint("CENTER", tabs.favorites, "TOP", 0, -BOX_BG_INSET)
    local placardRect = AddRoundedRect(placard)
    placardRect:PaintFill(0.06, 0.06, 0.07, 1)
    placardRect:PaintEdge(FRAME_BORDER[1], FRAME_BORDER[2], FRAME_BORDER[3], 1)
    local placardText = placard:CreateFontString(nil, "OVERLAY")
    placardText:SetFontObject(GOLD_FONT)
    placardText:SetPoint("CENTER", placard, "CENTER", 0, 0)
    placardText:SetText("Manage Group Glows")
    placard:SetWidth(placardText:GetStringWidth() + 24)
    local SetPlacardEnabled = Greyable(placardText)
    refreshers[#refreshers + 1] = function()
        SetPlacardEnabled(GlowEnabled())
        placardText:SetText(tabs.Selected() == "glow" and "Manage Group Glows" or "Current Glows")
        placard:SetWidth(placardText:GetStringWidth() + 24)
    end
    -- A box's size, as a favourite's was: as the cards, with room for the furthest-reaching look. The height
    -- the furthest glow's reach at FAVORITE_SCALE; the preview drawn at FAVORITE_PREVIEW_SCALE, centred, with
    -- the same space at its sides as above and below it. Also gives the pop-out its first width
    -- (tabs.WindowWidths), so it's known before the panel is laid out.
    function tabs.FavoriteSize()
        local _, _, reach = PreviewCardSize(plateWidth, plateHeight)
        local stageHeight = plateHeight + reach + FAVORITE_MARGIN
        local chipHeight = stageHeight * FAVORITE_SCALE + FAVORITE_TOP
        local space = math.max(0, (chipHeight - FAVORITE_TOP - plateHeight * FAVORITE_PREVIEW_SCALE) / 2)
        return math.max(FAVORITE_MIN_WIDTH, plateWidth * FAVORITE_PREVIEW_SCALE + 2 * space), chipHeight
    end
    local unitRow = AddRow(10)
    local picks = {}
    for _, unit in ipairs(ns.PREVIEW_UNITS) do
        local chip = CreateFrame("Frame", nil, unitRow)
        chip:Hide()
        chip:SetClipsChildren(true) -- a glow turned up past its default Intensity is cut off at the edge
        local rect = AddRoundedRect(chip)
        local stage = CreateFrame("Frame", nil, chip)
        stage:SetPoint("BOTTOM", chip, "BOTTOM", 0, 0)
        chip.stage = stage
        local sample = ns.NewPreviewPlate(stage)
        sample.kind = unit.key
        local sparkle = ns.NewSparkle(stage, ns.GlowStyleFor(unit.key))
        sparkle.levelWith = stage -- over the sample plate (a child of stage), under its text
        -- No box to see: the kind's name shows its state instead. It sits
        -- under the plate, centred, tabs.KIND_NAME_DROP below halfway to the box's bottom (placed by unitRow.OnWidth):
        -- gold on the Glow tab while it's the kind shown, white while hovered, else light grey;
        -- grey while the page is greyed out.
        rect:PaintFill(1, 1, 1, 0)
        rect:PaintEdge(1, 1, 1, 0)
        -- On a layer of its own over the glow, so a glow never hides it.
        -- A child of the row, not the box: the box cuts off what's outside it, and the name can hang below it.
        local nameLayer = CreateFrame("Frame", nil, unitRow)
        nameLayer:SetAllPoints(chip)
        nameLayer:SetFrameLevel(sparkle:GetFrameLevel() + 5)
        local kindName = nameLayer:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        kindName:SetText(unit.label)
        chip.kindName = kindName
        chip.unitKey = unit.key
        -- The preview's size: chip.growFactor eases towards chip.growTarget (set by unitRow.OnWidth).
        chip.growFactor = 1
        function chip.ApplyGrow()
            local layout = chip.layout
            if not layout then return end
            local scale = layout.scale * chip.growFactor
            stage:SetScale(scale)
            stage:SetSize(layout.width / scale, layout.height / scale)
        end
        chip:SetScript("OnUpdate", function(_, elapsed)
            local target = chip.growTarget or 1
            if chip.growFactor == target then return end
            local step = 1 - math.exp(-CURRENT_GLOWS_GROW_RATE * elapsed)
            chip.growFactor = chip.growFactor + (target - chip.growFactor) * step
            if math.abs(target - chip.growFactor) < 0.002 then chip.growFactor = target end
            chip.ApplyGrow()
        end)
        local function Paint()
            local shown = tabs.Selected() == "glow" and ns.PreviewUnit() == unit.key
            local hovered = chip:IsMouseOver()
            if not PageEnabled() then
                kindName:SetTextColor(0.5, 0.5, 0.5)
            elseif shown then
                kindName:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            elseif hovered then
                kindName:SetTextColor(1, 1, 1)
            else
                kindName:SetTextColor(0.7, 0.7, 0.7)
            end
        end
        chip:EnableMouse(true)
        chip:SetScript("OnEnter", Paint)
        chip:SetScript("OnLeave", Paint)
        chip:SetScript("OnMouseUp", function(_, button)
            if button ~= "LeftButton" or not PageEnabled() then return end
            db.previewUnit = unit.key
            if tabs.Selected() == "glow" then -- already there: just the kind, and its chosen look in view
                RefreshPage()
                if tabs.ShowChosenGlow then tabs.ShowChosenGlow() end
            else
                local tab = tabs.buttons.glow
                if tab then tab:Click() end
            end
        end)
        picks[#picks + 1] = chip
        local GiveColorsBack -- set while the preview is grey
        refreshers[#refreshers + 1] = function()
            -- Its own colours first: Refresh doesn't paint every part again.
            if GiveColorsBack then
                GiveColorsBack()
                GiveColorsBack = nil
            end
            local grey = tabs.Selected() == "glow" and ns.PreviewUnit() ~= unit.key
            sparkle.fixedStyle = ns.GlowStyleFor(unit.key) -- the sparkle takes up a new look at its next Cover
            local colors = ns.PreviewSparkleColors(unit.key)
            local ok, region, bar, plateW, plateH = pcall(sample.Refresh, sample)
            Paint()
            if grey then
                GiveColorsBack = ns.GreyFrame(stage, sparkle)
                colors = colors and ns.GreyGlowColors(colors)
            end
            if ok and plateW and plateH and plateW > 0 and plateH > 0 then plateWidth, plateHeight = plateW, plateH end
            local glowing = ok and region and colors and true or false
            if glowing then sparkle:Cover(region, colors, nil, bar) end
            sparkle:SetShown(glowing)
            sparkle.alphaScale = PageEnabled() and 1 or 0.35
        end
    end
    -- On one line, centred, together CURRENT_GLOWS_SHARE of the width: each
    -- box, and the preview in it, scaled up from a small box's size to fit.
    unitRow.OnWidth = function(width)
        local baseWidth, baseHeight = tabs.FavoriteSize()
        local chipWidth = (width * CURRENT_GLOWS_SHARE - (#picks - 1) * CURRENT_GLOWS_GAP) / #picks
        local grow = math.max(0.1, chipWidth / baseWidth)
        local chipHeight = baseHeight * grow
        local previewScale = FAVORITE_PREVIEW_SCALE * grow
        local left = (width - (#picks * (chipWidth + CURRENT_GLOWS_GAP) - CURRENT_GLOWS_GAP)) / 2
        for i, chip in ipairs(picks) do
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", unitRow, "TOPLEFT", left + (i - 1) * (chipWidth + CURRENT_GLOWS_GAP), 0)
            chip:SetSize(chipWidth, chipHeight)
            -- The kind shown on the Glow tab drawn bigger, easing up to it and
            -- back down (chip.ApplyGrow, run by its OnUpdate); the names stay level.
            local selected = tabs.Selected() == "glow" and ns.PreviewUnit() == chip.unitKey
            local stageHeight = chipHeight - FAVORITE_TOP * grow
            chip.layout = { scale = previewScale, width = chipWidth, height = stageHeight }
            chip.growTarget = selected and CURRENT_GLOWS_SELECTED_GROW or 1
            chip.ApplyGrow()
            -- The plate sits in the middle of the stage, which stands on the box's bottom edge.
            local plateBottom = math.max(0, (stageHeight - plateHeight * previewScale) / 2)
            chip.kindName:ClearAllPoints()
            chip.kindName:SetPoint("CENTER", chip, "BOTTOM", 0, plateBottom / 2 - tabs.KIND_NAME_DROP)
            chip:Show()
        end
        unitRow:SetHeight(chipHeight)
    end
end

local function AddStylePicker()
    local db = ns.db
    local plateWidth, plateHeight = 150, 28 -- the sample's size, until it has been drawn
    -- How narrow a card can get: the pop-out's width limits are set by it (tabs.WindowWidths). No narrower than
    -- a card was with the pop-out at its first width when the cards filled the tab,
    -- so Speed and Intensity always fit.
    local function CardsFor(width, least)
        local columns = math.floor((width + PREVIEW_GAP) / (least + PREVIEW_GAP))
        columns = math.max(1, math.min(#PickerStyles(), columns))
        local lines = math.ceil(#PickerStyles() / columns)
        columns = math.ceil(#PickerStyles() / lines) -- evened out: 2 and 2 rather than 3 and 1
        return columns, (width - PREVIEW_GAP * (columns - 1)) / columns
    end
    function tabs.GlowCardMinWidth()
        local least = PreviewCardSize(plateWidth, plateHeight) * PREVIEW_NARROWEST
        local firstInner = tabs.FirstInnerWidth and tabs.FirstInnerWidth()
        if not firstInner then return least end
        -- (A hair less, so rounding can't make the first width's own cards one too many for a line.)
        return math.max(least, select(2, CardsFor(firstInner, least)) - 0.01)
    end
    -- Space under the description to match the other boxes, where the checkbox art leaves about
    -- 5 px empty above each box: 3 px plus the usual 2 px gap between rows.
    AddRow(3)

    -- The editor (it replaced the Configure view and its dropdown): hovering a
    -- glow's box shows a small Edit button; clicking it dims the tab content area and shows that glow's card,
    -- with its name, preview, Speed and Intensity, in a popup over it. Done, or a click outside the popup,
    -- closes it, as does leaving the Glow tab.
    local EDITOR_PAD = 16
    local editor = CreateFrame("Frame", nil, page)
    editor:SetAllPoints(tabs.panel)
    editor:SetFrameLevel(scroll:GetFrameLevel() + 40) -- over the tab's contents and their edge shadows
    editor:EnableMouse(true)                          -- the dimmed area takes the clicks
    editor:Hide()
    local dim = editor:CreateTexture(nil, "BACKGROUND")
    dim:SetPoint("TOPLEFT", editor, "TOPLEFT", BOX_BG_INSET, -BOX_BG_INSET)
    dim:SetPoint("BOTTOMRIGHT", editor, "BOTTOMRIGHT", -BOX_BG_INSET, BOX_BG_INSET)
    dim:SetColorTexture(0, 0, 0, 0.6)
    local popup = CreateFrame("Frame", nil, editor)
    popup:SetFrameLevel(editor:GetFrameLevel() + 5)
    popup:EnableMouse(true) -- a click inside it doesn't close it
    popup:SetPoint("CENTER", editor, "CENTER", 0, 0)
    local done = RedButton(popup, true)
    done:SetText("Done")
    done:SetSize(96, BUTTON_HEIGHT)
    done:SetPoint("BOTTOM", popup, "BOTTOM", 0, EDITOR_PAD)
    local cards, editing = {}, nil
    local function CloseEditor()
        editing = nil
        editor:Hide()
        HideTooltip()
    end
    editor:SetScript("OnMouseUp", CloseEditor)
    done:SetScript("OnClick", CloseEditor)
    -- The card at its full width, unless the dimmed area is narrower; the popup round it.
    local function LayoutEditor()
        if not editing then return end
        local fullWidth, cardHeight = PreviewCardSize(plateWidth, plateHeight)
        cardHeight = cardHeight + CARD_SLIDERS_HEIGHT + CARD_EDGE_PAD
        local room = (tonumber(editor:GetWidth()) or fullWidth) - 4 * EDITOR_PAD
        local cardWidth = math.max(tabs.GlowCardMinWidth(), math.min(fullWidth, room))
        editing:ClearAllPoints()
        editing:SetPoint("TOP", popup, "TOP", 0, -EDITOR_PAD)
        editing:SetSize(cardWidth, cardHeight)
        editing.FitSliders(cardWidth)
        popup:SetSize(cardWidth + 2 * EDITOR_PAD, cardHeight + 3 * EDITOR_PAD + BUTTON_HEIGHT)
    end
    local function OpenEditor(styleKey)
        StyleBox(popup, true)
        for _, card in ipairs(cards) do
            card:SetShown(card.styleKey == styleKey)
            if card.styleKey == styleKey then editing = card end
        end
        HideTooltip()
        editor:Show()
        RefreshPage()
        LayoutEditor()
    end
    refreshers[#refreshers + 1] = function()
        if editing and tabs.Selected() ~= "glow" then CloseEditor() end
        LayoutEditor()
    end
    editor:SetScript("OnSizeChanged", LayoutEditor)

    -- A card for each look, made once and shown in the editor.
    for _, style in ipairs(PickerStyles()) do
        local card = CreateFrame("Frame", nil, popup)
        card:Hide()
        -- One size whatever the Intensity: a glow turned up past its default is cut off at the
        -- card's edge (rather than re-fitting the cards).
        card:SetClipsChildren(true)
        local rect = AddRoundedRect(card)
        -- The look's name, top left.
        local title = Text(card, "GameFontHighlight") -- white
        local titleFont, titleSize, titleFlags = title:GetFont()
        if titleFont and titleSize then title:SetFont(titleFont, titleSize + 1, titleFlags) end
        title:SetPoint("TOPLEFT", CARD_INSET, -6 - CARD_EDGE_PAD)
        title:SetPoint("RIGHT", card, "RIGHT", -CARD_INSET, 0)
        title:SetJustifyH("LEFT")
        title:SetWordWrap(false)
        title:SetText(style.label)
        local SetTitleEnabled = Greyable(title)
        -- The sample plate, in the middle of the whole card, then SAMPLE_RAISE px higher.
        -- Its glow follows it.
        local stage = CreateFrame("Frame", nil, card)
        local SAMPLE_RAISE = 4
        stage:SetPoint("TOPLEFT", card, "TOPLEFT", 0, SAMPLE_RAISE)
        stage:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, SAMPLE_RAISE)
        local sample = ns.NewPreviewPlate(stage)
        card.FitSliders = AddCardSliders(card, style.key)
        local sparkle = ns.NewSparkle(card, style.key)
        sparkle.levelWith = stage -- over the sample plate (a child of stage), under its text
        rect:PaintFill(1, 1, 1, 0.05)
        rect:PaintEdge(UNCHOSEN_BORDER[1], UNCHOSEN_BORDER[2], UNCHOSEN_BORDER[3], UNCHOSEN_BORDER[4])
        card.styleKey = style.key
        cards[#cards + 1] = card
        refreshers[#refreshers + 1] = function()
            SetTitleEnabled(GlowEnabled())
            local colors = PreviewColors()
            -- Guarded: a failure here would stop the rest of the page laying itself out.
            local ok, region, bar, width, height = pcall(sample.Refresh, sample)
            if ok and width and height and width > 0 and height > 0 then plateWidth, plateHeight = width, height end
            local glowing = ok and region and colors and true or false
            if glowing then sparkle:Cover(region, colors, nil, bar) end
            sparkle:SetShown(glowing)
            -- Times the Intensity slider's.
            sparkle.alphaScale = PageEnabled() and 1 or 0.35
        end
    end

    -- A small box for each look, the size of a Manage Group Glows box, its preview in that look and the
    -- colours of the kind shown; the chosen one with a gold border. No name (the preview says it; the
    -- tooltip names it). Clicking one chooses it for the kind shown; hovering shows its Edit button.
    local compactRow = AddRow(10)
    local chips = {}
    tabs.compactChips = chips
    -- Opening the Glow tab scrolls the chosen look's box into view if it isn't all on screen:
    -- just far enough, with a little room past its edge.
    function tabs.ShowChosenGlow()
        if tabs.Selected() ~= "glow" then return end
        local chosen = ns.GlowStyleFor(ns.PreviewUnit())
        for _, chip in ipairs(chips) do
            if chip.styleKey == chosen and chip:IsVisible() then
                local top, bottom = chip:GetTop(), chip:GetBottom()
                local viewTop, viewBottom = scroll:GetTop(), scroll:GetBottom()
                if not (top and bottom and viewTop and viewBottom) then return end
                local offset = tonumber(scroll:GetVerticalScroll()) or 0
                local ROOM = 8
                if top > viewTop then
                    ScrollTo(offset - (top - viewTop) - ROOM)
                elseif bottom < viewBottom then
                    -- Taller than the view: its top at the top.
                    local down = math.min(viewBottom - bottom + ROOM, viewTop - top - ROOM)
                    if down > 0 then ScrollTo(offset + down) end
                end
                tabs.UpdateShadows()
                return
            end
        end
    end
    -- The Edit badge: flush in the box's bottom-right corner (its outer corner follows the box's rounding,
    -- the inner ones square but the top left), dark and almost opaque so it stands out, with a pencil.
    local EDIT_WIDTH, EDIT_HEIGHT, PENCIL_SIZE = 24, 20, 13
    local PENCIL_TEXTURE = "Interface\\AddOns\\NameplatesOnHover\\Media\\Pencil" -- white, smooth edges, as Media/No
    for _, style in ipairs(PickerStyles()) do
        local chip = CreateFrame("Frame", nil, compactRow)
        chip:Hide()
        chip:SetClipsChildren(true) -- a glow turned up past its default Intensity is cut off at the edge
        local rect = AddRoundedRect(chip)
        local stage = CreateFrame("Frame", nil, chip)
        stage:SetPoint("CENTER", chip, "CENTER", 0, 0) -- the plate (not its glow) exactly in the middle
        chip.stage = stage
        chip.styleKey = style.key
        local sample = ns.NewPreviewPlate(stage)
        local sparkle = ns.NewSparkle(stage, style.key)
        sparkle.levelWith = stage -- over the sample plate (a child of stage), under its text
        local edit = CreateFrame("Button", nil, chip)
        edit:SetSize(EDIT_WIDTH, EDIT_HEIGHT)
        edit:SetPoint("BOTTOMRIGHT", chip, "BOTTOMRIGHT", 0, 0)
        edit:SetFrameLevel(chip:GetFrameLevel() + 30) -- over the preview and its glow
        local badge = AddRoundedRect(edit, { TOPRIGHT = true, BOTTOMLEFT = true })
        local pencil = edit:CreateTexture(nil, "ARTWORK")
        pencil:SetTexture(PENCIL_TEXTURE, "CLAMP", "CLAMP", "TRILINEAR")
        pencil:SetSize(PENCIL_SIZE, PENCIL_SIZE)
        pencil:SetPoint("CENTER", edit, "CENTER", 0, 0)
        edit:Hide()
        local function PaintBadge(edge)
            local lit = edit:IsMouseOver()
            if lit then badge:PaintFill(0.16, 0.16, 0.16, 0.95) else badge:PaintFill(0.06, 0.06, 0.06, 0.9) end
            if edge then badge:PaintEdge(edge[1], edge[2], edge[3], edge[4]) end
            local shade = lit and 1 or 0.8
            pencil:SetVertexColor(shade, shade, shade, 1)
        end
        local function Paint()
            local chosen = ns.GlowStyleFor(ns.PreviewUnit()) == style.key
            local live = GlowEnabled()
            local hovered = live and chip:IsMouseOver()
            rect:PaintFill(1, 1, 1, chosen and 0.08 or (hovered and 0.06 or 0.03))
            local edge
            if not (chosen and PageEnabled()) then
                edge = UNCHOSEN_BORDER
            elseif live then
                edge = { CHOSEN_BORDER[1], CHOSEN_BORDER[2], CHOSEN_BORDER[3], 0.8 }
            else
                edge = { 0.5, 0.5, 0.5, 0.8 }
            end
            rect:PaintEdge(edge[1], edge[2], edge[3], edge[4])
            edit:SetShown(hovered and not editor:IsShown())
            PaintBadge(edge) -- its outline the box's own, so it reads as part of the box
        end
        edit:SetScript("OnClick", function() OpenEditor(style.key) end)
        edit:SetScript("OnEnter", function()
            PaintBadge()
            ShowTooltip(edit, "Edit", "Set this glow's Speed and Intensity.")
        end)
        edit:SetScript("OnLeave", function()
            HideTooltip()
            Paint()
        end)
        chip:EnableMouse(true)
        chip:SetScript("OnEnter", function()
            Paint()
            ShowTooltip(chip, style.label, "Click to use this glow. The pencil sets its Speed and Intensity.")
        end)
        chip:SetScript("OnLeave", function()
            Paint()
            HideTooltip()
        end)
        chip:SetScript("OnMouseUp", function(_, button)
            if button == "LeftButton" and GlowEnabled() and ns.GlowStyleFor(ns.PreviewUnit()) ~= style.key then
                ns.SetGlowStyle(ns.PreviewUnit(), style.key)
                ns.MarkPlates() -- glows on plates change at once
                ns.Refresh()
                RefreshPage()
            end
        end)
        chips[#chips + 1] = chip
        refreshers[#refreshers + 1] = function()
            Paint()
            local colors = PreviewColors()
            local ok, region, bar = pcall(sample.Refresh, sample)
            local glowing = ok and region and colors and true or false
            if glowing then sparkle:Cover(region, colors, nil, bar) end
            sparkle:SetShown(glowing)
            sparkle.alphaScale = PageEnabled() and 1 or 0.35
        end
    end
    -- As many to a line as fit at a Manage Group Glows box's width, stretched to fill the line.
    compactRow.OnWidth = function(width)
        local least, chipHeight = tabs.FavoriteSize()
        local perLine = math.max(1, math.floor((width + FAVORITE_GAP) / (least + FAVORITE_GAP)))
        perLine = math.min(perLine, #chips)
        local chipWidth = (width - (perLine - 1) * FAVORITE_GAP) / perLine
        for i, chip in ipairs(chips) do
            local column, line = (i - 1) % perLine, math.floor((i - 1) / perLine)
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", compactRow, "TOPLEFT", column * (chipWidth + FAVORITE_GAP),
                -line * (chipHeight + FAVORITE_GAP))
            chip:SetSize(chipWidth, chipHeight)
            chip.stage:SetScale(FAVORITE_PREVIEW_SCALE)
            chip.stage:SetSize(chipWidth / FAVORITE_PREVIEW_SCALE, chipHeight / FAVORITE_PREVIEW_SCALE)
            chip:Show()
        end
        local lines = math.ceil(#chips / perLine)
        compactRow:SetHeight(lines * chipHeight + (lines - 1) * FAVORITE_GAP)
    end
end

---------------------------------------------------------------------------
-- Testers box (tester and dev builds, and the CurseForge alphas after /noh tester; see ns.IsTesterBuild)
---------------------------------------------------------------------------

local TESTER_BUTTON_HEIGHT = BUTTON_HEIGHT
local TESTER_BUTTON_GAP = 8

-- What each button does, and the tooltip that says so. devOnly: only in dev builds (the source
-- folder). primary: the red button; the rest are the secondary (desaturated) one. Testers get Open Report and Test Alone: the others give results they couldn't easily send.
-- The commands still work for everyone, and the report includes a plate recording
-- when there is one, so a tester can be asked to make one and then send a report.
local TESTER_ACTIONS = {
    { label = "Open Report", primary = true, tooltip = "Opens a window with your version, game client, settings and "
        .. "NOH's last errors (and any recording you just made), all selected. Press Ctrl+C and paste it "
        .. "into your message about the problem.",
      run = function()
          -- No email address: testers know who gave them their kit.
          local instructions = "1. Press Ctrl+C (Cmd+C on a Mac) to copy the report below. It's already selected.\n"
              .. "2. Write an email saying what went wrong and, if you can, the steps that make it happen.\n"
              .. "3. Paste the report under your description and send it to the person who asked you to test NOH."
          ns.ShowCopyWindow("NOH Problem Report", ns.ReportText(), {
              tooltip = "Forget NOH's recent errors and plate recording, so your next "
                  .. "report starts fresh. Your settings stay as they are.",
              run = function()
                  ns.db.testerErrors = {}
                  ns.db.plateDump = nil
              end,
          }, instructions)
      end },
    -- A toggle: its label says what clicking it does (labels: every label it can have, for its width). For
    -- testers too, in the secondary style, beside Open Report (it was in Dev, and for a while
    -- in About Test Alone). About Test Alone explains it.
    { label = function() return ns.TestingAlone() and "Back to My Setup" or "Test Alone" end,
      labels = { "Test Alone", "Back to My Setup" },
      tooltip = function()
          if ns.TestingAlone() then
              return "Reloads with the other add-ons back on, and puts back the game's nameplate settings and "
                  .. "NOH's as they were before Test Alone, whatever was changed since."
          end
          return "Reloads with every other add-on off, and sets the game's nameplate settings to their defaults, "
              .. "so you can see NOH on its own. Your setup is saved first, and Back to My Setup puts it back."
      end,
      run = function()
          -- Nothing else in this click: the game refuses to reload after a window has closed or a setting
          -- has changed in the same click.
          local done, message = ns.SetTestAlone(not ns.TestingAlone())
          if not done then
              ns.Say("|cffff6666couldn't: |r" .. (message or ""))
              return
          end
          -- Still here a second later: the game didn't reload.
          C_Timer.After(1, function()
              ns.Say("the game didn't reload. Click Reload at the bottom to finish.")
              RefreshPage()
          end)
      end },
    { label = "Record Plate", tooltip = "Runs /noh dumpplate: records your target's game nameplate (or "
        .. "any on screen). Open Report includes it until your next login.",
      run = function() SlashCmdList.NAMEPLATEONHOVER("dumpplate") end, devOnly = true },
    { label = "Debug", tooltip = "Runs /noh debug: prints to chat what NOH sees right now. To catch a hover, "
        .. "type /noh debug with the mouse over a unit instead.",
      run = function() SlashCmdList.NAMEPLATEONHOVER("debug") end, devOnly = true },
}

-- A line of the Testers tab's buttons that wraps when the box is narrow: those of actions that pick(action) chooses.
local function AddTesterButtons(pick)
    local buttonRow = AddRow(TESTER_BUTTON_HEIGHT)
    local buttons = {}
    for _, action in ipairs(TESTER_ACTIONS) do
        if pick(action) then
            -- The secondary look (the red button desaturated), unless it's the primary one.
            local button = RedButton(buttonRow, not action.primary)
            -- A label or tooltip may be a function (a toggle's, which says what clicking does now).
            local function Label() return ns.Resolve(action.label) end
            local function Tip() return ns.Resolve(action.tooltip) end
            local textWidth = 0
            for _, label in ipairs(action.labels or { Label() }) do
                button:SetText(label)
                textWidth = math.max(textWidth, button:GetFontString():GetStringWidth())
            end
            button:SetText(Label())
            button:SetSize(textWidth + 24, TESTER_BUTTON_HEIGHT)
            button:SetScript("OnClick", function(self)
                if type(action.label) == "function" then
                    action.run() -- a toggle reloads: nothing else may happen in its click (HideTooltip would hide a window)
                    return
                end
                HideTooltip()
                action.run()
            end)
            button:SetScript("OnEnter", function(self) ShowTooltip(self, Label(), Tip()) end)
            if type(action.label) == "function" then
                refreshers[#refreshers + 1] = function() button:SetText(Label()) end
            end
            button:SetScript("OnLeave", HideTooltip)
            buttons[#buttons + 1] = button
        end
    end
    -- All as wide as the widest, so they line up from line to line.
    local widest = 0
    for _, button in ipairs(buttons) do widest = math.max(widest, button:GetWidth()) end
    for _, button in ipairs(buttons) do button:SetWidth(widest) end
    buttonRow.OnWidth = function(width)
        local x, y = 0, 0
        for _, button in ipairs(buttons) do
            local w = button:GetWidth()
            if x > 0 and x + w > width then
                x, y = 0, y + TESTER_BUTTON_HEIGHT + TESTER_BUTTON_GAP
            end
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", buttonRow, "TOPLEFT", x, -y)
            x = x + w + TESTER_BUTTON_GAP
        end
        buttonRow:SetHeight(y + TESTER_BUTTON_HEIGHT + 6)
    end
end

local function AddTestersBox()
    StartBox()
    local always = function() return true end
    AddHeader("Testers", "Thank you for trying NOH early."
        .. (ns.TESTER_COMMAND and " Type /noh tester to hide this tab." or ""), always)

    -- (The build line that was here is gone, 2026-12-21: the version is at the bottom left,
    -- and Open Report has the build.)
    AddTesterButtons(function(action) return not action.devOnly end) -- Open Report and Test Alone

    -- Dev builds: a section of its own for the tools that are only for working on NOH,
    -- above Test Alone.
    if ns.CHANNEL == "dev" then
        StartBox()
        AddDivider()
        AddHeader("Dev", "This build runs straight from the source folder.", always)
        AddTesterButtons(function(action) return action.devOnly end)
    end

    -- About Test Alone, explained in full: what it's for, what it does, how to
    -- use it, why it's safe, and a disclaimer. Written for testers. Its button is beside Open Report.
    StartBox()
    AddDivider()
    AddHeader("About Test Alone", "See NOH on its own, as a new player would, then go back to exactly how you had "
        .. "things.", always)
    local function Paragraph(text, heading)
        local row = AddRow(20)
        local label = heading and Text(row, GOLD_FONT_SMALL) or Text(row, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
        label:SetPoint("TOPLEFT")
        label:SetText(text)
        row.OnWidth = function(width)
            label:SetWidth(width)
            row:SetHeight(label:GetStringHeight() + (heading and 4 or 10))
        end
    end
    Paragraph("What it does", true)
    Paragraph("Test Alone saves your setup, then reloads with every other add-on turned off for this character "
        .. "and the game's nameplate settings at their defaults. NOH then turns on the game settings it needs, "
        .. "as on a new install. Your NOH settings stay as they are.")
    Paragraph("How to use it", true)
    Paragraph("Use it to find out whether something you see comes from NOH or from another add-on or setting. "
        .. "If it still happens while testing alone, it's NOH or the game; if it stops, something in your "
        .. "setup is involved. While testing, change whatever you like: NOH's settings, the game's nameplate "
        .. "options, Defaults, Restore Previous, reloads. When you're done, click Back to My Setup.")
    Paragraph("Why it's safe", true)
    Paragraph("What's saved: which add-ons were on, every setting on the game's Nameplates options page and "
        .. "the game's other nameplate settings, and all of NOH's settings. Nothing you do while testing "
        .. "changes that saved copy. Back to My Setup turns the same add-ons back on and puts every saved "
        .. "setting back. Other add-ons' own settings are never touched: an add-on that's turned off keeps "
        .. "its settings on disk.")
    Paragraph("Disclaimer", true)
    Paragraph("Test Alone only saves what's listed above. The game's other settings, and anything other "
        .. "add-ons keep for themselves, aren't saved: if you change them while testing, they stay changed. "
        .. "An add-on you uninstall while testing can't be turned back on. Test Alone is a testing tool in "
        .. "a test build: use it at your own risk.")
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

-- "NOH" in gold, on the minimap button and, bigger (size), beside the game's options.
function ns.StyleLogo(label, size)
    size = size or 8 -- has to fit the minimap button's disc (20 px on the old clients)
    label:SetFontObject(GOLD_FONT_SMALL)
    local fontFile = label:GetFont()
    if fontFile then label:SetFont(fontFile, size, "OUTLINE") end
    label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    label:SetText("NOH")
end

-- A soft red glow behind a warning icon (icon, size px, drawn on parent in the ARTWORK layer or higher), so it stands out.
-- The picture's triangle is half its width, so at twice the icon's size it lines up with it.
function ns.AddWarningGlow(parent, icon, size)
    local glow = parent:CreateTexture(nil, "ARTWORK", nil, -1) -- just under the icon, over any backdrop
    glow:SetSize(size * 2, size * 2)
    glow:SetPoint("CENTER", icon, "CENTER")
    glow:SetTexture(WARNING_TEXTURE .. "Glow")
    glow:SetBlendMode("BLEND") -- not ADD, which mixes with what's behind it and turned the middle orange
    glow:SetVertexColor(1, 0, 0) -- red and nothing else
    return glow
end

-- A small warning icon and "NOH", as on the minimap button, in a box like a tooltip's, beside each of the game's own
-- nameplate options that's off while something ticked in NOH needs it (ns.OptionProblem in Core.lua decides). The game's rows are only read: nothing is
-- written on them or hooked. They're used again for other options as the list scrolls, so every frame while the
-- options show, each icon goes to the row that has its option then.
do
    local HEIGHT = 29 -- px, the row's checkbox's (SettingsCheckboxTemplate)
    local ICON, ICON_GAP, LOGO, PAD, ICON_X = 14, 3, 10, 7, -44 -- px; ICON_X: just right of the row's checkbox (30 px wide, starting 80 left of its middle)
    local icons = {} -- the option's setting -> its icon
    local watcher

    local function NewIcon(row)
        local icon = CreateFrame("Frame", nil, row:GetParent(), "BackdropTemplate")
        icon:EnableMouse(true)
        -- The game's thin rounded tooltip border in the page's muted bronze, on near-black. Nothing about it changes
        -- under the mouse, so it doesn't pass for a button.
        icon:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 10,
            insets = { left = 2, right = 2, top = 2, bottom = 2 },
        })
        icon:SetBackdropColor(0.06, 0.06, 0.07, 1)
        icon:SetBackdropBorderColor(FRAME_BORDER[1], FRAME_BORDER[2], FRAME_BORDER[3], 1)
        local art = icon:CreateTexture(nil, "ARTWORK")
        art:SetSize(ICON, ICON)
        art:SetPoint("LEFT", PAD, 0)
        art:SetTexture(WARNING_TEXTURE)
        local logo = icon:CreateFontString(nil, "ARTWORK")
        ns.StyleLogo(logo, LOGO)
        logo:SetPoint("LEFT", art, "RIGHT", ICON_GAP, 0)
        icon:SetSize(2 * PAD + ICON + ICON_GAP + logo:GetStringWidth(), HEIGHT)
        icon:SetScript("OnEnter", function() ShowTooltip(icon, "Nameplates on Hover", icon.problem) end)
        icon:SetScript("OnLeave", HideTooltip)
        icon:SetScript("OnHide", function()
            if icon.hovered then HideTooltip() end
        end)
        return icon
    end

    -- The game setting a row of the options is for, or nil.
    local function SettingOf(row)
        local initializer = row.GetElementData and row:GetElementData()
        local setting = type(initializer) == "table" and initializer.GetSetting and initializer:GetSetting()
        return type(setting) == "table" and setting.GetVariable and setting:GetVariable() or nil
    end

    local function Place()
        local seen = {}
        local options = rawget(_G, "SettingsPanel")
        local list = options:GetSettingsList()
        if list:IsVisible() then
            for _, row in ipairs(list.ScrollBox:GetFrames()) do
                local ok, cvar = pcall(SettingOf, row)
                local problem = ok and type(cvar) == "string" and row:IsShown() and ns.OptionProblem(cvar)
                if problem then
                    local icon = icons[cvar]
                    if not icon then
                        icon = NewIcon(row)
                        icons[cvar] = icon
                    end
                    seen[cvar] = true
                    icon.problem = problem
                    if icon.row ~= row then
                        icon.row = row
                        icon:SetParent(row:GetParent()) -- the rows' own, so it's cut off where they are
                        icon:ClearAllPoints()
                        icon:SetPoint("LEFT", row, "CENTER", ICON_X, 0)
                    end
                    icon:SetFrameLevel(row:GetFrameLevel() + 10)
                    icon:Show()
                    icon.hovered = icon:IsMouseOver()
                end
            end
        end
        for cvar, icon in pairs(icons) do
            if not seen[cvar] then icon:Hide() end
        end
    end

    -- Run by Core.lua's timer. The watcher is a child of the Options window, so it only runs while that shows.
    function ns.WatchGameOptions()
        local options = rawget(_G, "SettingsPanel")
        if watcher or not options or not options:IsShown() then return end
        watcher = CreateFrame("Frame", nil, options)
        -- A client whose options are built another way just gets no icons.
        watcher:SetScript("OnUpdate", function() pcall(Place) end)
    end
end

-- The yellow warning icon after the page's title, and the one after the pop-out's.
-- Both show while ns.pageWarnings, the page's warnings as one text, isn't nil, with that text as their tooltip.
-- While NOH is off they're a red NO symbol instead. Its colours are a first
-- guess, to play with: red, green, blue, and for the glow its strength (0 for none).
ns.OFF_ICON_COLOR = { 1, 0.16, 0.12 } -- brighter than NO_RED, which is too dark on the page's background
ns.OFF_ICON_GLOW = { 1, 0, 0, 0.6 }
ns.warningIcons = {}
function ns.NewWarningIcon(parent, size)
    local warning = CreateFrame("Button", nil, parent)
    warning:SetSize(size, size)
    local warningArt = warning:CreateTexture(nil, "ARTWORK")
    warningArt:SetAllPoints()
    -- NOH's own picture, flat bright yellow (#FFD600) with a dark mark and edge, untinted: the game's picture has
    -- its own shading, so tinted yellow it came out a muddy gold (seen in game, 2026-12-23).
    warningArt:SetTexture(WARNING_TEXTURE)
    local warningGlow = ns.AddWarningGlow(warning, warningArt, size)
    local off = warning:CreateTexture(nil, "ARTWORK")
    off:SetAllPoints()
    off:SetTexture(NO_TEXTURE, "CLAMP", "CLAMP", "TRILINEAR")
    off:SetVertexColor(ns.OFF_ICON_COLOR[1], ns.OFF_ICON_COLOR[2], ns.OFF_ICON_COLOR[3])
    local offGlow = ns.AddWarningGlow(warning, off, size)
    offGlow:SetTexture(NO_TEXTURE .. "Glow")
    offGlow:SetVertexColor(ns.OFF_ICON_GLOW[1], ns.OFF_ICON_GLOW[2], ns.OFF_ICON_GLOW[3], ns.OFF_ICON_GLOW[4])
    warning:SetScript("OnEnter", function()
        if ns.pageWarnings then ShowTooltip(warning, "Nameplates on Hover", ns.pageWarnings) end
    end)
    warning:SetScript("OnLeave", HideTooltip)
    function warning.Update()
        warning:SetShown(ns.pageWarnings ~= nil)
        local isOff = not ns.db.enabled
        warningArt:SetShown(not isOff)
        warningGlow:SetShown(not isOff)
        off:SetShown(isOff)
        offGlow:SetShown(isOff)
        if warning:IsVisible() and warning:IsMouseOver() then
            ShowTooltip(warning, "Nameplates on Hover", ns.pageWarnings)
        end
    end
    warning.Update()
    ns.warningIcons[#ns.warningIcons + 1] = warning
    return warning
end

-- The Targeting tab's section: I'd Hit That (HitThat.lua).
-- The About tab: the /noh commands for players, then why NOH exists. Only text, so it isn't
-- greyed while NOH is off: some of the commands are for turning it on.
function tabs.AddAbout()
    local COMMAND_WIDTH = 100 -- px, the commands' column
    local always = function() return true end
    local function Paragraph(text)
        local row = AddRow(20)
        local label = Text(row, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
        label:SetPoint("TOPLEFT")
        label:SetText(text)
        row.OnWidth = function(width)
            label:SetWidth(width)
            row:SetHeight(label:GetStringHeight() + 10)
        end
    end

    StartBox()
    AddHeader("Commands", nil, always)
    for _, info in ipairs({
        { "/noh", "Opens or closes these settings." },
        { "/noh toggle", "Turns NOH on or off. /noh on and /noh off work too." },
        { "/noh minimap", "Shows or hides the minimap button." },
        { "/noh glow 5", "Tries out your group glow on up to 5 friendly players nearby. Type /noh glow to stop." },
        { "/noh distance", "Shows nameplates from as far away as the game allows, except in cities, dungeons and "
            .. "raids. Type it again to turn it off." },
        { "/noh reset", "Puts every NOH setting back to its default and reloads. It doesn't ask first." },
    }) do
        local row = AddRow(20)
        local command = Text(row, GOLD_FONT_SMALL)
        command:SetPoint("TOPLEFT")
        command:SetText(info[1])
        local label = Text(row, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
        label:SetPoint("TOPLEFT", COMMAND_WIDTH, 0)
        label:SetJustifyH("LEFT")
        label:SetText(info[2])
        row.OnWidth = function(width)
            label:SetWidth(math.max(1, width - COMMAND_WIDTH))
            row:SetHeight(math.max(command:GetStringHeight(), label:GetStringHeight()) + 6)
        end
    end
    AddRow(4)
    Paragraph("You can also set keys under Options > Keybindings > Nameplates on Hover.")

    StartBox()
    AddDivider()
    AddHeader("Why NOH Exists", nil, always)
    Paragraph("World of Warcraft throws a lot of information at you at once. Nameplates are a big part of that. "
        .. "NOH keeps them out of sight until you want one. Hover over a unit and its nameplate shows at your "
        .. "cursor. Move away and it's gone.")
    Paragraph("Your friends, guild and party matter more than a crowd of strangers, so they get special treatment. "
        .. "Hover over one of them and the others nearby light up too.")
end

function tabs.AddHitThat()
    StartBox()
    AddHeader("I'd Hit That", "For attacking from behind. A marker beside your target's nameplate shows "
        .. "you when you're behind the unit.")
    local function Enabled() return PageEnabled() and ns.db.hitThat end
    AddCheckbox("Show the Target", nil,
        function() return ns.db.hitThat end,
        ns.SetHitThat)

    -- A regular enemy's nameplate, ForeverUI's or the game's, at the size it has while selected, as I'd Hit That is
    -- only for your target; with the chosen style at the chosen position while Show the Target is ticked. The
    -- nameplate stays put: there's always room for it on every side. Clicking it turns the target round, or the
    -- others on or off. The target can be dragged to another side, or moved there by clicking that spot.
    local previewRow = AddRow(10)
    -- A sunken panel across the page behind it, so it has something to sit in.
    local PANEL_GAP = 8 -- px above and below the panel
    local panel = CreateFrame("Frame", nil, previewRow)
    panel:SetPoint("TOPLEFT", 0, -PANEL_GAP)
    panel:SetPoint("BOTTOMRIGHT", 0, PANEL_GAP)
    panel:SetFrameLevel(previewRow:GetFrameLevel()) -- under the nameplate
    local panelRect = AddRoundedRect(panel)
    panelRect:PaintFill(0, 0, 0, 0.25)
    panelRect:PaintEdge(1, 1, 1, UNCHOSEN_BORDER[4])
    local stage = CreateFrame("Frame", nil, previewRow)
    local sample = ns.NewPreviewPlate(stage)
    sample.kind, sample.selected = "enemy", true
    local TARGET = ns.HIT_THAT_SIZE
    local sampleTarget = CreateFrame("Frame", nil, stage)
    sampleTarget:SetSize(TARGET, TARGET)
    sampleTarget:SetFrameLevel(stage:GetFrameLevel() + 80) -- over the spots' outlines
    local picture = ns.NewHitThatPicture(sampleTarget)
    local front, turned = 1, 1 -- 1: its bullseye, 0: its back; and how far it has turned
    sampleTarget:SetScript("OnShow", function() -- bullseye out whenever it comes up
        front, turned = 1, 1
        ns.PaintHitThat(picture, turned)
    end)
    sampleTarget:SetScript("OnUpdate", function(_, elapsed)
        if turned == front then return end
        turned = ns.TurnHitThat(turned, front, elapsed)
        ns.PaintHitThat(picture, turned)
    end)
    ns.PaintHitThat(picture, turned)
    local REACH = TARGET + 8 -- px: the target and its gap, at any side
    local turner = CreateFrame("Button", nil, stage) -- the nameplate, all the target's places, and the rest of the panel
    turner:SetAllPoints(panel)
    turner:SetFrameLevel(stage:GetFrameLevel() + 60)
    local function Turn() front = 1 - front end
    turner:SetScript("OnClick", Turn)
    local tipShown = false
    -- spot: the one under the mouse; its tooltip goes beside it, on the side away from the nameplate.
    local function ShowTip(spot)
        local empty = spot.side ~= ns.HitThatSide()
        tipShown = true
        ShowTooltip(turner, "Preview", empty and "Click to move the target here." or (({ LIGHT = "Click to turn the light on or off.",
            ARCHER = "Click to roll the target up or out.", DUCK = "Click to slide the duck out or back." })[ns.HitThatStyle()] or "Click to turn the target round."))
        local side = spot.side
        ownTooltip:ClearAllPoints()
        ownTooltip:SetPoint(side.point, spot, side.to, side.x * TOOLTIP_GAP, side.y * TOOLTIP_GAP)
    end
    local function HideTip()
        if tipShown then HideTooltip() end
        tipShown = false
    end

    -- The four spots it can be in. With the mouse anywhere on the preview's row,
    -- but not over the nameplate, the empty ones show their outlines, so they don't come and go between the spots, the one
    -- under the mouse in gold; otherwise they're only just visible (SPOT_REST). All four show while the target is dragged, with gold where it would land. Let go anywhere else, it goes back.
    local spots, sampleRegion = {}, nil
    local dragging -- while it's dragged: the spot it's from, where on it the mouse holds it, and the spot it would land in
    local SPOT_REST = 0.25 -- their opacity then
    local function ShowOutlines()
        local current = ns.HitThatSide()
        local landing = dragging and dragging.spot -- where it would go
        local inside = turner.over
        for _, spot in ipairs(dragging and {} or spots) do
            inside = inside or spot.over
            if spot.over and spot.side ~= current then landing = spot end
        end
        for _, spot in ipairs(spots) do
            spot.outline:SetShown(dragging ~= nil or spot.side ~= current)
            spot.outline:SetAlpha((dragging or inside) and 1 or SPOT_REST)
            if spot == landing then
                spot.outline:SetBackdropBorderColor(1, 0.82, 0)
            else
                spot.outline:SetBackdropBorderColor(0.6, 0.6, 0.6)
            end
        end
    end
    local function MoveTo(spot)
        ns.db.hitThatSide = spot.side.key
        ns.Refresh()
        RefreshPage()
    end
    local function Drag()
        local x, y = GetCursorPosition()
        local scale = sampleTarget:GetEffectiveScale()
        local fromX, fromY = dragging.from:GetCenter()
        if not fromX then return end
        x, y = x / scale - dragging.x, y / scale - dragging.y -- its middle
        sampleTarget:ClearAllPoints()
        sampleTarget:SetPoint("CENTER", dragging.from, "CENTER", x - fromX, y - fromY)
        local nearest = TARGET -- px: how close its middle has to be to a spot's
        dragging.spot = nil
        for _, spot in ipairs(spots) do
            local spotX, spotY = spot:GetCenter()
            local away = spotX and math.sqrt((spotX - x) ^ 2 + (spotY - y) ^ 2)
            if away and away < nearest then nearest, dragging.spot = away, spot end
        end
        ShowOutlines()
    end
    -- move: false where the drag was cut short (the page closed, or locked in combat).
    local function StopDrag(move)
        if not dragging then return end
        local spot = dragging.spot
        dragging = nil
        turner:SetScript("OnUpdate", nil)
        ns.PaintHitThat(picture, turned)
        if sampleRegion then ns.PlaceHitThatSample(sampleTarget, sampleRegion) end
        if move and spot and spot.side ~= ns.HitThatSide() then MoveTo(spot) end
        ShowOutlines()
    end
    turner:SetScript("OnEnter", function() -- between the spots: their outlines, but no tooltip
        turner.over = true
        ShowOutlines()
    end)
    local function Left()
        turner.over = false
        HideTip()
        ShowOutlines()
    end
    turner:SetScript("OnLeave", Left)
    turner:SetScript("OnHide", Left)
    -- The nameplate itself: clicks as the rest does, but over it turner isn't, so the outlines are faint. No tooltip.
    local onPlate = CreateFrame("Button", nil, turner)
    onPlate:SetFrameLevel(turner:GetFrameLevel() + 3) -- under the spots
    onPlate:SetScript("OnClick", Turn)
    for i, side in ipairs(ns.HIT_THAT_SIDES) do
        local spot = CreateFrame("Button", nil, turner) -- so it's there only while the target can be moved
        spot.side = side
        spot:SetSize(TARGET, TARGET)
        spot:SetFrameLevel(turner:GetFrameLevel() + 5)
        spot.outline = CreateFrame("Frame", nil, spot, "BackdropTemplate")
        spot.outline:SetAllPoints()
        spot.outline:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10 })
        spot.outline:Hide()
        spot:RegisterForDrag("LeftButton")
        spot:SetScript("OnClick", function()
            if ns.HitThatSide() == side then
                Turn()
            else
                MoveTo(spot)
                ShowTip(spot)
            end
            ShowOutlines()
        end)
        spot:SetScript("OnEnter", function()
            spot.over = true
            if not dragging then ShowTip(spot) end
            ShowOutlines()
        end)
        spot:SetScript("OnLeave", function()
            spot.over = false
            HideTip()
            ShowOutlines()
        end)
        -- Where the mouse takes hold is read as the button goes down: the game only says a drag has started once the
        -- mouse has moved a little, farther the faster it goes, and the target would stay behind by that much.
        local holdX, holdY
        spot:SetScript("OnMouseDown", function(_, button)
            if button ~= "LeftButton" then return end
            local x, y = GetCursorPosition()
            local scale = spot:GetEffectiveScale()
            local middleX, middleY = spot:GetCenter()
            holdX, holdY = middleX and x / scale - middleX, middleY and y / scale - middleY
        end)
        spot:SetScript("OnDragStart", function()
            if ns.HitThatSide() ~= side or not (holdX and holdY) then return end
            HideTip()
            dragging = { from = spot, x = holdX, y = holdY }
            if ns.HitThatStyle() == "DUCK" then ns.PaintHitThat(picture, 1) end -- the duck too, not just its board
            turner:SetScript("OnUpdate", Drag)
            Drag()
        end)
        spot:SetScript("OnDragStop", function() StopDrag(true) end)
        spot:SetScript("OnHide", function()
            spot.over = false
            StopDrag(false)
            ShowOutlines()
        end)
        spots[i] = spot
    end
    local PREVIEW_GAP = PANEL_GAP + 12 -- px above and below it all: 12 inside the panel
    local sampleWidth, sampleHeight = 160, 36 -- until it's measured
    previewRow.OnWidth = function(width)
        local scale = math.min(ns.SelectedPlateScale(), width / (sampleWidth + 2 * REACH)) -- smaller where a narrow window has no room
        stage:SetScale(scale)
        stage:SetSize(sampleWidth, sampleHeight)
        stage:ClearAllPoints()
        stage:SetPoint("TOP", previewRow, "TOP", 0, -PREVIEW_GAP / scale - REACH)
        previewRow:SetHeight(2 * PREVIEW_GAP + (sampleHeight + 2 * REACH) * scale)
    end
    refreshers[#refreshers + 1] = function() -- before OnWidth, which sizes the row by the nameplate
        local ok, region, _, width, height = pcall(sample.Refresh, sample)
        if ok and width and height and width > 0 and height > 0 then
            local own = region:GetScale()
            sampleWidth, sampleHeight = width * own, height * own
        end
        sampleTarget:SetShown(ok and region ~= nil and ns.db.hitThat)
        ns.PaintHitThat(picture, turned) -- the style may have changed
        turner:SetShown(PageEnabled() and sampleTarget:IsShown())
        sampleRegion = ok and region or nil
        if sampleRegion then
            onPlate:SetAllPoints(sampleRegion)
            if not dragging then ns.PlaceHitThatSample(sampleTarget, sampleRegion) end
            for _, spot in ipairs(spots) do ns.PlaceHitThatSample(spot, sampleRegion, spot.side) end
        end
        ShowOutlines()
        stage:SetAlpha(PageEnabled() and 1 or 0.5)
    end

    -- Its look: a picture of each style as it looks on, in boxes side by side, the chosen one's marked like the
    -- Glow tab's and tinted gold. The name is in the tooltip. The side of the nameplate is chosen on the preview.
    -- Its title is a subhead, smaller than the section's.
    local headRow = AddRow(16)
    local head = Text(headRow, GOLD_FONT_SMALL)
    head:SetPoint("BOTTOMLEFT", 0, 4)
    head:SetText("Target Style")
    local SetHeadEnabled = Greyable(head)
    refreshers[#refreshers + 1] = function() SetHeadEnabled(Enabled()) end
    local BOX, BOX_GAP, BOX_TOP = TARGET + 8, 12, 4 -- BOX_TOP: px more than usual under the title
    local STYLE_TEXT = { STRAW = "Turns its bullseye to you while you're behind the unit.",
        LIGHT = "Goes green while you're behind the unit.",
        ARCHER = "Unrolls while you're behind the unit.",
        DUCK = "Slides out from behind a board while you're behind the unit." }
    local styleRow = AddRow(BOX_TOP + BOX + 4)
    for i, style in ipairs(ns.HIT_THAT_STYLES) do
        local box = CreateFrame("Button", nil, styleRow)
        box:SetSize(BOX, BOX)
        box:SetPoint("TOPLEFT", (i - 1) * (BOX + BOX_GAP), -BOX_TOP)
        local rect = AddRoundedRect(box)
        local art = CreateFrame("Frame", nil, box)
        art:SetSize(TARGET, TARGET)
        art:SetPoint("CENTER")
        art:EnableMouse(false)
        ns.PaintHitThat(ns.NewHitThatPicture(art), 1, style.key)
        local function Paint()
            local enabled = Enabled()
            local over = enabled and box:IsMouseOver()
            if ns.HitThatStyle() ~= style.key then
                rect:PaintFill(1, 1, 1, over and 0.08 or 0.03)
                rect:PaintEdge(1, 1, 1, over and 0.3 or UNCHOSEN_BORDER[4])
            elseif enabled then
                rect:PaintFill(CHOSEN_BORDER[1], CHOSEN_BORDER[2], CHOSEN_BORDER[3], 0.22)
                rect:PaintEdge(CHOSEN_BORDER[1], CHOSEN_BORDER[2], CHOSEN_BORDER[3], 1)
            else
                rect:PaintFill(1, 1, 1, 0.15)
                rect:PaintEdge(0.5, 0.5, 0.5, 1)
            end
        end
        box:SetScript("OnClick", function()
            if ns.HitThatStyle() == style.key then return Turn() end -- the chosen one: as a click on the preview
            ns.db.hitThatStyle = style.key
            ns.Refresh()
            RefreshPage()
        end)
        box:SetScript("OnEnter", function()
            Paint()
            ShowTooltip(box, style.label, STYLE_TEXT[style.key])
            ownTooltip:ClearAllPoints() -- under it, so it doesn't cover the preview
            ownTooltip:SetPoint("TOP", box, "BOTTOM", 0, -TOOLTIP_GAP)
        end)
        box:SetScript("OnLeave", function()
            Paint()
            HideTooltip()
        end)
        refreshers[#refreshers + 1] = function()
            local enabled = Enabled() and true or false
            if box:IsEnabled() and not enabled and box:IsMouseOver() then HideTooltip() end
            box:SetEnabled(enabled)
            box:SetAlpha(enabled and 1 or 0.5)
            Paint()
        end
    end

    -- What it needs, under the controls, like the description above them but a little less bright.
    local NOTE_GRAY = 0.6 -- the description's is 0.7
    local NOTE_GAP, PARAGRAPH_GAP = 24, 12 -- px above the first paragraph, and between the two
    local noteRow = AddRow(14)
    local needs = Text(noteRow, "GameFontHighlightSmall", NOTE_GRAY, NOTE_GRAY, NOTE_GRAY)
    needs:SetText("The marker comes on when the unit is attacking your pet or someone else in your party, and you're "
        .. "behind it, facing it and in melee range. It only works outdoors, not in dungeons or raids, for rogues who "
        .. "know Backstab, Ambush or Garrote, and druids who know Shred, Ravage or Pounce.")
    local guess = Text(noteRow, "GameFontHighlightSmall", NOTE_GRAY, NOTE_GRAY, NOTE_GRAY)
    guess:SetText("The game doesn't say which way a unit faces, so NOH guesses. It can be wrong near the unit's sides.")
    -- While something it needs is missing, what that is, in the warning red. Last on the tab, so nothing moves for it.
    local missing = Text(noteRow, "GameFontHighlightSmall", ns.WARNING_RED[1], ns.WARNING_RED[2], ns.WARNING_RED[3])
    noteRow.OnWidth = function(width)
        needs:SetPoint("TOPLEFT", 0, -NOTE_GAP)
        needs:SetWidth(width)
        local top = NOTE_GAP + needs:GetStringHeight() + PARAGRAPH_GAP
        guess:SetPoint("TOPLEFT", 0, -top)
        guess:SetWidth(width)
        top = top + guess:GetStringHeight()
        if missing:IsShown() then
            missing:SetPoint("TOPLEFT", 0, -top - PARAGRAPH_GAP)
            missing:SetWidth(width)
            top = top + PARAGRAPH_GAP + missing:GetStringHeight()
        end
        noteRow:SetHeight(top + 8)
    end
    local SetNeedsEnabled, SetGuessEnabled = Greyable(needs), Greyable(guess)
    refreshers[#refreshers + 1] = function() -- before OnWidth, which makes room for the warning
        SetNeedsEnabled(PageEnabled())
        SetGuessEnabled(PageEnabled())
        local problem = ns.HitThatProblem()
        missing:SetText(problem or "")
        missing:SetShown(problem ~= nil)
    end
end

function ns.CreateOptions()
    local db = ns.db

    panel = CreateFrame("Frame")
    panel.OnCommit = function() end
    panel.OnDefault = function() end
    panel.OnRefresh = function() RefreshPage() end

    -- The top stays put (the On checkbox with the title, the description and the modifier
    -- keys); the boxes under it scroll, above the version at the bottom.
    -- The page itself, so it can move between the Options window and the pop-out window.
    page = CreateFrame("Frame", nil, panel)
    page:SetAllPoints()
    fixed = CreateFrame("Frame", nil, page)
    fixed:SetPoint("TOPLEFT", 4, -8)
    -- As far from the right edge as the boxes are from the left (4 + PAGE_LEFT), now that no scroll bar
    -- needs room there.
    fixed:SetPoint("TOPRIGHT", -PAGE_LEFT, -8)
    fixed:SetHeight(100)

    -- The tab content area (placed by RefreshPage, styled like the boxes on first open), with the
    -- scrolling area inside it: PANEL_PAD in from the sides, and reaching its top and bottom edges,
    -- where the padding is part of what scrolls, so the sections scroll under
    -- them. Each tab scrolls on its own, under the tabs. The mouse wheel over the sides scrolls it too.
    tabs.panel = CreateFrame("Frame", nil, page)
    tabs.panel:SetFrameLevel(page:GetFrameLevel())
    -- The Favorites panel under it (RefreshPage places it; hidden while nothing is starred).
    tabs.favorites = CreateFrame("Frame", nil, page)
    tabs.favorites:SetFrameLevel(page:GetFrameLevel())
    tabs.favorites:Hide()
    scroll = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", tabs.panel, "TOPLEFT", tabs.PANEL_PAD, -tabs.EDGE)
    scroll:SetPoint("BOTTOMRIGHT", tabs.panel, "BOTTOMRIGHT", -tabs.PANEL_PAD, tabs.EDGE)
    tabs.panel:EnableMouseWheel(true)
    tabs.panel:SetScript("OnMouseWheel", function(_, delta)
        local wheel = scroll:GetScript("OnMouseWheel")
        if wheel then wheel(scroll, delta) end
    end)
    -- The scroll bar is left exactly as the template makes it: changing the scroll frame once
    -- lost the boxes. (It was made invisible and unclickable while the page fit without
    -- scrolling; the Glow box made it taller.)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH + 24, 400)
    scroll:SetScrollChild(content)
    HideScrollBar()

    -- The shadows inside the tab content area's top and bottom edges (where the scrolling area
    -- ends), across its whole inside, over the sections: the top one while there's more above to
    -- scroll back to, the bottom one while there's more below. Darkest at the edge, under its middle.
    local shadowHolder = CreateFrame("Frame", nil, page)
    shadowHolder:SetAllPoints(tabs.panel)
    shadowHolder:SetFrameLevel(scroll:GetFrameLevel() + 10)
    tabs.shadows = {}
    for _, edge in ipairs({ "TOP", "BOTTOM" }) do
        local inward = edge == "TOP" and -1 or 1 -- which way the rows go from the edge
        local y = inward * tabs.EDGE
        local shadow = CreateFrame("Frame", nil, shadowHolder)
        shadow:SetPoint(edge .. "LEFT", tabs.panel, edge .. "LEFT", BOX_BG_INSET, y)
        shadow:SetPoint(edge .. "RIGHT", tabs.panel, edge .. "RIGHT", -BOX_BG_INSET, y)
        shadow:SetHeight(tabs.SHADOW.rows)
        shadow:Hide()
        for k = 0, tabs.SHADOW.rows - 1 do
            local alpha = tabs.SHADOW.alpha * (1 - k / tabs.SHADOW.rows) ^ 1.5
            local fade = tabs.SHADOW.taper + k * tabs.SHADOW.taperStep -- px over which each end fades in
            local left = shadow:CreateTexture(nil, "ARTWORK")
            left:SetTexture("Interface\\Buttons\\WHITE8X8")
            left:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, alpha))
            left:SetPoint(edge .. "LEFT", shadow, edge .. "LEFT", 0, inward * k)
            left:SetSize(fade, 1)
            local right = shadow:CreateTexture(nil, "ARTWORK")
            right:SetTexture("Interface\\Buttons\\WHITE8X8")
            right:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, alpha), CreateColor(0, 0, 0, 0))
            right:SetPoint(edge .. "RIGHT", shadow, edge .. "RIGHT", 0, inward * k)
            right:SetSize(fade, 1)
            local middle = shadow:CreateTexture(nil, "ARTWORK")
            middle:SetColorTexture(0, 0, 0, alpha)
            middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
            middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
        end
        tabs.shadows[edge] = shadow
    end
    function tabs.UpdateShadows()
        local offset = tonumber(scroll:GetVerticalScroll()) or 0
        local range = tonumber(scroll:GetVerticalScrollRange()) or 0
        tabs.shadows.TOP:SetShown(offset > 0.5)
        tabs.shadows.BOTTOM:SetShown(range - offset > 0.5)
    end
    scroll:HookScript("OnVerticalScroll", tabs.UpdateShadows)
    scroll:HookScript("OnScrollRangeChanged", tabs.UpdateShadows)
    -- The scroll frame keeps its own idea of where its contents are and how far they reach, and
    -- doesn't always notice when that changes: the contents then go blank (scrolled past their end,
    -- or not drawn at all) or stay on screen where they were while the window moves. Remeasure tells it again and keeps the offset within the new range.
    -- RefreshPage calls it after every layout, the page's OnUpdate whenever the page has moved,
    -- and the tabs and OnShow once more on the next frame.
    function tabs.Remeasure()
        scroll:UpdateScrollChildRect()
        ScrollTo(tonumber(scroll:GetVerticalScroll()) or 0)
        tabs.UpdateShadows()
    end
    function tabs.RemeasureSoon() C_Timer.After(0, tabs.Remeasure) end

    -- The on/off switch is a checkbox with the title as its label, so it can't be missed:
    -- clicking either toggles it. It depends on nothing else: no other add-on, no game setting.
    local on = InlineToggle(fixed, "Nameplates on Hover (NOH)",
        function() return db.enabled end,
        function(enabled) ns.SetEnabled(enabled) end,
        false, "GameFontHighlightHuge")
    on:SetPoint("TOPLEFT", PAGE_LEFT + tabs.HEADER_SHIFT, -8) -- the description and notes follow it
    local title = on.text
    title:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) -- the page's main title, in NOH's gold
    -- The game's "huge" font at its own size (it was 2 points smaller).
    local TITLE_SIZE_CHANGE = 0
    local fontFile, fontSize, fontFlags = title:GetFont()
    if fontFile and fontSize then title:SetFont(fontFile, fontSize + TITLE_SIZE_CHANGE, fontFlags) end
    -- Popped out, 1 point smaller: set in the layout, which knows where the page is.
    local TITLE_POPOUT_CHANGE = -1
    local function TitleFont(popout)
        if fontFile and fontSize then
            title:SetFont(fontFile, fontSize + TITLE_SIZE_CHANGE + (popout and TITLE_POPOUT_CHANGE or 0), fontFlags)
        end
    end
    -- A bigger checkbox than usual, to the left of the title, with the bottom of the box drawn
    -- in it level with the title's baseline. The art leaves empty space under the box, so the
    -- checkbox reaches below the title; ON_DROP is how far, judged in game (17 was about 8 px
    -- too low; 1 was about 16 px too high).
    local ON_SIZE = 36
    local ON_DROP = 9
    local ON_GAP = 6 -- between the checkbox and the title
    -- Hidden for now: the title, description and modifier row then sit flush with the boxes,
    -- and the title no longer toggles anything. /noh on and /noh off still work.
    local SHOW_ON = false
    local indent = SHOW_ON and ON_SIZE + ON_GAP or 0
    title:ClearAllPoints()
    title:SetPoint("TOPLEFT", on, "TOPLEFT", indent, 0)
    on.box:SetSize(ON_SIZE, ON_SIZE)
    on.box:ClearAllPoints()
    on.box:SetPoint("BOTTOMLEFT", title, "BOTTOMLEFT", -(ON_SIZE + ON_GAP), -ON_DROP)
    if not SHOW_ON then
        on.box:Hide()
        on:EnableMouse(false)
    end
    -- The toggle is as tall as the title; the checkbox hangs out of it and is clickable itself.
    on:SetSize(indent + title:GetStringWidth(), title:GetStringHeight())

    -- Bottom left, in line with the title.
    local version = page:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    version:SetPoint("LEFT", page, "BOTTOMLEFT", 16 + tabs.HEADER_SHIFT, FOOTER_BOTTOM + BUTTON_HEIGHT / 2)
    version:SetText("v" .. ns.VERSION)

    -- The description, 1 point smaller than the game's normal font (DESC_SIZE_CHANGE; it was 2).
    -- While ForeverUI shows its
    -- tooltips at the cursor (Core.lua then hides them for units in the world), it goes on to say
    -- so, in the tooltips' blue, on a line of its own.
    local DESCRIPTION = "Hover over a unit to reveal its nameplate at your cursor (ForeverUI compatible)."
    local LOCKED_NOTE = "Settings can't be changed in combat. They'll be back as soon as it ends."
    local FOREVERUI_NOTE = "ForeverUI is currently set to show tooltips at the cursor, so its "
        .. "tooltips for units in the world are hidden while NOH is on."
    local description = Text(fixed, "GameFontHighlight", 0.8, 0.8, 0.8)
    local DESC_SIZE_CHANGE = -1
    local descFile, descSize, descFlags = description:GetFont()
    if descFile and descSize then
        description:SetFont(descFile, descSize + DESC_SIZE_CHANGE, descFlags)
        description:SetSpacing((descSize + DESC_SIZE_CHANGE) * (LINE_HEIGHT - 1))
    end
    description:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8) -- in line with the title text
    description:SetText(DESCRIPTION)
    refreshers[#refreshers + 1] = function()
        -- The ForeverUI note only while NOH is working: stepping aside, it leaves ForeverUI's tooltips alone.
        description:SetText((ns.ForeverUITooltipAtCursor() and not ns.SteppingAside())
            and (DESCRIPTION .. "\n" .. BLUE_CODE .. FOREVERUI_NOTE .. "|r") or DESCRIPTION)
    end
    -- The page's errors and warnings (until then a block of red lines above
    -- the title, which moved the page): a yellow warning icon (a red NO symbol while NOH is off) just after the title while there is any, its
    -- tooltip listing them all. Settings locked in combat, in red; then, in the warning red, NOH turned off,
    -- stepping aside in an Ignored place or the game at its nameplate limit.
    -- Nothing on the page moves for it.
    local warning = ns.NewWarningIcon(fixed, 18)
    refreshers[#refreshers + 1] = function()
        local lines = {}
        local function Add(text, colorCode)
            lines[#lines + 1] = colorCode .. text .. "|r"
        end
        if Locked() then Add(LOCKED_NOTE, "|cffff2020") end
        local text = ns.SteppingAsideText() or ns.CROWD.Note()
        if text then Add(text, ns.WARNING_RED_CODE) end
        ns.pageWarnings = #lines > 1 and ns.Bullets(lines) or lines[1]
        for _, icon in ipairs(ns.warningIcons) do icon.Update() end
    end
    header = { description = description, on = on, indent = indent, conflict = AddConflictNotice(), warning = warning,
        TitleFont = TitleFont }

    -- Top right: Pop Out moves the settings into their own window (and closes Options); in that
    -- window it reads Dock and moves them back. RefreshPage places it and sets its text.
    local popButton = RedButton(fixed)
    popButton:SetSize(POP_BUTTON_WIDTH, BUTTON_HEIGHT)
    popButton:SetText("Pop Out")
    popButton:SetScript("OnClick", function()
        HideTooltip()
        ns.SetPopout(not db.popout)
    end)
    -- What popping out is for: a window you can move and resize, to keep beside the game.
    popButton:SetScript("OnEnter", function(self)
        if db.popout then
            ShowTooltip(self, "Dock", "Put the settings back on their page in the Options window.")
        else
            ShowTooltip(self, "Pop Out", "Open the settings in a window of their own. You can "
                .. "move and resize it, so it's easier to see how changes impact what you see.")
        end
    end)
    popButton:SetScript("OnLeave", HideTooltip)
    header.popButton = popButton

    -- Bottom right, where they stay put while the boxes scroll; from right to left. The secondary
    -- (desaturated red) buttons, like the Testers box's.
    header.footer = {}
    -- tooltip: what it does. None while it's disabled (in combat): the game sends no
    -- OnEnter to a disabled button.
    local function AddFooterButton(label, onClick, tooltip)
        local button = RedButton(page, true) -- secondary; its fonts are set there
        button:SetText(label)
        button:SetWidth(math.ceil(button:GetFontString():GetStringWidth() + 24)) -- whole pixels, as below
        button:SetScript("OnClick", onClick)
        button:SetScript("OnEnter", function(self) ShowTooltip(self, label, tooltip) end)
        button:SetScript("OnLeave", HideTooltip)
        header.footer[#header.footer + 1] = button
    end
    -- Seen left to right: Restore Previous, Defaults, Reload, Game Options.
    AddFooterButton("Game Options", function() HideTooltip() ns.OpenGameSettings() end,
        "Opens the game's own nameplate options. If these settings are popped out, their window moves beside the game's.")
    -- The same as typing /reload. Nothing else in the click, or the game refuses.
    AddFooterButton("Reload", function() ReloadUI() end, -- nothing else in this click: the game refuses to reload then
        "Reloads the game's interface, like typing /reload.")
    AddFooterButton("Defaults", function() HideTooltip() ns.AskToReset() end,
        "Puts every NOH setting back to how it was when you installed it, and reloads. It asks first.")
    -- Restore Previous, left of Defaults.
    -- Nothing but the reload in its click, not even hiding the tooltip.
    AddFooterButton("Restore Previous", function() ns.RestorePrevious() end,
        "Puts back the settings you had before you last clicked Defaults, and reloads. Click it again to undo.")
    header.restoreButton = header.footer[#header.footer]
    -- Shown only while there's something to restore. That changes only with a reload.
    header.restoreButton:SetShown(type(ns.db.restorePoint) == "table")

    -- Shows or hides the minimap button: at the right end of the tabs' row (it was in the
    -- bottom bar), placed with them in the layout. It stays clickable while NOH is off: the minimap button is
    -- one way to turn NOH back on.
    local minimapToggle = InlineToggle(fixed, "Minimap Button",
        function() return not db.minimap.hide end,
        function(on)
            db.minimap.hide = not on
            ns.RefreshMinimapButton()
        end, false, GOLD_FONT)
    header.minimapToggle = minimapToggle

    -- The tabs, in the game's own look (it may change). Switching tabs starts
    -- the new one at its top.
    tabs.bar = CreateFrame("Frame", nil, fixed)
    -- The tab content area: a box behind the scrolling area (styled like the boxes on first open),
    -- under the scrolling boxes, with the tabs over its top edge.
    tabs.bar:SetFrameLevel(tabs.panel:GetFrameLevel() + 20)
    -- The Glow tab's sparkle icon (the Groups rows' star cluster), just before its word and in line with it
    -- (it was after it, and before that before the Group Focus Glow title, now Group Nameplate Glow), always in the
    -- tab text's colour: gold on the chosen tab, grey on the others. A copy of each star added on top (BOOST)
    -- makes it as bright as the text, which a tint alone can't. The tab is widened by the icon and its text
    -- moved right by half that (tabs.TextShift), so the two are centred together.
    -- The icon sits GLOW_ICON_GAP screen pixels before the word itself, measured from the
    -- word's own width: the tab's text frame is wider than the word, so its edge couldn't be the anchor (the
    -- icon showed far out to the left).
    tabs.GLOW_ICON_SCALE = 0.6
    tabs.GLOW_ICON_GAP = 6 -- screen pixels
    -- The icon's width and the gap, in the tab's units.
    function tabs.GlowIconRoom(tab)
        local px = ns.PixelSize and ns.PixelSize(tab) or 0.7
        return 24 * tabs.GLOW_ICON_SCALE + tabs.GLOW_ICON_GAP * px
    end
    -- Screen pixels the whole unit moves left of true centre, to look centred: the star
    -- art has empty space at its left, so the unit looked to sit right of centre.
    tabs.GLOW_OPTICAL_SHIFT = 3
    function tabs.TextShift(tab)
        if tab ~= tabs.glowTab then return 0 end
        local px = ns.PixelSize and ns.PixelSize(tab) or 0.7
        return tabs.GlowIconRoom(tab) / 2 - tabs.GLOW_OPTICAL_SHIFT * px
    end
    -- Puts the icon just before the word, wherever the word is now.
    function tabs.PlaceGlowIcon()
        local tab = tabs.glowTab
        if not (tab and tab.glowIcon) then return end
        local px = ns.PixelSize and ns.PixelSize(tab) or 0.7
        local wordLeft = -(tab.Text:GetStringWidth() or 0) / 2 -- from the middle of the text frame
        tab.glowIcon:ClearAllPoints()
        tab.glowIcon:SetPoint("RIGHT", tab.Text, "CENTER", (wordLeft - tabs.GLOW_ICON_GAP * px) / tabs.GLOW_ICON_SCALE, 1)
    end
    function tabs.AddGlowIcon(tab)
        local BOOST = 0.45
        local icon = CreateFrame("Frame", nil, tab)
        icon:SetSize(24, 22)
        icon:SetScale(tabs.GLOW_ICON_SCALE)
        tab.glowIcon = icon -- placed by tabs.PlaceGlowIcon
        local stars, shine = {}, {}
        for _, s in ipairs(STARS) do
            stars[#stars + 1] = Star(icon, s[1], s[2], s[3])
            local copy = Star(icon, s[1], s[2], s[3], "OVERLAY")
            copy:SetBlendMode("ADD")
            shine[#shine + 1] = copy
        end
        refreshers[#refreshers + 1] = function()
            local color = tabs.Selected() == "glow" and GOLD or tabs.UNCHOSEN_TEXT
            for _, star in ipairs(stars) do star:SetVertexColor(color[1], color[2], color[3]) end
            for _, copy in ipairs(shine) do copy:SetVertexColor(color[1], color[2], color[3], BOOST) end
        end
        tabs.glowTab = tab
    end
    local tabX = 0
    for _, info in ipairs(tabs.list) do
        if tabs.Available(info) then
            local tab = CreateFrame("Button", nil, tabs.bar, "PanelTopTabButtonTemplate")
            tab:SetText(info.label)
            tab:SetPushedTextOffset(0, 0) -- its text doesn't move while pressed
            PanelTemplates_TabResize(tab, info.key == "glow" and tabs.GlowIconRoom(tab) or 0)
            if info.key == "glow" then tabs.AddGlowIcon(tab) end
            tab:SetPoint("BOTTOMLEFT", tabs.bar, "BOTTOMLEFT", tabX, 0)
            -- No glow on hover (while the design is worked out).
            for _, key in ipairs({ "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
                local art = rawget(tab, key)
                if art then art:SetAlpha(0) end
            end
            tabX = tabX + tab:GetWidth() + tabs.GAP
            tab:SetScript("OnClick", function()
                HideTooltip()
                -- Each tab keeps its own place (this session only).
                tabs.offsets[tabs.Selected()] = tonumber(scroll:GetVerticalScroll()) or 0
                db.settingsTab = info.key
                RefreshPage()
                local offset = tabs.offsets[info.key] or 0
                ScrollTo(offset)
                C_Timer.After(0, function() -- once the new range is known
                    scroll:UpdateScrollChildRect()
                    ScrollTo(offset)
                    tabs.UpdateShadows()
                    if tabs.ShowChosenGlow then tabs.ShowChosenGlow() end
                end)
            end)
            tabs.buttons[info.key] = tab
        end
    end
    tabs.rowWidth = tabX - tabs.GAP -- for the Minimap Button checkbox at the row's right end
    refreshers[#refreshers + 1] = function()
        local selected = tabs.Selected()
        -- The unchosen first, as the game draws them; one of them gives the gap between the top of its
        -- art and the top of its text.
        local gap
        for key, tab in pairs(tabs.buttons) do
            if key ~= selected then
                tab.Text:ClearAllPoints() -- drops the chosen look's anchor, below
                PanelTemplates_DeselectTab(tab)
                local point, relativeTo, relativePoint, x, y = tab.Text:GetPoint(1)
                if point and tabs.TextShift(tab) ~= 0 then
                    tab.Text:SetPoint(point, relativeTo, relativePoint, (x or 0) + tabs.TextShift(tab), y or 0)
                end
                -- Unchosen: greyed, art and text, and the art fainter so its shading is softer.
                tabs.fonts[tab] = tabs.fonts[tab] or tab:GetNormalFontObject()
                local grey = ColorFont(tabs.fonts[tab], tabs.UNCHOSEN_TEXT)
                if grey then tab:SetNormalFontObject(grey) end
                tab.Text:SetTextColor(unpack(tabs.UNCHOSEN_TEXT)) -- not left gold from when it was chosen
                for _, part in ipairs({ "Left", "Middle", "Right" }) do
                    local art = rawget(tab, part)
                    if art then
                        art:SetDesaturated(true)
                        art:SetAlpha(tabs.UNCHOSEN_ART_ALPHA)
                    end
                end
                for part, height in pairs(tab.plainHeights or {}) do
                    local art = rawget(tab, part)
                    if art then art:SetHeight(height) end
                end
                local artTop, textTop = tab.Middle:GetTop(), tab.Text:GetTop()
                if artTop and textTop then gap = artTop - textTop end
            end
        end
        -- Chosen: as tall as the game's chosen tab, with gold text: the unchosen tabs' plain art, stretched
        -- to the chosen art's height, with a very faint gold version of the game's chosen glow over it 
        -- (it had none for a while), and its text as far below the top of that art as on the
        -- others.
        local tab = tabs.buttons[selected]
        if tab then
            PanelTemplates_SelectTab(tab)
            -- Its own art, in colour, and its text in NOH's gold.
            tabs.fonts[tab] = tabs.fonts[tab] or tab:GetNormalFontObject()
            local gold = GoldFont(tabs.fonts[tab])
            -- The game's chosen tab is a disabled button, drawn in its disabled font (white): gold too, the
            -- title's colour.
            if gold then
                tab:SetNormalFontObject(gold)
                tab:SetDisabledFontObject(gold)
            end
            tab.Text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            for _, part in ipairs({ "Left", "Middle", "Right" }) do
                local art, glow = rawget(tab, part), rawget(tab, part .. "Active")
                if art and glow then
                    tab.plainHeights = tab.plainHeights or {}
                    tab.plainHeights[part] = tab.plainHeights[part] or art:GetHeight()
                    art:SetHeight(glow:GetHeight())
                    art:SetDesaturated(false)
                    art:SetAlpha(1)
                    art:Show()
                    -- The game's glow over it, greyed so it takes NOH's gold, and faint.
                    glow:SetDesaturated(true)
                    glow:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
                    glow:SetAlpha(tabs.CHOSEN_GLOW_ALPHA)
                    glow:Show()
                end
            end
            -- Centred on the tab itself, like the others' text: its art's middle piece sits off centre
            -- (the game's left and right pieces stick out by different amounts), so it can't be the anchor
            -- across, only the measure down.
            local artTop, tabTop = tab.Middle:GetTop(), tab:GetTop()
            if gap and artTop and tabTop then
                tab.Text:ClearAllPoints()
                tab.Text:SetPoint("TOP", tab, "TOP", tabs.TextShift(tab), artTop - tabTop - gap - tabs.CHOSEN_TEXT_DROP)
            end
        end
        tabs.PlaceGlowIcon()
    end

    -- Hover: unit types first, in two columns: friendly and neutral on the left, enemies on the right.
    tabs.building = "hover"
    StartBox()
    AddHeader("Reveal For", "Nameplates of the checked units stay hidden until you hover over or select the unit.")
    local TypeColumn = AddColumns()
    -- A ticked type whose nameplates are off in the game gets a red asterisk, and its tooltip says why
    -- hovering it shows nothing.
    local function TypeBlocked(key) return db.categories[key] and ns.TypeIsOff(key) end
    for _, info in ipairs(ns.CATEGORIES) do
        TypeColumn(info.key:find("^enemy") and 2 or 1)
        local row = AddCheckbox(info.label, nil,
            function() return db.categories[info.key] end,
            function(on) ns.SetType(info.key, on) end, nil,
            function()
                if not TypeBlocked(info.key) then return nil end
                return ns.WARNING_RED_CODE .. "*|r Their nameplates are turned off in the game's Options > "
                    .. "Nameplates, so hovering them shows nothing" .. ns.HoverExceptions(info.key)
                    .. ". Turn them on there, or untick and tick "
                    .. "this to have NOH turn them on."
            end)
        refreshers[#refreshers + 1] = function()
            row.text:SetText(info.label .. (TypeBlocked(info.key) and (" " .. ns.WARNING_RED_CODE .. "*|r") or ""))
        end
        AddCombatToggle(row, info)
    end
    TypeColumn(nil)

    -- Ignored In and Modifier Keys side by side under the unit types, a separator between them, so the whole
    -- tab fits without scrolling: Ignored In on the left, as people come back
    -- to it more; stacked, in that order, in a narrow window.
    StartBox()
    AddDivider()
    local BandColumn, band = AddColumns()
    band.separator = band:CreateTexture(nil, "ARTWORK")
    band.separator:SetColorTexture(0.3, 0.3, 0.32, 0.5) -- the dividers' soft grey, as the Groups separator
    BandColumn(1)
    local ignored = {}
    for _, info in ipairs({ { "Raids", "disableInRaid" }, { "Dungeons", "disableInDungeon" },
        { "Cities", "disableInCity" } }) do
        ignored[#ignored + 1] = { info[1], function() return db[info[2]] end, function(on) db[info[2]] = on end }
    end
    AddToggleSection("Ignored In", "If NOH is distracting or doesn't work well in these places, set it to ignore them.",
        ignored)
    BandColumn(2)
    local keys = {}
    for _, info in ipairs(ns.MODIFIERS) do
        keys[#keys + 1] = { info.label, function() return db.modifiers[info.key] end,
            function(on) db.modifiers[info.key] = on end }
    end
    AddToggleSection("Modifier Keys", "Hovering shows a nameplate only while every ticked key is held.", keys)
    BandColumn(nil)

    -- Groups. These add to the unit types: a ticked group shows even if its type is unticked.
    tabs.building = "groups"
    StartBox()
    AddHeader("Groups", "Members of selected groups get a nameplate on hover, whatever their unit type.")
    -- The groups side by side, each with its glow's stars just after its name, left to right from the
    -- left edge at their own widths, wrapping onto another line when the box is too narrow.
    local groupRow, groupItems = AddRow(28), {}
    local GROUP_LINE = 28 -- px: a line's height
    for _, info in ipairs(ns.RELATIONSHIPS) do
        local item = CreateFrame("Frame", nil, groupRow)
        local toggle = InlineToggle(item, info.label,
            function() return db.relationships[info.key] end,
            function(on) ns.SetGroup(info.key, on) end)
        toggle:SetPoint("TOPLEFT", item, "TOPLEFT", 0, 0) -- as a checkbox row: the glow stars beside it don't move it
        -- The stars at the right end of the item, as the combat icons are in Reveal For's rows.
        if info.sparkle then AddSparkleToggle(item, info) end
        item:SetSize(toggle:GetWidth(), GROUP_LINE)
        item.toggle, item.npc = toggle, info.npc
        groupItems[#groupItems + 1] = item
    end
    -- Two columns, like Reveal For's rows: the groups of people (friendly units) on the left, of NPCs (enemies)
    -- on the right, one under the other; in a narrow window one column, the left's first 
    -- (for a while they were side by side, a fixed gap apart).
    -- A separator between the two columns: a line down the middle of the gap
    -- between them, or across, between the two lists, in one column. The dividers' soft grey.
    local separator = groupRow:CreateTexture(nil, "ARTWORK")
    separator:SetColorTexture(0.3, 0.3, 0.32, 0.5)
    local SEPARATOR_ROOM = 6 -- px above and below the line in one column
    groupRow.OnWidth = function(width)
        local two = width >= TWO_COLUMNS_MIN
        local columnWidth = two and (width - COLUMN_GAP) / 2 or width
        local heights = { 0, 0 }
        for pass = 1, 2 do -- the left column's first, so one column lists them in that order
            if pass == 2 and not two then
                separator:ClearAllPoints()
                separator:SetPoint("TOPLEFT", groupRow, "TOPLEFT", 0, -(heights[1] + SEPARATOR_ROOM))
                separator:SetPoint("TOPRIGHT", groupRow, "TOPRIGHT", 0, -(heights[1] + SEPARATOR_ROOM))
                separator:SetHeight(1)
                heights[1] = heights[1] + 2 * SEPARATOR_ROOM + 1
            end
            for _, item in ipairs(groupItems) do
                if (item.npc and 2 or 1) == pass then
                    local column = two and pass or 1
                    item:ClearAllPoints()
                    item:SetPoint("TOPLEFT", groupRow, "TOPLEFT", column == 2 and columnWidth + COLUMN_GAP or 0,
                        -heights[column])
                    item:SetWidth(columnWidth)
                    heights[column] = heights[column] + GROUP_LINE
                end
            end
        end
        local height = math.max(heights[1], heights[2])
        groupRow:SetHeight(height)
        if two then
            separator:ClearAllPoints()
            separator:SetPoint("TOP", groupRow, "TOPLEFT", columnWidth + COLUMN_GAP / 2, 0)
            separator:SetSize(1, height)
        end
    end
    refreshers[#refreshers + 1] = function()
        for _, item in ipairs(groupItems) do item.toggle.SetToggleEnabled(PageEnabled()) end
    end
    -- Focus: the groups' options, a section of its own under a divider, side by
    -- side: two columns, one under the other in a narrow window.
    StartBox()
    AddDivider()
    AddHeader("Group Options", "Change how the nameplates of your selected groups show.")
    local GroupOption = AddColumns()
    GroupOption(1)
    -- Greyed out while no group is ticked.
    AddConflictWarning(AddCheckbox("Always On and Hide Others", nil,
        function() return db.alwaysOn end,
        ns.SetAlwaysOn,
        nil, "Don't want to hover to see your groups? Enable this to always show their nameplates and hide "
            .. "those of other friendly players.",
        ns.AnyGroupTicked))
    GroupOption(2)
    AddCheckbox("Show Your Guild's Name", nil,
        function() return db.guildName end,
        function(on)
            db.guildName = on
            ns.MarkPlates()
        end,
        nil, "Puts your guild's name under the nameplates of its members.")
    GroupOption(nil)

    -- Glow: every look. (The favorites are under the tabs, whichever is open.)
    AddFavoritesBox()
    tabs.building = "glow"

    -- The look of the group sparkles: how fast they go round, and which style.
    StartBox()
    do
        local header = AddHeader("Group Nameplate Glow", "Selected groups can also be highlighted with a glow.", GlowEnabled)
        -- The kind being changed, at the right end of the title's line: the title's size, white, gold while
        -- hovered. Clicking it goes on to the next kind. Unlike a click in Manage Group Glows it doesn't scroll
        -- to the chosen look, so the name stays under the mouse for the next click.
        local kind = Text(header, "GameFontHighlight")
        local fontFile, fontSize, fontFlags = header.text:GetFont()
        if fontFile and fontSize then kind:SetFont(fontFile, fontSize, fontFlags) end
        kind:SetPoint("BOTTOMRIGHT", 0, select(5, header.text:GetPoint(1)) or 0) -- level with the title
        local SetKindEnabled = Greyable(kind)
        local button = CreateFrame("Button", nil, header)
        button:SetAllPoints(kind)
        button:SetHitRectInsets(-8, -8, -6, -6) -- easier to hit than the word alone
        local hovered = false
        local function Paint()
            SetKindEnabled(GlowEnabled())
            if hovered and GlowEnabled() then kind:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) end
        end
        button:SetScript("OnEnter", function() hovered = true; Paint() end)
        button:SetScript("OnLeave", function() hovered = false; Paint() end)
        button:SetScript("OnHide", function() hovered = false end)
        button:SetScript("OnClick", function()
            if not GlowEnabled() then return end
            ns.NextPreviewUnit()
            RefreshPage()
        end)
        refreshers[#refreshers + 1] = function()
            for _, unit in ipairs(ns.PREVIEW_UNITS) do
                if unit.key == ns.PreviewUnit() then kind:SetText(unit.label) end
            end
            Paint()
        end
    end
    AddStylePicker()

    tabs.building = "experimental"
    tabs.AddHitThat()

    tabs.building = "about"
    tabs.AddAbout()

    -- Only for testers (ns.IsTesterBuild): a problem report and Test Alone.
    tabs.building = "testers"
    if ns.IsTesterBuild() then AddTestersBox() end
    tabs.building = nil

    -- Styled on first open, when the Options window (and its category list) exists.
    page:SetScript("OnShow", function()
        for _, box in ipairs(boxes) do
            if not box.plain and not box.section then StyleBox(box.frame) end
        end
        StyleBox(tabs.panel, true)
        if not CURRENT_GLOWS_PLAIN then StyleBox(tabs.favorites, true) end
        RefreshPage()
        tabs.RemeasureSoon()
        -- Opened on the Glow tab: the chosen look in view, once laid out.
        C_Timer.After(0, function()
            scroll:UpdateScrollChildRect()
            if tabs.ShowChosenGlow then tabs.ShowChosenGlow() end
        end)
    end)
    -- Re-fit when the Options window (or the pop-out) changes size, or the scrolling area does (the
    -- Favorites panel under it coming or going). RefreshPage remeasures the scroll frame; when the page
    -- is hidden it doesn't lay out, so remeasure here too. (This replaced an earlier HookScript that
    -- did the remeasuring: SetScript drops hooks, so that one never ran.)
    scroll:SetScript("OnSizeChanged", function()
        RefreshPage()
        tabs.Remeasure()
    end)
    -- The page's width is measured on the fixed top (the scrolling area follows the tab content area,
    -- which RefreshPage sizes), so a change in its width re-fits the page; its height is RefreshPage's own.
    fixed:SetScript("OnSizeChanged", function(_, fixedWidth)
        if fixedWidth == tabs.fixedWidth then return end
        tabs.fixedWidth = fixedWidth
        RefreshPage()
    end)
    -- ForeverUI's tooltip setting can change while this page is open (its own window sits
    -- beside the Options window), so check it a few times a second while the page shows, and
    -- add or remove the note when it changes. OnUpdate only runs while the page is visible.
    local tooltipAtCursor, sinceCheck = nil, 0
    -- Closing the Options window (or moving to another page) takes NOH's tooltip with it: it's
    -- parented to UIParent, so it would otherwise stay on screen.
    page:SetScript("OnHide", HideTooltip)
    local fuiPlatesOn = nil
    local conflicts = nil
    local lastLeft, lastTop
    page:SetScript("OnUpdate", function(_, elapsed)
        -- The page moved (a window dragged, or the page moved between windows): the scroll frame is
        -- told where its contents are now, every frame while it moves, so they go with it.
        local left, top = scroll:GetLeft(), scroll:GetTop()
        if left ~= lastLeft or top ~= lastTop then
            lastLeft, lastTop = left, top
            scroll:UpdateScrollChildRect()
        end
        sinceCheck = sinceCheck + elapsed
        if sinceCheck < 0.25 then return end
        sinceCheck = 0
        local now = ns.ForeverUITooltipAtCursor()
        -- ForeverUI's nameplates switched on or off: the previews change look.
        local fuiPlates = ns.ForeverUIPlatesOn()
        -- The game's nameplate settings changed: the Groups warning.
        local conflictsNow = table.concat(ns.Conflicts(), ",") .. #ns.Conflicts(true)
            .. tostring(ns.SteppingAside()) -- NOH stepping aside or back: the line under the description
            .. tostring(ns.HitThatProblem()) -- the warning at the end of I'd Hit That's section
        if now ~= tooltipAtCursor or fuiPlates ~= fuiPlatesOn or conflictsNow ~= conflicts then
            tooltipAtCursor, fuiPlatesOn, conflicts = now, fuiPlates, conflictsNow
            RefreshPage()
        end
    end)


    -- While the settings are popped out, the Options page keeps only the title and description,
    -- with a button under them that opens the window (and closes Options).
    docked = CreateFrame("Frame", nil, panel)
    docked:SetAllPoints()
    docked:Hide()
    local dockedTitle = docked:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
    dockedTitle:SetPoint("TOPLEFT", PAGE_LEFT + 4, -16)
    if fontFile and fontSize then dockedTitle:SetFont(fontFile, fontSize + TITLE_SIZE_CHANGE, fontFlags) end
    dockedTitle:SetText("Nameplates on Hover (NOH)")
    local dockedDescription = Text(docked, "GameFontHighlight", 0.8, 0.8, 0.8)
    dockedDescription:SetPoint("TOPLEFT", dockedTitle, "BOTTOMLEFT", 0, -8)
    dockedDescription:SetWidth(WIDTH)
    if descFile and descSize then dockedDescription:SetFont(descFile, descSize + DESC_SIZE_CHANGE, descFlags) end
    dockedDescription:SetText(DESCRIPTION)
    -- Why the page is nearly empty, and how to bring the settings back here.
    local dockedNote = Text(docked, "GameFontHighlight", 0.8, 0.8, 0.8)
    dockedNote:SetPoint("TOPLEFT", dockedDescription, "BOTTOMLEFT", 0, -14)
    dockedNote:SetWidth(WIDTH)
    dockedNote:SetJustifyH("LEFT")
    dockedNote:SetText("The settings are in their own window right now. You can move and resize it, "
        .. "so it's easier to see how changes impact what you see. To bring the settings back to "
        .. "this page, open the window and click Dock at its top right.")
    local openWindow = RedButton(docked)
    openWindow:SetSize(100, BUTTON_HEIGHT)
    openWindow:SetPoint("TOPLEFT", dockedNote, "BOTTOMLEFT", 0, -10)
    openWindow:SetText("Open")
    openWindow:SetScript("OnClick", function() ns.ShowWindow() end)

    -- In combat the settings are locked: the window closes (and stays closed until it's opened again),
    -- everything on the page is greyed out under a frame that takes the clicks, and Open is disabled.
    local DOCKED_NOTE = dockedNote:GetText()
    local cover = CreateFrame("Frame", nil, page)
    cover:SetAllPoints()
    cover:SetFrameLevel(page:GetFrameLevel() + 500)
    cover:EnableMouse(true)
    cover:Hide()
    local function Lock(locked)
        ns.inCombat = locked
        if locked then
            HideTooltip()
            if ns.resetDialog then ns.resetDialog:Hide() end
            if window then window:Hide() end
        end
        cover:SetShown(locked)
        popButton:SetEnabled(not locked)
        openWindow:SetEnabled(not locked)
        for _, button in ipairs(header.footer) do button:SetEnabled(not locked) end
        dockedNote:SetText(locked and ("|cffff2020" .. LOCKED_NOTE .. "|r") or DOCKED_NOTE)
        RefreshPage()
    end
    local combat = CreateFrame("Frame")
    combat:RegisterEvent("PLAYER_REGEN_DISABLED")
    combat:RegisterEvent("PLAYER_REGEN_ENABLED")
    combat:SetScript("OnEvent", function(_, event) Lock(event == "PLAYER_REGEN_DISABLED") end)
    if InCombatLockdown() then Lock(true) end -- reloaded in combat
    refreshers[#refreshers + 1] = function() minimapToggle.box:SetEnabled(not Locked()) end

    local category = Settings.RegisterCanvasLayoutCategory(panel, "Nameplates on Hover")
    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
    -- Popped out last time: the page starts in its window (hidden until opened).
    if db.popout then ns.SetPopout(true, true) end
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------

-- A standard round minimap button: left-click opens the settings, right-click turns NOH on or
-- off, and dragging moves it round the map's edge. It is a child of the Minimap, so add-ons
-- that gather minimap buttons (ForeverUI's button bar) pick it up; while one holds it, NOH
-- leaves its position alone. /noh minimap shows or hides it.
local minimapButton

-- Opening the Options window this way also brings up the game Menu, which is left behind when
-- Options closes. So when NOH opened Options, and the Menu wasn't already open before, NOH
-- closes the Menu after Options closes. Opening Options any other way is left alone.
local openedByNOH, menuWasOpen, hookedSettings

-- Opens Options at a category, or goes to it if Options is open already.
local function OpenOptions(categoryID)
    local shown = rawget(_G, "SettingsPanel")
    local open = shown and shown:IsShown()
    -- Options already opened by the player: the Menu behind it is theirs too, so it's left alone. If NOH
    -- opened it, what was noted then still holds.
    if not (open and openedByNOH) then
        local gameMenu = rawget(_G, "GameMenuFrame")
        menuWasOpen = open or (gameMenu and gameMenu:IsShown()) or false
    end
    Settings.OpenToCategory(categoryID)
    local settingsPanel = rawget(_G, "SettingsPanel")
    if not settingsPanel then return end
    if not hookedSettings then
        hookedSettings = true
        settingsPanel:HookScript("OnHide", function()
            if not openedByNOH then return end
            openedByNOH = false
            -- A frame later, in case the Menu is shown again only after Options has gone.
            C_Timer.After(0, function()
                local menu = rawget(_G, "GameMenuFrame")
                if not menuWasOpen and menu and menu:IsShown() and not InCombatLockdown() then
                    HideUIPanel(menu)
                end
            end)
        end)
    end
    openedByNOH = settingsPanel:IsShown()
end

-- Moves the pop-out window beside Options, so both can be seen: to the right if it fits there, else to the
-- left. With too little room on either side it goes to the edge of the screen on the roomier one, partly
-- behind Options. Not saved: the window opens where the player last put it. Where it was
-- is kept in window.placeBefore, so ns.PutWindowBack can put it back when Options closes.
local function MoveBesideOptions()
    local options, gap = rawget(_G, "SettingsPanel"), 8
    if not window or not window:IsShown() or not options or not options:IsShown() then return end
    local scale = window:GetEffectiveScale()
    local theirs, screen = options:GetEffectiveScale() / scale, UIParent:GetEffectiveScale() / scale
    local left, right, top = options:GetLeft(), options:GetRight(), options:GetTop()
    if not left or not right or not top then return end
    left, right, top = left * theirs, right * theirs, top * theirs
    local width, edge = window:GetWidth(), UIParent:GetRight() * screen
    local mine = window:GetLeft()
    if mine and (mine >= right or mine + width <= left) then return end -- beside it already
    local x
    if right + gap + width <= edge then
        x = right + gap
    elseif left - gap - width >= 0 then
        x = left - gap - width
    else
        x = edge - right >= left and edge - width or 0
    end
    if not window.placeBefore then window.placeBefore = { window:GetPoint(1) } end
    window:ClearAllPoints()
    window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, top)
end

-- Once Options is closed, puts the pop-out back where it was before MoveBesideOptions, unless the player has
-- dragged it since (that clears window.placeBefore). Asked every frame while the window shows (WatchMenu) and as
-- it's shown (ns.ShowWindow), so it doesn't matter how Options was closed or if the window was hidden then.
function ns.PutWindowBack()
    local place = window and window.placeBefore
    if not place then return end
    local options = rawget(_G, "SettingsPanel")
    if options and options:IsShown() then return end
    window.placeBefore = nil
    window:ClearAllPoints()
    window:SetPoint(place[1], place[2] or UIParent, place[3], place[4], place[5])
end

-- Brings the pop-out to the front of the layer most of the game's windows are in, so clicking another window
-- brings that one in front. While Options is open, of Options' layer, which is above theirs.
function ns.LiftWindow()
    local options = rawget(_G, "SettingsPanel")
    window:SetFrameStrata(options and options:IsShown() and options:GetFrameStrata() or "MEDIUM")
    window:Raise()
end

-- The Game Options button: the game's own Nameplates page. The pop-out window stays open beside it.
function ns.OpenGameSettings()
    local id = Settings.NAMEPLATE_OPTIONS_CATEGORY_ID
    if Locked() or not id then return end
    -- Opening Options closes every window in UISpecialFrames, and the pop-out is in there while it has focus.
    if window then ns.SetWindowFocus(false) end
    OpenOptions(id)
    MoveBesideOptions()
    -- Where there's no room beside Options, Options is on top: its layer is above this one.
    if window then window:SetFrameStrata("MEDIUM") end
end

local function OpenSettings()
    if not ns.settingsCategory then return end
    -- Popped out: /noh and the minimap button open or close the settings window instead.
    if ns.db.popout then
        if window and window:IsShown() then
            window:Hide()
        elseif Locked() then
            ns.Say("settings can't be changed in combat. Open them again when it ends.")
        else
            ns.ShowWindow(true)
        end
        return
    end
    -- Clicked again while NOH's own opening of Options still shows NOH's page: close it, which
    -- closes the Menu too (below).
    local shown = rawget(_G, "SettingsPanel")
    if openedByNOH and shown and shown:IsShown() and panel and panel:IsVisible() then
        if not pcall(HideUIPanel, shown) then shown:Hide() end
        return
    end
    OpenOptions(ns.settingsCategory:GetID())
end

-- Opens the settings where they were before a reload NOH asked for (Test Alone): the pop-out window, or
-- NOH's page in the Options window. Never closes them.
function ns.ReopenSettings()
    if not ns.settingsCategory or Locked() then return end
    if ns.db.popout then
        if not (window and window:IsShown()) then ns.ShowWindow(true) end
        return
    end
    local shown = rawget(_G, "SettingsPanel")
    if not (shown and shown:IsShown() and panel and panel:IsVisible()) then OpenOptions(ns.settingsCategory:GetID()) end
end

---------------------------------------------------------------------------
-- The pop-out window
---------------------------------------------------------------------------

-- The settings in their own window: moved by its top strip, resized from its bottom right
-- corner, closed with its X or Escape. Where it sits and its size are saved (db.window).
local WINDOW_TITLE_HEIGHT = 24
-- px more room at the pop-out's left: its frame's left edge reaches further in than its right, so the
-- tab content area sat closer to it (measured on a screenshot, 2026-12-21: about 17 px left, 22 right).
local POPOUT_LEFT_EXTRA = 5
local POPOUT_PAD = 10 -- px more room round the page on every side in the pop-out
-- The width's is raised by ns.LimitWindowWidth. Both, and the widest, include POPOUT_PAD on each side.
local WINDOW_MIN_WIDTH, WINDOW_MIN_HEIGHT = 420 + 2 * POPOUT_PAD, 360 + 2 * POPOUT_PAD
-- The widest it gets: where the page stops growing (POPOUT_WIDTH, plus its margins, the scroll bar
-- and the window's edges), so widening it further would only add empty space.
local WINDOW_MAX_WIDTH = POPOUT_WIDTH + PAGE_LEFT + BOX_PAD * 2 + 4 + 30 + 8 + 2 * POPOUT_PAD
local WINDOW_MAX_HEIGHT = 2000
-- Its first height; its first width comes from tabs.WindowWidths.
local WINDOW_DEFAULT_HEIGHT = 640
-- The resize grip in the bottom right corner: dots GRIP_DOT_SIZE px square, GRIP_DOT_STEP px apart,
-- the nearest GRIP_INSET px in from the window's right and bottom edges.
local GRIP_INSET = 9
local GRIP_DOT_SIZE, GRIP_DOT_STEP = 2, 4
local GRIP_HIT_SIZE, GRIP_HIT_INSET = 20, 4 -- the clickable square and how far in it sits
local GRIP_COLOUR = { 0.55, 0.55, 0.55, 0.8 }
local GRIP_COLOUR_LIT = { 0.95, 0.95, 0.95, 1 }

-- Where the Options window's background sits inside its border (SettingsFrameTemplate in the game's code).
local OPTIONS_BG_INSETS = { 7, -18, -3, 3 } -- left, top, right, bottom
local OPTIONS_FILL = { 0.07, 0.07, 0.08 } -- what shows through where the game's color is see-through
local OPTIONS_SEE_THROUGH = true -- the pop-out as see-through as the game's Options window; false: solid

-- The game's Options window look on frame: its background and border, made from the same templates. False
-- if they don't exist, and then nothing is added. The background is four pieces, the bottom corners shaped
-- to fit inside the border, so it neither sticks out past the frame nor leaves a gap inside it.
local function StyleLikeOptions(frame)
    if not (NineSliceUtil and NineSliceUtil.ApplyLayoutByName) then return false end
    local settingsPanel = rawget(_G, "SettingsPanel")
    local nine = settingsPanel and rawget(settingsPanel, "NineSlice")
    local layoutType = nine and rawget(nine, "layoutType") or "ButtonFrameTemplateNoPortrait"
    local made, bg = pcall(CreateFrame, "Frame", nil, frame, "FlatPanelBackgroundTemplate")
    if not made or not bg then return false end
    local border = CreateFrame("Frame", nil, frame, "NineSlicePanelTemplate")
    if not (bg.BottomLeft and bg.BottomRight and bg.BottomEdge and bg.TopSection)
        or not pcall(NineSliceUtil.ApplyLayoutByName, border, layoutType) then
        bg:Hide()
        border:Hide()
        return false
    end
    border:SetAllPoints()
    border:SetFrameLevel(frame:GetFrameLevel())
    bg:SetPoint("TOPLEFT", OPTIONS_BG_INSETS[1], OPTIONS_BG_INSETS[2])
    bg:SetPoint("BOTTOMRIGHT", OPTIONS_BG_INSETS[3], OPTIONS_BG_INSETS[4])
    bg:SetFrameLevel(frame:GetFrameLevel())
    -- Its color: the game's, see-through like the Options window, or made solid over OPTIONS_FILL.
    local r, g, b = OPTIONS_FILL[1], OPTIONS_FILL[2], OPTIONS_FILL[3]
    local fillAlpha = 1
    local color = rawget(_G, "PANEL_BACKGROUND_COLOR")
    if color and color.GetRGBA then
        local r2, g2, b2, a = color:GetRGBA()
        a = a or 1
        if OPTIONS_SEE_THROUGH then -- the game's own colour and opacity, the world showing through
            r, g, b, fillAlpha = r2, g2, b2, a
        else
            r, g, b = r2 * a + r * (1 - a), g2 * a + g * (1 - a), b2 * a + b * (1 - a)
        end
    end
    bg.BottomLeft:SetVertexColor(r, g, b, fillAlpha)
    bg.BottomRight:SetVertexColor(r, g, b, fillAlpha)
    bg.BottomEdge:SetColorTexture(r, g, b, fillAlpha)
    bg.TopSection:SetColorTexture(r, g, b, fillAlpha)
    -- A soft inner shadow round the inside of the background (like CSS
    -- box-shadow: inset 0 0 40px rgba(0,0,0,.3)). A blur of 40 px is a spread of about 20 px either side of the
    -- edge, so at the edge it's half of 0.3 and it fades to nothing about 40 px in, along a bell curve: here
    -- four steps of 10 px, each a straight fade, on every side. Where two sides meet they add up, darker in
    -- the corners as in CSS. Over the background's fill, under the border and the page.
    local SHADOW_STEPS = { 0.6, 0.093, 0.048, 0.020, 0 } -- the alpha every 10 px in from the edge
    local STEP = 20
    local function Strip(edge, i)
        local strip = bg:CreateTexture(nil, "BORDER")
        strip:SetColorTexture(1, 1, 1, 1)
        local outer, inner = SHADOW_STEPS[i], SHADOW_STEPS[i + 1]
        local from = (i - 1) * STEP
        local dark, light = CreateColor(0, 0, 0, outer), CreateColor(0, 0, 0, inner)
        if edge == "LEFT" or edge == "RIGHT" then
            local sign = edge == "LEFT" and 1 or -1
            strip:SetPoint("TOP" .. edge, sign * from, 0)
            strip:SetPoint("BOTTOM" .. edge, sign * from, 0)
            strip:SetWidth(STEP)
            -- HORIZONTAL runs from left to right.
            if edge == "LEFT" then strip:SetGradient("HORIZONTAL", dark, light)
            else strip:SetGradient("HORIZONTAL", light, dark) end
        else
            local sign = edge == "TOP" and -1 or 1
            strip:SetPoint(edge .. "LEFT", 0, sign * from)
            strip:SetPoint(edge .. "RIGHT", 0, sign * from)
            strip:SetHeight(STEP)
            -- VERTICAL runs from bottom to top.
            if edge == "TOP" then strip:SetGradient("VERTICAL", light, dark)
            else strip:SetGradient("VERTICAL", dark, light) end
        end
    end
    pcall(function()
        for _, edge in ipairs({ "LEFT", "RIGHT", "TOP", "BOTTOM" }) do
            for i = 1, #SHADOW_STEPS - 1 do Strip(edge, i) end
        end
    end)
    return true
end

-- The pop-out's width limits, from the Group Nameplate Glow cards, which are never
-- narrower than where four small boxes just fit (tabs.GlowCardMinWidth): at its narrowest one card fits, at its widest three
-- (where three first fit). Its first width, and its width after Defaults (which forgets the saved one), is
-- tabs.WINDOW_FIRST_WIDTH, or wider if four small boxes side by side (FIRST_WIDTH_BOXES) need it. Never narrower than WINDOW_MIN_WIDTH. around: the window's width outside the page's fixed top (its edges and the page's
-- margins). Returns least, first and most. Run by RefreshPage, which knows how much of the window the page gets.
-- The width inside the tab content area's padding (RefreshPage's inner) with the pop-out just wide enough for
-- four small boxes side by side, and 1 for rounding, as in tabs.WindowWidths. Sets the glow cards' narrowest width.
function tabs.FirstInnerWidth()
    if not tabs.FavoriteSize then return nil end
    return FIRST_WIDTH_BOXES * (tabs.FavoriteSize() + FAVORITE_GAP) - FAVORITE_GAP + 1
end

function tabs.WindowWidths(around)
    around = around or 24 + POPOUT_LEFT_EXTRA + 2 * POPOUT_PAD -- the page (POPOUT_PAD further in on each side) 4 px in from each side (and the extra at the left), the fixed top 4 and PAGE_LEFT in from the page's
    -- The window's width for a given width inside the tab content area's padding (RefreshPage's inner).
    local function ForInner(inner) return inner + 2 * tabs.PANEL_PAD + PAGE_LEFT + 4 + around end
    -- Four small boxes side by side. The 1 is for rounding: at the exact width the last could drop to a second line.
    local fourFavorites = WINDOW_MIN_WIDTH
    if tabs.FavoriteSize then
        local chip = tabs.FavoriteSize()
        fourFavorites = math.max(fourFavorites,
            math.ceil(ForInner(FIRST_WIDTH_BOXES * (chip + FAVORITE_GAP) - FAVORITE_GAP)) + 1)
    end
    -- At least tabs.WINDOW_FIRST_WIDTH. Not in tabs.FirstInnerWidth, so the glow cards' narrowest width stays as it was.
    fourFavorites = math.max(fourFavorites, tabs.WINDOW_FIRST_WIDTH)
    local floor = WINDOW_MIN_WIDTH
    local card = tabs.GlowCardMinWidth and tabs.GlowCardMinWidth()
    if not card then return floor, fourFavorites, WINDOW_MAX_WIDTH end
    local least = math.max(floor, math.ceil(ForInner(card)))
    local most = math.max(least, math.min(WINDOW_MAX_WIDTH, math.ceil(ForInner(3 * card + 2 * PREVIEW_GAP)) + 1))
    return least, math.max(least, math.min(most, fourFavorites)), most
end

function ns.LimitWindowWidth()
    if not window or not ns.db.popout then return end
    local least, _, most = tabs.WindowWidths(window:GetWidth() - fixed:GetWidth())
    if least ~= window.leastWidth or most ~= window.mostWidth then
        window.leastWidth, window.mostWidth = least, most
        if window.SetResizeBounds then
            window:SetResizeBounds(least, WINDOW_MIN_HEIGHT, most, WINDOW_MAX_HEIGHT)
        elseif window.SetMinResize then
            window:SetMinResize(least, WINDOW_MIN_HEIGHT)
            if window.SetMaxResize then window:SetMaxResize(most, WINDOW_MAX_HEIGHT) end
        end
    end
    if window:GetWidth() < least then window:SetWidth(least) end
    if window:GetWidth() > most + 0.5 then window:SetWidth(most) end
end

-- Resized while NOH has it beside Options: saves the place it goes back to, not that one.
local function SaveWindow()
    local point, _, relativePoint, x, y = unpack(window.placeBefore or { window:GetPoint(1) }, 1, 5)
    ns.db.window = { point = point, relativePoint = relativePoint, x = x, y = y,
        width = window:GetWidth(), height = window:GetHeight() }
end

-- Escape closes the window while it has focus: from when it opens or is clicked until something
-- else is clicked. The game has no such focus for windows, so clicks are watched
-- (GLOBAL_MOUSE_DOWN). Clicking the game's Menu button takes the focus away first, so the Menu
-- leaves the window open.
-- Out of combat the window takes the Escape key itself, so only it closes. In combat add-ons can't
-- choose which keys to pass on. So while it has focus it's also in the game's list of windows Escape
-- closes: if the key reaches the game after all, it closes the window rather than opening the Menu.
local SetWindowFocus
do
    local focused, passesKeys = false, false
    local watcher = CreateFrame("Frame")

    local function Apply()
        local inCombat = watcher.inCombat or InCombatLockdown()
        if not inCombat then
            passesKeys = pcall(window.SetPropagateKeyboardInput, window, true)
        end
        -- Never listens unless every other key is sure to reach the game.
        local listens = focused and passesKeys and not inCombat
        window:EnableKeyboard(listens)
        local name, listed = window:GetName(), nil
        for i, entry in ipairs(UISpecialFrames) do
            if entry == name then listed = i end
        end
        local wanted = focused
        if wanted and not listed then
            table.insert(UISpecialFrames, name)
        elseif listed and not wanted then
            table.remove(UISpecialFrames, listed)
        end
    end

    function SetWindowFocus(on)
        focused = on
        Apply()
    end
    ns.SetWindowFocus = SetWindowFocus

    local function ClickedInWindow()
        local frames = GetMouseFoci and GetMouseFoci() or { GetMouseFocus and GetMouseFocus() or nil }
        local frame = frames[1]
        while frame do
            if frame == window then return true end
            local ok, parent = pcall(frame.GetParent, frame)
            frame = ok and parent or nil
        end
        return false
    end

    watcher:RegisterEvent("GLOBAL_MOUSE_DOWN")
    watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    watcher:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            watcher.inCombat = true -- sent just before the game locks things
        elseif event == "PLAYER_REGEN_ENABLED" then
            watcher.inCombat = false
        end
        if not window then return end
        if event ~= "GLOBAL_MOUSE_DOWN" then
            Apply()
        elseif window:IsShown() then
            local mine = ClickedInWindow()
            SetWindowFocus(mine)
            if mine then ns.LiftWindow() end
        end
    end)

    function ns.WindowKeyDown(_, key)
        if key ~= "ESCAPE" or InCombatLockdown() then return end
        window:SetPropagateKeyboardInput(false) -- this press goes no further
        window:Hide()
        -- Back to passing keys on, and no longer listening.
        C_Timer.After(0, function() SetWindowFocus(window:IsShown()) end)
    end
end

local WatchMenu
local function CreateWindow()
    window = CreateFrame("Frame", "NameplatesOnHoverSettingsWindow", UIParent)
    WatchMenu()
    window:SetFrameStrata("MEDIUM") -- as most of the game's windows; ns.LiftWindow changes it
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:SetResizable(true)
    if window.SetResizeBounds then
        window:SetResizeBounds(WINDOW_MIN_WIDTH, WINDOW_MIN_HEIGHT, WINDOW_MAX_WIDTH, WINDOW_MAX_HEIGHT)
    elseif window.SetMinResize then
        window:SetMinResize(WINDOW_MIN_WIDTH, WINDOW_MIN_HEIGHT)
        if window.SetMaxResize then window:SetMaxResize(WINDOW_MAX_WIDTH, WINDOW_MAX_HEIGHT) end
    end
    local saved = ns.db.window
    if type(saved) == "table" and saved.point then
        window:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, saved.x or 0, saved.y or 0)
        window:SetSize(math.min(WINDOW_MAX_WIDTH, math.max(WINDOW_MIN_WIDTH, saved.width or select(2, tabs.WindowWidths()))),
            math.max(WINDOW_MIN_HEIGHT, saved.height or WINDOW_DEFAULT_HEIGHT))
    else
        window:SetPoint("CENTER")
        window:SetSize(select(2, tabs.WindowWidths()), WINDOW_DEFAULT_HEIGHT)
    end
    -- Never wider than its most (ns.LimitWindowWidth) nor taller than WINDOW_MAX_HEIGHT, even where the
    -- game's resize bounds don't hold (it was seen to keep growing).
    window:HookScript("OnSizeChanged", function(self, width, height)
        local most = self.mostWidth or WINDOW_MAX_WIDTH
        if width and width > most + 0.5 then self:SetWidth(most) end
        if height and height > WINDOW_MAX_HEIGHT + 0.5 then self:SetHeight(WINDOW_MAX_HEIGHT) end
    end)
    -- The Options window's background and border; the tooltip's if those can't be read.
    local styledOk, styled = pcall(StyleLikeOptions, window)
    styled = styledOk and styled
    if not styled then StyleTooltip(window) end
    window:EnableMouse(true) -- clicks don't fall through to the world
    window:Hide()
    window:EnableKeyboard(false) -- until it has focus (SetWindowFocus)
    window:SetScript("OnKeyDown", ns.WindowKeyDown)

    -- The title, centred in the title bar like the game's own windows; on a frame of its own above
    -- the border, so the border's title bar art can't cover it.
    local titleFrame = CreateFrame("Frame", nil, window)
    titleFrame:SetAllPoints()
    titleFrame:SetFrameLevel(window:GetFrameLevel() + 5)
    local title = titleFrame:CreateFontString(nil, "OVERLAY")
    title:SetFontObject(GOLD_FONT)
    title:SetPoint("TOP", window, "TOP", 0, styled and -5 or -9)
    title:SetText("NOH Settings")
    -- The page's warning icon again, just after the title while there's a warning; the title stays centred.
    ns.NewWarningIcon(titleFrame, 14):SetPoint("LEFT", title, "RIGHT", 6, 0)

    -- The top strip moves it.
    local strip = CreateFrame("Frame", nil, window)
    strip:SetPoint("TOPLEFT", 4, -4)
    strip:SetPoint("TOPRIGHT", -28, -4)
    strip:SetHeight(WINDOW_TITLE_HEIGHT)
    strip:EnableMouse(true)
    strip:RegisterForDrag("LeftButton")
    strip:SetScript("OnDragStart", function()
        window.placeBefore = nil -- the player's own place now: it stays there when Options closes
        window:StartMoving()
    end)
    strip:SetScript("OnDragStop", function()
        window:StopMovingOrSizing()
        SaveWindow()
    end)

    -- In the Options look, the close button sits where the game's windows put theirs.
    local placed, close = false, nil
    if styled then placed, close = pcall(CreateFrame, "Button", nil, window, "UIPanelCloseButtonDefaultAnchors") end
    if not placed or not close then
        close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
    end
    close:SetScript("OnClick", function() window:Hide() end)

    -- The bottom right corner resizes it: six dots in a triangle (3, 2, 1), flat grey, brighter
    -- while hovered or dragged. The dots sit GRIP_INSET px in from the corner, clear of the
    -- border's inner shadow; the clickable area is bigger than the dots and reaches nearer the
    -- corner, so it stays easy to grab.
    local grip = CreateFrame("Button", nil, window)
    grip:SetSize(GRIP_HIT_SIZE, GRIP_HIT_SIZE)
    grip:SetPoint("BOTTOMRIGHT", -GRIP_HIT_INSET, GRIP_HIT_INSET)
    grip:SetFrameLevel(window:GetFrameLevel() + 20)
    local dots = {}
    local fromEdge = GRIP_INSET - GRIP_HIT_INSET
    for across = 0, 2 do
        for up = 0, 2 - across do
            local dot = grip:CreateTexture(nil, "OVERLAY")
            dot:SetSize(GRIP_DOT_SIZE, GRIP_DOT_SIZE)
            dot:SetPoint("BOTTOMRIGHT", grip, "BOTTOMRIGHT",
                -(fromEdge + across * GRIP_DOT_STEP), fromEdge + up * GRIP_DOT_STEP)
            dots[#dots + 1] = dot
        end
    end
    local hovered, sizing = false, false
    local function ColourDots()
        local colour = (hovered or sizing) and GRIP_COLOUR_LIT or GRIP_COLOUR
        for _, dot in ipairs(dots) do dot:SetColorTexture(colour[1], colour[2], colour[3], colour[4]) end
    end
    ColourDots()
    grip:SetScript("OnEnter", function() hovered = true ColourDots() end)
    grip:SetScript("OnLeave", function() hovered = false ColourDots() end)
    grip:SetScript("OnMouseDown", function()
        sizing = true
        ColourDots()
        window:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
        sizing = false
        ColourDots()
        window:StopMovingOrSizing()
        SaveWindow()
    end)
end

-- Closes the game's Options window, if it's open.
local function CloseOptions()
    local settingsPanel = rawget(_G, "SettingsPanel")
    if settingsPanel and settingsPanel:IsShown() then
        if not pcall(HideUIPanel, settingsPanel) then settingsPanel:Hide() end
    end
end

-- When the game's Menu is dismissed (or Options, opened from it), the pop-out window comes to the front
-- and gets the focus back, so the next Escape closes it. Looked at every frame
-- while the window is open: hooking the Menu's OnHide didn't work in game.
function WatchMenu()
    local function MenuUp()
        for _, name in ipairs({ "GameMenuFrame", "SettingsPanel" }) do
            local frame = rawget(_G, name)
            if frame and frame:IsVisible() then return true end
        end
        return false
    end
    local watcher = CreateFrame("Frame", nil, window)
    local wasUp = false
    watcher:SetScript("OnShow", function() wasUp = MenuUp() end)
    watcher:SetScript("OnUpdate", function()
        ns.PutWindowBack()
        local up = MenuUp()
        if up == wasUp then return end
        wasUp = up
        if not up then ns.LiftWindow() end
        SetWindowFocus(not up)
    end)
end

-- keepOptions: leave the Options window open if it is (the minimap button and /noh); the Pop Out
-- and Open buttons, on NOH's Options page, close it.
function ns.ShowWindow(keepOptions)
    if not window then CreateWindow() end
    if not keepOptions then CloseOptions() end
    ns.PutWindowBack()
    window:Show()
    ns.LiftWindow()
    SetWindowFocus(true)
    RefreshPage()
end

-- on: moves the page into the pop-out window and opens it (unless quiet, as on load); off: moves
-- it back into the Options window and opens that on NOH's page.
function ns.SetPopout(on, quiet)
    if not page then return end
    ns.db.popout = on and true or false
    HideTooltip()
    if on then
        if not window then CreateWindow() end
        page:SetParent(window)
        page:ClearAllPoints()
        page:SetPoint("TOPLEFT", window, "TOPLEFT", 4 + POPOUT_LEFT_EXTRA + POPOUT_PAD, -WINDOW_TITLE_HEIGHT - POPOUT_PAD)
        page:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -4 - POPOUT_PAD, 4 + POPOUT_PAD)
        docked:Show()
        if not quiet then ns.ShowWindow() end
    else
        if window then window:Hide() end
        page:SetParent(panel)
        page:ClearAllPoints()
        page:SetAllPoints(panel)
        docked:Hide()
        if not quiet then OpenSettings() end
    end
    page:Show()
    RefreshPage()
end

local function HeldByAnotherAddOn()
    return rawget(minimapButton, "fuiInBar") and true or false
end

-- Round the edge of the map at the saved angle; on a square map, out to the square's edge.
local function PlaceMinimapButton()
    if HeldByAnotherAddOn() then return end
    local angle = math.rad(ns.db.minimap.angle or 225)
    local x, y = math.cos(angle), math.sin(angle)
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    if shape == "SQUARE" then
        local stretch = 1 / math.max(math.abs(x), math.abs(y))
        x, y = x * stretch, y * stretch
    end
    local radius = Minimap:GetWidth() / 2 + 5
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

-- Shown unless hidden with /noh minimap; "NOH" in gold while on, grey while off.
function ns.RefreshMinimapButton()
    if not minimapButton then return end
    minimapButton:SetShown(not ns.db.minimap.hide)
    minimapButton.off:SetShown(not ns.db.enabled)
    if ns.db.enabled then
        minimapButton.label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    else
        minimapButton.label:SetTextColor(0.5, 0.5, 0.5)
    end
end

-- The warning icon on the minimap button, shown as long as the settings page's is (ns.Conflicts).
-- Called on Core.lua's glow timer, so it comes and goes with the game's settings.
function ns.RefreshMinimapWarning()
    if not minimapButton then return end
    local conflict = #ns.Conflicts() > 0
    if conflict == minimapButton.warning:IsShown() then return end
    minimapButton.warning:SetShown(conflict)
    if GameTooltip:IsOwned(minimapButton) then minimapButton:GetScript("OnEnter")(minimapButton) end
end

function ns.CreateMinimapButton()
    if minimapButton or not Minimap then return end
    -- The name is what add-ons that move or collect minimap buttons show for it.
    local button = CreateFrame("Button", "Nameplates on Hover", Minimap)
    minimapButton = button
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    -- The usual minimap button art, with "NOH" in gold for its icon: a dark disc, the letters,
    -- and the gold ring over them. On ForeverUI's square bar the disc becomes the square.
    -- Drawn exactly as the standard minimap button library (LibDBIcon) draws its own, so it matches theirs
    -- (next to two of those it was bigger, with a gap). LibDBIcon goes by
    -- whether the game has the add-on compartment, not by which client it is: with it, a 50 px ring and
    -- a 24 px disc in the middle; without it, a 53 px ring and a 20 px disc.
    local modern = AddonCompartmentFrame ~= nil
    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    if modern then
        background:SetSize(24, 24)
        background:SetPoint("CENTER")
    else
        background:SetSize(20, 20)
        background:SetPoint("TOPLEFT", 7, -5)
    end
    local label = button:CreateFontString(nil, "OVERLAY")
    ns.StyleLogo(label)
    label:SetPoint("CENTER", background, "CENTER", 0, 0)
    button.label = label
    local ring = button:CreateTexture(nil, "OVERLAY")
    ring:SetSize(modern and 50 or 53, modern and 50 or 53)
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetPoint("TOPLEFT")
    -- A frame of its own, over the ring: ForeverUI's bar hides or restyles a button's own textures.
    local warning = CreateFrame("Frame", nil, button)
    warning:SetSize(14, 14)
    warning:SetPoint("CENTER", background, "TOPRIGHT", -1, -1)
    warning:SetFrameLevel(button:GetFrameLevel() + 5)
    warning:EnableMouse(false)
    local warningArt = warning:CreateTexture(nil, "OVERLAY")
    warningArt:SetAllPoints()
    warningArt:SetTexture(WARNING_TEXTURE) -- as on the settings page
    ns.AddWarningGlow(warning, warningArt, 14)
    warning:Hide()
    button.warning = warning
    -- While NOH is turned off, the red "no" circle over the disc, as on the combat toggles.
    -- A frame of its own, like the warning's, under the warning.
    local off = CreateFrame("Frame", nil, button)
    off:SetAllPoints(background)
    off:SetFrameLevel(button:GetFrameLevel() + 3)
    off:EnableMouse(false)
    local offArt = off:CreateTexture(nil, "OVERLAY")
    offArt:SetAllPoints()
    offArt:SetTexture(NO_TEXTURE, "CLAMP", "CLAMP", "TRILINEAR")
    offArt:SetVertexColor(ns.OFF_ICON_COLOR[1], ns.OFF_ICON_COLOR[2], ns.OFF_ICON_COLOR[3]) -- bright, as after the page's title
    if offArt.SetSnapToPixelGrid then
        offArt:SetSnapToPixelGrid(false)
        offArt:SetTexelSnappingBias(0)
    end
    off:Hide()
    button.off = off

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            NameplatesOnHover_Toggle()
        else
            OpenSettings()
        end
    end)

    -- Dragging: follow the cursor's direction from the map's centre.
    button:SetScript("OnDragStart", function(self)
        if HeldByAnotherAddOn() then return end
        GameTooltip:Hide()
        self:SetScript("OnUpdate", function()
            local mapX, mapY = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local cursorX, cursorY = GetCursorPosition()
            ns.db.minimap.angle = math.deg(math.atan2(cursorY / scale - mapY, cursorX / scale - mapX))
            PlaceMinimapButton()
        end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Nameplates on Hover")
        GameTooltip:AddLine(ns.db.enabled and "|cff66ff66On|r" or "|cffff6666Off|r")
        local why = ns.SteppingAside()
        if why and why ~= "off" then
            GameTooltip:AddLine("Stepping aside: you're in a " .. why .. " (Ignored In).", 0.6, 0.6, 0.6, true)
        end
        local conflicts = ns.Conflicts()
        if #conflicts > 0 then
            GameTooltip:AddLine(ns.ConflictText() .. (#conflicts > 1 and "\n" or " ")
                .. "Open settings and click Fix Now.", 1, 0.125, 0.125, true)
        end
        GameTooltip:AddLine("• Left-click: open or close settings", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("• Right-click: turn on or off", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("• Drag: move round the map", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    PlaceMinimapButton()
    ns.RefreshMinimapButton()
    ns.RefreshMinimapWarning()
end

-- A window with text to copy, for the Testers box's Open Report. It opens with everything selected,
-- so Ctrl+C is enough, and can't be changed. Esc or the X closes it.
local RESULTS_WIDTH, RESULTS_HEIGHT, RESULTS_PAD = 480, 280, 10
local resultsWindow

-- clear: optional { tooltip = "...", run = function } for a Clear
-- button; run throws away what the text came from, then the text area is emptied.
-- instructions: optional text shown under the title, above the copyable text (the window grows
-- to fit it).
local INSTRUCTIONS_GAP = 8
local function ShowCopyWindow(titleText, text, clear, instructions)
    if not resultsWindow then
        local window = CreateFrame("Frame", "NameplatesOnHoverResults", UIParent)
        window:SetSize(RESULTS_WIDTH, RESULTS_HEIGHT)
        window:SetPoint("CENTER")
        -- Above the pop-out window (DIALOG) and the Options window, so it never ends up behind them.
        -- NOH's tooltips (TOOLTIP) still show above it.
        window:SetFrameStrata("FULLSCREEN_DIALOG")
        window:SetToplevel(true)
        window:SetMovable(true)
        window:EnableMouse(true)
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", window.StopMovingOrSizing)
        window:SetClampedToScreen(true)
        StyleTooltip(window)
        tinsert(UISpecialFrames, "NameplatesOnHoverResults") -- Esc closes it

        local title = window:CreateFontString(nil, "OVERLAY")
        title:SetFontObject(GOLD_FONT)
        title:SetPoint("TOPLEFT", RESULTS_PAD, -RESULTS_PAD)
        window.title = title
        -- In the blue of the tooltips' body text and the page's notes.
        local help = Text(window, "GameFontHighlightSmall", BLUE[1], BLUE[2], BLUE[3])
        help:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -INSTRUCTIONS_GAP)
        help:SetWidth(RESULTS_WIDTH - 2 * RESULTS_PAD)
        window.help = help
        local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
        -- Clear at the bottom right, with the text area ending above it. (A plain Close button there
        -- was added and removed on 2026-12-18: the X is enough. It had only been missed because the
        -- window sat behind the pop-out. Clear was briefly "Clear and Close".)
        local clearButton = RedButton(window)
        clearButton:SetText("Clear")
        clearButton:SetSize(clearButton:GetFontString():GetStringWidth() + 24, BUTTON_HEIGHT)
        clearButton:SetPoint("BOTTOMRIGHT", -RESULTS_PAD, RESULTS_PAD)
        -- Empties the text area too, so it's plain that everything is gone.
        clearButton:SetScript("OnClick", function()
            HideTooltip()
            if window.clear then window.clear.run() end
            window.text = ""
            window.box:SetText("")
        end)
        clearButton:SetScript("OnEnter", function(self)
            if window.clear then ShowTooltip(self, "Clear", window.clear.tooltip) end
        end)
        clearButton:SetScript("OnLeave", HideTooltip)
        window:HookScript("OnHide", HideTooltip)
        window.clearButton = clearButton

        local scroll = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("BOTTOMRIGHT", -(RESULTS_PAD + 22), RESULTS_PAD + BUTTON_HEIGHT + 8)
        window.scroll = scroll -- its top is set on each show, under the instructions if any
        -- A black background behind the report text, a little bigger than the
        -- text area, on its own layer between the window's border and the text.
        local textBackground = CreateFrame("Frame", nil, window)
        textBackground:SetPoint("TOPLEFT", scroll, "TOPLEFT", -4, 4)
        textBackground:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 4, -4)
        textBackground:SetFrameLevel(window:GetFrameLevel() + 2)
        local black = textBackground:CreateTexture(nil, "BACKGROUND")
        black:SetAllPoints()
        black:SetColorTexture(0, 0, 0, 1)
        scroll:SetFrameLevel(window:GetFrameLevel() + 3)
        local box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFontObject(GameFontHighlightSmall)
        local _, size = box:GetFont()
        box:SetSpacing((size or 10) * (LINE_HEIGHT - 1))
        box:SetWidth(RESULTS_WIDTH - 2 * RESULTS_PAD - 22)
        box:SetScript("OnEscapePressed", function() window:Hide() end)
        -- Read only: typing puts the results straight back.
        box:SetScript("OnTextChanged", function(self, userInput)
            if userInput then self:SetText(window.text or "") end
        end)
        scroll:SetScrollChild(box)
        window.box = box
        resultsWindow = window
    end
    resultsWindow.title:SetText(titleText)
    local help, scroll = resultsWindow.help, resultsWindow.scroll
    help:SetText(instructions or "")
    help:SetShown(instructions ~= nil)
    local helpHeight = instructions and (help:GetStringHeight() + INSTRUCTIONS_GAP) or 0
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", RESULTS_PAD, -(RESULTS_PAD + 22 + helpHeight))
    scroll:SetPoint("BOTTOMRIGHT", -(RESULTS_PAD + 22), RESULTS_PAD + BUTTON_HEIGHT + 8)
    resultsWindow:SetHeight(RESULTS_HEIGHT + helpHeight)
    resultsWindow.clear = clear
    resultsWindow.clearButton:SetShown(clear ~= nil)
    resultsWindow.text = text
    resultsWindow.box:SetText(resultsWindow.text)
    resultsWindow.box:SetCursorPosition(0)
    resultsWindow:Show()
    -- Selected from the start, ready for Ctrl+C. A frame later, so the chat box closing after a
    -- slash command doesn't take the focus back.
    C_Timer.After(0, function()
        if not resultsWindow:IsShown() then return end
        resultsWindow.box:SetFocus()
        resultsWindow.box:HighlightText()
    end)
end
ns.ShowCopyWindow = ShowCopyWindow

-- /noh reset and the Defaults button: back to what a first-time user gets. The saved settings are dropped,
-- so the next load starts fresh and turns on the game settings NOH needs. That erases the recorded plate
-- too. Nothing but the reload may happen in this click: the game refuses to reload for an
-- add-on that has hidden a window or changed settings first (ForeverUI found the same).
local function Reset()
    if Locked() then
        ns.Say("settings can't be changed in combat. Try again when it ends.")
        return
    end
    local fresh = ns.SettingsToKeep()
    fresh.restorePoint = ns.RestorePoint(NameplatesOnHoverDB) -- for Restore Previous
    NameplatesOnHoverDB = fresh
    ReloadUI()
end

-- The Restore Previous button: swaps the settings from before the last Defaults or /noh reset with the
-- current ones (ns.SwapRestorePoint), then reloads. Like Reset, nothing else may happen in this click.
function ns.RestorePrevious()
    if Locked() then
        ns.Say("settings can't be changed in combat. Try again when it ends.")
        return
    end
    local back = ns.SwapRestorePoint()
    if not back then return end
    NameplatesOnHoverDB = back
    ReloadUI()
end

-- The Defaults button asks first, in a dialog of NOH's own that looks like the game's: the game's is shared
-- by everything that asks something, so its text can't be restyled safely. Escape answers it rather than
-- closing the pop-out window, which gets the focus back afterwards.
function ns.AskToReset()
    local dialog = ns.resetDialog
    if not dialog then
        local WIDTH, PAD, GAP = 320, 20, 16
        dialog = CreateFrame("Frame", nil, UIParent)
        ns.resetDialog = dialog
        dialog:Hide()
        dialog:SetFrameStrata("FULLSCREEN_DIALOG") -- above the pop-out and Options windows
        dialog:SetPoint("TOP", 0, -135) -- where the game's dialogs show
        dialog:EnableMouse(true)
        local made, border = pcall(CreateFrame, "Frame", nil, dialog, "DialogBorderOpaqueTemplate")
        if made and border then
            border:SetAllPoints()
            border:SetFrameLevel(dialog:GetFrameLevel())
        else
            StyleTooltip(dialog)
        end
        local layer = CreateFrame("Frame", nil, dialog) -- above the border
        layer:SetAllPoints()
        layer:SetFrameLevel(dialog:GetFrameLevel() + 5)
        local text = Text(layer, "GameFontHighlight")
        local file, size, flags = text:GetFont()
        if file and size then -- 1 point smaller than the game's dialogs
            text:SetFont(file, size - 1, flags)
            text:SetSpacing((size - 1) * (LINE_HEIGHT - 1))
        end
        text:SetPoint("TOPLEFT", PAD, -PAD)
        text:SetWidth(WIDTH - PAD * 2)
        text:SetText("Put all Nameplates on Hover settings back to their defaults?\n\nThis clears everything "
            .. "you've changed, glows included, and turns on the game's nameplate settings it needs. "
            .. "The interface will reload.")
        dialog:SetSize(WIDTH, PAD + text:GetStringHeight() + GAP + BUTTON_HEIGHT + PAD)
        local buttonWidth = (WIDTH - PAD * 2 - GAP) / 2
        local reset, cancel = RedButton(layer), RedButton(layer)
        reset:SetText("Reset")
        reset:SetWidth(buttonWidth)
        reset:SetPoint("BOTTOMLEFT", PAD, PAD)
        reset:SetScript("OnClick", Reset) -- the dialog stays: hiding it would stop the reload
        cancel:SetText(CANCEL or "Cancel")
        cancel:SetWidth(buttonWidth)
        cancel:SetPoint("BOTTOMRIGHT", -PAD, PAD)
        cancel:SetScript("OnClick", function() dialog:Hide() end)
        dialog:SetScript("OnKeyDown", function(_, key)
            if InCombatLockdown() then return end
            dialog:SetPropagateKeyboardInput(key ~= "ESCAPE") -- every other key still reaches the game
            if key == "ESCAPE" then dialog:Hide() end
        end)
        dialog:SetScript("OnHide", function()
            if window and window:IsShown() then ns.SetWindowFocus(true) end
        end)
    end
    if window then ns.SetWindowFocus(false) end
    dialog:SetPropagateKeyboardInput(true)
    dialog:EnableKeyboard(true)
    dialog:Show()
end

-- The key bindings (Bindings.xml), besides NameplatesOnHover_Toggle. They work in combat too: they only
-- change what NOH does, and any game setting that needs waits for it to end.
function NameplatesOnHover_Binding(action)
    local db = ns.db
    if not db then return end
    if action == "SETTINGS" then return OpenSettings() end
    if not db.enabled then
        ns.Say("it's off, so that key does nothing. Turn it on first.")
        return
    end
    local function Say(what, on)
        ns.Say(what .. " " .. (on and "|cff66ff66on|r" or "|cffff6666off|r"))
    end
    if action == "GROUPFOCUS" then
        Say("Group Focus", ns.ToggleGroupFocus())
    elseif action == "ALWAYSON" then
        if not ns.AnyGroupTicked() then
            ns.Say("Always On and Hide Others needs a group ticked under Groups.")
            return
        end
        ns.SetAlwaysOn(not db.alwaysOn)
        Say("Always On and Hide Others", db.alwaysOn)
    elseif action == "HITTHAT" then
        ns.SetHitThat(not db.hitThat)
        Say("I'd Hit That", db.hitThat)
        if db.hitThat and not ns.HitThatHasAbility() then
            ns.Say("your character doesn't know an ability that needs you behind the target, so nothing shows.")
        end
    end
    ns.Refresh()
    RefreshPage()
end

SLASH_NAMEPLATEONHOVER1 = "/noh"
SLASH_NAMEPLATEONHOVER2 = "/nameplateonhover"
SlashCmdList.NAMEPLATEONHOVER = function(msg)
    local options
    msg, options = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    msg, options = msg or "", options or ""
    if msg == "debug" then
        ns.Debug()
    elseif msg == "reset" then
        Reset()
    elseif msg == "dumpplate" then
        -- Say so if it fails, rather than failing silently.
        local ok, err = pcall(ns.DumpPlate)
        if not ok then
            ns.KeepError("dumpplate failed: " .. tostring(err)) -- for Open Report
            ns.Say("|cffff6666dumpplate failed:|r " .. tostring(err))
        end
    elseif msg == "glow" then
        -- /noh glow 8: up to 8 (5 without a number) random friendly players with a plate on screen sparkle in the settings page
        -- preview's colours, to try the look out. /noh glow again turns it off.
        local number = tonumber(options:match("^%d+$"))
        if options ~= "" and not number then
            ns.Say("use a whole number, such as /noh glow 5.")
            return
        end
        local on, count, wanted = ns.ToggleTestSparkle(number)
        if on then
            ns.Say((not ns.db.enabled and "test glow on, but NOH is off, so nothing glows until /noh on."
                    or not ns.PreviewSparkleColors("friendly") and "test glow on, but none of Friends, Guild and Party has its glow on in /noh."
                    or count == 0 and "test glow on, but no friendly player's nameplate is on screen yet."
                    or ("test glow on for %d of the %d friendly players asked for."):format(count, wanted))
                .. " /noh glow again turns it off.")
        else
            ns.Say("test sparkles off.")
        end
    elseif msg == "crowd" then -- how near the game is to its nameplate limit
        ns.Say(ns.CROWD.Describe())
    elseif msg == "distance" then -- distance by place on or off
        if ns.ToggleDistanceByPlace() then
            ns.Say("distance by place on: nameplates appear from the farthest distance, except in major cities, "
                .. "dungeons and raids, where the game's default is used. /noh distance turns it off.")
        else
            ns.Say("distance by place off: how far away nameplates appear is left to the game's settings. "
                .. "/noh distance turns it back on.")
        end
    elseif msg == "tester" and ns.TESTER_COMMAND then -- shows or hides the Testers tab, in the alphas
        local done, message = ns.ToggleTester()
        if not done then
            ns.Say("|cffff6666couldn't: |r" .. message)
            return
        end
        -- Still here a second later: the game didn't reload.
        C_Timer.After(1, function() ns.Say("the game didn't reload. Type /reload to finish.") end)
    elseif msg == "disc" and ns.PlayWithDisc then -- dev builds only (HitThat.lua)
        ns.PlayWithDisc(options)
    elseif msg == "minimap" then
        ns.db.minimap.hide = not ns.db.minimap.hide
        ns.RefreshMinimapButton()
        RefreshPage() -- the Minimap checkbox, if the page is open
        ns.Say("minimap button "
            .. (ns.db.minimap.hide and "hidden. /noh minimap brings it back." or "shown."))
    elseif msg == "toggle" or msg == "on" or msg == "off" then
        if msg == "toggle" then
            NameplatesOnHover_Toggle()
        else
            ns.SetEnabled(msg == "on")
            ns.Say((msg == "on" and "|cff66ff66on|r" or "|cffff6666off|r"))
        end
    else
        OpenSettings()
    end
end
