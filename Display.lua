--------------------------------------------------------------------------------
-- nugsComboBar
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsComboBar  -  Display.lua
-- The pips themselves: one draggable anchor, a row of pips chained off it, and an
-- optional Stagger bar underneath. The settings window's preview is drawn here too, by
-- the same code on another frame, so it cannot disagree with the real thing.
--
-- THE ONE IDEA THIS FILE IS BUILT ON
-- Pip number `i` is a StatusBar whose range is (i-1, i), and every pip is fed the
-- SAME raw resource value. Pip 3 fills exactly when the value passes 3, and no Lua
-- code ever compares, divides or subtracts anything. That matters because in 12.0
-- some resources - buff stacks especially - arrive as secret values that may not be
-- used in arithmetic at all. Handing the raw number to a widget and letting the
-- widget do the division is the whole trick, and it costs nothing for the resources
-- that are still plain numbers.
--
-- It also gets fractional resources right for free: Destruction reads its shards in
-- tenths, so the shard being built shows as a part-filled pip without a special case.
--
-- SHAPES
-- A pip is the user's chosen bar texture seen through a hole. The hole is a
-- MaskTexture anchored to the PIP rather than to the fill, which is what keeps a
-- half-filled circle looking like a half-filled circle instead of a squashed one.
--------------------------------------------------------------------------------
local ADDON_NAME, NCB = ...

local Display = {}
NCB.Display = Display

-- A ROW is one drawing of the resource: { frame, pips, number, stagger, sigil,
-- lastPlain }. `main` is the one on your screen, on `anchor`; `samples` are the
-- settings window's.
local anchor, main, lockLabel
local samples = {}
local testValue, testDirection = 0, 1

-- Forward declaration: the demo cycle is defined at the bottom of the file but the
-- drawing code above has to ask whether it is running.
local Cycling

local MASK_PATH    = "Interface\\AddOns\\nugsComboBar\\mask-%s"
local MASKPAD_PATH = "Interface\\AddOns\\nugsComboBar\\maskpad-%s"
local MASKINV_PATH = "Interface\\AddOns\\nugsComboBar\\maskinv-%s"
local GLOW_PATH    = "Interface\\AddOns\\nugsComboBar\\glow-%s"
-- Orb shading and halo, one of each per shape (themes.js in nugsComboBar-art). Both
-- follow the outline: a single radial shading made every shape but the circle read
-- as a blown-out blob, and a halo with a lit core bleached the pip it sat on.
local SHADE_PATH   = "Interface\\AddOns\\nugsComboBar\\shade-%s"
local HALO_PATH    = "Interface\\AddOns\\nugsComboBar\\halo-%s"
local SHINE_PATH   = "Interface\\AddOns\\nugsComboBar\\shine"
local SIGIL_PATH   = "Interface\\AddOns\\nugsComboBar\\sigil"

-- Orb halo strength, as a fraction of the user's "at maximum" glow strength. Lit
-- pips glow a little all the time; a capped row still glows clearly harder.
local HALO_ALPHA   = 0.45

-- glow-*.blp draws its shape at this fraction of the texture and spends the rest on
-- the halo. Must match SHAPE_SCALE in nugsComboBar-art\glow.js, or the lit core
-- stops lining up with the pip it is meant to be lighting.
local GLOW_TEX_SCALE = 0.62

-- maskinv-*.blp and maskpad-*.blp do the same, to keep a margin all round the shape.
-- Must match INV_SCALE in nugsComboBar-art\masks.js. maskinv-rect fills its texture.
local MASKINV_SCALE = 0.75

-- A hair under a whole point. The "row is full" overlay is a StatusBar ranged
-- (max - EPS, max), so it reads as a plain on/off for integer resources while still
-- being driven entirely by the widget - the comparison a secret value would refuse.
local EPS = 0.001

-- A sample may be drawn with some settings swapped for others: a picture of the Orb
-- theme while you are using Flat. Set only for as long as that one row is being drawn.
local lookNow
local function look()      return lookNow or NCB.db.look end
local function behaviour() return NCB.db.behaviour end

