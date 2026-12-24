--------------------------------------------------------------------------------
-- nugsComboBar
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsComboBar  -  Options.lua
-- One settings window: six pages down the left, the settings in the middle, and a live
-- preview on the right.
--
-- The preview is the pip row itself, drawn a second time by Display.lua. The pips on
-- your screen run the same demo while the window is open, so both can be watched.
--
--   General          whether, when and where the display shows
--   Appearance       what a pip looks like
--   Effects          what moves and lights up
--   Class resources  the colours, your own first
--   Resource bars    Energy, Rage, Mana and the rest
--   Profiles         looks saved for every character
--
-- This file says WHAT the settings are. How a row, a switch or a slider looks and works
-- is nugsUI.lua's business, shared with the rest of the nugs addons.
--------------------------------------------------------------------------------
local ADDON_NAME, NCB = ...
local Kit = NCB.Kit

-- The family's own colours, for the few things drawn here by hand.
local C = {
    accent = { 0.35, 0.72, 1.00, 1.00 },
    text   = { 0.82, 0.82, 0.82 },
    faint  = { 0.50, 0.50, 0.50 },
    gold   = { 1.00, 0.84, 0.42 },
}

local MEDIA = "Interface\\AddOns\\nugsComboBar\\"
local WIDTH, HEIGHT, SIDE_W = 1010, 650, 324
local STAGE_W, PIPS_H, BARS_H = SIDE_W - 28, 230, 150

local window

local function look()      return NCB.db.look      end
local function behaviour() return NCB.db.behaviour end

--------------------------------------------------------------------------------
-- Short ways to say "this setting"
--------------------------------------------------------------------------------
-- A setting in one block of the saved variables: "look", "behaviour", "power" and so on.
-- `after` runs once it is stored.
local function Setting(block, key, row, after)
    row.get = function() return NCB.db[block][key] end
    row.set = function(v)
        NCB.db[block][key] = v
        if after then after() end
    end
    row.default = function() return NCB.defaults[block][key] end
    return row
end

local function Look(key, row) return Setting("look", key, row) end

-- A dropdown of textures or fonts, showing the one chosen.
local function Media(kind, block, key, row)
    row = Setting(block, key, row)
    row.text = function() return tostring(row.get()) end
    if kind == "font" then
        row.font = function() return NCB.FontPath(row.get()) end
    else
        row.texture = function() return NCB.TexturePath(row.get()) end
    end
    row.items = function()
        local out = {}
        for _, e in ipairs(kind == "font" and NCB.FontList() or NCB.TextureList()) do
            out[#out + 1] = {
                text = e.name, checked = (e.name == row.get()),
                texture = (kind ~= "font") and e.path or nil,
                font = (kind == "font") and e.path or nil,
                func = function() row.set(e.name); window:Changed() end,
            }
        end
        return out
    end
    return row
end

-- The resource this character plays with, even while it is switched off or, for a druid,
-- out of Cat Form. nil for a spec that has none.
local function MyKey()
    local R = NCB.Resources
    return R.key or (R.class == "DRUID" and "combo") or nil
end

local function ClassIs(class)
    return function() return NCB.Resources.class == class end
end

-- Whether the game may keep this character's count to itself. It can for buff stacks and
-- cast counts, and then nothing can be told to happen at the moment a pip fills.
local function CountMayHide()
    local res = NCB.ResourceByKey(MyKey())
    return res and (res.aura or res.castCount) and true or false
end

--------------------------------------------------------------------------------
-- Picture tiles
--------------------------------------------------------------------------------
local TILE_GAP = 8

-- One choice shown as a picture. tile.Refresh(chosen) marks it.
local function Tile(holder, w, h, label, tip, onClick)
    local tile = CreateFrame("Button", nil, holder)
    tile.kitLabel = label
    tile:SetSize(w, h)
    local box = Kit.Panel(tile, 8, Kit.C.well, Kit.C.cardRim)
    local name = Kit.Text(tile, label, 11, Kit.C.sub)
    name:SetPoint("BOTTOM", 0, 8)
    name:SetJustifyH("CENTER")
    local function Paint()
        box:SetRim(unpack(tile.chosen and C.accent or tile.over and Kit.C.hover or Kit.C.cardRim))
        name:SetTextColor(unpack((tile.chosen or tile.over) and Kit.C.text or Kit.C.sub))
        if tile.picture then tile.picture:SetAlpha((tile.chosen or tile.over) and 1 or 0.75) end
    end
    tile:SetScript("OnClick", function()
        onClick()
        window:Changed()
    end)
    tile:SetScript("OnEnter", function(self)
        self.over = true
        Paint()
        if tip then Kit.ShowTip(self, label, tip) end
    end)
    tile:SetScript("OnLeave", function(self)
        self.over = false
        Paint()
        GameTooltip:Hide()
    end)
    function tile.Refresh(chosen)
        tile.chosen = chosen
        Paint()
    end
    return tile
end

