local common = require("mer.ashfall.common.common")
local logger = common.createLogger("PotteryDecals")
local footAccentUVIndex = 3
local Artwork = require("mer.ashfall.clay.Decoration.Artwork")

---@class Ashfall.Clay.PotteryDecals.data
---@field id string The unique identifier for this decal type
---@field texturePath string The path to the decal texture file
---@field uvIndex number The UV index to use for the decal (default: 1)
---@field usesFootAccentLayout? boolean Use the foot accent layout when the pottery mesh supports it
---@field plainPlateBottom? boolean Use the alternate plate underside on the rim channel
---@field barePlateUnderside? boolean Keep the artwork wrap off the exposed clay underside
---@field onlyPlateUnderside? boolean Apply the full-resolution slip to the named underside shapes
---@field underside? Ashfall.Clay.PotteryDecals Dedicated slip for a plate artwork wrap

---@class Ashfall.Clay.PotteryDecals : Ashfall.Clay.PotteryDecals.data
---@field texture niSourceTexture The loaded texture for the decal
local PotteryDecals = {
    ---@type table<string, Ashfall.Clay.PotteryDecals>
    registeredDecals = {},
}

---Register a pottery decal type
---@param data Ashfall.Clay.PotteryDecals.data
function PotteryDecals.register(data)
    logger:assert(data.id ~= nil, "Pottery decal must have an id")
    logger:assert(data.texturePath ~= nil, "Pottery decal must have a texturePath")

    local decal = PotteryDecals:new(data)
    PotteryDecals.registeredDecals[data.id:lower()] = decal
    logger:debug("Registered pottery decal: %s", data.id)
end

local paintings = setmetatable({}, { __mode = "v" })

function PotteryDecals.paintUV(root)
    if not root then return end
    if root:getObjectByName("POTTERY_UV_PAINT_3") then return 3 end
    if root:getObjectByName("POTTERY_UV_PAINT_4") then return 4 end
end

-- Broken pottery saves decal IDs, so resolve generated finishes without the artist mod.
function PotteryDecals.get(id)
    id = id:lower()
    local registered = PotteryDecals.registeredDecals[id] or paintings[id]
    if registered then return registered end
    local stage, finish = id:match("^(%a+)_(.+)$")
    if stage ~= "raw" and stage ~= "fired" then return nil end
    local key, _, wrap, wrapUV, undersideSlip = Artwork.parse(finish)
    if not key then return nil end
    local path = "textures\\ashfallPaintings\\" .. key .. (stage == "raw" and "_r.dds" or "_f.dds")
    if not lfs.attributes("Data Files\\" .. path, "size") then return nil end
    local ok, decal = pcall(PotteryDecals.new, PotteryDecals, {
        id = id, texturePath = path, painting = true,
    })
    if ok and decal.texture then
        if wrap then
            local borderPath = wrap .. (stage == "raw" and "_r.dds" or "_f.dds")
            local size = lfs.attributes("Data Files\\" .. borderPath, "size")
            local expectedSize = wrap:match("slip5%-dish%-") and 43856 or 699216
            -- Earlier wraps used other sizes. Current BC3 wraps include the full mip chain.
            if not size or size <= 128 or (wrap:match("slip5%-") and size ~= expectedSize) then
                return decal
            end
            local loaded, border = pcall(PotteryDecals.new, PotteryDecals, {
                id = id .. "_border", texturePath = borderPath, uvIndex = 2,
                plainPlateBottom = wrapUV == 4, barePlateUnderside = undersideSlip == nil,
            })
            -- Leave the incomplete finish uncached so it can pick up a repaired wrap.
            if not loaded or not border.texture then return decal end
            if undersideSlip then
                local texturePath = "textures\\Ashfall\\clay\\" .. undersideSlip
                    .. (stage == "raw" and "_r.dds" or ".dds")
                local undersideLoaded, underside = pcall(PotteryDecals.new, PotteryDecals, {
                    id = id .. "_underside", texturePath = texturePath, uvIndex = 0, onlyPlateUnderside = true,
                })
                if undersideLoaded and underside.texture then border.underside = underside end
            end
            decal.border = border
        end
        paintings[id] = decal
        return decal
    end
    return nil
end

---Constructor
---@param data Ashfall.Clay.PotteryDecals.data
---@return Ashfall.Clay.PotteryDecals
function PotteryDecals:new(data)
    local obj = table.copy(data)
    setmetatable(obj, self)
    self.__index = self
    ---@cast obj Ashfall.Clay.PotteryDecals
    obj.uvIndex = obj.uvIndex or 1
    obj.texture = niSourceTexture.createFromPath(obj.texturePath)
    return obj --[[@as Ashfall.Clay.PotteryDecals]]
end


function PotteryDecals:hasDecal(texturingProperty)
    if not texturingProperty then return false end

    for index, map in ipairs(texturingProperty.maps) do
        local texture = map and map.texture
        local fileName = texture and texture.fileName
        if fileName == self.texture.fileName then
            return true, index
        end
    end
    return false
end


-- The renderer samples UV0 when a decal requests UV4. Swap the plate's
-- plain-bottom layout into UV2 on this instance, and swap back on removal.
local function swapPlateLayout(node)
    if node.data.textureSets <= 4 then return end
    local data = node.data:copy()
    local coords, count = data.texCoords, data.vertexCount
    for i = 1, count do
        local rim, plain = coords[2 * count + i], coords[4 * count + i]
        rim.x, plain.x = plain.x, rim.x
        rim.y, plain.y = plain.y, rim.y
    end
    node.data = data
    data:markAsChanged()