--------------------------------------------------------------------------------
-- Pip construction
--------------------------------------------------------------------------------
local function NewPip(row, index)
    local pip = CreateFrame("Frame", nil, row.frame)
    pip.row = row.frame
    pip.index = index

    -- Masks shape everything. The outer one traces the border, the inner one
    -- everything inside it, and each is anchored to the PIP rather than to the
    -- texture it masks - that is what makes a partly filled circle clip to a circle
    -- instead of squashing into an ellipse as it fills.
    --
    -- Each is created on the same frame as the texture it masks. A mask can reach
    -- across frames, but the fill lives on a StatusBar child and this is not worth
    -- being clever about: an extra MaskTexture per pip costs nothing, and the pips
    -- top out at ten.
    pip.masks = {}
    local function NewMask(owner)
        local m = owner:CreateMaskTexture()
        pip.masks[#pip.masks + 1] = m
        return m
    end

    pip.maskOuter = NewMask(pip)
    pip.maskOuter:SetAllPoints(pip)
    pip.maskInner = NewMask(pip)

    -- Opaque outside the shape, clear inside. Masks INTERSECT and there is no
    -- subtract, so this is the only way to get a ring: keep what is inside the pip
    -- and outside the inset, at exactly the border thickness. Drawing the border as
    -- a solid shape instead made "dimmed pip" and "outline only" identical - both
    -- were a filled blob, one with a 25% overlay on it.
    pip.maskInnerInv = NewMask(pip)

    pip.border = pip:CreateTexture(nil, "BACKGROUND")
    pip.border:SetAllPoints(pip)
    pip.border:AddMaskTexture(pip.maskOuter)
    pip.border:AddMaskTexture(pip.maskInnerInv)

    pip.empty = pip:CreateTexture(nil, "BORDER")
    pip.empty:AddMaskTexture(pip.maskInner)

    pip.bar = CreateFrame("StatusBar", nil, pip)
    pip.bar:SetFrameLevel(pip:GetFrameLevel() + 1)
    pip.barTex = pip.bar:CreateTexture(nil, "ARTWORK")
    pip.bar:SetStatusBarTexture(pip.barTex)
    pip.maskBar = NewMask(pip.bar)
    pip.barTex:AddMaskTexture(pip.maskBar)

    -- Lights the whole row the moment the resource caps. Ranged rather than
    -- branched, for the reason EPS exists.
    pip.full = CreateFrame("StatusBar", nil, pip)
    pip.full:SetFrameLevel(pip.bar:GetFrameLevel() + 1)
    pip.fullTex = pip.full:CreateTexture(nil, "ARTWORK")
    pip.full:SetStatusBarTexture(pip.fullTex)
    pip.maskFull = NewMask(pip.full)
    pip.fullTex:AddMaskTexture(pip.maskFull)

    -- THEMES. Everything below that only belongs on a FILLED pip is a StatusBar fed
    -- the same raw value as pip.bar, for the same reason pip.bar is one: a secret
    -- value can be shown but not compared, so the widget has to decide what is lit.

    -- Orb: shading over the fill. Above pip.full so a recoloured capped row is
    -- shaded too. orb-shade.blp is shapeless; the mask makes it the pip's shape.
    pip.shade = CreateFrame("StatusBar", nil, pip)
    pip.shade:SetFrameLevel(pip.full:GetFrameLevel() + 1)
    pip.shadeTex = pip.shade:CreateTexture(nil, "ARTWORK")
    pip.shade:SetStatusBarTexture(pip.shadeTex)
    pip.maskShade = NewMask(pip.shade)
    pip.shadeTex:AddMaskTexture(pip.maskShade)
    pip.shade:Hide()

    -- Orb: a soft halo round each lit pip, in the resource's own colour. The same
    -- glow-*.blp the "at maximum" glow uses, just quieter and always on.
    pip.halo = CreateFrame("StatusBar", nil, pip)
    pip.halo:SetFrameLevel(pip.shade:GetFrameLevel())
    pip.haloTex = pip.halo:CreateTexture(nil, "BACKGROUND")
    pip.haloTex:SetBlendMode("ADD")
    pip.halo:SetStatusBarTexture(pip.haloTex)
    pip.halo:Hide()

    -- Orb: the light that sweeps across a pip as it fills. Not a StatusBar: it is
    -- only ever started by Pop, which only runs on a plain value.
    pip.shineLayer = CreateFrame("Frame", nil, pip)
    pip.shineLayer:SetAllPoints(pip)
    pip.shineLayer:SetFrameLevel(pip.shade:GetFrameLevel() + 2)
    pip.shine = pip.shineLayer:CreateTexture(nil, "OVERLAY")
    pip.shine:SetTexture(SHINE_PATH)
    pip.shine:SetBlendMode("ADD")
    pip.shine:SetRotation(-0.35)
    pip.maskShine = NewMask(pip.shineLayer)
    pip.shine:AddMaskTexture(pip.maskShine)
    pip.shine:Hide()

    -- Socketed: a carved socket behind the pip, drawn from the pip's own mask used
    -- as a plain texture (it is white with the shape in its alpha). Larger than the
    -- pip, so close-set pips run together into one carved strip.
    pip.socketRim = pip:CreateTexture(nil, "BACKGROUND", nil, -8)
    pip.socketWell = pip:CreateTexture(nil, "BACKGROUND", nil, -7)
    pip.socketRim:Hide()
    pip.socketWell:Hide()

    -- A threshold line, on its own frame ABOVE the fills.
    --
    -- Not a texture on `pip`: pip.bar and pip.full are child FRAMES at higher frame
    -- levels, and a child frame's textures draw over the parent's whatever draw layer
    -- the parent's are on. A mark on the pip itself is therefore painted over by the
    -- fill the moment the bar reaches it - and invisible from the start on a bar whose
    -- empty backing is opaque, which is why the first version of this showed nothing.
    pip.markLayer = CreateFrame("Frame", nil, pip)
    pip.markLayer:SetAllPoints(pip)
    pip.markLayer:SetFrameLevel(pip:GetFrameLevel() + 6)
    pip.mark = pip.markLayer:CreateTexture(nil, "OVERLAY")
    pip.mark:SetTexture("Interface\\Buttons\\WHITE8X8")
    pip.mark:Hide()

    pip.glow = pip:CreateTexture(nil, "OVERLAY")
    pip.glow:SetTexture("Interface\\Buttons\\WHITE8X8")
    pip.glow:SetBlendMode("ADD")
    pip.glow:AddMaskTexture(pip.maskOuter)
    pip.glow:Hide()

    -- "Resource is full" glow. A StatusBar rather than a texture for the same reason
    -- pip.full is one: whether the row is capped is a comparison, and a secret value
    -- may not be compared. Ranged (max - EPS, max) and fed the raw value, so the
    -- widget decides and every pip lights at the same instant.
    --
    -- It is larger than the pip because glow-*.blp draws its shape at GLOW_TEX_SCALE
    -- of the texture and spends the rest on the halo; sizing the frame by the
    -- reciprocal is what lines the lit core up with the pip underneath.
    pip.fullGlow = CreateFrame("StatusBar", nil, pip)
    pip.fullGlow:SetFrameLevel(pip.shade:GetFrameLevel() + 1)
    pip.fullGlowTex = pip.fullGlow:CreateTexture(nil, "OVERLAY")
    pip.fullGlowTex:SetBlendMode("ADD")
    pip.fullGlow:SetStatusBarTexture(pip.fullGlowTex)
    pip.fullGlow:Hide()

    -- Recharge sweep for runes and essence. The template has outlived several
    -- expansions, but it is still a Blizzard template, so a client without it loses
    -- the sweep and nothing else.
    local ok, cd = pcall(CreateFrame, "Cooldown", nil, pip, "CooldownFrameTemplate")
    if ok and cd then
        cd:SetAllPoints(pip)
        cd:SetDrawEdge(false)
        cd:SetDrawBling(false)
        cd:SetHideCountdownNumbers(true)
        cd:SetReverse(true)
        pip.cd = cd
    end

    return pip
end

--------------------------------------------------------------------------------
-- Error trapping
--
-- One bad widget call used to abandon the rest of the styling pass silently: the
-- pips still drew, but everything after the failing line - colours, glow, layout -
-- never ran, which looks exactly like "the options do nothing". Now a failure is
-- caught, counted and reported by /ncb diag instead of vanishing.
--------------------------------------------------------------------------------
NCB.errors = {}

local function Guard(label, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and not NCB.errors[label] then
        NCB.errors[label] = tostring(err)
        NCB.Print("|cffff8080error in " .. label .. "|r - see |cffffd479/ncb diag|r")
    end
    return ok
end
NCB.Guard = Guard

-- Everything size-, colour- and texture-dependent, applied once per rebuild rather
-- than on every value change.
-- Split into independently guarded phases. The masks are the one part of this that
-- depends on client behaviour I cannot verify from outside the game, so a failure
-- there must not be allowed to take the colours and the glow down with it - which is
-- exactly what a single flat function did.
-- A pip's size, which in bar mode is the whole row's worth.
local function PipSize()
    local L = look()
    local span = math.max(1, NCB.Resources.barSpan or 1)
    if span == 1 then return L.pipWidth, L.pipHeight end

    local horizontal = (L.direction == "right" or L.direction == "left")
    local total = span * (horizontal and L.pipWidth or L.pipHeight)
                  + (span - 1) * L.spacing
    if horizontal then return total, L.pipHeight end
    return L.pipWidth, total
end

-- The game puts a texture's edges on whole pixels unless told not to, each texture on
-- its own. That keeps a rectangle sharp, but it moves the layers of a curved pip apart
-- by up to a pixel, which shows as a border thicker on one side than the other.
local function SetSnapping(region, on)
    if region.SetSnapToPixelGrid and region.SetTexelSnappingBias then
        if region.snapBias == nil then
            region.snapBias = region.GetTexelSnappingBias and region:GetTexelSnappingBias() or 1
        end
        region:SetSnapToPixelGrid(on)
        region:SetTexelSnappingBias(on and region.snapBias or 0)
    end
end

local function StylePip(pip, res, cfg)
    local L = look()
    local w, h = PipSize()
    local inset = L.showBorder and L.borderSize or 0
    local R = NCB.Resources
    local shape = NCB.ResolveShape(L.shape, res and res.key, R.class, (R.barSpan or 1) > 1)

    -- The art is several times larger than a pip. TRILINEAR lets the game use the
    -- smaller copies stored in each file; its default reads a few texels of the big one
    -- and skips the rest, which turns a curved border into dots and steps. Not for a
    -- rectangle, which has no curve to smooth, nor for a long bar, where the smaller
    -- copies would blur the ends.
    local smooth = shape ~= "rect" and math.max(w, h) <= math.min(w, h) * 2.5
    local filter = smooth and "TRILINEAR" or "LINEAR"

    -- A smooth shape is drawn inside a margin. One that reaches the end of its texture
    -- has its last part-covered pixels cut off square, and a circle grows a stub.
    local maskPath = (smooth and MASKPAD_PATH or MASK_PATH):format(shape)
    local maskScale = smooth and MASKINV_SCALE or 1

    -- Lays a region so the shape in its texture ends `cut` inside the pip's edge.
    local function Fit(region, cut, scale)
        region:ClearAllPoints()
        region:SetPoint("CENTER", pip, "CENTER", 0, 0)
        region:SetSize(math.max(1, w - cut * 2) / scale, math.max(1, h - cut * 2) / scale)
    end

    ------------------------------------------------------------------ geometry
    Guard("geometry", function()
        pip:SetSize(w, h)
        for _, region in ipairs({ pip.empty, pip.bar, pip.full, pip.shade }) do
            region:ClearAllPoints()
            region:SetPoint("TOPLEFT", pip, "TOPLEFT", inset, -inset)
            region:SetPoint("BOTTOMRIGHT", pip, "BOTTOMRIGHT", -inset, inset)
        end
        pip.glow:ClearAllPoints()
        pip.glow:SetPoint("TOPLEFT", pip, "TOPLEFT", -2, 2)
        pip.glow:SetPoint("BOTTOMRIGHT", pip, "BOTTOMRIGHT", 2, -2)

        -- Past the pip's edge, so the mask is what ends a curved border and not the
        -- edge of the texture being masked.
        local over = smooth and 2 or 0
        pip.border:ClearAllPoints()
        pip.border:SetPoint("TOPLEFT", pip, "TOPLEFT", -over, over)
        pip.border:SetPoint("BOTTOMRIGHT", pip, "BOTTOMRIGHT", over, -over)
    end)

    --------------------------------------------------------------------- masks
    -- Every mask must be both textured AND anchored. A MaskTexture with no points
    -- has no size and silently masks nothing, which is what left the border a solid
    -- blob and made "outline only" identical to "dimmed".
    local masksOK = Guard("masks", function()
        for _, m in ipairs(pip.masks) do
            if m ~= pip.maskInnerInv then
                m:SetTexture(maskPath,
                             "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", filter)
            end
        end
        -- CLAMP, not CLAMPTOBLACKADDITIVE: this mask is anchored to the INSET rect,
        -- so the border band lies outside its bounds, and clamping to black there
        -- would erase the one part of the border meant to survive. Every shape
        -- leaves a margin at the texture edge (INV_SCALE and PAD in masks.js), so the
        -- inverted mask's edge texels are opaque and clamping to them keeps the band.
        pip.maskInnerInv:SetTexture(MASKINV_PATH:format(shape), "CLAMP", "CLAMP", filter)

        -- A curved edge is half see-through, on the border and the fill alike, and two
        -- halves over each other let the world show between them. Running the border a
        -- little way under the fill closes that. Less of it when the empty pip is see-
        -- through, where the extra would be seen as a thicker border.
        local under = 0
        if shape ~= "rect" then
            under = (L.emptyStyle == "dim" and L.emptyAlpha >= 1) and 1 or 0.5
        end
        Fit(pip.maskInnerInv, inset + under, (shape == "rect") and 1 or MASKINV_SCALE)

        Fit(pip.maskOuter, 0, maskScale)
        for _, m in ipairs({ pip.maskInner, pip.maskShine, pip.maskBar, pip.maskFull,
                             pip.maskShade }) do
            Fit(m, inset, maskScale)
        end
    end)
    pip.masksOK = masksOK

    --------------------------------------------------------------------- paint
    Guard("paint", function()
        local texture = NCB.TexturePath(L.texture)
        -- The backing takes the same texture as the fill, tinted, rather than a flat
        -- colour block - otherwise picking a textured bar leaves the empty pips
        -- looking like they belong to a different addon.
        pip.empty:SetTexture(texture)
        pip.barTex:SetTexture(texture)
        pip.fullTex:SetTexture(texture)

        -- A real texture tinted, not SetColorTexture. A solid-colour texture is a
        -- 1x1 source and masking one is far less predictable than masking texels.
        local bc = L.colorBorder
        pip.border:SetTexture("Interface\\Buttons\\WHITE8X8")
        pip.border:SetVertexColor(bc[1], bc[2], bc[3], bc[4] or 1)
        -- With no working mask the border would be a solid slab covering the pip, so
        -- it is only drawn when the masks that cut it into a ring actually took.
        pip.border:SetShown(L.showBorder and L.emptyStyle ~= "none" and masksOK)

        local c = cfg.color
        pip.barTex:SetVertexColor(c[1], c[2], c[3], 1)
        pip.fullTex:SetVertexColor(L.colorFull[1], L.colorFull[2], L.colorFull[3], 1)
        -- Whether these are actually shown is Update's call, since only it knows
        -- whether the resource is capped.
        pip.full:Hide()

        local e = L.colorEmpty
        pip.empty:SetVertexColor(e[1], e[2], e[3], e[4] or 1)
        pip.empty:SetAlpha(L.emptyAlpha)
        pip.empty:SetShown(L.emptyStyle == "dim")
    end)

    ---------------------------------------------------------------------- glow
    -- The threshold marker. Only meaningful on a bar: on a row of pips the boundary
    -- between one pip and the next already IS the mark, and a line drawn inside one
    -- of them would be a second, competing division.
    Guard("mark", function()
        -- Resolved once per shape change rather than recomputed here: it may come
        -- from a spell's real cost, which is a client lookup and not free.
        local frac = NCB.Resources.markFrac
        if not frac or frac <= 0 or frac >= 1 or (NCB.Resources.barSpan or 1) <= 1 then
            pip.mark:Hide()
            return
        end

        local horizontal = (L.direction == "right" or L.direction == "left")
        -- Measured from the end the bar fills FROM, so the mark lands on the same
        -- amount of resource whichever way the bar is pointed.
        local thickness = 2
        pip.mark:ClearAllPoints()
        -- White at low alpha over the fill reads on both a dark empty bar and a lit
        -- one; solid black vanished into the empty backing.
        pip.mark:SetVertexColor(1, 1, 1, 0.9)
        if horizontal then
            local x = (L.direction == "left") and -(frac * w) or (frac * w)
            local from = (L.direction == "left") and "TOPRIGHT" or "TOPLEFT"
            pip.mark:SetPoint("TOP", pip.markLayer, from, x, -inset)
            pip.mark:SetSize(thickness, h - inset * 2)
        else
            local y = (L.direction == "up") and (frac * h) or -(frac * h)
            local from = (L.direction == "up") and "BOTTOMLEFT" or "TOPLEFT"
            pip.mark:SetPoint("LEFT", pip.markLayer, from, inset, y)
            pip.mark:SetSize(w - inset * 2, thickness)
        end
        pip.mark:Show()
    end)

    Guard("glow", function()
        pip.fullGlow:ClearAllPoints()
        pip.fullGlow:SetPoint("CENTER", pip, "CENTER", 0, 0)
        pip.fullGlow:SetSize(w / GLOW_TEX_SCALE, h / GLOW_TEX_SCALE)
        pip.fullGlowTex:SetTexture(GLOW_PATH:format(shape), nil, nil, filter)
        local fg = L.colorFullGlow
        pip.fullGlowTex:SetVertexColor(fg[1], fg[2], fg[3], L.fullGlowStrength)
        pip.fullGlow:Hide()
    end)

    --------------------------------------------------------------------- range
    -- The line that makes the whole design work.
    Guard("range", function()
        local scale = NCB.Resources:Scale()
        pip.scale = scale
        pip.bar:SetMinMaxValues((pip.index - 1) * scale, pip.index * scale)
        pip.shade:SetMinMaxValues((pip.index - 1) * scale, pip.index * scale)
        pip.halo:SetMinMaxValues((pip.index - 1) * scale, pip.index * scale)
        if pip.cd then pip.cd:SetShown(false) end
    end)

    --------------------------------------------------------------------- theme
    -- Last, so a failure here costs the theme and nothing else.
    Guard("theme", function()
        local theme = L.theme or "flat"
        local orb, socket = (theme == "orb"), (theme == "socket")

        pip.shadeTex:SetTexture(SHADE_PATH:format(shape), nil, nil, filter)
        pip.shade:SetShown(orb)

        pip.halo:ClearAllPoints()
        pip.halo:SetPoint("CENTER", pip, "CENTER", 0, 0)
        pip.halo:SetSize(w / GLOW_TEX_SCALE, h / GLOW_TEX_SCALE)
        pip.haloTex:SetTexture(HALO_PATH:format(shape), nil, nil, filter)
        local c = cfg.color
        pip.haloTex:SetVertexColor(c[1], c[2], c[3], HALO_ALPHA * L.fullGlowStrength)
        pip.halo:SetShown(orb)

        -- The band is narrower than the pip and swept across it by Display:Shine.
        pip.shine:SetSize(math.max(6, w * 0.55), h * 1.6)
        pip.shine:Hide()

        -- Socket: a lit rim, then a dark well inside it, both just outside the pip.
        local pad = math.max(2, math.floor(math.min(w, h) * 0.14 + 0.5))
        for _, t in ipairs({ pip.socketRim, pip.socketWell }) do
            t:SetTexture(maskPath, nil, nil, filter)
        end
        Fit(pip.socketWell, -pad, maskScale)
        pip.socketWell:SetVertexColor(0.03, 0.03, 0.04, 0.92)
        Fit(pip.socketRim, -pad - 1, maskScale)
        pip.socketRim:SetVertexColor(0.42, 0.40, 0.36, 0.85)
        pip.socketRim:SetShown(socket)
        pip.socketWell:SetShown(socket)
    end)

    -- After every SetTexture above, since loading a texture may put its snapping back.
    Guard("snapping", function()
        for _, m in ipairs(pip.masks) do SetSnapping(m, not smooth) end
        for _, t in ipairs({ pip.border, pip.empty, pip.barTex, pip.fullTex, pip.shadeTex,
                             pip.haloTex, pip.fullGlowTex, pip.socketRim, pip.socketWell }) do
            SetSnapping(t, not smooth)
        end
    end)
end

-- nil when nothing has been built yet, otherwise whether the mask pass succeeded.
-- Reported by /ncb diag, because a mask that fails takes the shapes and the
-- outline border with it and there is no other way to see that from in game.
function Display:MasksWorking()
    if not (main and main.pips[1]) then return nil end
    return main.pips[1].masksOK and true or false
end

-- Reports the live state of one pip's widgets. Reasoning about what a StatusBar
-- "should" be doing is how this addon shipped broken three times; this measures it.
local function Field(label, get)
    local ok, a, b, c, d = pcall(get)
    if not ok then return ("    %s: |cffff8080errored|r"):format(label) end
    local parts = {}
    for _, v in ipairs({ a, b, c, d }) do
        if type(v) == "number" then parts[#parts + 1] = ("%.3f"):format(v)
        else parts[#parts + 1] = tostring(v) end
    end
    return ("    %s: |cffffd479%s|r"):format(label, table.concat(parts, ", "))
end

function Display:Probe()
    local pips = main and main.pips
    if not (pips and pips[1]) then
        NCB.Print("nothing built yet - open the options window or /ncb test first.")
        return
    end
    local n = math.max(1, NCB.Resources.maxPips or 1)
    local pip = pips[n]
    if not pip then NCB.Print("no pip " .. n) return end

    NCB.Print(("probe of pip %d (the last one, so it only fills at maximum)"):format(n))
    print(Field("pip shown / size", function()
        return pip:IsShown(), pip:GetWidth(), pip:GetHeight() end))
    print(Field("bar  min,max / value", function()
        local lo, hi = pip.bar:GetMinMaxValues() return lo, hi, pip.bar:GetValue() end))
    print(Field("bar  fill width / colour", function()
        local t = pip.bar:GetStatusBarTexture()
        local r, g, b = pip.barTex:GetVertexColor()
        return t and t:GetWidth() or -1, r, g, b end))
    print(Field("full shown / fill width", function()
        local t = pip.full:GetStatusBarTexture()
        return pip.full:IsShown(), t and t:GetWidth() or -1 end))
    print(Field("full colour", function()
        local r, g, b, a = pip.fullTex:GetVertexColor() return r, g, b, a end))
    print(Field("glow shown / size", function()
        return pip.fullGlow:IsShown(), pip.fullGlow:GetWidth(), pip.fullGlow:GetHeight() end))
    print(Field("glow fill width / alpha", function()
        local t = pip.fullGlow:GetStatusBarTexture()
        local _, _, _, a = pip.fullGlowTex:GetVertexColor()
        return t and t:GetWidth() or -1, a end))
    print(Field("glow texture set", function()
        return pip.fullGlowTex:GetTexture() end))
    print(Field("border shown", function() return pip.border:IsShown() end))
    print(Field("empty shown / alpha", function()
        return pip.empty:IsShown(), pip.empty:GetAlpha() end))

    -- The colours being compared. Two that are nearly identical make a working
    -- recolour look like a broken one.
    local L, res = look(), NCB.Resources.active
    if res then
        local c = NCB.ResourceConfig(res.key).color
        print(("    resource colour: |cffffd479%.2f %.2f %.2f|r")
            :format(c[1], c[2], c[3]))
        print(("    at-max colour:   |cffffd479%.2f %.2f %.2f|r")
            :format(L.colorFull[1], L.colorFull[2], L.colorFull[3]))
        local diff = math.abs(c[1] - L.colorFull[1]) + math.abs(c[2] - L.colorFull[2])
                   + math.abs(c[3] - L.colorFull[3])
        if diff < 0.45 then
            print(("    |cffff8080Those two are nearly the same colour (difference %.2f).|r " ..
                   "A recolour between them is invisible - pick contrasting ones."):format(diff))
        end
    end
end

-- Whether what is on screen is actually ours. If this addon drew nothing and
-- Blizzard's own frame is still up, then recolouring, the glow and the empty-pip
-- styles would ALL appear to do nothing - one cause, not three bugs.
function Display:Presence()
    local built, shown = 0, 0
    for _, pip in ipairs(main and main.pips or {}) do
        built = built + 1
        if pip:IsShown() then shown = shown + 1 end
    end
    return {
        built   = built,
        shown   = shown,
        visible = anchor and anchor:IsVisible() and true or false,
        alpha   = anchor and anchor:GetAlpha() or 0,
        scale   = anchor and anchor:GetScale() or 0,
        testing = Display.testing and true or false,
    }
end

--------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------
local function RowSize(count)
    local L = look()
    local horizontal = (L.direction == "right" or L.direction == "left")
    if count <= 0 then
        -- Brewmaster: no pips, but a Stagger bar that needs a width to be. Five pips'
        -- worth, which is what most classes have.
        if Display.staggerVisible then return 5 * L.pipWidth + 4 * L.spacing, 1 end
        return 1, 1
    end

    -- Asked of PipSize rather than recomputed from pipWidth, so the anchor and the
    -- pip inside it cannot disagree about how wide a bar is.
    local pw, ph = PipSize()
    if horizontal then
        return count * pw + (count - 1) * L.spacing, ph
    end
    return pw, count * ph + (count - 1) * L.spacing
end

-- Sets a pip's scale and puts its centre back where LayoutRow wants it.
local function PlacePip(pip, scale)
    pip:SetScale(scale)
    pip:ClearAllPoints()
    pip:SetPoint("CENTER", pip.row, "TOPLEFT", (pip.homeX or 0) / scale, (pip.homeY or 0) / scale)
end

local function LayoutRow(row, count)
    local L = look()
    local w, h = RowSize(count)
    row.frame:SetSize(w, h + (Display.staggerVisible and (L.staggerHeight or 6) + 3 or 0))

    -- Each pip is placed by its CENTRE, measured from the row's top-left. Anchor
    -- offsets are in the pip's own scale, so a pip placed by a corner slides along
    -- the row when Pop scales it; placed by its centre, PlacePip can divide the scale
    -- back out and the pip grows where it stands.
    local pw, ph = PipSize()
    for i = 1, count do
        local pip = row.pips[i]
        local step = i - 1
        local x, y
        if L.direction == "right" then
            x, y = step * (L.pipWidth + L.spacing) + pw / 2, -ph / 2
        elseif L.direction == "left" then
            x, y = w - step * (L.pipWidth + L.spacing) - pw / 2, -ph / 2
        elseif L.direction == "up" then
            -- From the bottom of the row; the Stagger bar sits under that.
            x, y = pw / 2, -(h - step * (L.pipHeight + L.spacing) - ph / 2)
        else
            x, y = pw / 2, -(step * (L.pipHeight + L.spacing) + ph / 2)
        end
        pip.homeX, pip.homeY = x, y
        PlacePip(pip, 1)
    end
end

--------------------------------------------------------------------------------
-- The anchor
--------------------------------------------------------------------------------
local function SavePosition()
    local a = NCB.db.anchor
    -- StopMovingOrSizing can re-anchor to a different corner, so the relative point
    -- has to be saved alongside the point or the display walks on every reload.
    local point, _, relPoint, x, y = anchor:GetPoint()
    a.point, a.relPoint, a.x, a.y = point, relPoint, x, y
end

local function RestorePosition()
    local a = NCB.db.anchor
    anchor:ClearAllPoints()
    anchor:SetPoint(a.point or "CENTER", UIParent, a.relPoint or a.point or "CENTER",
                    a.x or 0, a.y or 0)
    anchor:SetScale(a.scale or 1)
end

-- What a row has besides its pips, which DrawRow makes as they are needed.
local function NewRow(frame)
    local row = { frame = frame, pips = {} }

    -- The number lives on its own frame stacked above the pips. On the row itself it was
    -- drawn behind them: pips are child frames, and a parent's font string can never
    -- come out in front of a child.
    local overlay = CreateFrame("Frame", nil, frame)
    overlay:SetAllPoints(frame)
    overlay:SetFrameLevel(frame:GetFrameLevel() + 20)
    row.number = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormal")

    local stagger = CreateFrame("StatusBar", nil, frame)
    stagger.bg = stagger:CreateTexture(nil, "BACKGROUND")
    stagger.bg:SetAllPoints()
    stagger.bg:SetColorTexture(0, 0, 0, 0.6)
    stagger.tex = stagger:CreateTexture(nil, "ARTWORK")
    stagger:SetStatusBarTexture(stagger.tex)
    stagger:Hide()
    row.stagger = stagger
    return row
end

function Display:Init()
    anchor = CreateFrame("Frame", "nugsComboBarAnchor", UIParent)
    anchor:SetFrameStrata("MEDIUM")
    anchor:SetClampedToScreen(true)
    -- Dragging, from the shared nugsMove.lua. Read the note at the top of that file:
    -- it asserts that a frame nobody is holding is not moving, rather than closing one
    -- more route by which a move could be left running.
    NCB.InstallMove(anchor, {
        label = "the resource bar",
        -- The mouse belongs to the lock state, not to this call: the anchor takes
        -- clicks only while unlocked, so every click lands in the world otherwise.
        mouse = false,
        -- Runs however the move ended, including when the invariant ended it because
        -- the mouse-up never arrived.
        onEnd = function() SavePosition() end,
    })

    -- Only drawn while unlocked, so there is something to grab when the resource
    -- itself is empty or the class has none at all.
    anchor.grip = anchor:CreateTexture(nil, "BACKGROUND")
    anchor.grip:SetPoint("TOPLEFT", -4, 4)
    anchor.grip:SetPoint("BOTTOMRIGHT", 4, -4)
    anchor.grip:SetColorTexture(0.35, 0.72, 1.00, 0.22)
    anchor.grip:Hide()

    lockLabel = anchor:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lockLabel:SetPoint("BOTTOM", anchor, "TOP", 0, 4)
    lockLabel:SetText("nugsComboBar - drag me")
    lockLabel:Hide()

    main = NewRow(anchor)
    RestorePosition()
    Display:SetLocked(NCB.db.locked)
end

function Display:SetLocked(locked)
    -- The guard lives HERE, not only in the toggle above it, because this is where
    -- the state actually changes. Every button and slash command is polite about
    -- asking first, but "every caller is polite" is an assumption rather than a
    -- guarantee, and it takes one direct call to leave drag handles on screen
    -- mid-pull.
    if not locked and InCombatLockdown() then return end
    NCB.db.locked = locked and true or false
    if not anchor then return end
    anchor:EnableMouse(not NCB.db.locked)
    anchor.grip:SetShown(not NCB.db.locked)
    lockLabel:SetShown(not NCB.db.locked)
    Display:UpdateVisibility()
    -- The resource bars are draggable too, and a lock that left them loose would be
    -- a lock that does not mean what it says.
    if NCB.Power then NCB.Power:SetLocked(NCB.db.locked) end
    if NCB.RefreshOptions then NCB.RefreshOptions() end
end

-- The deliberate act, as opposed to SetLocked which ApplySettings calls on every
-- change to re-assert the current state. Everything chatty, and everything that
-- rearranges windows, belongs here so that neither happens on a slider tick.
function Display:ToggleLock(locked)
    -- Unlocking mid-fight is refused, for the same reason a pull locks the bar:
    -- placing it puts the drag box and a filled sample bar on screen, which cannot be
    -- told apart from your actual resource during a real pull. The button and the
    -- slash command both come through here, so this is the only place it needs saying.
    if not locked and InCombatLockdown() then
        NCB.Print("the bar cannot be placed during combat - try again after the fight.")
        return
    end

    self:SetLocked(locked)
    if locked then
        NCB.Print("locked.")
    else
        NCB.Print("unlocked - drag it where you want it, then |cffffd479/ncb lock|r.")
    end
    -- The options window gets out of the way while you are placing things, and a
    -- small bar takes its place. Options.lua owns that; guarded because that file is
    -- only loaded on demand.
    if NCB.OnLockChanged then NCB.OnLockChanged(NCB.db.locked) end
end

--------------------------------------------------------------------------------
-- Rebuild: called when the resource, the pip count or the look changes
--------------------------------------------------------------------------------
-- `still` is for a row that never fills: no finisher, and no glow to breathe.
local function DrawRow(row, res, count, still)
    local cfg  = res and NCB.ResourceConfig(res.key)
    local L    = look()
    local pips = row.pips

    for i = 1, count do
        pips[i] = pips[i] or NewPip(row, i)
        pips[i].index = i
        StylePip(pips[i], res, cfg)
        pips[i]:Show()
    end
    for i = count + 1, #pips do
        pips[i]:Hide()
    end

    LayoutRow(row, count)
    Guard("sigil", Display.StyleSigil, Display, row, count)
    if not still then Guard("effects", function()
        local pw, ph = PipSize()
        local rowW, rowH = RowSize(count)
        NCB.Effects:Rebuild(row.frame, pips, {
            count = count, pw = pw, ph = ph, rowW = rowW, rowH = rowH,
            spacing = L.spacing, direction = L.direction,
            shape = NCB.ResolveShape(L.shape, res and res.key, NCB.Resources.class,
                                     (NCB.Resources.barSpan or 1) > 1),
        })
    end) end

    -- Forget the previous count, or switching spec pops every pip on the first update.
    row.lastPlain = nil

    -- Count readout
    local countText, frame = row.number, row.frame
    local font, size = NCB.FontPath(L.font), L.fontSize
    pcall(countText.SetFont, countText, font, size, L.fontOutline ~= "NONE" and L.fontOutline or "")
    countText:SetTextColor(unpack(L.colorText))
    -- Anchored for every mode that is not "none", with the middle as the fallback.
    --
    -- The chain used to name three modes and silently do nothing for a fourth, which
    -- left the font string with no anchor at all: still "shown", drawing nowhere.
    -- A value that reaches here and matches nothing is a bug somewhere else, and the
    -- readable failure is a number in the wrong place, not an invisible one.
    countText:ClearAllPoints()
    if L.countMode == "above" then
        countText:SetPoint("BOTTOM", frame, "TOP", 0, 3)
    elseif L.countMode == "below" then
        countText:SetPoint("TOP", frame, "BOTTOM", 0, -3)
    else
        countText:SetPoint("CENTER", frame, "CENTER", 0, 0)
    end
    countText:SetShown(L.countMode ~= "none" and count > 0)

    -- Stagger bar
    local stagger = row.stagger
    if Display.staggerVisible then
        local h = L.staggerHeight or 6
        stagger:ClearAllPoints()
        -- Inside the row, in the strip LayoutRow leaves for it.
        stagger:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        stagger:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        stagger:SetHeight(h)
        stagger.tex:SetTexture(NCB.TexturePath(L.texture))
        stagger:Show()
    else
        stagger:Hide()
    end

    Display:UpdatePulse(row, still and 0 or count)
end

function Display:Rebuild()
    if not anchor then return end
    local res = NCB.Resources.active
    Display.staggerVisible = NCB.Resources.staggerShown

    DrawRow(main, res, res and NCB.Resources.maxPips or 0)
    RestorePosition()
    for _, sample in ipairs(samples) do sample:Draw() end

    Display:Update()
    Display:UpdateVisibility()
end

--------------------------------------------------------------------------------
-- Update: called on every value change
--------------------------------------------------------------------------------
-- The next Update draws the value as it stands instead of as a change from the last one.
function Display:Settle()
    main.lastPlain = nil
    NCB.Effects:Settle(anchor)
end

-- Puts a value on a row. `pretend` is a made-up one: nothing about the character's real
-- resource belongs on the row then.
local function FeedRow(row, res, count, value, pretend)
    local pips = row.pips
    local maxRaw = count * NCB.Resources:Scale()
    local charged = (not pretend) and NCB.Resources:ChargedPoints() or nil
    local L = look()

    -- A plain value lets us do the nice things - pop a pip as it fills, dim the row
    -- when it is empty. A secret one still draws perfectly; it just does not animate,
    -- because knowing that a pip changed is exactly the thing we are not allowed to
    -- know. Degrading here rather than erroring is the whole point of the design.
    local plain = NCB.Plain(value)

    -- The pip that just filled, if one did. `plain` is in raw units, so it comes back
    -- through the scale to name a pip - Destruction counts in tenths, and a pip is only
    -- full on the tenth of them.
    local filled
    if L.animate and plain and row.lastPlain then
        local scale = NCB.Resources:Scale()
        local now = math.floor(plain / scale + EPS)
        if now > math.floor(row.lastPlain / scale + EPS) then filled = now end
    end

    -- Guarded per pip: a value setter that rejects something is a client behaviour I
    -- cannot test for from here, and one refusal must not stop the rest of the row -
    -- or the readout, the stagger bar and the visibility rules below it.
    for i = 1, count do
      Guard("update", function()
        local pip = pips[i]
        pip.bar:SetValue(value)
        if pip.shade:IsShown() then pip.shade:SetValue(value) end
        if pip.halo:IsShown() then pip.halo:SetValue(value) end

        -- Two ways to light the "at maximum" layers, and the plain one is used
        -- whenever it can be. A resource that is a normal number can simply be
        -- compared, and a bar shown or hidden outright is far more robust than one
        -- asked to fill across a 0.001-wide range. The range trick is kept only for
        -- secret values, where comparing is not allowed at all.
        if plain then
            local isFull = plain >= maxRaw - EPS
            for _, layer in ipairs({ pip.full, pip.fullGlow }) do
                layer:SetMinMaxValues(0, 1)
                layer:SetValue(1)
            end
            pip.full:SetShown(L.fullHighlight and isFull)
            pip.fullGlow:SetShown(L.fullGlow and isFull)
        else
            pip.full:SetShown(L.fullHighlight)
            pip.fullGlow:SetShown(L.fullGlow)
            if L.fullHighlight then
                pip.full:SetMinMaxValues(maxRaw - EPS, maxRaw)
                pip.full:SetValue(value)
            end
            if L.fullGlow then
                pip.fullGlow:SetMinMaxValues(maxRaw - EPS, maxRaw)
                pip.fullGlow:SetValue(value)
            end
        end

        -- Supercharged combo points: plain data, so this one can branch.
        local isCharged = charged and charged[i]
        if isCharged then
            pip.barTex:SetVertexColor(1.00, 0.86, 0.32, 1)
        else
            local c = NCB.ResourceConfig(res.key).color
            pip.barTex:SetVertexColor(c[1], c[2], c[3], 1)
        end

        if L.glow then
            pip.glow:SetShown(isCharged and true or false)
            pip.glow:SetVertexColor(1.00, 0.86, 0.32, L.glowAlpha)
        else
            pip.glow:Hide()
        end

        if row == main then Display:UpdateRecharge(pip, res, i) end

        if i == filled then Display:Pop(pip) end
      end)
    end

    row.lastPlain = plain

    -- The Socketed sigil lights on the same terms as the "at maximum" glow: shown
    -- outright for a plain value, left to a (max - EPS, max) range for a secret one.
    Guard("effects", NCB.Effects.Update, NCB.Effects, row.frame, value, plain, maxRaw)

    local sigil = row.sigil
    if sigil and sigil.on then
      Guard("sigil", function()
        if plain then
            sigil:SetMinMaxValues(0, 1)
            sigil:SetValue(1)
            sigil:SetShown(plain >= maxRaw - EPS)
        else
            sigil:SetMinMaxValues(maxRaw - EPS, maxRaw)
            sigil:SetValue(value)
            sigil:Show()
        end
        if sigil:IsShown() and not sigil.spin:IsPlaying() then sigil.spin:Play() end
      end)
    end

    if L.countMode ~= "none" then
        -- SetText is a display sink and accepts a secret; string.format does not, so
        -- the number goes in raw and unformatted.
        local shown = value
        if pretend then
            -- Destruction counts in tenths and reads in whole shards.
            shown = math.floor(value / (res.scale or 1))
        elseif res.CountValue then
            local ok, v = pcall(res.CountValue, res)
            if ok then shown = v end
        end
        row.number:SetText(shown)
    end
end

function Display:Update()
    if not anchor then return end
    local res   = NCB.Resources.active
    local count = res and NCB.Resources.maxPips or 0
    if count > 0 then
        FeedRow(main, res, count, Cycling() and testValue or NCB.Resources:Value(), Cycling())
    end
    for _, sample in ipairs(samples) do sample:Feed() end

    Display:UpdateStagger()
    Display:UpdateVisibility()
end

-- Spent runes and essence come back one at a time on their own clock, which is the
-- one thing a StatusBar range cannot express. A radial sweep over the empty pip is
-- what players already read as "recharging".
--
-- Pips fill from the first one along, but any of the six runes can be the one that is
-- ready. So the pips are matched to the runes in order of readiness: the lit ones to
-- the runes that are up, and the first empty one to the rune that is back soonest.
local runeOrder, runeDone = {}, {}

local function SoonerRune(a, b)
    if runeDone[a] ~= runeDone[b] then return runeDone[a] < runeDone[b] end
    return a < b
end

local function SortRunes(count)
    for i = #runeOrder, count + 1, -1 do runeOrder[i] = nil end
    for i = 1, count do
        local start, duration, ready = NCB.Resources:RuneCooldown(i)
        runeOrder[i] = i
        runeDone[i] = (ready or not (start and duration)) and 0 or start + duration
    end
    table.sort(runeOrder, SoonerRune)
end

function Display:UpdateRecharge(pip, res, index)
    if not (pip.cd and res.recharging and NCB.db.extras.runeCooldowns) then
        if pip.cd then pip.cd:Hide() end
        return
    end

    if res.key == "runes" then
        if index == 1 then SortRunes(NCB.Resources.maxPips or 6) end
        local start, duration, ready = NCB.Resources:RuneCooldown(runeOrder[index] or index)
        if ready or not (start and duration) or duration <= 0 then
            pip.cd:Hide()
        else
            pip.cd:Show()
            pcall(pip.cd.SetCooldown, pip.cd, start, duration)
        end
    else
        pip.cd:Hide()
    end
end

local function FeedStagger(stagger, cur, max)
    stagger:Show()
    -- Both go straight to the widget. Stagger has been observed coming back secret
    -- even though it was not supposed to, so nothing here reads either number.
    pcall(stagger.SetMinMaxValues, stagger, 0, max)
    pcall(stagger.SetValue, stagger, cur)

    local plain = NCB.Plain(cur)
    local plainMax = NCB.Plain(max)
    local r, g, b = 0.52, 0.79, 0.28
    if plain and plainMax and plainMax > 0 then
        local pct = plain / plainMax
        if pct >= 0.6 then r, g, b = 0.86, 0.28, 0.24
        elseif pct >= 0.3 then r, g, b = 0.94, 0.76, 0.24 end
    end
    stagger.tex:SetVertexColor(r, g, b, 1)
end

function Display:UpdateStagger()
    if not (main and Display.staggerVisible) then return end
    local cur, max = NCB.Resources:Stagger()
    if not (cur and max) then
        main.stagger:Hide()
        return
    end
    FeedStagger(main.stagger, cur, max)
end

-- The full-glow breathes rather than sitting flat. This runs whenever the glow is
-- enabled and never asks whether the resource is actually full - it only changes the
-- texture's alpha, and the StatusBar underneath decides whether any of it is on
-- screen. That is what keeps a pulsing glow legal on a secret value.
function Display:UpdatePulse(row, count)
    local L = look()
    local on = L.fullGlow and L.fullGlowPulse and count > 0

    if not on then
        if row.pulse then row.pulse:SetScript("OnUpdate", nil) end
        -- Settle back to the flat strength, or turning the pulse off leaves the glow
        -- stuck at whatever brightness it happened to be mid-breath.
        for _, pip in ipairs(row.pips) do
            local fg = L.colorFullGlow
            pip.fullGlowTex:SetVertexColor(fg[1], fg[2], fg[3], L.fullGlowStrength)
        end
        return
    end

    -- A child of the row, so it stops with it instead of breathing off screen.
    row.pulse = row.pulse or CreateFrame("Frame", nil, row.frame)
    row.pulse:SetScript("OnUpdate", function()
        local LL = look()
        local fg = LL.colorFullGlow
        -- 1.4s cycle, dipping to 55% of the set strength at the bottom.
        local wave = 0.775 + 0.225 * math.sin(GetTime() * (2 * math.pi / 1.4))
        local a = LL.fullGlowStrength * wave
        for i = 1, count do
            row.pips[i].fullGlowTex:SetVertexColor(fg[1], fg[2], fg[3], a)
        end
    end)
end

-- A short scale-up on the pip that just filled. Cosmetic, and skipped entirely when
-- the value is secret.
--
-- The Orb theme replaces the pop with a "gather": the pip starts larger and faint
-- and settles in, with a light swept across it as it lands. Longer than the pop,
-- because a pip that condenses has to be seen doing it.
function Display:Pop(pip)
    local L = look()
    local gather = (L.theme == "orb")
    local dur = gather and 0.30 or 0.18
    pip.popUntil = GetTime() + dur
    -- A gather starts further out than a pop, scaled by the same slider.
    pip.popFrom = gather and (1 + ((L.gainPop or 1.18) - 1) * 2.4) or (L.gainPop or 1.18)
    if gather then Display:Shine(pip) end
    pip:SetScript("OnUpdate", function(self)
        local left = (self.popUntil or 0) - GetTime()
        if left <= 0 then
            PlacePip(self, 1)
            self.bar:SetAlpha(1)
            self:SetScript("OnUpdate", nil)
            return
        end
        local t = left / dur
        if gather then
            t = t * t   -- ease out: fast at first, settling at the end
            self.bar:SetAlpha(1 - 0.75 * t)
        end
        PlacePip(self, 1 + (self.popFrom - 1) * t)
    end)
end

-- The Socketed theme's tell for a capped resource: a sigil turning slowly behind the
-- last pip to fill. One per row, so it lives on the row rather than on a pip, and
-- one frame level below the pips so it sits behind them.
--
-- A StatusBar for the same reason pip.fullGlow is one. It spins by animation rather
-- than SetRotation, because the bar rewrites its texture's coordinates on every
-- value and would undo a rotation set that way.
function Display:StyleSigil(row, count)
    local L = look()
    local sigil = row.sigil
    local on = (L.theme == "socket") and count > 0 and (NCB.Resources.barSpan or 1) <= 1
    if not sigil then
        if not on then return end
        sigil = CreateFrame("StatusBar", nil, row.frame)
        row.sigil = sigil
        sigil.tex = sigil:CreateTexture(nil, "BACKGROUND")
        sigil.tex:SetTexture(SIGIL_PATH)
        sigil.tex:SetBlendMode("ADD")
        sigil:SetStatusBarTexture(sigil.tex)
        sigil.spin = sigil.tex:CreateAnimationGroup()
        sigil.spin:SetLooping("REPEAT")
        local turn = sigil.spin:CreateAnimation("Rotation")
        turn:SetDegrees(-360)
        turn:SetDuration(9)
        turn:SetOrigin("CENTER", 0, 0)
    end

    sigil.on = on
    if not on then
        sigil.spin:Stop()
        sigil:Hide()
        return
    end

    local last = row.pips[count]
    local w, h = PipSize()
    local size = math.max(w, h) * 2.1
    sigil:SetFrameLevel(math.max(0, last:GetFrameLevel() - 1))
    sigil:ClearAllPoints()
    sigil:SetPoint("CENTER", last, "CENTER", 0, 0)
    sigil:SetSize(size, size)
    local fg = L.colorFullGlow
    sigil.tex:SetVertexColor(fg[1], fg[2], fg[3], 0.6 * L.fullGlowStrength)
    sigil:Hide()
end

-- Sweeps the shine band across a pip, left to right, once. Its own frame and its
-- own OnUpdate, so it never fights the pip's scale animation for the script slot.
function Display:Shine(pip)
    local w = pip:GetWidth()
    local band = pip.shine:GetWidth()
    local from, to = -band, w + band * 0.2
    local start = GetTime() + 0.08
    local dur = 0.34
    pip.shine:Show()
    pip.shineLayer:SetScript("OnUpdate", function(self)
        local t = (GetTime() - start) / dur
        if t >= 1 then
            pip.shine:Hide()
            self:SetScript("OnUpdate", nil)
            return
        end
        if t < 0 then t = 0 end
        pip.shine:ClearAllPoints()
        pip.shine:SetPoint("CENTER", pip, "LEFT", from + (to - from) * t, 0)
        pip.shine:SetAlpha(math.sin(t * math.pi))
    end)
end

--------------------------------------------------------------------------------
-- Visibility
--------------------------------------------------------------------------------
local fadeTarget, fadeFrame = 1

function Display:UpdateVisibility()
    if not anchor then return end
    local db = NCB.db
    local B  = behaviour()

    if not NCB.db.locked then
        anchor:Show()
        anchor:SetAlpha(1)
        return
    end

    local show = db.enabled and (NCB.Resources.active ~= nil or Display.staggerVisible or Cycling())

    -- Flying, a vehicle, a pet battle - each its own switch, read by nugsHide.lua.
    -- Only this addon's own anchor is hidden; Blizzard's resource frames are
    -- protected and are never touched from here. The demo wins, like placing does
    -- above: it only runs because you asked to see the pips.
    if show and not Cycling() and NCB.HideReason(db.hideWhen) then
        show = false
    end

    anchor:SetShown(show and true or false)
    if not show then return end

    -- Soft rules only dim the display; hard ones above hide it outright.
    local dim = false
    if B.visibility == "combat" then
        dim = not (InCombatLockdown() or NCB.Resources.inCombat)
    elseif B.visibility == "target" then
        dim = not (UnitName("target") and not UnitIsFriend("player", "target"))
    elseif B.visibility == "spent" then
        -- Needs to know whether the resource is empty. If the value is secret that
        -- is unknowable, so the rule quietly stops applying rather than guessing.
        local plain = NCB.Plain(NCB.Resources:Value())
        dim = (plain ~= nil) and plain <= 0 or false
    end
    -- Never dim while the demo is running: the whole point is to see the thing.
    if Cycling() or not NCB.db.locked then dim = false end

    fadeTarget = dim and (B.fadeAlpha or 0.35) or 1
    if (B.fadeTime or 0) <= 0 then
        anchor:SetAlpha(fadeTarget)
        return
    end

    fadeFrame = fadeFrame or CreateFrame("Frame")
    fadeFrame:SetScript("OnUpdate", function(self, elapsed)
        local current = anchor:GetAlpha()
        local step = elapsed / (behaviour().fadeTime or 0.25)
        if math.abs(fadeTarget - current) <= step then
            anchor:SetAlpha(fadeTarget)
            self:SetScript("OnUpdate", nil)
            return
        end
        anchor:SetAlpha(current + (fadeTarget > current and step or -step))
    end)
end

--------------------------------------------------------------------------------
-- Demo cycle
--
-- Drives the pips through their whole range so the look can be judged without going
-- and hitting something. Two things turn it on: /ncb test, and simply having the
-- options window open.
--
-- The options-window case is the important one. Every colour and glow control acts
-- on a FILLED pip, and a resource sitting at zero out of combat has none - so the
-- window shipped with controls that visibly did nothing, which reads as broken
-- rather than as empty. Cycling while the window is open is what makes them
-- self-evident.
--------------------------------------------------------------------------------
local cycleFrame
local Watched     -- whether a preview that runs through the demo is on show

Cycling = function() return (Display.testing or Display.previewing) and true or false end

-- Somewhere to show. A class with no resource of its own still gets a row so the
-- options window is not a guessing game. Asked again on every re-detect, or the first
-- spellbook event would take the borrowed row away in the middle of the demo.
function Display:BorrowResource()
    Display.fakeResource = nil
    if NCB.Resources.active or not Cycling() then return end
    NCB.Resources.active  = NCB.ResourceByKey("combo")
    NCB.Resources.maxPips = 5
    Display.fakeResource = true
end

-- What a sample draws: this character's resource, or combo points where it has none.
local function SampleResource()
    local R = NCB.Resources
    if R.active then return R.active, R.maxPips end
    return NCB.ResourceByKey("combo"), 5
end

local function RunCycle()
    cycleFrame = cycleFrame or CreateFrame("Frame")
    local nextStep = 0
    cycleFrame:SetScript("OnUpdate", function(self)
        if not (Cycling() or Watched()) then self:SetScript("OnUpdate", nil) return end
        if GetTime() < nextStep then return end
        local _, count = SampleResource()
        local step  = NCB.Resources:Scale()
        local top   = count * step

        testValue = testValue + testDirection * step
        -- Hold at both ends. The full row is where the glow and the recolour live,
        -- and sweeping straight past it is exactly how you miss them.
        if testValue >= top then
            testValue, testDirection = top, -1
            nextStep = GetTime() + 1.4
        elseif testValue <= 0 then
            testValue, testDirection = 0, 1
            nextStep = GetTime() + 0.8
        else
            nextStep = GetTime() + 0.4
        end
        Display:Update()
    end)
end

local function StartCycle()
    if not Display.fakeResource then Display:BorrowResource() end
    testValue, testDirection = 0, 1
    Display:Rebuild()
    RunCycle()
end

local function StopCycle()
    if cycleFrame and not Watched() then cycleFrame:SetScript("OnUpdate", nil) end
    -- Refresh rather than Rebuild: the cycle may have borrowed a resource this
    -- character does not have, and only a re-detect undoes that.
    NCB.Resources:Refresh()
end

-- Called by the options window as it opens and closes.
function Display:SetPreview(on)
    on = on and NCB.db and NCB.db.behaviour.previewInOptions and true or false
    if on == (Display.previewing or false) then return end
    Display.previewing = on
    if on then
        StartCycle()
    elseif not Display.testing then
        StopCycle()
    end
end

-- A pull ends the demo: sample pips cannot be told apart from your own.
function Display:StopTest()
    if not Display.testing then return end
    Display.testing = false
    if not Display.previewing then StopCycle() end
end

function Display:Test()
    if not Display.testing and InCombatLockdown() then
        NCB.Print("the demo cannot run during combat - try again after the fight.")
        return
    end
    Display.testing = not Display.testing
    if Display.testing then
        StartCycle()
        NCB.Print("demo cycle on - |cffffd479/ncb test|r again to stop.")
    else
        if not Display.previewing then StopCycle() end
        NCB.Print("demo cycle off.")
    end
end

--------------------------------------------------------------------------------
-- Samples: the row drawn somewhere else, for the settings window
--------------------------------------------------------------------------------
Watched = function()
    for _, sample in ipairs(samples) do
        if not sample.still and sample.frame:IsVisible() then return true end
    end
    return false
end

local Sample = {}
Sample.__index = Sample

-- Drawn in the middle of `parent`, no larger than `maxW` by `maxH`. Redraws itself with
-- the real row for as long as it is on show. Options:
--   look        settings to swap for the player's own
--   pips, lit   a still picture of this many pips, this many of them filled. Without
--               these the sample is the resource's own row running through the demo, in
--               step with the pips on screen when those are running it too.
function Display:NewSample(parent, maxW, maxH, o)
    o = o or {}
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetPoint("CENTER")
    local sample = setmetatable(NewRow(frame), Sample)
    sample.maxW, sample.maxH, sample.still, sample.lit = maxW, maxH, o.pips, o.lit
    sample.look = o.look and setmetatable(o.look, { __index = function(_, key) return NCB.db.look[key] end })
    samples[#samples + 1] = sample
    frame:SetScript("OnShow", function()
        sample:Draw()
        sample:Feed()
        if not sample.still and not Cycling() then RunCycle() end
    end)
    return sample
end

function Sample:Shape()
    local res, count = SampleResource()
    -- One long bar stays one long bar.
    if self.still and (NCB.Resources.barSpan or 1) <= 1 then count = self.still end
    return res, count
end

function Sample:Draw()
    if not self.frame:IsVisible() then return end
    local res, count = self:Shape()
    lookNow = self.look
    Guard("sample", function()
        DrawRow(self, res, count, self.still ~= nil)
        local w, h = self.frame:GetSize()
        self.scale = math.min(NCB.db.anchor.scale or 1, self.maxW / w, self.maxH / h)
        self.frame:SetScale(self.scale)
    end)
    lookNow = nil
end

function Sample:Feed()
    if not self.frame:IsVisible() then return end
    local res, count = self:Shape()
    local top = count * NCB.Resources:Scale()
    local value = self.still and top * self.lit / self.still or math.min(testValue, top)
    lookNow = self.look
    Guard("sample", function()
        FeedRow(self, res, count, value, true)
        if Display.staggerVisible then FeedStagger(self.stagger, value, top) end
    end)
    lookNow = nil
end
