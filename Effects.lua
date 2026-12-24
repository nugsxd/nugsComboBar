--------------------------------------------------------------------------------
-- nugsComboBar
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsComboBar  -  Effects.lua
-- Finisher Flash: the "at maximum" effects, one per spec and on any theme, built
-- from a handful of particle textures (fx-*.blp) moved by AnimationGroups.
--
-- TWO HALVES, BECAUSE OF SECRET VALUES
-- An effect has a BURST, played once the moment the row fills, and a LOOP, a quieter
-- version that runs for as long as it stays full.
--
--   The burst needs to know the moment the resource reached its cap, which is a
--   comparison - so it only ever plays for a plain value. Power-type resources are
--   plain; buff stacks (Maelstrom Weapon, Icicles, Tip of the Spear, Devourer) and
--   Vengeance's cast count are not, and they never burst.
--
--   The loop is gated the way pip.fullGlow is: a StatusBar ranged (max - EPS, max)
--   and fed the raw value, so the widget decides whether the row is full. The loop's
--   particles live in two containers anchored to that bar's fill texture with
--   SetClipsChildren on: below the cap the fill has no width, the containers have no
--   area, and everything in them is clipped away. For a plain value the containers
--   are simply shown or hidden instead, which is the more robust of the two.
--
-- Every particle is described in units of one pip (`u`, the pip's shorter side), so
-- an effect scales with the pips and survives any size the options allow.
--------------------------------------------------------------------------------
local ADDON_NAME, NCB = ...

local Effects = {}
NCB.Effects = Effects

local PATH = "Interface\\AddOns\\nugsComboBar\\"
local TEX = setmetatable({ sigil = PATH .. "sigil", wisp = PATH .. "mask-wisp" },
    { __index = function(_, name) return PATH .. "fx-" .. name end })

-- The loop gate's range, as in Display.lua.
local EPS = 0.001

local random, rad, cos, sin, min, max = math.random, math.rad, math.cos, math.sin, math.min, math.max
local function R(a, b) return a + random() * (b - a) end

--------------------------------------------------------------------------------
-- Colours
--------------------------------------------------------------------------------
local WHITE     = { 1.00, 1.00, 1.00 }
local POISON    = { 0.48, 0.86, 0.25 }
local GOLD      = { 0.98, 0.80, 0.30 }
local INK       = { 0.03, 0.02, 0.06 }
local INK_RIM   = { 0.70, 0.50, 1.00 }
local FERAL     = { 1.00, 0.55, 0.18 }
local HOLY      = { 1.00, 0.90, 0.50 }
local PROT      = { 0.98, 0.78, 0.36 }
local RET       = { 1.00, 0.72, 0.30 }
local HOT       = { 1.00, 0.92, 0.65 }
local JADE      = { 0.38, 0.92, 0.72 }
local AFF       = { 0.66, 0.90, 0.36 }
local AFF_DARK  = { 0.56, 0.32, 0.86 }
local FEL       = { 0.50, 0.96, 0.42 }
local CHAOS     = { 1.00, 0.50, 0.22 }
local ARCANE    = { 0.90, 0.50, 1.00 }
local ICE       = { 0.66, 0.89, 1.00 }
local FROST_DK  = { 0.50, 0.79, 0.96 }
local BLOOD     = { 0.92, 0.12, 0.12 }
local PLAGUE    = { 0.58, 0.90, 0.30 }
local DRAGON    = { 1.00, 0.45, 0.20 }
local BLOOM     = { 0.52, 0.95, 0.70 }
local BLOOM_PALE= { 1.00, 0.96, 0.75 }
local SANDS     = { 0.90, 0.72, 0.40 }
local STORM     = { 0.38, 0.68, 1.00 }
local WILDFIRE  = { 1.00, 0.60, 0.22 }
local SOUL      = { 0.78, 0.56, 1.00 }
local DEVOUR    = { 0.62, 0.38, 1.00 }
local VOID      = { 0.72, 0.45, 1.00 }
local VOID_DARK = { 0.12, 0.04, 0.20 }

--------------------------------------------------------------------------------
-- The effects
--
-- Each is function(add, ctx, loop): call add{...} once per particle, for the burst
-- when `loop` is false and for the loop when it is true.
--
-- A particle, every length in pips:
--   tex          fx-<tex>.blp (or "sigil", "wisp")
--   pip          anchor to this pip's centre; nil = the centre of the row
--   x, y         offset from that anchor
--   w, h         size. A particle with a fixed `rot` must be square: SetRotation
--                turns the image inside its box, and only a square box holds it
--   rot          fixed rotation, degrees anticlockwise
--   axis         lies ALONG the row: swapped onto the other axis for a vertical row
--   color, a     tint and peak alpha
--   blend        "ADD" (default) or "BLEND" for anything dark
--   back         draw behind the pips rather than over them
--   dx, dy       travel over the particle's life
--   hop          rise this far and come back down, instead of dx/dy
--   s0, s1       scale at the start and the end
--   spin         degrees turned over its life
--   dur, delay   seconds
--   fin          fraction of `dur` spent fading in (default 0.2)
--   smooth       easing for the travel: "OUT" (default), "IN", "IN_OUT", "NONE"
--   period       loop only: seconds per cycle, so delays become phases
--------------------------------------------------------------------------------
local FX = {}

local function Embers(col, burstN, loopN)
    return function(add, ctx, loop)
        for k = 1, loop and loopN or burstN do
            local s = R(0.18, 0.32)
            add{ tex = "dot", pip = (k - 1) % ctx.n + 1, x = R(-0.35, 0.35), w = s, h = s,
                 color = (k % 3 == 0) and HOT or col, a = loop and 0.8 or 1,
                 dx = R(-0.6, 0.6), dy = R(1.2, 2.4), dur = R(0.8, 1.3),
                 delay = loop and R(0, 1.6) or R(0, 0.5), period = 2.4 }
        end
    end
end

local function Shards(col)
    return function(add, ctx, loop)
        for k = 1, loop and 5 or 14 do
            local ang = R(0, 360)
            local r = loop and 0.15 or R(0.9, 1.6)
            add{ tex = "shard", pip = (k - 1) % ctx.n + 1, w = 0.7, h = 0.7, rot = ang - 90,
                 color = (k % 2 == 0) and WHITE or col, a = loop and 0.7 or 1,
                 dx = cos(rad(ang)) * r, dy = sin(rad(ang)) * r,
                 s0 = loop and 0.6 or 0.3, s1 = loop and 1 or 1.2,
                 dur = loop and 1.4 or 1.2, delay = loop and R(0, 2) or R(0, 0.25), period = 2.6 }
        end
    end
end

-- Assassination: poison drips from every pip.
FX.drip = function(add, ctx, loop)
    for i = 1, ctx.n do
        for k = 1, loop and 1 or 2 do
            add{ tex = "drop", pip = i, x = R(-0.22, 0.22), y = -0.45, w = 0.26, h = 0.34,
                 color = POISON, a = loop and 0.7 or 0.95, dy = -1.7, s0 = 0.3, s1 = 1.1,
                 dur = loop and 1.4 or 1.1, smooth = "IN", fin = 0.25,
                 delay = loop and R(0, 2.2) or (i - 1) * 0.08 + (k - 1) * 0.45, period = 3 }
        end
    end
end

-- Outlaw: a coin flips off the last pip, then a glint runs the row.
FX.coinflip = function(add, ctx, loop)
    if not loop then
        add{ tex = "coin", pip = ctx.n, w = 0.7, h = 0.7, color = GOLD, blend = "BLEND",
             a = 1, hop = 2.1, spin = 720, dur = 0.95, fin = 0.08 }
    end
    add{ tex = "beam", axis = true, x = -ctx.rw / 2, dx = ctx.rw, w = 0.35, h = 1.4,
         color = WHITE, a = loop and 0.45 or 0.6, dur = 0.6, delay = loop and 1.8 or 0.9,
         smooth = "IN_OUT", fin = 0.3, period = 3 }
end

-- Subtlety: a black shadow splash behind the row.
FX.ink = function(add, ctx, loop)
    if loop then
        for _ = 1, 5 do
            add{ tex = "blob", pip = random(ctx.n), back = true, blend = "BLEND", color = INK,
                 a = 0.55, w = 0.6, h = 0.6, dx = R(-0.3, 0.3), dy = 1.3, s0 = 0.5, s1 = 1.3,
                 dur = 2.2, delay = R(0, 2), period = 3 }
        end
        return
    end
    for k = 1, 6 do
        add{ tex = "dot", pip = (k - 1) % ctx.n + 1, back = true, layer = "BACKGROUND",
             color = INK_RIM, a = 0.35, w = 1.6, h = 1.6, s0 = 0.3, s1 = 1.4,
             dur = 1.0, delay = k * 0.04 }
    end
    for k = 1, 14 do
        local ang, r, s = R(0, 6.28), R(1, 2.4), R(0.5, 0.9)
        add{ tex = "blob", pip = (k - 1) % ctx.n + 1, back = true, blend = "BLEND",
             color = INK, a = 0.92, w = s, h = s, dx = cos(ang) * r, dy = sin(ang) * r * 0.6,
             s0 = 0.2, s1 = 1, dur = 1.3, delay = k * 0.015, fin = 0.15 }
    end
end

-- Feral: three claw rakes across the row.
FX.slash = function(add, ctx, loop)
    local L = ctx.rw + 1.2
    for k = 1, 3 do
        add{ tex = "line", axis = true, y = (k - 2) * 0.45, w = L, h = L, rot = -18,
             color = FERAL, a = loop and 0.3 or 1,
             s0 = loop and 1 or 0.3, s1 = 1, dur = loop and 1.6 or 0.55, fin = loop and 0.4 or 0.15,
             delay = loop and 1 + (k - 1) * 0.1 or (k - 1) * 0.08, period = 3 }
    end
end

-- Holy: rays of light fan out behind the row.
FX.rays = function(add, ctx, loop)
    local S = ctx.rw * 0.9 + 2
    add{ tex = "rays", back = true, w = S, h = S, color = HOLY, a = loop and 0.3 or 0.9,
         s0 = loop and 1 or 0.3, s1 = loop and 1 or 1.1, spin = loop and 30 or 40,
         dur = loop and 3 or 1.5, fin = loop and 0.4 or 0.25, period = 3 }
    if not loop then
        for i = 1, ctx.n do
            add{ tex = "spark", pip = i, w = 0.5, h = 0.5, color = WHITE, a = 1, dy = 1,
                 s0 = 0.3, s1 = 1, dur = 0.9, delay = (i - 1) * 0.06 }
        end
    end
end

-- Protection: a golden shield shockwave.
FX.ring = function(add, ctx, loop)
    for k = 1, loop and 1 or 2 do
        add{ tex = "ring", axis = true, back = true, w = ctx.rw + 1, h = 1.6, color = PROT,
             a = loop and 0.35 or 0.9, s0 = loop and 0.85 or 0.4, s1 = loop and 1.15 or 1.3,
             dur = loop and 1.6 or 0.9, fin = 0.15,
             delay = loop and 0.8 or (k - 1) * 0.25, period = 3 }
    end
end

-- Retribution: a sword of light strikes the middle of the row.
FX.strike = function(add, ctx, loop)
    if not loop then
        add{ tex = "beam", y = 2, dy = -2, w = 0.8, h = 4, color = RET, a = 1,
             dur = 0.5, fin = 0.2, smooth = "IN" }
        add{ tex = "dot", back = true, w = 3.4, h = 3.4, color = RET, a = 0.8,
             s0 = 0.3, s1 = 1.4, dur = 0.7, delay = 0.15 }
    end
    for _ = 1, loop and 5 or 8 do
        local s = R(0.16, 0.26)
        add{ tex = "dot", pip = random(ctx.n), w = s, h = s, color = (random() < 0.4) and HOT or RET,
             a = loop and 0.7 or 1, dx = R(-0.6, 0.6), dy = R(1, 2),
             dur = loop and R(1.2, 1.8) or R(0.7, 1.1),
             delay = loop and R(0, 1.8) or 0.3 + R(0, 0.4), period = 2.6 }
    end
end

-- Windwalker: gusts sweep the row.
FX.swirl = function(add, ctx, loop)
    for k = 1, loop and 2 or 3 do
        add{ tex = "streak", axis = true, x = -ctx.rw / 2 - 1, y = (k - 2) * 0.5,
             dx = ctx.rw + 2, w = 2.2, h = 0.35, color = JADE, a = loop and 0.45 or 0.85,
             dur = loop and 1.1 or 0.9, smooth = "IN_OUT",
             delay = loop and 1.2 + k * 0.3 or (k - 1) * 0.15, period = 3 }
    end
end

-- Affliction: corruption creeps out of the pips, up and down.
FX.tendril = function(add, ctx, loop)
    for k = 1, loop and 4 or 8 do
        local up = (k % 2 == 0)
        add{ tex = "tendril", pip = (k - 1) % ctx.n + 1, back = true, w = 1.2, h = 1.2,
             rot = up and 0 or 180, y = up and 0.8 or -0.8,
             color = (k % 3 == 0) and AFF_DARK or AFF, a = loop and 0.45 or 0.95,
             s0 = 0.2, s1 = 1, dur = loop and 2 or 1.3, fin = 0.3,
             delay = loop and R(0, 2) or (k - 1) * 0.07, period = 3.2 }
    end
end

-- Demonology: fel flames lick up from every pip.
FX.flames = function(add, ctx, loop)
    for i = 1, ctx.n do
        for k = 1, loop and 1 or 2 do
            add{ tex = "flame", pip = i, x = (k - 1.5) * 0.3, y = 0.45, w = 0.55, h = 0.8,
                 color = FEL, a = loop and 0.6 or 0.95, dy = 0.9, s0 = 0.3, s1 = 1,
                 dur = loop and 1.1 or 0.9,
                 delay = loop and R(0, 1.2) or (i - 1) * 0.06 + (k - 1) * 0.35, period = 2.2 }
        end
    end
end

-- Destruction: chaos embers erupt. Survival: wildfire sparks.
FX.chaos    = Embers(CHAOS, 16, 6)
FX.wildfire = Embers(WILDFIRE, 16, 6)

-- Arcane: a rune circle turns, ringed with sparkles.
FX.runes = function(add, ctx, loop)
    add{ tex = "sigil", back = true, w = 3.2, h = 3.2, color = ARCANE,
         a = loop and 0.3 or 0.9, s0 = loop and 1 or 0.5, s1 = loop and 1 or 1.05,
         spin = loop and -60 or -120, dur = loop and 3 or 1.8, fin = loop and 0.35 or 0.2,
         period = 3 }
    for k = 1, loop and 3 or 8 do
        local ang = loop and R(0, 360) or k * 45
        add{ tex = "spark", x = cos(rad(ang)) * 1.5, y = sin(rad(ang)) * 1.5, w = 0.45, h = 0.45,
             color = WHITE, a = loop and 0.8 or 1, s0 = 0.3, s1 = 1, dur = 0.8,
             delay = loop and R(0, 2.2) or 0.2 + k * 0.08, period = 3 }
    end
end

-- Frost mage and Frost death knight: shards of ice.
FX.frostMage = Shards(ICE)
FX.frostDK   = Shards(FROST_DK)

-- Blood: a splatter, then a heartbeat in every pip.
FX.splatter = function(add, ctx, loop)
    for i = 1, ctx.n do
        for r = 1, 2 do
            add{ tex = "ring", pip = i, w = 1.3, h = 1.3, color = BLOOD,
                 a = loop and 0.55 or 0.9, s0 = loop and 0.85 or 0.8, s1 = loop and 1.2 or 1.3,
                 dur = loop and 0.5 or 0.6, fin = 0.1, delay = (r - 1) * (loop and 0.22 or 0.25),
                 period = 1.1 }
        end
    end
    if loop then return end
    for k = 1, 14 do
        local ang, r = rad(R(20, 160)), R(0.8, 1.6)
        add{ tex = "dot", pip = (k - 1) % ctx.n + 1, w = 0.22, h = 0.22, color = BLOOD,
             blend = "BLEND", a = 1, dx = cos(ang) * r, dy = sin(ang) * r - 0.8,
             dur = 1.1, delay = R(0, 0.2) }
    end
end

-- Unholy: plague bubbles rise.
FX.bubbles = function(add, ctx, loop)
    for _ = 1, loop and 6 or 14 do
        local s = R(0.22, 0.38)
        add{ tex = "ring", pip = random(ctx.n), x = R(-0.3, 0.3), w = s, h = s, color = PLAGUE,
             a = loop and 0.7 or 0.95, dx = R(-0.2, 0.2), dy = R(1, 1.8), s0 = 0.3, s1 = 1.2,
             dur = 1.3, smooth = "NONE", delay = loop and R(0, 1.8) or R(0, 0.7), period = 2.6 }
    end
end

-- Devastation: fire breath sweeps the row.
FX.breath = function(add, ctx, loop)
    if not loop then
        add{ tex = "cone", axis = true, x = -ctx.rw / 2 - 0.5, dx = ctx.rw + 1, w = 2.6, h = 1.6,
             color = DRAGON, a = 0.85, s0 = 0.4, s1 = 1.2, dur = 1.1, smooth = "IN", fin = 0.25 }
    end
    for _ = 1, loop and 6 or 10 do
        local s = R(0.16, 0.26)
        add{ tex = "dot", pip = random(ctx.n), w = s, h = s, color = loop and DRAGON or HOT,
             a = loop and 0.7 or 1, dx = R(-0.5, 0.5), dy = R(1, 2), dur = R(0.8, 1.3),
             delay = loop and R(0, 1.6) or 0.2 + R(0, 0.5), period = 2.4 }
    end
end

-- Preservation: petals bloom out of every pip.
FX.petals = function(add, ctx, loop)
    for i = 1, ctx.n do
        for k = 1, loop and 2 or 5 do
            local ang = loop and R(0, 360) or (k * 72 + i * 20)
            local out = rad(ang + 90)   -- the way the petal's tip points
            add{ tex = "petal", pip = i, w = 0.9, h = 0.9, rot = ang,
                 x = cos(out) * 0.4, y = sin(out) * 0.4,
                 dx = cos(out) * 0.45, dy = sin(out) * 0.45,
                 color = (k % 2 == 0) and BLOOM_PALE or BLOOM, a = loop and 0.45 or 0.85,
                 s0 = 0.2, s1 = 1.1, dur = loop and 1.8 or 1.4,
                 delay = loop and R(0, 2) or (i - 1) * 0.08, period = 2.8 }
        end
    end
end

-- Augmentation: the sands of time fall onto the row.
FX.sand = function(add, ctx, loop)
    for k = 1, loop and 8 or 26 do
        add{ tex = "dot", axis = true, x = R(-ctx.rw / 2, ctx.rw / 2), y = 2,
             dy = -R(1.8, 2.6), w = 0.14, h = 0.14,
             color = (k % 3 == 0) and BLOOM_PALE or SANDS, a = loop and 0.7 or 1,
             dur = R(0.9, 1.4), smooth = "IN", delay = loop and R(0, 1.4) or R(0, 0.7),
             period = 2.2 }
    end
end

-- Enhancement: lightning arcs between neighbouring pips. Loop only in practice -
-- Maelstrom Weapon is a secret buff stack - but a burst is defined for completeness.
FX.arcs = function(add, ctx, loop)
    local L = ctx.step - 0.2
    for i = 1, ctx.n - 1 do
        for r = 1, loop and 1 or 2 do
            add{ tex = "bolt", pip = i, x = ctx.dirx * ctx.step / 2, y = ctx.diry * ctx.step / 2,
                 w = L, h = L, rot = ctx.vertical and 90 or 0,
                 color = (i % 2 == 0) and WHITE or STORM, a = 1, dur = 0.35, fin = 0.15,
                 delay = loop and R(0, 1.2) or (i - 1) * 0.06 + (r - 1) * 0.3, period = 1.6 }
        end
    end
end

-- Vengeance: souls rise out of the pips. Loop only - a cast count is secret.
FX.wisps = function(add, ctx, loop)
    for i = 1, ctx.n do
        add{ tex = "wisp", pip = i, y = 0.4, dy = 1.6, w = 0.5, h = 0.65, color = SOUL,
             a = loop and 0.7 or 0.8, s0 = 0.6, s1 = 1, dur = 1.5, smooth = "IN_OUT",
             delay = loop and R(0, 1.6) or (i - 1) * 0.15, period = 2.4 }
    end
end

-- Devourer: a void vortex turns behind the row. Loop only - its stacks are secret.
FX.vortex = function(add, ctx, loop)
    add{ tex = "swirl", back = true, w = loop and 2.6 or 3, h = loop and 2.6 or 3,
         color = DEVOUR, a = loop and 0.4 or 0.9, spin = loop and -360 or -420,
         s0 = loop and 1 or 0.6, s1 = loop and 1 or 1.5, dur = loop and 4 or 1.7,
         fin = loop and 0.3 or 0.25, period = 4 }
end

-- Shadow: void tentacles erupt from a dark pool.
FX.void = function(add, ctx, loop)
    if not loop then
        add{ tex = "dot", axis = true, back = true, layer = "BACKGROUND", blend = "BLEND",
             w = ctx.rw + 1, h = 1.8, color = VOID_DARK, a = 0.7, s0 = 0.3, s1 = 1.1,
             dur = 0.9, fin = 0.15 }
    end
    for k = 1, loop and 3 or 6 do
        add{ tex = "tendril", pip = (k - 1) % ctx.n + 1, back = true, w = 1.3, h = 1.3, y = 0.85,
             color = (k % 2 == 0) and AFF_DARK or VOID, a = loop and 0.5 or 1,
             s0 = 0.2, s1 = 1, dur = 1.3, fin = 0.3,
             delay = loop and R(0, 1.6) or (k - 1) * 0.08, period = 2.6 }
    end
end

--------------------------------------------------------------------------------
-- POWERFUL finishers. Centred on the final pip, layered, and bigger. Two particle
-- fields only these use:
--   arc = { dx, up, down }   rise `up` while drifting dx/2, then fall `down` while
--                            drifting the rest - a splash that comes back to earth
--   tex = "pipshape"         the pip's own mask, whatever shape is chosen
--------------------------------------------------------------------------------
local VENOM_PALE = { 0.85, 1.00, 0.60 }
local SMOKE      = { 0.55, 0.52, 0.47 }
local SHADE_PALE = { 0.91, 0.85, 1.00 }

-- Assassination: Envenom. A crown of venom splashes up off the final pip and rains
-- back down, a toxic ring spreads, and thick drops fall from underneath.
FX.envenom = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 2 do
            add{ tex = "drop", pip = last, x = (k - 1.5) * 0.25, y = -0.45, w = 0.26, h = 0.34,
                 color = POISON, a = 0.8, dy = -1.6, s0 = 0.3, s1 = 1.1, dur = 1.4,
                 smooth = "IN", delay = k * 0.9, period = 2.4 }
            add{ tex = "dot", pip = last, back = true, y = 0.2, w = 0.9, h = 0.9, color = POISON,
                 a = 0.3, dy = 1.2, s0 = 0.4, s1 = 1.4, dur = 2, delay = k * 1.1, period = 2.6 }
        end
        return
    end
    add{ tex = "dot", pip = last, back = true, w = 1.6, h = 1.6, color = POISON, a = 0.8,
         s0 = 0.6, s1 = 1.6, dur = 0.7 }
    add{ tex = "ring", pip = last, axis = true, back = true, w = 3.2, h = 1.1, color = VENOM_PALE,
         a = 1, s0 = 0.3, s1 = 1.4, dur = 0.8, delay = 0.12, fin = 0.1 }
    for k = 1, 12 do
        local s, up = R(0.16, 0.32), R(1.1, 1.9)
        add{ tex = "drop", pip = last, y = 0.2, w = s, h = s * 1.25,
             color = (k % 4 == 0) and VENOM_PALE or POISON, a = 1,
             arc = { R(-1.3, 1.3), up, up + R(0, 0.5) }, s0 = 0.3, s1 = 1,
             dur = 1.3, delay = 0.08 + k * 0.012, fin = 0.1 }
    end
    for k = 1, 3 do
        add{ tex = "drop", pip = last, x = (k - 2) * 0.22, y = -0.5, w = 0.26, h = 0.34,
             color = POISON, a = 1, dy = -1.4, s0 = 0.2, s1 = 1.2, dur = 1.4,
             smooth = "IN", delay = 0.5 + k * 0.18 }
    end
    for k = 1, 4 do
        add{ tex = "dot", pip = last, back = true, x = R(-0.3, 0.3), y = 0.2, w = 0.9, h = 0.9,
             color = POISON, a = 0.3, dy = 1.4, s0 = 0.4, s1 = 1.4, dur = 1.6,
             delay = 0.3 + k * 0.15 }
    end
end

-- Outlaw: Between the Eyes. Crosshairs spin in and lock onto the final pip, then a
-- muzzle flash, a spray of gold sparks and a puff of gun smoke.
FX.betweenEyes = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        add{ tex = "crosshair", pip = last, w = 2, h = 2, color = GOLD, a = 0.45,
             spin = -360, dur = 6, fin = 0.15, period = 6 }
        return
    end
    add{ tex = "crosshair", pip = last, w = 2, h = 2, color = GOLD, a = 1,
         s0 = 2.4, s1 = 1, spin = 90, dur = 0.75, fin = 0.35 }
    add{ tex = "dot", pip = last, back = true, w = 2.6, h = 2.6, color = GOLD, a = 0.8,
         s0 = 0.2, s1 = 1.3, dur = 0.5, delay = 0.62 }
    add{ tex = "flash", pip = last, w = 2, h = 2, color = HOT, a = 1,
         s0 = 0.1, s1 = 1.5, spin = 30, dur = 0.45, delay = 0.62, fin = 0.25 }
    for k = 1, 16 do
        local ang, r = R(0, 360), R(1, 2)
        add{ tex = "dash", pip = last, w = 0.55, h = 0.55, rot = ang,
             dx = cos(rad(ang)) * r, dy = sin(rad(ang)) * r,
             color = (k % 3 == 0) and WHITE or GOLD, a = 1,
             dur = 0.5, delay = 0.64 + R(0, 0.08), fin = 0.05 }
    end
    for k = 1, 3 do
        add{ tex = "dot", pip = last, back = true, blend = "BLEND", w = 0.7, h = 0.7,
             color = SMOKE, a = 0.5, dx = R(-0.5, 0.5), dy = 1.2, s0 = 0.4, s1 = 1.8,
             dur = 1.4, delay = 0.75 + k * 0.12 }
    end
end

-- Subtlety: Shadow Strike. Shadow rushes into the final pip, shadow clones streak
-- off it, a violet X slashes across, and it bursts into ink.
FX.shadowStrike = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 5 do
            local ang = rad(k * 72 + R(-15, 15))
            add{ tex = "blob", pip = last, back = true, blend = "BLEND", color = INK, a = 0.5,
                 x = cos(ang) * 0.75, y = sin(ang) * 0.5, w = 0.6, h = 0.6,
                 dx = R(-0.2, 0.2), dy = 0.6, s0 = 0.6, s1 = 1.2, dur = 2.4,
                 delay = k * 0.45, period = 2.4 }
        end
        add{ tex = "dot", pip = last, back = true, layer = "BACKGROUND", w = 1.4, h = 1.4,
             color = INK_RIM, a = 0.2, s0 = 0.9, s1 = 1.1, dur = 2.4, fin = 0.5, period = 2.4 }
        return
    end
    for k = 1, 10 do
        local ang = rad(k * 36)
        local x, y = cos(ang) * 2, sin(ang) * 1.2
        add{ tex = "blob", pip = last, back = true, blend = "BLEND", color = INK, a = 0.95,
             x = x, y = y, dx = -x, dy = -y, w = 0.45, h = 0.45, s0 = 1, s1 = 0.2,
             dur = 0.52, smooth = "IN", fin = 0.3 }
    end
    for k = 1, 3 do
        add{ tex = "pipshape", pip = last, back = true, w = 1, h = 1,
             color = INK_RIM, a = 0.55 - k * 0.12, along = -k * 0.45,
             dur = 0.7, delay = 0.52 + k * 0.04 }
    end
    for i = 1, 2 do
        add{ tex = "line", pip = last, w = 2, h = 2, rot = (i == 1) and 45 or 135,
             color = (i == 1) and INK_RIM or SHADE_PALE, a = 1, s0 = 0.3, s1 = 1,
             dur = 0.5, delay = 0.54 + (i - 1) * 0.11, fin = 0.15 }
    end
    add{ tex = "dot", pip = last, back = true, layer = "BACKGROUND", w = 1.6, h = 1.6,
         color = INK_RIM, a = 0.6, s0 = 0.3, s1 = 1.8, dur = 0.6, delay = 0.7 }
    for k = 1, 14 do
        local ang, r, s = R(0, 6.28), R(0.9, 2), R(0.3, 0.6)
        add{ tex = "blob", pip = last, back = true, blend = "BLEND", color = INK, a = 0.9,
             w = s, h = s, dx = cos(ang) * r, dy = sin(ang) * r * 0.7,
             s0 = 0.2, s1 = 1, dur = 1.1, delay = 0.7 + k * 0.01, fin = 0.15 }
    end
end

--------------------------------------------------------------------------------
-- Shared pieces for the rest of the powerful finishers. All centre on pip `last`.
--------------------------------------------------------------------------------
-- A flash of light, swelling and fading.
local function Flash(add, last, col, size, delay, dur, a)
    add{ tex = "dot", pip = last, back = true, w = size, h = size, color = col,
         a = a or 0.85, s0 = 0.3, s1 = 1.4, dur = dur or 0.55, delay = delay or 0 }
end

-- A shockwave ring.
local function Shock(add, last, col, size, delay, dur)
    add{ tex = "ring", pip = last, w = size, h = size, color = col, a = 1,
         s0 = 0.2, s1 = 1.3, dur = dur or 0.7, delay = delay or 0, fin = 0.08 }
end

-- `n` particles thrown outward at even-ish angles. o: tex, color, alt (every third),
-- r0/r1 reach, size, delay, dur, align (point along the throw, offset by `turn`),
-- squash (vertical reach), back, blend, a, lift (added upward drift).
local function Spray(add, last, n, o)
    local base = R(0, 360)
    for k = 1, n do
        local ang = base + k * 360 / n + R(-12, 12)
        local r, s = R(o.r0 or 1, o.r1 or 2), R(0.7, 1) * (o.size or 0.4)
        add{ tex = o.tex, pip = last, w = s, h = s, back = o.back, blend = o.blend,
             rot = o.align and (ang + (o.turn or 0)) or nil,
             dx = cos(rad(ang)) * r, dy = sin(rad(ang)) * r * (o.squash or 1) + (o.lift or 0),
             color = (o.alt and k % 3 == 0) and o.alt or o.color, a = o.a or 1,
             s0 = o.s0, s1 = o.s1, smooth = o.smooth,
             dur = o.dur or 0.6, delay = (o.delay or 0) + R(0, 0.08), fin = 0.06 }
    end
end

-- Druid (Feral, and any spec in Cat Form): Rip and Tear. Three claw rakes tear
-- across the final pip, then a burst of orange sparks.
FX.ripTear = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for i = 1, 3 do
            add{ tex = "line", pip = last, x = (i - 2) * 0.28, w = 1.8, h = 1.8, rot = 62,
                 color = FERAL, a = 0.45, s0 = 0.95, s1 = 1.05, dur = 1.6,
                 delay = i * 0.12, fin = 0.4, period = 1.8 }
        end
        return
    end
    Flash(add, last, FERAL, 2.2, 0.1)
    for i = 1, 3 do
        add{ tex = "line", pip = last, x = (i - 2) * 0.32, w = 2.6, h = 2.6, rot = 62,
             color = (i == 2) and HOT or FERAL, a = 1, s0 = 0.2, s1 = 1,
             dur = 0.55, delay = (i - 1) * 0.08, fin = 0.12 }
    end
    Spray(add, last, 16, { tex = "dash", color = FERAL, alt = HOT, r0 = 1, r1 = 2.2,
                           size = 0.55, align = true, delay = 0.2, dur = 0.55 })
    Shock(add, last, FERAL, 2.4, 0.2)
end

-- Holy Paladin: Light of Dawn. A column of light comes down onto the final pip,
-- rays wheel out behind it and a golden ring spreads.
FX.lightOfDawn = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        add{ tex = "rays", pip = last, back = true, w = 2.4, h = 2.4, color = HOLY, a = 0.4,
             spin = -360, dur = 12, fin = 0.1, period = 12 }
        return
    end
    add{ tex = "beam", pip = last, y = 1.4, w = 1, h = 3.4, color = HOT, a = 1,
         s0 = 0.4, s1 = 1, dur = 0.7, fin = 0.15 }
    add{ tex = "rays", pip = last, back = true, w = 3.4, h = 3.4, color = HOLY, a = 0.9,
         s0 = 0.3, s1 = 1.1, spin = -40, dur = 1.1, delay = 0.25 }
    Flash(add, last, HOT, 2, 0.25)
    Shock(add, last, HOLY, 3, 0.3, 0.8)
    Spray(add, last, 12, { tex = "spark", color = HOLY, alt = WHITE, r0 = 1, r1 = 1.8,
                           size = 0.5, delay = 0.3, dur = 0.8, lift = 0.4 })
end

-- Protection Paladin: Shield of the Righteous. A golden sigil slams down onto the
-- final pip and two shockwaves roll out.
FX.righteous = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        add{ tex = "sigil", pip = last, back = true, w = 2, h = 2, color = PROT, a = 0.35,
             spin = 360, dur = 10, fin = 0.1, period = 10 }
        return
    end
    add{ tex = "sigil", pip = last, back = true, w = 2.2, h = 2.2, color = PROT, a = 1,
         s0 = 2.2, s1 = 1, spin = 60, dur = 0.8, fin = 0.25, smooth = "IN" }
    Flash(add, last, HOT, 2.2, 0.3)
    Shock(add, last, PROT, 3, 0.32, 0.6)
    Shock(add, last, HOT, 4, 0.45, 0.8)
    Spray(add, last, 14, { tex = "dash", color = PROT, alt = WHITE, r0 = 1.2, r1 = 2,
                           size = 0.5, align = true, delay = 0.32, dur = 0.5 })
end

-- Retribution Paladin: Final Verdict. A blade of light drives down into the final
-- pip, the impact flashes and a hammer-ring of rays bursts out.
FX.finalVerdict = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        add{ tex = "beam", pip = last, y = 0.6, w = 0.6, h = 2, color = RET, a = 0.4,
             s0 = 0.9, s1 = 1.1, dur = 1.4, fin = 0.5, period = 1.4 }
        return
    end
    add{ tex = "shard", pip = last, y = 2.6, w = 0.9, h = 2.6, color = HOT, a = 1,
         dy = -2.2, dur = 0.38, smooth = "IN", fin = 0.3 }
    add{ tex = "beam", pip = last, y = 1.2, w = 0.8, h = 3, color = RET, a = 0.8,
         s0 = 0.6, s1 = 1, dur = 0.6, delay = 0.3 }
    Flash(add, last, HOT, 2.4, 0.34)
    add{ tex = "rays", pip = last, back = true, w = 3.2, h = 3.2, color = RET, a = 1,
         s0 = 0.2, s1 = 1.1, spin = 30, dur = 0.8, delay = 0.36 }
    Shock(add, last, RET, 3, 0.38)
end

-- Windwalker Monk: Touch of Death. A jade whirlwind spins tight around the final
-- pip, a palm strike flashes and wind streaks rip outward.
FX.touchOfDeath = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        add{ tex = "swirl", pip = last, back = true, w = 2, h = 2, color = JADE, a = 0.45,
             spin = -360, dur = 3, fin = 0.15, period = 3 }
        return
    end
    add{ tex = "swirl", pip = last, back = true, w = 3, h = 3, color = JADE, a = 1,
         s0 = 1.4, s1 = 0.5, spin = -540, dur = 0.6, smooth = "IN", fin = 0.2 }
    Flash(add, last, WHITE, 1.8, 0.55, 0.4)
    Shock(add, last, JADE, 3, 0.58)
    Spray(add, last, 12, { tex = "streak", color = JADE, alt = WHITE, r0 = 1.4, r1 = 2.4,
                           size = 0.9, align = true, delay = 0.58, dur = 0.5 })
end

-- Affliction Warlock: Malefic Rapture. Corruption tendrils erupt from the final pip
-- in every direction around a dark core.
FX.maleficRapture = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 4 do
            add{ tex = "tendril", pip = last, back = true, w = 1.6, h = 1.6, rot = k * 90 + 45,
                 color = (k % 2 == 0) and AFF or AFF_DARK, a = 0.5, s0 = 0.8, s1 = 1.1,
                 dur = 1.8, delay = k * 0.3, fin = 0.4, period = 2.4 }
        end
        return
    end
    add{ tex = "blob", pip = last, back = true, blend = "BLEND", w = 1.8, h = 1.8,
         color = VOID_DARK, a = 0.9, s0 = 0.2, s1 = 1.2, dur = 1.2 }
    for k = 1, 8 do
        local ang = k * 45 + R(-10, 10)
        add{ tex = "tendril", pip = last, w = 2.4, h = 2.4, rot = ang - 90,
             x = cos(rad(ang)) * 0.6, y = sin(rad(ang)) * 0.6,
             color = (k % 2 == 0) and AFF or AFF_DARK, a = 1, s0 = 0.1, s1 = 1,
             dur = 0.9, delay = 0.1 + k * 0.03, fin = 0.15 }
    end
    Flash(add, last, AFF, 1.8, 0.15)
    Spray(add, last, 10, { tex = "dot", color = AFF, r0 = 1, r1 = 2, size = 0.3,
                           delay = 0.2, dur = 0.9 })
end

-- Demonology Warlock: Demonbolt. A fel sigil flares under the final pip and green
-- flames roar up from it.
FX.demonbolt = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 3 do
            add{ tex = "flame", pip = last, x = (k - 2) * 0.35, y = 0.5, w = 0.6, h = 0.9,
                 color = FEL, a = 0.55, dy = 0.4, s0 = 0.7, s1 = 1.1,
                 dur = 0.9, delay = k * 0.25, period = 1 }
        end
        return
    end
    add{ tex = "sigil", pip = last, back = true, w = 2.6, h = 2.6, color = FEL, a = 1,
         s0 = 0.3, s1 = 1, spin = -90, dur = 1.2, fin = 0.2 }
    for k = 1, 7 do
        local x = (k - 4) * 0.25
        add{ tex = "flame", pip = last, x = x, y = 0.4, w = 0.7, h = 1.4 - math.abs(x),
             color = (k % 3 == 0) and HOT or FEL, a = 1, dy = R(1, 1.7), s0 = 0.5, s1 = 1.2,
             dur = 0.8, delay = 0.1 + R(0, 0.15) }
    end
    Flash(add, last, FEL, 2, 0.1)
    Shock(add, last, FEL, 2.8, 0.15)
end

-- Destruction Warlock: Chaos Bolt. A bolt of chaos slams into the final pip from
-- above and it explodes in fire and rising embers.
FX.chaosBolt = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 4 do
            add{ tex = "spark", pip = last, x = R(-0.5, 0.5), w = 0.3, h = 0.3, color = CHAOS,
                 a = 0.8, dy = 1.4, dx = R(-0.3, 0.3), dur = 1.2, delay = k * 0.3, period = 1.2 }
        end
        return
    end
    add{ tex = "dot", pip = last, x = -1.6, y = 2.2, w = 0.9, h = 0.9, color = CHAOS, a = 1,
         dx = 1.6, dy = -2.2, dur = 0.3, smooth = "IN", fin = 0.3 }
    add{ tex = "flash", pip = last, w = 2.8, h = 2.8, color = HOT, a = 1,
         s0 = 0.1, s1 = 1.3, spin = 20, dur = 0.5, delay = 0.28 }
    Flash(add, last, CHAOS, 3, 0.28, 0.7)
    Shock(add, last, CHAOS, 3.2, 0.3)
    Spray(add, last, 18, { tex = "spark", color = CHAOS, alt = FEL, r0 = 1, r1 = 2.4,
                           size = 0.35, delay = 0.3, dur = 1, lift = 0.8 })
end

-- Arcane Mage: Arcane Barrage. A rune circle spins up behind the final pip, missiles
-- of arcane converge on it, and it flares.
FX.arcaneBarrage = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        add{ tex = "sigil", pip = last, back = true, w = 2.2, h = 2.2, color = ARCANE, a = 0.45,
             spin = 360, dur = 6, fin = 0.1, period = 6 }
        return
    end
    add{ tex = "sigil", pip = last, back = true, w = 2.8, h = 2.8, color = ARCANE, a = 1,
         s0 = 0.4, s1 = 1, spin = 180, dur = 1.1, fin = 0.2 }
    for k = 1, 8 do
        local ang = rad(k * 45)
        local x, y = cos(ang) * 2.2, sin(ang) * 1.6
        add{ tex = "spark", pip = last, x = x, y = y, w = 0.5, h = 0.5, color = ARCANE, a = 1,
             dx = -x, dy = -y, dur = 0.4, delay = k * 0.04, smooth = "IN", fin = 0.3 }
    end
    Flash(add, last, WHITE, 1.8, 0.6, 0.4)
    Shock(add, last, ARCANE, 3, 0.62)
end

-- Frost Mage: Glacial Spike. Icicles are a buff stack, so this is mostly the loop:
-- ice shards hover round the final pip. Where a burst can play, a great spike
-- falls onto it and shatters.
FX.glacialSpike = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 4 do
            local ang = k * 90 + 45
            add{ tex = "shard", pip = last, x = cos(rad(ang)) * 0.9, y = sin(rad(ang)) * 0.7,
                 w = 0.7, h = 0.7, rot = ang - 90, color = ICE, a = 0.85, hop = 0.2,
                 dur = 1.6, delay = k * 0.2, fin = 0.3, period = 1.6 }
        end
        add{ tex = "dot", pip = last, back = true, w = 1.8, h = 1.8, color = ICE, a = 0.3,
             s0 = 0.9, s1 = 1.1, dur = 1.6, fin = 0.5, period = 1.6 }
        return
    end
    add{ tex = "shard", pip = last, y = 2.6, w = 0.9, h = 2.4, color = ICE, a = 1,
         dy = -2.2, dur = 0.35, smooth = "IN", fin = 0.3 }
    Flash(add, last, WHITE, 1.8, 0.33, 0.4)
    Shock(add, last, ICE, 2.8, 0.34)
    Spray(add, last, 14, { tex = "shard", color = ICE, alt = WHITE, r0 = 1, r1 = 2,
                           size = 0.6, align = true, turn = -90, delay = 0.34, dur = 0.7 })
end

-- Blood Death Knight: Blood Boil. Two heartbeats thud through the final pip, then
-- it bursts in a blood splash.
FX.bloodBoil = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 0, 1 do
            add{ tex = "dot", pip = last, back = true, w = 1.8, h = 1.8, color = BLOOD,
                 a = 0.55, s0 = 0.6, s1 = 1.2, dur = 0.35, delay = k * 0.25, period = 1.4 }
        end
        return
    end
    for k = 0, 1 do
        add{ tex = "dot", pip = last, back = true, w = 2, h = 2, color = BLOOD, a = 0.9,
             s0 = 0.5, s1 = 1.2, dur = 0.3, delay = k * 0.22 }
    end
    Flash(add, last, BLOOD, 3, 0.45, 0.6)
    Shock(add, last, BLOOD, 3, 0.48)
    for k = 1, 14 do
        local s, up = R(0.18, 0.32), R(0.8, 1.6)
        add{ tex = "drop", pip = last, w = s, h = s * 1.25, color = BLOOD, a = 1,
             arc = { R(-2, 2), up, up + R(0.2, 0.8) }, dur = 1.1, delay = 0.48 + R(0, 0.06),
             fin = 0.08 }
    end
end

-- Frost Death Knight: Frost Strike. A frozen burst: a cold flash, a ring of rime and
-- ice splinters flung outward.
FX.frostStrike = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        add{ tex = "dot", pip = last, back = true, w = 2, h = 2, color = FROST_DK, a = 0.35,
             s0 = 0.9, s1 = 1.15, dur = 2, fin = 0.5, period = 2 }
        for k = 1, 3 do
            add{ tex = "spark", pip = last, x = R(-0.6, 0.6), y = -0.3, w = 0.3, h = 0.3,
                 color = WHITE, a = 0.8, dy = 0.9, dur = 1.4, delay = k * 0.45, period = 1.4 }
        end
        return
    end
    add{ tex = "line", pip = last, w = 2.6, h = 2.6, rot = 120, color = FROST_DK, a = 1,
         s0 = 0.2, s1 = 1, dur = 0.45, fin = 0.15 }
    Flash(add, last, WHITE, 2, 0.1, 0.4)
    Shock(add, last, FROST_DK, 3, 0.12)
    Spray(add, last, 16, { tex = "shard", color = FROST_DK, alt = WHITE, r0 = 1.1, r1 = 2.2,
                           size = 0.6, align = true, turn = -90, delay = 0.12, dur = 0.65 })
end

-- Unholy Death Knight: Epidemic. A sickly plague cloud billows off the final pip,
-- full of bursting bubbles.
FX.epidemic = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 3 do
            add{ tex = "ring", pip = last, x = R(-0.5, 0.5), y = 0.2, w = 0.35, h = 0.35,
                 color = PLAGUE, a = 0.8, dy = 1, s0 = 0.5, s1 = 1.2, dur = 1.3,
                 delay = k * 0.4, period = 1.3 }
        end
        return
    end
    for k = 1, 5 do
        add{ tex = "dot", pip = last, back = true, x = R(-0.8, 0.8), y = R(-0.3, 0.3),
             w = 1.4, h = 1.4, color = PLAGUE, a = 0.5, dy = R(0.3, 0.9), s0 = 0.4, s1 = 1.5,
             dur = 1.4, delay = k * 0.05 }
    end
    for k = 1, 12 do
        add{ tex = "ring", pip = last, x = R(-1, 1), y = R(-0.2, 0.4), w = 0.4, h = 0.4,
             color = (k % 3 == 0) and WHITE or PLAGUE, a = 1, dy = R(0.6, 1.6),
             s0 = 0.3, s1 = 1.3, dur = R(0.6, 1), delay = R(0.05, 0.4) }
    end
    Flash(add, last, PLAGUE, 2.2, 0)
end

-- Devastation Evoker: Fire Breath. A cone of dragonfire roars up off the final pip,
-- trailing embers.
FX.fireBreath = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        add{ tex = "flame", pip = last, y = 0.6, w = 0.8, h = 1.1, color = DRAGON, a = 0.55,
             s0 = 0.85, s1 = 1.1, dur = 0.8, fin = 0.4, period = 0.8 }
        return
    end
    add{ tex = "cone", pip = last, y = 1.4, w = 2.8, h = 2.8, rot = 90, color = DRAGON, a = 1,
         s0 = 0.3, s1 = 1, dur = 0.9, fin = 0.2 }
    add{ tex = "cone", pip = last, y = 1, w = 1.8, h = 1.8, rot = 90, color = HOT, a = 0.9,
         s0 = 0.3, s1 = 1, dur = 0.7, delay = 0.05 }
    Flash(add, last, DRAGON, 2, 0)
    for k = 1, 14 do
        add{ tex = "spark", pip = last, x = R(-0.4, 0.4), y = 0.5, w = 0.35, h = 0.35,
             color = (k % 3 == 0) and HOT or DRAGON, a = 1, dx = R(-1.2, 1.2), dy = R(1.6, 2.8),
             dur = 0.9, delay = R(0.05, 0.35) }
    end
end

-- Preservation Evoker: Dream Bloom. Petals spiral open from the final pip in a ring
-- of green and gold.
FX.dreamBloom = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 3 do
            add{ tex = "petal", pip = last, x = R(-0.6, 0.6), y = 0.3, w = 0.35, h = 0.35,
                 rot = R(0, 180), color = BLOOM, a = 0.8, dx = R(-0.4, 0.4), dy = 0.9,
                 spin = 90, dur = 1.8, delay = k * 0.6, period = 1.8 }
        end
        return
    end
    for k = 1, 10 do
        local ang = k * 36
        add{ tex = "petal", pip = last, w = 1, h = 1, rot = ang - 90,
             x = cos(rad(ang)) * 0.6, y = sin(rad(ang)) * 0.6,
             dx = cos(rad(ang)) * 0.6, dy = sin(rad(ang)) * 0.6,
             color = (k % 2 == 0) and BLOOM or BLOOM_PALE, a = 1, s0 = 0.1, s1 = 1,
             dur = 1.1, delay = k * 0.03, fin = 0.25 }
    end
    Flash(add, last, BLOOM_PALE, 2, 0.15)
    Shock(add, last, BLOOM, 3, 0.25, 0.9)
end

-- Augmentation Evoker: Sands of Time. An hourglass sigil turns behind the final pip
-- and bronze sand pours down through it.
FX.sandsOfTime = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        add{ tex = "sigil", pip = last, back = true, w = 2, h = 2, color = SANDS, a = 0.35,
             spin = -360, dur = 14, fin = 0.1, period = 14 }
        for k = 1, 3 do
            add{ tex = "dot", pip = last, x = R(-0.2, 0.2), y = 1, w = 0.18, h = 0.18,
                 color = SANDS, a = 0.9, dy = -2, dur = 1, smooth = "IN",
                 delay = k * 0.33, period = 1 }
        end
        return
    end
    add{ tex = "sigil", pip = last, back = true, w = 2.8, h = 2.8, color = SANDS, a = 1,
         s0 = 0.4, s1 = 1, spin = -180, dur = 1.2, fin = 0.2 }
    for k = 1, 16 do
        add{ tex = "dot", pip = last, x = R(-1.2, 1.2), y = R(1.4, 2.2), w = 0.2, h = 0.2,
             color = (k % 3 == 0) and HOT or SANDS, a = 1, dy = -R(2.4, 3.2),
             dur = 0.8, delay = R(0, 0.5), smooth = "IN" }
    end
    Flash(add, last, SANDS, 2, 0.5)
    Shock(add, last, SANDS, 2.8, 0.55)
end

-- Enhancement Shaman: Stormstrike. Maelstrom Weapon is a buff stack, so this is
-- mostly the loop: lightning keeps striking the final pip. Where a burst can play,
-- three bolts hit at once and the air crackles.
FX.stormstrike = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 2 do
            add{ tex = "bolt", pip = last, x = (k - 1.5) * 0.5, y = 0.9, w = 1.4, h = 1.4, rot = 90,
                 color = (k == 1) and STORM or WHITE, a = 1, dur = 0.25,
                 delay = k * 0.55, fin = 0.1, period = 1.3 }
        end
        add{ tex = "dot", pip = last, back = true, w = 1.8, h = 1.8, color = STORM, a = 0.4,
             s0 = 0.8, s1 = 1.2, dur = 0.65, fin = 0.3, period = 0.65 }
        return
    end
    for k = 1, 3 do
        add{ tex = "bolt", pip = last, x = (k - 2) * 0.6, y = 1.2, w = 2, h = 2, rot = 90,
             color = (k == 2) and WHITE or STORM, a = 1, dur = 0.35, delay = k * 0.05, fin = 0.1 }
    end
    Flash(add, last, STORM, 2.4, 0.1)
    Shock(add, last, STORM, 3, 0.12)
    Spray(add, last, 12, { tex = "dash", color = STORM, alt = WHITE, r0 = 1, r1 = 2,
                           size = 0.5, align = true, delay = 0.12, dur = 0.4 })
end

-- Survival Hunter: Wildfire Bomb. Tip of the Spear is a buff stack, so this is
-- mostly the loop: the final pip smoulders and spits embers. Where a burst can
-- play, a bomb lobs in and explodes.
FX.wildfireBomb = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 2 do
            add{ tex = "flame", pip = last, x = (k - 1.5) * 0.4, y = 0.5, w = 0.6, h = 0.9,
                 color = WILDFIRE, a = 0.7, dy = 0.3, s0 = 0.8, s1 = 1.1,
                 dur = 0.8, delay = k * 0.4, period = 0.8 }
        end
        for k = 1, 3 do
            add{ tex = "spark", pip = last, x = R(-0.4, 0.4), y = 0.3, w = 0.3, h = 0.3,
                 color = HOT, a = 0.9, dx = R(-0.4, 0.4), dy = 1.3, dur = 1,
                 delay = k * 0.33, period = 1 }
        end
        return
    end
    add{ tex = "dot", pip = last, x = -1.4, w = 0.6, h = 0.6, color = WILDFIRE, a = 1,
         arc = { 1.4, 1.4, 1.4 }, dur = 0.45, fin = 0.2 }
    add{ tex = "flash", pip = last, w = 3, h = 3, color = HOT, a = 1, s0 = 0.1, s1 = 1.2,
         dur = 0.5, delay = 0.45 }
    Flash(add, last, WILDFIRE, 3, 0.45, 0.7)
    Shock(add, last, WILDFIRE, 3.2, 0.47)
    Spray(add, last, 16, { tex = "spark", color = WILDFIRE, alt = HOT, r0 = 1, r1 = 2.2,
                           size = 0.4, delay = 0.47, dur = 0.9, lift = 0.6 })
end

-- Vengeance Demon Hunter: Spirit Bomb. Souls are counted from the cast, a secret,
-- so this is mostly the loop: souls orbit the final pip. Where a burst can play,
-- they rush into it and it detonates.
FX.spiritBomb = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 4 do
            local ang = rad(k * 90)
            add{ tex = "wisp", pip = last, x = cos(ang) * 0.9, y = sin(ang) * 0.6 - 0.2,
                 w = 0.45, h = 0.55, color = SOUL, a = 0.9, dy = 0.5,
                 dur = 1.6, delay = k * 0.4, fin = 0.3, period = 1.6 }
        end
        add{ tex = "dot", pip = last, back = true, w = 1.8, h = 1.8, color = SOUL, a = 0.3,
             s0 = 0.9, s1 = 1.1, dur = 1.6, fin = 0.5, period = 1.6 }
        return
    end
    for k = 1, 6 do
        local ang = rad(k * 60)
        local x, y = cos(ang) * 2, sin(ang) * 1.4
        add{ tex = "wisp", pip = last, x = x, y = y, w = 0.5, h = 0.6, color = SOUL, a = 1,
             dx = -x, dy = -y, dur = 0.5, delay = k * 0.03, smooth = "IN", fin = 0.3 }
    end
    Flash(add, last, SOUL, 3, 0.55, 0.7)
    Shock(add, last, SOUL, 3.2, 0.57)
    Spray(add, last, 12, { tex = "spark", color = SOUL, alt = WHITE, r0 = 1.2, r1 = 2.2,
                           size = 0.4, delay = 0.57, dur = 0.7 })
end

-- Devourer Demon Hunter: Collapsing Star. Devourer is a buff stack, so this is
-- mostly the loop: a void vortex churns under the final pip. Where a burst can
-- play, it collapses inward and blows out.
FX.collapsingStar = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        add{ tex = "swirl", pip = last, back = true, w = 2.2, h = 2.2, color = DEVOUR, a = 0.6,
             spin = 360, dur = 2.4, fin = 0.15, period = 2.4 }
        add{ tex = "blob", pip = last, back = true, layer = "BACKGROUND", blend = "BLEND",
             w = 1.6, h = 1.6, color = VOID_DARK, a = 0.6, s0 = 0.9, s1 = 1.1,
             dur = 2.4, fin = 0.5, period = 2.4 }
        return
    end
    add{ tex = "swirl", pip = last, back = true, w = 3.4, h = 3.4, color = DEVOUR, a = 1,
         s0 = 1.2, s1 = 0.2, spin = 540, dur = 0.6, smooth = "IN", fin = 0.2 }
    add{ tex = "blob", pip = last, back = true, blend = "BLEND", w = 2, h = 2,
         color = VOID_DARK, a = 0.9, s0 = 0.2, s1 = 1.4, dur = 0.9, delay = 0.55 }
    Flash(add, last, DEVOUR, 2.6, 0.58)
    Shock(add, last, DEVOUR, 3.2, 0.6)
end

-- Shadow Priest: Void Eruption. Void tentacles burst out of the final pip around a
-- black core.
FX.voidEruption = function(add, ctx, loop)
    local last = ctx.n
    if loop then
        for k = 1, 3 do
            add{ tex = "tendril", pip = last, back = true, x = (k - 2) * 0.5, y = 0.6,
                 w = 1.2, h = 1.2, color = VOID, a = 0.5, s0 = 0.8, s1 = 1.1,
                 dur = 1.6, delay = k * 0.35, fin = 0.4, period = 2 }
        end
        return
    end
    add{ tex = "blob", pip = last, back = true, blend = "BLEND", w = 2, h = 2,
         color = VOID_DARK, a = 0.95, s0 = 0.2, s1 = 1.3, dur = 1.2 }
    for k = 1, 6 do
        local ang = k * 60 + 30
        add{ tex = "tendril", pip = last, w = 2.6, h = 2.6, rot = ang - 90,
             x = cos(rad(ang)) * 0.7, y = sin(rad(ang)) * 0.7, color = VOID, a = 1,
             s0 = 0.1, s1 = 1, dur = 1, delay = 0.1 + k * 0.04, fin = 0.15 }
    end
    Flash(add, last, VOID, 2.2, 0.15)
    Shock(add, last, VOID, 3, 0.2)
end

-- Every spec with a class resource has a powerful finisher. Druid is any spec in
-- Cat Form. A spec without one here gets its Subtle effect rather than nothing.
local POWER_FX = {
    ROGUE       = { "envenom", "betweenEyes", "shadowStrike" },
    DRUID       = "ripTear",
    PALADIN     = { "lightOfDawn", "righteous", "finalVerdict" },
    MONK        = { [3] = "touchOfDeath" },
    WARLOCK     = { "maleficRapture", "demonbolt", "chaosBolt" },
    MAGE        = { [1] = "arcaneBarrage", [3] = "glacialSpike" },
    DEATHKNIGHT = { "bloodBoil", "frostStrike", "epidemic" },
    EVOKER      = { "fireBreath", "dreamBloom", "sandsOfTime" },
    SHAMAN      = { [2] = "stormstrike" },
    HUNTER      = { [3] = "wildfireBomb" },
    DEMONHUNTER = { [2] = "spiritBomb", [3] = "collapsingStar" },
    PRIEST      = { [3] = "voidEruption" },
}

function Effects.PowerKeyFor(class, spec)
    local entry = class and POWER_FX[class]
    if type(entry) == "table" then entry = spec and entry[spec] end
    return entry
end

--------------------------------------------------------------------------------
-- Which effect a spec gets. Indexed by GetSpecialization's tab number, as in
-- Resources.lua. Druid is any spec in Cat Form, since that is where the combo
-- points are.
--------------------------------------------------------------------------------
local SPEC_FX = {
    ROGUE       = { "drip", "coinflip", "ink" },
    DRUID       = "slash",
    PALADIN     = { "rays", "ring", "strike" },
    MONK        = { [3] = "swirl" },
    WARLOCK     = { "tendril", "flames", "chaos" },
    MAGE        = { [1] = "runes", [3] = "frostMage" },
    DEATHKNIGHT = { "splatter", "frostDK", "bubbles" },
    EVOKER      = { "breath", "petals", "sand" },
    SHAMAN      = { [2] = "arcs" },
    HUNTER      = { [3] = "wildfire" },
    DEMONHUNTER = { [2] = "wisps", [3] = "vortex" },
    PRIEST      = { [3] = "void" },
}

function Effects.KeyFor(class, spec)
    local entry = class and SPEC_FX[class]
    if type(entry) == "table" then entry = spec and entry[spec] end
    return entry
end

--------------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------------
-- What one row of pips has, by the frame it is drawn on. The row on your screen is one,
-- the settings window's preview another.
--   frames    row reference, burst layers, loop gate and containers
--   cache     built effects, by key and pip count
--   current   the effect on show, or nil
--   wasFull   whether the row was full at the last update
local rows = {}

-- How far each of a particle's animations travels. Separate from making them, because
-- the distances follow the row's length and an effect outlives a change of pip size.
local function SetMoves(part, p)
    local a, b = part.moves[1], part.moves[2]
    if not a then return end
    a.along = p.along
    if p.hop then
        a.dx, a.dy, b.dx, b.dy = 0, p.hop, 0, -p.hop
    elseif p.arc then
        local dx, up, down = p.arc[1], p.arc[2], p.arc[3]
        a.dx, a.dy, b.dx, b.dy = dx / 2, up, dx / 2, -down
    else
        a.dx, a.dy = p.dx or 0, p.dy or 0
    end
end

local function NewParticle(parent, p, loop)
    local t = parent:CreateTexture(nil, p.layer or "ARTWORK")
    t:SetTexture(TEX[p.tex])
    t:SetBlendMode(p.blend or "ADD")
    t:SetVertexColor(p.color[1], p.color[2], p.color[3])
    t:SetAlpha(0)

    local ag = t:CreateAnimationGroup()
    local dur, delay = p.dur, p.delay or 0
    local fin, peak = p.fin or 0.2, p.a or 1

    -- In and out as two Alpha animations in the same order, the second delayed to
    -- start where the first ends. The texture rests at alpha 0, so it is invisible
    -- before its delay and after it has finished.
    local fadeIn = ag:CreateAnimation("Alpha")
    fadeIn:SetFromAlpha(0)
    fadeIn:SetToAlpha(peak)
    fadeIn:SetDuration(dur * fin)
    fadeIn:SetStartDelay(delay)
    local fadeOut = ag:CreateAnimation("Alpha")
    fadeOut:SetFromAlpha(peak)
    fadeOut:SetToAlpha(0)
    fadeOut:SetDuration(dur * (1 - fin))
    fadeOut:SetStartDelay(delay + dur * fin)
    fadeOut:SetSmoothing("IN")

    local part = { p = p, tex = t, ag = ag, moves = {} }

    if p.hop then
        local up = ag:CreateAnimation("Translation")
        up:SetDuration(dur / 2)
        up:SetStartDelay(delay)
        up:SetSmoothing("OUT")
        local down = ag:CreateAnimation("Translation")
        down:SetDuration(dur / 2)
        down:SetStartDelay(delay + dur / 2)
        down:SetSmoothing("IN")
        part.moves[1] = { anim = up }
        part.moves[2] = { anim = down }
    elseif p.arc then
        -- A splash: rise while drifting half the way, then fall the rest.
        local rise = ag:CreateAnimation("Translation")
        rise:SetDuration(dur * 0.45)
        rise:SetStartDelay(delay)
        rise:SetSmoothing("OUT")
        local fall = ag:CreateAnimation("Translation")
        fall:SetDuration(dur * 0.55)
        fall:SetStartDelay(delay + dur * 0.45)
        fall:SetSmoothing("IN")
        part.moves[1] = { anim = rise }
        part.moves[2] = { anim = fall }
    elseif p.along then
        -- Back along the row, against its fill direction. Resolved in Place, since
        -- the direction can change without the effect being rebuilt.
        local move = ag:CreateAnimation("Translation")
        move:SetDuration(dur)
        move:SetStartDelay(delay)
        move:SetSmoothing(p.smooth or "OUT")
        part.moves[1] = { anim = move }
    elseif p.dx or p.dy then
        local move = ag:CreateAnimation("Translation")
        move:SetDuration(dur)
        move:SetStartDelay(delay)
        move:SetSmoothing(p.smooth or "OUT")
        part.moves[1] = { anim = move }
    end
    SetMoves(part, p)

    if p.s0 then
        local scale = ag:CreateAnimation("Scale")
        scale:SetScaleFrom(p.s0, p.s0)
        scale:SetScaleTo(p.s1 or 1, p.s1 or 1)
        scale:SetDuration(dur)
        scale:SetStartDelay(delay)
        scale:SetSmoothing("OUT")
        scale:SetOrigin("CENTER", 0, 0)
    end

    if p.spin then
        local spin = ag:CreateAnimation("Rotation")
        spin:SetDegrees(p.spin)
        spin:SetDuration(dur)
        spin:SetStartDelay(delay)
        spin:SetOrigin("CENTER", 0, 0)
    end

    if loop then
        -- Pad the cycle out to its period, so a short particle with a random delay
        -- comes round on a steady beat rather than as fast as it can.
        if p.period and p.period > delay + dur then
            local pad = ag:CreateAnimation("Alpha")
            pad:SetFromAlpha(0)
            pad:SetToAlpha(0)
            pad:SetDuration(0.01)
            pad:SetStartDelay(p.period - 0.01)
        end
        ag:SetLooping("REPEAT")
    end
    return part
end

local function Build(row, key, n, ctx)
    local fx, frames = FX[key], row.frames
    if not fx then return nil end
    local inst = { key = key, burst = {}, loop = {} }
    for _, loop in ipairs({ false, true }) do
        local list = loop and inst.loop or inst.burst
        fx(function(p)
            local parent
            if loop then parent = p.back and frames.loopBack or frames.loopFront
            else parent = p.back and frames.back or frames.front end
            list[#list + 1] = NewParticle(parent, p, loop)
        end, ctx, loop)
    end
    return inst
end

-- The same particles, asked for again at a new row length. An effect always asks for the
-- same number of them in the same order for one pip count, so each takes the matching
-- answer: where it sits, its size and how far it goes. Making new ones instead would
-- leak a set of textures per step of a slider drag.
local function Remeasure(inst, ctx)
    for _, loop in ipairs({ false, true }) do
        local list, i = loop and inst.loop or inst.burst, 0
        FX[inst.key](function(p)
            i = i + 1
            local part = list[i]
            if part then
                part.p = p
                SetMoves(part, p)
            end
        end, ctx, loop)
    end
end

-- Sizes and places every particle for the current pip size and direction. Cheap, and
-- run on every rebuild.
local function Place(row, inst, ctx, pips)
    local u = ctx.u
    for _, list in ipairs({ inst.burst, inst.loop }) do
        for _, part in ipairs(list) do
            local p, t = part.p, part.tex
            local x, y, w, h, rot = p.x or 0, p.y or 0, p.w, p.h, p.rot
            local swap = p.axis and ctx.vertical
            if swap then
                x, y, w, h = y, -x, h, w
                if rot then rot = rot + 90 end
            end
            if p.tex == "pipshape" then
                -- The pip's own outline, at the pip's own size, whatever shape is set.
                t:SetTexture(PATH .. "mask-" .. ctx.shape)
                w, h, rot = ctx.pw / u, ctx.ph / u, nil
            end
            local rel = (p.pip and pips[p.pip]) or row.frames.row
            t:ClearAllPoints()
            t:SetPoint("CENTER", rel, "CENTER", x * u, y * u)
            t:SetSize(max(1, w * u), max(1, h * u))
            t:SetRotation(rot and rad(rot) or 0)
            for _, m in ipairs(part.moves) do
                local dx, dy = m.dx, m.dy
                if m.along then dx, dy = m.along * ctx.dirx, m.along * ctx.diry
                elseif swap then dx, dy = dy, -dx end
                m.anim:SetOffset(dx * u, dy * u)
            end
        end
    end
end

local function Stop(inst)
    if not inst then return end
    for _, list in ipairs({ inst.burst, inst.loop }) do
        for _, part in ipairs(list) do
            part.ag:Stop()
            part.tex:Hide()
        end
    end
end

local function PlayLoops(row)
    if not row.current then return end
    for _, part in ipairs(row.current.loop) do
        part.tex:Show()
        if not part.ag:IsPlaying() then part.ag:Play() end
    end
end

local function Init(row, anchor)
    local frames = {}
    row.frames = frames
    frames.row = CreateFrame("Frame", nil, anchor)
    frames.back = CreateFrame("Frame", nil, anchor)
    frames.front = CreateFrame("Frame", nil, anchor)

    local gate = CreateFrame("StatusBar", nil, anchor)
    gate.tex = gate:CreateTexture(nil, "BACKGROUND")
    gate.tex:SetTexture("Interface\\Buttons\\WHITE8X8")
    gate:SetStatusBarTexture(gate.tex)
    gate:SetStatusBarColor(0, 0, 0, 0)
    frames.gate = gate

    for _, name in ipairs({ "loopBack", "loopFront" }) do
        local f = CreateFrame("Frame", nil, anchor)
        f:SetClipsChildren(true)
        f:SetPoint("TOPLEFT", gate.tex, "TOPLEFT", 0, 0)
        f:SetPoint("BOTTOMRIGHT", gate.tex, "BOTTOMRIGHT", 0, 0)
        -- A hidden frame's animations stop, so the loop restarts whenever it shows.
        f:SetScript("OnShow", function() PlayLoops(row) end)
        frames[name] = f
    end
end

--------------------------------------------------------------------------------
-- Display's side
--------------------------------------------------------------------------------
-- Called whenever Display draws a row. `info` carries what only Display knows: the
-- pips, their size, the row's size and the fill direction.
function Effects:Rebuild(anchor, pips, info)
    local row = rows[anchor] or { cache = {} }
    rows[anchor] = row
    local L = NCB.db.look
    local R_ = NCB.Resources
    local mode = NCB.FinisherMode(L)
    local key
    if mode ~= "off" and info.count > 0 then
        -- Powerful falls back to the spec's Subtle effect should a spec lack one.
        key = (mode == "powerful" and Effects.PowerKeyFor(R_.class, R_.spec))
              or Effects.KeyFor(R_.class, R_.spec)
    end

    if not row.frames then
        if not key then return end
        Init(row, anchor)
    end
    local frames = row.frames

    row.wasFull = nil
    if not key then
        Stop(row.current)
        row.current = nil
        for _, f in ipairs({ frames.loopBack, frames.loopFront }) do f:Hide() end
        return
    end

    local u = math.min(info.pw, info.ph)
    local d = info.direction
    local ctx = {
        n = info.count, u = u, pw = info.pw, ph = info.ph, shape = info.shape or "rounded",
        rw = info.rowW / u, rh = info.rowH / u,
        vertical = (d == "up" or d == "down"),
        step = ((d == "up" or d == "down") and (info.ph + info.spacing) or (info.pw + info.spacing)) / u,
        dirx = (d == "right" and 1) or (d == "left" and -1) or 0,
        diry = (d == "up" and 1) or (d == "down" and -1) or 0,
    }
    -- `rw` is always the length ALONG the row, which is what the effects mean by it.
    if ctx.vertical then ctx.rw, ctx.rh = ctx.rh, ctx.rw end

    local id = key .. ":" .. info.count .. ":" .. (ctx.vertical and "v" or "h")
    local inst = row.cache[id]
    -- What an effect reads off the row itself, rather than off a pip.
    local shape = ("%.3f:%.3f:%.3f:%d:%d"):format(ctx.rw, ctx.rh, ctx.step, ctx.dirx, ctx.diry)
    if not inst then
        inst = Build(row, key, info.count, ctx)
        row.cache[id] = inst
    elseif inst.shape ~= shape then
        Remeasure(inst, ctx)
    end
    if inst then inst.shape = shape end
    if inst ~= row.current then Stop(row.current) end
    row.current = inst
    if not inst then return end

    frames.row:ClearAllPoints()
    frames.row:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0)
    frames.row:SetSize(info.rowW, info.rowH)
    for _, f in ipairs({ frames.back, frames.front }) do f:SetAllPoints(frames.row) end

    -- Big enough to hold every particle's travel; the loop is clipped to it.
    frames.gate:ClearAllPoints()
    frames.gate:SetPoint("CENTER", frames.row, "CENTER", 0, 0)
    frames.gate:SetSize(info.rowW + 8 * u, info.rowH + 8 * u)

    -- Behind the pips, and above everything a pip draws.
    local level = pips[1]:GetFrameLevel()
    for _, f in ipairs({ frames.back, frames.loopBack }) do f:SetFrameLevel(math.max(0, level - 1)) end
    for _, f in ipairs({ frames.front, frames.loopFront }) do f:SetFrameLevel(level + 10) end

    Place(row, inst, ctx, pips)
    for _, part in ipairs(inst.burst) do part.tex:Show() end
    for _, part in ipairs(inst.loop) do part.tex:Show() end
end

-- A full row that was not just filled loops without the burst.
function Effects:Settle(anchor)
    if rows[anchor] then rows[anchor].wasFull = nil end
end

-- Called on every value with what Display worked out for the row: the raw value, its
-- plain reading if there is one, and the cap in raw units.
function Effects:Update(anchor, value, plain, maxRaw)
    local row = rows[anchor]
    if not (row and row.current) then return end
    local frames = row.frames
    local gate = frames.gate

    if plain then
        local isFull = plain >= maxRaw - EPS
        gate:SetMinMaxValues(0, 1)
        gate:SetValue(1)
        frames.loopBack:SetShown(isFull)
        frames.loopFront:SetShown(isFull)
        -- OnShow starts the loop, but not when the containers were already showing
        -- and the effect underneath them changed.
        if isFull then PlayLoops(row) end
        -- wasFull is nil straight after a rebuild, so a spec change or a reload that
        -- lands on a full row does not burst - it only bursts on the way up.
        if isFull and row.wasFull == false then
            for _, part in ipairs(row.current.burst) do
                part.ag:Stop()
                part.ag:Play()
            end
        end
        row.wasFull = isFull
    else
        gate:SetMinMaxValues(maxRaw - EPS, maxRaw)
        gate:SetValue(value)
        frames.loopBack:Show()
        frames.loopFront:Show()
        PlayLoops(row)
    end
end