end

function PotteryDecals:matchesSurface(node)
    local name = node.name
    if name == "POTTERY_UNDERSIDE" or (name and name:match("^POTTERY_UNDERSIDE_%d+$")) then
        return self.onlyPlateUnderside or not (self.underside or self.painting or self.barePlateUnderside)
    end
    return not self.onlyPlateUnderside
end

---Apply this decal to pottery
---@param sceneNode niNode The scene node to apply the decal to
function PotteryDecals:applyDecal(sceneNode)
    if not sceneNode then
        logger:warn("No sceneNode provided to apply decal")
        return
    end
    logger:trace("Applying decal %s to sceneNode", self.id)
    local useFootAccent = self.usesFootAccentLayout and sceneNode:getObjectByName("POTTERY_UV_FOOT_ACCENT")
    local paintUV = self.painting and PotteryDecals.paintUV(sceneNode)
    if self.painting and not paintUV then return end
    local borderApplied = self.border and self.border:applyDecal(sceneNode)
    local undersideApplied = self.underside and self.underside:applyDecal(sceneNode) or false

    -- A cooking pot also contains the hanger, liquid, steam and any attached ladle.
    sceneNode = sceneNode:getObjectByName("POTTERY_BODY") or sceneNode
    local didUpdate = false
    ---@param node niNode
    for node in table.traverse{sceneNode} do
        local texturingProperty = node.texturingProperty
        local alphaProperty = node.alphaProperty
        local noDecalsName = node.parent and node.parent.name == "NO_DECALS"
        if texturingProperty and not alphaProperty and not noDecalsName and self:matchesSurface(node)
            and (not paintUV or (node.data and node.data.textureSets > paintUV)) then
            local hasDecal, paintIndex = self:hasDecal(texturingProperty)
            local hasBorder, borderIndex
            if borderApplied then hasBorder, borderIndex = self.border:hasDecal(texturingProperty) end
            local reorder = hasDecal and hasBorder and paintIndex < borderIndex
            if not hasDecal or reorder then
                node.texturingProperty = texturingProperty:clone()
                if reorder then node.texturingProperty:removeDecalMap(paintIndex) end
                -- MWSE appends decals in the order applied.
                local decal = node.texturingProperty:addDecalMap(self.texture)
                if decal then
                    local uv = paintUV or self.uvIndex
                    if self.plainPlateBottom then swapPlateLayout(node) end
                    decal.texCoordSet = uv
                    if paintUV then
                        -- The projected cheek extends past the image edges.
                        decal.clampMode = ni.texturingPropertyClampMode.clampSclampT
                    end
                    local textureSets = useFootAccent and node.data and node.data.textureSets
                    if textureSets and textureSets > footAccentUVIndex then
                        decal.texCoordSet = footAccentUVIndex
                    end
                    didUpdate = true
                end
            end
        end
    end
    if didUpdate then
        logger:debug("Decal applied, updating properties")
        sceneNode:updateProperties()
    end
    return didUpdate or undersideApplied
end

---Remove this decal from pottery
---@param sceneNode niNode The scene node to remove the decal from
function PotteryDecals:removeDecal(sceneNode)
    if not sceneNode then return end
    if self.border then self.border:removeDecal(sceneNode) end
    if self.underside then self.underside:removeDecal(sceneNode) end
    local didUpdate = false
    ---@param node niNode
    for node in table.traverse{sceneNode} do
        local texturingProperty = node.texturingProperty
        if texturingProperty and self:matchesSurface(node) then
            local hasDecal, mapIndex = self:hasDecal(texturingProperty)
            if hasDecal then
                logger:trace("Found decal on node, removing")
                texturingProperty:removeDecalMap(mapIndex)
                if self.plainPlateBottom then swapPlateLayout(node) end
                didUpdate = true
            end
        end
    end
    if didUpdate then
        logger:debug("Decals removed, updating properties")
        sceneNode:updateProperties()
    end
end

-- Keep the stored pattern stable and use its scale variant for this recipe.
local crackAlternates = {
    cracks = 1,
    ["crack-branch"] = 2,
    ["crack-rim"] = 1,
    ["crack-crossgrain"] = 2,
    ["crack-fork"] = 1,
    ["crack-wide-branch"] = 2,
    ["crack-wide-split"] = 1,
    ["crack-wide-rimfall"] = 2,
    ["crack-wide-shear"] = 1,
}

---@param variant string?
---@param recipe Ashfall.PotteryRecipe?
function PotteryDecals.getCrackDecal(variant, recipe)
    local id = type(variant) == "string" and variant:lower() or "cracks"
    local alternate = crackAlternates[id]
    if recipe and recipe.crackDensity and alternate then
        local scaled = PotteryDecals.get(("crack-%s-%d"):format(recipe.crackDensity, alternate))
        if scaled then return scaled end
    end
    return PotteryDecals.get(id) or PotteryDecals.get("cracks")
end

---Apply cracked decal (convenience wrapper for backwards compatibility)
---@param pottery tes3reference
function PotteryDecals.applyCrackedDecal(pottery)
    local cracks = PotteryDecals.get("cracks")
    if cracks then
        cracks:applyDecal(pottery.sceneNode)
    end
end

---Remove cracked decal (convenience wrapper for backwards compatibility)
---@param pottery tes3reference
function PotteryDecals.removeCrackedDecal(pottery)
    local cracks = PotteryDecals.get("cracks")
    if cracks then
        cracks:removeDecal(pottery.sceneNode)
    end
end

return PotteryDecals
