-- Ashfall can restore finished pieces, including older artwork, without JoP.
local Artwork = {}
-- Pigments are RGB bytes shared by the live shader and the baked decal.
Artwork.colors = {
    { id = "black", name = "Black", slip = "slip_bl",
        pigment = { 24, 20, 20 }, ingredient = "ashfall_ingred_coal_01" },
    { id = "white", name = "White", slip = "slip_w",
        pigment = { 239, 222, 181 }, ingredient = "ingred_bonemeal_01" },
    { id = "clear", name = "Transparent" },
}
-- Each row in JoP's rim texture holds the matching slip motif.
Artwork.patterns = {
    { id = "chevrons", name = "Chevrons", row = 1 },
    { id = "strokes", name = "Twin Strokes", row = 0 },
    { id = "maze", name = "Spiral Maze", row = 2 },
    { id = "waves", name = "Hooked Waves", row = 3 },
    { id = "flint", name = "Flint Teeth", row = 4 },
    { id = "key", name = "Stepped Key", row = 6 },
    { id = "weave", name = "Reed Weave", row = 7 },
    { id = "shields", name = "Split Shields", row = 9 },
    { id = "river", name = "River Stones", row = 8 },
    { id = "scales", name = "Nested Scales", row = 5 },
    { id = "scrolls", name = "Wind Scrolls", row = 10 },
    { id = "lotus", name = "Lotus", row = 11 },
    { id = "vines", name = "Vines", row = 13 },
    { id = "sun", name = "Sun Wheel", row = 12 },
    { id = "racers", name = "Cliff Racers", row = 14 },
    { id = "mountain", name = "Red Mountain", row = 15 },
}
local legacyLayouts = { vessel = true, dish = true }
local layouts = { vessel = true, dish = true, jug = true }
-- Read-only labels for finishes already present on saved pottery.
local legacyFrames = { rings = "Etched Rings", flowers = "Etched Flowers", diamond = "Etched Diamonds" }
local colors = {}
for _, color in ipairs(Artwork.colors) do colors[color.id] = color end
local patterns = {}
for _, pattern in ipairs(Artwork.patterns) do patterns[pattern.id] = pattern end

local legacyNames = { etch = "Clay Etching", wash = "Watercolor" }
local legacyBorders = {
    plain = "", rings = "Incised Rings", flowers = "Floral Imprint",
    diamond = "Geometric", bands = "Painted Bands",
}
local function wrapPath(layout, frame)
    return "textures\\Ashfall\\clay\\art-" .. layout .. "-" .. frame
end

function Artwork.wrap(layout, pattern, front, back, version)
    if not back.pigment then return wrapPath(layout, front.id .. "-" .. pattern.id) end
    local cache = version == "4" and "slip1" or version == "5" and "slip2" or "slip3"
    if layout ~= "dish" and (not version or version == "7") then cache = "slip4" end
    local name = table.concat({ cache, layout, pattern.id, front.id, back.id }, "-")
    return "textures\\ashfallPaintings\\" .. name, wrapPath(layout, "black-" .. pattern.id)
end

function Artwork.makeId(paint, pattern, layout, key)
    local front, back = paint.front, paint.back
    if not back.pigment then
        return table.concat({ "art_v3", front.id, pattern.id, layout, key }, "_")
    end
    local version = layout == "dish" and "art_v6" or "art_v7"
    return table.concat({ version, front.id, back.id, pattern.id, layout, key }, "_")
end

function Artwork.parse(id)
    if type(id) ~= "string" then return end
    local version, fg, bg, design, layout, key = id:match("^art_v([4567])_(%a+)_(%a+)_(%a+)_(%a+)_(%x+)$")
    if fg then
        local front, back, pattern = colors[fg], colors[bg], patterns[design]
        if not front or not back or not back.pigment or front == back or not pattern or not layouts[layout] then return end
        if version ~= "7" and not legacyLayouts[layout] then return end
        local name = ("Painted %s on %s (%s)"):format(front.name, back.name, pattern.name)
        -- UV2 shares the plate well and underside. UV4 puts the underside
        -- on plain slip, outside the transparent foreground cutout.
        local wrapUV = layout == "dish" and version == "6" and not front.pigment and 4 or 2
        return key, name, Artwork.wrap(layout, pattern, front, back, version), wrapUV
    end
    local color, motif, shape, token = id:match("^art_v3_(%a+)_(%a+)_(%a+)_(%x+)$")
    if color then
        local paint, pattern = colors[color], patterns[motif]
        if not paint or not paint.pigment or not pattern or not layouts[shape] then return end
        return token, "Painted " .. paint.name .. " (" .. pattern.name .. ")", wrapPath(shape, color .. "-" .. motif)
    end
    local style, layout, key = id:match("^art_v2_(%a+)_(%a+)_(%x+)$")
    if style then
        if not legacyLayouts[layout] then return end
        if style == "red" then return key, "Painted Red", wrapPath(layout, style) end
        if colors[style] and colors[style].pigment then
            return key, "Painted " .. colors[style].name, wrapPath(layout, style)
        end
        local label = legacyFrames[style]
        if not label then return end
        return key, label, style ~= "rings" and wrapPath(layout, style) or nil
    end

    local legacy = id:match("^etch_v1_(%x+)$")
    if legacy then return legacy, "Etching" end
    local medium, frame, form, oldKey = id:match("^art_v1_(%a+)_(%a+)_(%a+)_(%x+)$")
    local name, border = legacyNames[medium], legacyBorders[frame]
    if not name or not border or not legacyLayouts[form] then return end
    if frame ~= "plain" then name = name .. " (" .. border .. ")" end
    local wrap = (frame ~= "plain" and frame ~= "rings") and wrapPath(form, frame)
    return oldKey, name, wrap
end

return Artwork