-- A card row of tiles, `across` to a line. `make(holder, entry, w)` returns a tile, and
-- `chosen(entry)` says whether it is the one in use.
local function Tiles(page, card, entries, across, tileH, make, chosen)
    local holder, tiles = CreateFrame("Frame"), {}
    local w = (page.width - 32 - TILE_GAP * (across - 1)) / across
    for i, entry in ipairs(entries) do
        local col, line = (i - 1) % across, math.floor((i - 1) / across)
        tiles[i] = make(holder, entry, w)
        tiles[i]:SetPoint("TOPLEFT", col * (w + TILE_GAP), -line * (tileH + TILE_GAP))
    end
    holder.Refresh = function()
        for i, tile in ipairs(tiles) do tile.Refresh(chosen(entries[i])) end
    end
    local lines = math.ceil(#entries / across)
    return card:Custom(holder, lines * tileH + (lines - 1) * TILE_GAP)
end

local SHAPE_H = 68

local function ShapeTile(holder, shape, w)
    local tile = Tile(holder, w, SHAPE_H, shape.label, shape.tip, function() look().shape = shape.key end)
    local mask = tile:CreateMaskTexture()
    mask:SetPoint("CENTER", 0, 10)
    mask:SetSize(34, 23)
    tile.picture = tile:CreateTexture(nil, "ARTWORK")
    tile.picture:SetAllPoints(mask)
    tile.picture:SetColorTexture(unpack(C.accent))
    tile.picture:AddMaskTexture(mask)
    -- "Class" has no picture of its own: it shows whatever this character would get, so it
    -- is asked again each time in case the spec has changed.
    local mark = tile.Refresh
    function tile.Refresh(chosen)
        local R = NCB.Resources
        mask:SetTexture(MEDIA .. "mask-" .. NCB.ResolveShape(shape.key, MyKey(), R.class, false),
                        "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
        mark(chosen)
    end
    return tile
end

-- A theme is shown on your own pips: the same drawing, with only the theme swapped.
local THEME_H = 80

local function ThemeTile(holder, theme, w)
    local tile = Tile(holder, w, THEME_H, theme.label, theme.tip, function() look().theme = theme.key end)
    tile.picture = CreateFrame("Frame", nil, tile)
    tile.picture:SetPoint("TOPLEFT", 6, -6)
    tile.picture:SetPoint("BOTTOMRIGHT", -6, 26)
    NCB.Display:NewSample(tile.picture, w - 44, 26, {
        look = { theme = theme.key, countMode = "none", direction = "right" }, pips = 3, lit = 2 })
    return tile
end

local TEXTURE_H = 50

local function TextureTile(holder, entry, w)
    local tile = Tile(holder, w, TEXTURE_H, entry.name, nil, function() look().texture = entry.name end)
    tile.picture = tile:CreateTexture(nil, "ARTWORK")
    tile.picture:SetPoint("TOPLEFT", 9, -9)
    tile.picture:SetPoint("TOPRIGHT", -9, -9)
    tile.picture:SetHeight(13)
    tile.picture:SetTexture(entry.path)
    tile.picture:SetVertexColor(unpack(C.accent))
    return tile
end

--------------------------------------------------------------------------------
-- General page
--------------------------------------------------------------------------------
local function ConfirmReset()
    StaticPopupDialogs["NUGSCOMBOBAR_RESET"] = StaticPopupDialogs["NUGSCOMBOBAR_RESET"] or {
        text = "Reset every nugsComboBar setting on this character?\n\nSaved profiles are kept.",
        button1 = YES or "Yes", button2 = NO or "No",
        OnAccept = function()
            NCB.ResetAll()
            NCB.Print("reset to defaults.")
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("NUGSCOMBOBAR_RESET")
end

local function BuildGeneralPage()
    local page = window:Page({
        key = "general", label = "General", icon = "tune",
        subtitle = "When the display shows, and where it sits.",
    })

    local card = page:Card("When to show")
    card:Switch({
        label = "Turn on nugsComboBar", desc = "Off hides the pips and both resource bars.",
        get = function() return NCB.db.enabled end,
        set = function(v)
            NCB.db.enabled = v
            NCB.ApplyAll()
        end,
        default = function() return NCB.defaults.enabled end,
    })
    card:Segment(Setting("behaviour", "visibility", { label = "Show the pips", below = true, options = NCB.VISIBILITY }))
    local function Fades() return behaviour().visibility ~= "always" end
    card:Slider(Setting("behaviour", "fadeAlpha", { label = "Otherwise dim to", min = 0, max = 1, step = 0.05,
        percent = true, show = Fades }))
    card:Slider(Setting("behaviour", "fadeTime", { label = "Fade time", min = 0, max = 1, step = 0.05,
        format = "%.2f s", show = Fades }))
    for _, opt in ipairs(NCB.HIDE_OPTIONS) do
        card:Switch(Setting("hideWhen", opt.key, { label = opt.label, desc = opt.tip },
            function() if NCB.RecheckHide then NCB.RecheckHide() end end))
    end

    card = page:Card("Position of the pips")
    card:Button({
        label = "Drag it on screen",
        desc = "Puts this window away until you lock the pips and bars again.",
        button = "Unlock", icon = "unlock",
        func = function() NCB.Display:ToggleLock(false) end,
    })
    -- The offsets count from whichever part of the screen the row was last dropped on. The
    -- default is only a place worth going back to while that is still the middle.
    local function Offset(key, label, reach)
        local d = NCB.defaults.anchor
        card:Slider({
            label = label, min = -reach, max = reach, step = 1,
            get = function() return NCB.db.anchor[key] end,
            set = function(v) NCB.db.anchor[key] = v end,
            default = function()
                local a = NCB.db.anchor
                return a.point == d.point and a.relPoint == d.relPoint and d[key] or a[key]
            end,
        })
    end
    Offset("x", "Horizontal position", 900)
    Offset("y", "Vertical position", 700)
    card:Slider(Setting("anchor", "scale", { label = "Scale", min = 0.5, max = 3, step = 0.05, percent = true }))

    card = page:Card("Other")
    card:Switch(Setting("behaviour", "previewInOptions", {
        label = "Demo on screen while this window is open",
        desc = "Your real pips fill and empty, so there is something to look at.",
    }, function() NCB.Display:SetPreview(behaviour().previewInOptions) end))
    card:Switch({
        label = "Minimap button",
        get = function() return not NCB.db.minimapHidden end,
        set = function(v)
            NCB.db.minimapHidden = not v
            NCB.SetMinimapShown(v)
        end,
        default = function() return not NCB.defaults.minimapHidden end,
    })
    card:Button({
        label = "Start over", desc = "Every setting on this character. Saved profiles are kept.",
        button = "Reset...", icon = "revert", kind = "danger", func = ConfirmReset,
    })
    card:Note("Chat commands: |cffffd479/ncb unlock|r, |cffffd479lock|r, |cffffd479test|r, |cffffd479on|r, "
        .. "|cffffd479off|r, |cffffd479minimap|r, |cffffd479diag|r and |cffffd479reset|r. "
        .. "|cffffd479/ncb help|r says what each one does.")
end

--------------------------------------------------------------------------------
-- Appearance page
--------------------------------------------------------------------------------
-- The resource bars borrow the pips' font and number colour, so those settings matter
-- whenever either one prints a number.
local function BarNumber(id)
    local bar = NCB.db[id]
    return bar.enabled and bar.textMode ~= "none"
end
local function AnyNumber()
    return look().countMode ~= "none" or BarNumber("power") or BarNumber("power2")
end

local function BuildAppearancePage()
    local page = window:Page({
        key = "appearance", label = "Appearance", icon = "layers",
        subtitle = "What a pip looks like, filled and empty.",
    })

    local card = page:Card("Shape")
    Tiles(page, card, NCB.SHAPES, #NCB.SHAPES, SHAPE_H, ShapeTile,
        function(shape) return look().shape == shape.key end)

    card = page:Card("Theme")
    Tiles(page, card, NCB.THEMES, #NCB.THEMES, THEME_H, ThemeTile,
        function(theme) return (look().theme or "flat") == theme.key end)

    card = page:Card("Size")
    -- Up to 250 because a pip and a bar are the same setting here, and a bar wants the
    -- width of a resource bar rather than of one combo point.
    card:Slider(Look("pipWidth", { label = "Width", min = 4, max = 250, step = 1, format = "%d px" }))
    card:Slider(Look("pipHeight", { label = "Height", min = 4, max = 120, step = 1, format = "%d px" }))
    card:Slider(Look("spacing", { label = "Space between", min = 0, max = 30, step = 1, format = "%d px" }))
    card:Segment(Look("direction", { label = "Fills towards", options = NCB.DIRECTIONS }))

    -- The game's own textures as tiles. LibSharedMedia can add dozens more, which are left
    -- to a list.
    card = page:Card("Texture")
    Tiles(page, card, NCB.STOCK_TEXTURES, 3, TEXTURE_H, TextureTile,
        function(entry) return look().texture == entry.name end)
    card:Dropdown(Media("texture", "look", "texture", { label = "All textures",
        show = function() return #NCB.TextureList() > #NCB.STOCK_TEXTURES end }))

    card = page:Card("Border")
    local function NoBorder() return look().emptyStyle == "none" end
    local function Bordered() return look().showBorder end
    card:Switch(Look("showBorder", { label = "Draw a border", grey = NoBorder }))
    card:Slider(Look("borderSize", { label = "Thickness", min = 1, max = 6, step = 1, format = "%d px",
        show = Bordered, grey = NoBorder }))
    card:Color(Look("colorBorder", { label = "Colour", alpha = true, show = Bordered, grey = NoBorder }))
    card:Note("Not drawn while empty pips are set to Nothing.", NoBorder)

    card = page:Card("Empty pips")
    card:Segment(Look("emptyStyle", { label = "Shown as", options = NCB.EMPTY_STYLES }))
    local function Dimmed() return look().emptyStyle == "dim" end
    card:Slider(Look("emptyAlpha", { label = "Opacity", min = 0, max = 1, step = 0.05, percent = true, show = Dimmed }))
    card:Color(Look("colorEmpty", { label = "Colour", alpha = true, show = Dimmed }))
    card:Note("|cffff8080There is no border to outline them with.|r Turn on Draw a border above.",
        function() return look().emptyStyle == "hollow" and not look().showBorder end)

    card = page:Card("Number")
    card:Segment(Look("countMode", { label = "Count", options = NCB.COUNT_MODES }))
    card:Dropdown(Media("font", "look", "font", { label = "Font", show = AnyNumber }))
    card:Slider(Look("fontSize", { label = "Size", min = 6, max = 32, step = 1, show = AnyNumber }))
    card:Segment(Look("fontOutline", { label = "Outline", options = NCB.OUTLINES, show = AnyNumber }))
    card:Color(Look("colorText", { label = "Colour", show = AnyNumber }))
    card:Note("The resource bars use the same font and colour.",
        function() return BarNumber("power") or BarNumber("power2") end)
end

--------------------------------------------------------------------------------
-- Effects page
--------------------------------------------------------------------------------
local function BuildEffectsPage()
    local page = window:Page({
        key = "effects", label = "Effects", icon = "star",
        subtitle = "What moves and lights up as you gain points.",
    })

    local card = page:Card("Finisher flash")
    local flash = Look("maxFx", {
        label = "When the row fills", desc = "Your spec's own effect.", options = NCB.FINISHER_MODES })
    -- Settings from before there was a Powerful look hold true or false here.
    flash.get = function() return NCB.FinisherMode(look()) end
    card:Segment(flash)
    card:Note("The game can hide your resource's count from addons. While it does, only the quiet part of the effect plays.",
        function() return CountMayHide() and NCB.FinisherMode(look()) ~= "off" end)

    -- Two separate tells for a full row, either, both or neither. The glow's strength and
    -- colour also belong to the Orb theme's haloes and the Socketed theme's sigil.
    card = page:Card("At maximum")
    local function GlowUsed() return look().fullGlow or (look().theme or "flat") ~= "flat" end
    card:Switch(Look("fullGlow", { label = "Glow every pip", desc = "The whole row lights up when it is full." }))
    card:Switch(Look("fullGlowPulse", { label = "Let the glow breathe", desc = "A slow pulse instead of a steady light.",
        show = function() return look().fullGlow end }))
    card:Slider(Look("fullGlowStrength", { label = "Glow strength", min = 0.1, max = 1.5, step = 0.05,
        percent = true, show = GlowUsed }))
    card:Color(Look("colorFullGlow", { label = "Glow colour",
        show = function() return look().fullGlow or look().theme == "socket" end }))
    card:Switch(Look("fullHighlight", { label = "Recolour the pips", desc = "Works with the glow or without it." }))
    card:Color(Look("colorFull", { label = "Colour at maximum",
        show = function() return look().fullHighlight end }))

    card = page:Card("When a pip fills")
    card:Switch(Look("animate", { label = "Pop the new pip" }))
    card:Slider(Look("gainPop", { label = "How big a pop", min = 1, max = 1.6, step = 0.02, percent = true,
        show = function() return look().animate end }))
    card:Note("The game can hide your resource's count from addons. While it does, pips fill without a pop.",
        function() return CountMayHide() and look().animate end)

    -- Only these two have points worth double, and only on retail.
    card = page:Card("Supercharged points", function()
        return not NCB.IS_FOREVER and (NCB.Resources.class == "ROGUE" or NCB.Resources.class == "DRUID")
    end)
    card:Switch(Look("glow", { label = "Glow on Supercharged points", desc = "They are always drawn in gold." }))
    card:Slider(Look("glowAlpha", { label = "Glow strength", min = 0, max = 1, step = 0.05, percent = true,
        show = function() return look().glow end }))
end

--------------------------------------------------------------------------------
-- Class resources page
--------------------------------------------------------------------------------
-- Where a name starts in the list of other classes' resources.
local NAME_X = 66

-- Puts a row's words under the name of the resource it belongs to.
local function Indent(row)
    local fit = row.Fit
    function row:Fit(width)
        local height = fit(self, width - NAME_X)
        for _, text in pairs({ self.label, self.desc }) do
            local point, _, _, x, y = text:GetPoint(1)
            text:SetPoint(point, x + NAME_X, y)
        end
        self.line:SetPoint("TOPLEFT", 16 + NAME_X, 0)
        return height
    end
end

-- What can be set for one resource. `key` and `there` are functions, because which one is
-- yours changes with the spec. Returns the rows.
local function ResourceRows(card, key, there)
    local function res() return NCB.ResourceByKey(key()) end
    local function cfg() return NCB.ResourceConfig(key()) end
    local function Off() return not cfg().enabled end
    -- A cap too big for pips is drawn as a bar without being asked.
    local function IsBar()
        return cfg().barMode or (key() == MyKey() and (NCB.Resources.barSpan or 1) > 1)
    end

    local rows = {}
    rows[1] = card:Color({
        label = "Colour", show = there, grey = Off,
        get = function() return cfg().color end,
        default = function() return res().color end,
    })
    rows[2] = card:Switch({
        label = "Draw as one bar", desc = "How full you are, instead of how many you have.",
        show = there, grey = Off,
        get = function() return cfg().barMode end,
        set = function(v)
            cfg().barMode = v
            -- A bar with no number on it is the one thing this is not for. Said out loud,
            -- because the number is shared and turning it on affects every resource.
            if v and look().countMode == "none" then
                look().countMode = "center"
                NCB.Print("turned the number on so the bar has something to read; "
                          .. "it is on the Appearance page, under Number, if you want it elsewhere.")
            end
            NCB.Resources:Refresh()
        end,
        default = function() return false end,
    })
    -- A percentage of the bar and not a number of points, so it cannot be wrong about what
    -- the points are: Insanity reads 0 to 100 and has been stored at ten times that.
    rows[3] = card:Slider({
        label = "Mark on the bar", min = 0, max = 100, step = 1, format = "%d%%",
        show = function() return there() and IsBar() end, grey = Off,
        get = function() return cfg().markAt or 0 end,
        set = function(v)
            cfg().markAt = v
            -- Where the line goes is worked out when the resource is resolved, because it
            -- can come from a spell's cost.
            NCB.Resources:Refresh()
        end,
        default = function() return 0 end,
    })
    rows[4] = card:Note(function() return "At 0% the mark follows what " .. (res().markSpell or "") .. " costs." end,
        function() return there() and IsBar() and res().markSpell ~= nil end)
    rows[5] = card:Switch({
        label = "Hide Blizzard's version", desc = "In a fight, this waits until the fight is over.",
        show = function() return there() and res().blizz ~= nil end, grey = Off,
        get = function() return cfg().hideBlizzard end,
        set = function(v)
            cfg().hideBlizzard = v
            NCB.Resources:ApplyBlizzardVisibility()
        end,
        default = function() return true end,
    })
    return rows
end

local function SetDrawn(key, v)
    NCB.ResourceConfig(key).enabled = v
    NCB.Resources:Refresh()
end

local HEAD_H = 44

-- Another class's resource in the list: its colour, its name, who has it and whether it is
-- drawn. Clicking it unfolds the rest, clicking the colour changes it.
local function ResourceHead(res, folds)
    local head = CreateFrame("Button")
    head.kitLabel = res.label
    local arrow = Kit.Glyph(head, "chevronR", 9, Kit.C.sub)
    arrow:SetPoint("LEFT", 0, 0)

    local swatch = CreateFrame("Button", nil, head)
    swatch:SetSize(34, 20)
    swatch:SetPoint("LEFT", 19, 0)
    local rim = Kit.Panel(swatch, 5, { 0.4, 0.4, 0.4, 1 }, { 0.42, 0.46, 0.53, 1 })
    swatch:SetScript("OnClick", function()
        local c = NCB.ResourceConfig(res.key).color
        Kit.PickColor(c[1], c[2], c[3], 1, false, function(r, g, b)
            local now = NCB.ResourceConfig(res.key).color
            now[1], now[2], now[3] = r, g, b
            window:Changed()
        end)
    end)
    swatch:SetScript("OnEnter", function(self)
        rim:SetRim(unpack(C.accent))
        Kit.ShowTip(self, nil, "Change the colour")
    end)
    swatch:SetScript("OnLeave", function()
        rim:SetRim(0.42, 0.46, 0.53, 1)
        GameTooltip:Hide()
    end)

    local name = Kit.Text(head, res.label, 12.5)
    name:SetPoint("LEFT", NAME_X, 7)
    local who = Kit.Text(head, res.who, 10.5, Kit.C.sub)
    who:SetPoint("LEFT", NAME_X, -8)

    local toggle = Kit.Toggle(head, function()
        SetDrawn(res.key, not NCB.ResourceConfig(res.key).enabled)
        window:Changed()
    end)
    toggle:SetPoint("RIGHT")
    toggle:SetScript("OnEnter", function(self) Kit.ShowTip(self, nil, "Draw this resource") end)
    toggle:SetScript("OnLeave", function() GameTooltip:Hide() end)

    head:SetScript("OnEnter", function() arrow:SetVertexColor(1, 1, 1) end)
    head:SetScript("OnLeave", function() arrow:SetVertexColor(unpack(Kit.C.sub)) end)
    head:SetScript("OnClick", function()
        folds.open = folds.open ~= res.key and res.key or nil
        window:Refresh()
    end)
    function head.Refresh()
        local cfg = NCB.ResourceConfig(res.key)
        arrow:SetGlyph(folds.open == res.key and "chevron" or "chevronR")
        rim:SetFill(cfg.color[1], cfg.color[2], cfg.color[3], 1)
        swatch:SetAlpha(cfg.enabled and 1 or 0.4)
        name:SetTextColor(unpack(cfg.enabled and Kit.C.text or Kit.C.sub))
        toggle:SetOn(cfg.enabled)
    end
    return head
end

local function BuildResourcesPage()
    local page = window:Page({
        key = "colours", label = "Class resources", icon = "drop",
        subtitle = "Colours, and how each resource is drawn.",
    })

    -- Yours ---------------------------------------------------------------------
    local function Mine() return MyKey() ~= nil end
    local function MineIs(key) return function() return MyKey() == key end end
    local card = page:Card(function()
        local res = NCB.ResourceByKey(MyKey())
        return res and "Yours: |cffffd56b" .. res.label .. "|r" or "Yours"
    end)
    card:Note("This spec has no class resource, so it gets no pips. Its Energy, Rage, Mana and so on are on the Resource bars page.",
        function() return not Mine() end)
    card:Switch({
        label = "Draw this resource", show = Mine,
        get = function() return NCB.ResourceConfig(MyKey()).enabled end,
        set = function(v) SetDrawn(MyKey(), v) end,
        default = function() return true end,
    })
    ResourceRows(card, MyKey, Mine)

    -- What only one class has.
    local function Redetect() NCB.Resources:Refresh() end
    card:Switch(Setting("extras", "comboAnticipation", {
        label = "Add pips when your maximum goes up", desc = "For talents that let you hold more than five.",
        show = MineIs("combo") }, Redetect))
    card:Switch(Setting("extras", "runeCooldowns", {
        label = "Sweep a spent rune as it recharges", show = ClassIs("DEATHKNIGHT") }))
    card:Switch(Setting("extras", "stagger", {
        label = "Stagger bar", desc = "Brewmaster only. Turns yellow, then red, as your Stagger builds.",
        show = ClassIs("MONK") }, Redetect))
    card:Slider(Look("staggerHeight", { label = "Stagger bar height", min = 2, max = 24, step = 1, format = "%d px",
        show = function() return NCB.Resources.class == "MONK" and NCB.db.extras.stagger end }))

    -- What is worth knowing about it, if anything is.
    local function About()
        local key = MyKey()
        if not key then return nil end
        if not NCB.Resources.key then return "Drawn while you are in Cat Form." end
        if key == "soulFragments" then return "The shard you are building shows as a partly filled pip." end
        if not CountMayHide() then return nil end
        return "Read from " .. (NCB.ResourceByKey(key).aura and "buff stacks" or "a cast count")
            .. ". The game can hide those from addons; the pips then fill but do not animate."
    end
    card:Note(function() return About() or "" end, function() return About() ~= nil end)

    -- Everybody else's ----------------------------------------------------------
    -- All of them and not just this class's: a profile saved here can be loaded on any
    -- other character. WoW Forever has only combo points.
    local folds = {}
    local function Listed(res)
        return res.key ~= MyKey() and (not NCB.IS_FOREVER or res.key == "combo")
    end
    card = page:Card("Other classes", function()
        for _, res in ipairs(NCB.RESOURCES) do if Listed(res) then return true end end
        return false
    end)
    for _, res in ipairs(NCB.RESOURCES) do
        local row = card:Custom(ResourceHead(res, folds), HEAD_H, { show = function() return Listed(res) end })
        -- A list row fills its line, without the room a setting leaves above and below.
        function row:Fit()
            self.control:ClearAllPoints()
            self.control:SetPoint("LEFT", 16, 0)
            self.control:SetPoint("RIGHT", -16, 0)
            return HEAD_H
        end
        for _, setting in ipairs(ResourceRows(card, function() return res.key end,
            function() return folds.open == res.key and Listed(res) end)) do Indent(setting) end
    end
end

--------------------------------------------------------------------------------
-- Resource bars page
--------------------------------------------------------------------------------
-- Both bars get the same settings, because they are the same thing pointed at different
-- powers. The second has to be told which; the first asks the game.
local function BarCard(page, id, title, words)
    local function bar() return NCB.db[id] end
    local function On() return bar().enabled end
    local function Numbered() return On() and bar().textMode ~= "none" end
    local function OwnFont() return Numbered() and bar().ownFont end
    local function Bar(key, row)
        row.show = row.show or On
        return Setting(id, key, row)
    end

    local card = page:Card(title)
    card:Switch(Setting(id, "enabled", { label = "Show this bar", desc = words }))
    if id == "power2" then
        local function Label()
            for _, choice in ipairs(NCB.POWER_CHOICES) do
                if choice.key == bar().powerType then return choice.label end
            end
            return ""
        end
        card:Dropdown(Bar("powerType", { label = "Power", text = Label, items = function()
            local out = {}
            for _, choice in ipairs(NCB.POWER_CHOICES) do
                out[#out + 1] = {
                    text = choice.label, checked = choice.key == bar().powerType,
                    func = function() bar().powerType = choice.key; window:Changed() end,
                }
            end
            return out
        end }))
        card:Note(function() return "|cffffd56bHidden for now.|r You have no " .. Label() .. ", or the main bar already shows it." end,
            function() return On() and NCB.Power.bars[2]:Resolve() == nil end)
    end
    card:Slider(Bar("width", { label = "Width", min = 40, max = 400, step = 1, format = "%d px" }))
    card:Slider(Bar("height", { label = "Height", min = 4, max = 60, step = 1, format = "%d px" }))
    card:Dropdown(Media("texture", id, "texture", { label = "Texture", show = On }))
    card:Switch(Bar("showBorder", { label = "Border" }))
    card:Switch(Bar("useClassColor", { label = "Use the game's colour", desc = "Energy is yellow, Rage is red, and so on." }))
    card:Color(Bar("color", { label = "Colour", show = function() return On() and not bar().useClassColor end }))
    card:Segment(Bar("textMode", { label = "Number", options = NCB.POWER_TEXT_MODES }))
    card:Switch({
        label = "Own font for the number", desc = "Off, it uses the font from the Appearance page.",
        show = Numbered,
        get = function() return bar().ownFont end,
        set = function(v)
            -- Starts from what the bar is showing right now, so nothing changes on screen
            -- until one of the font settings does.
            if v and not bar().ownFont then
                local L = look()
                bar().font, bar().fontSize, bar().fontOutline = L.font, L.fontSize, L.fontOutline
            end
            bar().ownFont = v
        end,
        default = function() return NCB.defaults[id].ownFont end,
    })
    card:Dropdown(Media("font", id, "font", { label = "Font", show = OwnFont }))
    card:Slider(Bar("fontSize", { label = "Size", min = 6, max = 32, step = 1, show = OwnFont }))
    card:Segment(Bar("fontOutline", { label = "Outline", options = NCB.OUTLINES, show = OwnFont }))
    card:Switch(Bar("hideWhenFull", { label = "Hide while full",
        desc = "For a power that rests at maximum until you spend it." }))
end

local function BuildBarsPage()
    local page = window:Page({
        key = "bars", label = "Resource bars", icon = "bars",
        subtitle = "Energy, Rage, Mana and the like, next to your pips.",
    })
    BarCard(page, "power", "Main bar", "Whatever you spend. It follows your spec and form by itself.")
    BarCard(page, "power2", "Second bar", "For a class with two at once, such as Mana next to Insanity.")

    local card = page:Card("Both bars", AnyNumber)
    card:Color(Look("colorText", { label = "Number colour", desc = "Shared with the number on the pips." }))
end

--------------------------------------------------------------------------------
-- Profiles page
--------------------------------------------------------------------------------
local PROFILE_ROW = 34
local newName, pickedProfile = "", nil

-- The profile the buttons act on: the one clicked, or else the one loaded.
local function PickedProfile()
    local store = NCB.Profile.account.profiles
    if not (pickedProfile and store[pickedProfile]) then
        pickedProfile = NCB.ProfileStatus() or NCB.ProfileNames()[1]
    end
    return pickedProfile
end

local function SaveProfile(name)
    name = NCB.TrimName(name)
    if name == "" then NCB.Print("give the profile a name first.") return end
    local existed = NCB.Profile.account.profiles[name] ~= nil
    if NCB.SaveProfile(name) then
        NCB.Print((existed and "profile updated: " or "profile saved: ") .. name)
        pickedProfile, newName = name, ""
        NCB.RefreshOptions()
    end
end

local function ConfirmDelete(name)
    StaticPopupDialogs["NUGSCOMBOBAR_DELETE_PROFILE"] = StaticPopupDialogs["NUGSCOMBOBAR_DELETE_PROFILE"] or {
        text = "Delete the nugsComboBar profile \"%s\"?",
        button1 = YES or "Yes", button2 = NO or "No",
        OnAccept = function(_, which)
            if NCB.DeleteProfile(which) then
                NCB.Print("profile deleted: " .. which)
                NCB.RefreshOptions()
            end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("NUGSCOMBOBAR_DELETE_PROFILE", name, nil, name)
end

local function BuildProfilesPage()
    local page = window:Page({
        key = "profiles", label = "Profiles", icon = "user",
        subtitle = "Save a setup here and load it on any of your characters.",
    })

    local card = page:Card("Save this setup")
    local holder = CreateFrame("Frame")
    local field = Kit.Field(holder, {
        placeholder = "Profile name",
        get = function() return newName end,
        set = function(text) newName = text end,
    })
    local save = Kit.Button(holder, "Save", 84, 28, function() SaveProfile(field:GetText()) end, "primary")
    save:SetPoint("TOPRIGHT")
    field:SetPoint("TOPLEFT")
    field:SetPoint("RIGHT", save, "LEFT", -8, 0)
    holder.Refresh = function() field:Sync() end
    card:Custom(holder, 28)
    card:Note("Nothing saves by itself. A change you make stays yours until you save it into a profile, or load another over it.")

    card = page:Card("Saved profiles")
    local function Any() return next(NCB.Profile.account.profiles) ~= nil end
    card:Note("None yet. Name your setup above to save the first one.", function() return not Any() end)
    local list, rows, listRow = CreateFrame("Frame"), {}, nil
    -- How tall the row is has to be known before it is laid out, which is before it is
    -- refreshed.
    function page:onRefresh()
        listRow.controlH = math.max(1, #NCB.ProfileNames()) * PROFILE_ROW - 2
        list:SetHeight(listRow.controlH)
    end
    list.Refresh = function()
        local names, picked = NCB.ProfileNames(), PickedProfile()
        local loaded, same = NCB.ProfileStatus()
        for i, name in ipairs(names) do
            local row = rows[i]
            if not row then
                row = Kit.ListRow(list, { height = PROFILE_ROW - 2 })
                row:SetPoint("TOPLEFT", -8, -(i - 1) * PROFILE_ROW)
                row:SetPoint("TOPRIGHT", 8, -(i - 1) * PROFILE_ROW)
                row.onClick = function(self)
                    pickedProfile = self.profile
                    window:Refresh()
                end
                rows[i] = row
            end
            row.profile, row.kitLabel = name, name
            row:Set({ title = name, selected = name == picked,
                      note = name == loaded and (same and "Loaded" or "Loaded, |cffffd56bchanged since|r") or "" })
            row:Show()
        end
        for i = #names + 1, #rows do rows[i]:Hide() end
    end
    listRow = card:Custom(list, PROFILE_ROW, { show = Any })
    card:Buttons({ show = Any,
        { label = "Load", icon = "import", kind = "primary", func = function()
            local name = PickedProfile()
            if NCB.LoadProfile(name) then NCB.Print("profile loaded: " .. name) end
        end },
        { label = "Save over it", func = function() SaveProfile(PickedProfile()) end },
        { label = "Delete...", icon = "trash", kind = "danger", func = function() ConfirmDelete(PickedProfile()) end },
    })
end

--------------------------------------------------------------------------------
-- Preview
--------------------------------------------------------------------------------
local previewHint, barTitle, barStage, barsOff, caption
local pipSample
local barSamples = {}

local function RenderBars()
    local shown, tall = {}, 0
    for _, bar in ipairs(barSamples) do
        bar.lastMax = nil
        bar:Restyle()
        bar:Update()
        if bar.frame:IsShown() then
            local cfg = bar:cfg()
            shown[#shown + 1] = bar
            bar.fit = math.min(1, (STAGE_W - 40) / cfg.width)
            tall = tall + cfg.height * bar.fit + (#shown > 1 and 14 or 0)
        end
    end
    -- Off, they are only worth the room on the page that turns them on.
    barStage:SetShown(#shown > 0 or window.at == "bars")
    barTitle:SetShown(barStage:IsShown())
    barsOff:SetShown(#shown == 0)
    local y = tall / 2
    for _, bar in ipairs(shown) do
        local h = bar:cfg().height * bar.fit
        bar.frame:SetScale(bar.fit)
        bar.frame:ClearAllPoints()
        bar.frame:SetPoint("CENTER", barStage, "CENTER", 0, (y - h / 2) / bar.fit)
        y = y - h - 14
    end
end

local function RenderPreview()
    RenderBars()
    local small = (pipSample.scale or 1) < NCB.db.anchor.scale - 0.005
    previewHint:SetText(small and ("Shrunk to fit, at %d%% of the real size."):format(pipSample.scale / NCB.db.anchor.scale * 100)
        or "Your pips, filling and emptying.")

    local own = NCB.Resources:Own()
    local words
    if not NCB.db.enabled then words = "nugsComboBar is |cffffd56bturned off|r"
    elseif own then words = "Showing |cffffd56b" .. own.label .. "|r"
    elseif MyKey() then words = "Sample pips: yours are |cffffd56bnot showing|r"
    else words = "Sample pips: this spec |cffffd56bhas none|r" end
    caption:SetText(words)
end

local function BuildPreview(side)
    local title = Kit.Text(side, "Live preview", 12.5)
    title:SetPoint("TOPLEFT", 15, -14)
    previewHint = Kit.Text(side, "", 11, Kit.C.sub)
    previewHint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
    local dot = Kit.Glyph(side, "disc", 7, C.gold)
    dot:SetPoint("BOTTOMLEFT", 16, 16)
    caption = Kit.Text(side, "", 11.5)
    caption:SetPoint("LEFT", dot, "RIGHT", 8, 0)

    -- Lighter than the window, about as light as the world the pips are seen against: on
    -- near-black, dark empty pips and black borders would not show.
    local function Stage(y, h)
        local stage = CreateFrame("Frame", nil, side)
        stage:SetPoint("TOP", 0, y)
        stage:SetSize(STAGE_W, h)
        Kit.Panel(stage, 8, { 0.180, 0.200, 0.245, 1 }, Kit.C.rim)
        -- A finisher can throw sparks a long way. They stop at the edge.
        local holder = CreateFrame("Frame", nil, stage)
        holder:SetPoint("TOPLEFT", 1, -1)
        holder:SetPoint("BOTTOMRIGHT", -1, 1)
        holder:SetClipsChildren(true)
        return stage, holder
    end
    local _, pips = Stage(-60, PIPS_H)
    pipSample = NCB.Display:NewSample(pips, STAGE_W - 50, PIPS_H - 70)

    local bars
    barStage, bars = Stage(-60 - PIPS_H - 42, BARS_H)
    barTitle = Kit.Text(side, "Resource bars", 11, Kit.C.sub)
    barTitle:SetPoint("BOTTOMLEFT", barStage, "TOPLEFT", 1, 8)
    barSamples[1] = NCB.Power.NewSample("power", bars)
    barSamples[2] = NCB.Power.NewSample("power2", bars)
    barsOff = Kit.Text(bars, "Turn a bar on to see it here.", 11.5, Kit.C.sub)
    barsOff:SetPoint("CENTER")
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local moveBar

local function BuildWindow()
    window = Kit.Window({
        name = "nugsComboBarOptions", title = "nugsComboBar", version = NCB.version,
        icon = MEDIA .. "icon",
        width = WIDTH, height = HEIGHT, sideWidth = SIDE_W,
        -- The bars as well as the pips: they share a font and a number colour.
        changed = function()
            NCB.Display:Rebuild()
            NCB.Power:Rebuild()
        end,
        refreshed = function()
            if NCB.char then NCB.char.lastTab = window.at end
            RenderPreview()
        end,
    })

    BuildGeneralPage()
    BuildAppearancePage()
    BuildEffectsPage()
    BuildResourcesPage()
    BuildBarsPage()
    BuildProfilesPage()
    BuildPreview(window.side)

    window:Signature("/ncb")
    window:FootButton(function() return NCB.Display.testing and "Stop the demo" or "Keep the demo on" end,
        function() return NCB.Display.testing and "close" or "play" end,
        function()
            NCB.Display:Test()
            NCB.RefreshOptions()
        end)
    window:FootButton(function() return NCB.db.locked and "Unlock to move" or "Lock in place" end,
        function() return NCB.db.locked and "unlock" or "lock" end,
        function() NCB.Display:ToggleLock(not NCB.db.locked) end)

    -- Run the pips through their range while the window is open, so the colour and glow
    -- settings are acting on something you can see. Opening it while things are unlocked
    -- must not leave two lock buttons on screen, and closing it then must put the bar back
    -- rather than leave no way out.
    window:HookScript("OnShow", function()
        if moveBar then moveBar:Hide() end
        NCB.Display:SetPreview(true)
        NCB.RefreshOptions()
    end)
    window:HookScript("OnHide", function()
        NCB.Display:SetPreview(false)
        if not NCB.db.locked then NCB.OnLockChanged(false) end
    end)

    -- The page it was last left on. The Extras page went into Class resources.
    local last = NCB.char and NCB.char.lastTab
    if last == "extras" then last = "colours" end
    window:Open(window.pages[last or ""] and last or "general")
end

function NCB.RefreshOptions()
    if window and NCB.db then window:Refresh() end
end

--------------------------------------------------------------------------------
-- Move bar
--
-- The settings window usually sits on top of the very things being placed. Unlocking
-- puts it away and shows a small bar instead; locking brings it back where it was.
--------------------------------------------------------------------------------
-- Whether the settings window was open when things were unlocked, so locking puts it back
-- only if it was there to begin with.
local windowWasOpen = false

function NCB.OnLockChanged(locked)
    if not locked then
        if window and window:IsShown() then
            windowWasOpen = true
            window:Hide()
        end
        moveBar = moveBar or Kit.MoveBar({
            name = "nugsComboBarMoveBar",
            title = "Placing the pips and bars", hint = "Drag them to where you want them.",
            lock = "Lock in place", onLock = function() NCB.Display:ToggleLock(true) end,
            buttons = { { label = "Demo", icon = "play", func = function()
                NCB.Display:Test()
                NCB.RefreshOptions()
            end } },
        })
        moveBar:Show()
    else
        if moveBar then moveBar:Hide() end
        if windowWasOpen then
            windowWasOpen = false
            if window then window:Show() end
        end
    end
end

--------------------------------------------------------------------------------
-- Combat
--
-- The settings window closes and the anchor locks the moment a fight starts. Nothing
-- here would be blocked; both states put FAKE data on screen, and sample pips during a
-- real pull cannot be told apart from your own. Nothing reopens when the fight ends.
--------------------------------------------------------------------------------
local combatWatch = CreateFrame("Frame")
combatWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
combatWatch:SetScript("OnEvent", function()
    if NCB.db and not NCB.db.locked then
        -- Not ToggleLock, which prints: a line of chat on every pull is noise. And
        -- windowWasOpen goes first, or locking would open the window as the fight starts.
        windowWasOpen = false
        NCB.Display:SetLocked(true)
        NCB.OnLockChanged(true)
    end
    if window and window:IsShown() then window:Hide() end
    Kit.Menu.Close()
    NCB.Display:StopTest()
end)

function NCB.ToggleOptions()
    if not window then BuildWindow() end
    if window:IsShown() then
        window:Hide()
    elseif InCombatLockdown() then
        -- The pips demo themselves while the window is open.
        NCB.Print("the settings cannot be opened during combat - try again after the fight.")
    else
        window:Show()
        window:Raise()
    end
end

function NCB.InitOptions()
    Kit.GameSettings("nugsComboBar", "Your class resource as a row of configurable pips.", "/ncb", function()
        if not (window and window:IsShown()) then NCB.ToggleOptions() end
    end)
end
