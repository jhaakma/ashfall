local common = require("mer.ashfall.common.common")
local logger = common.createLogger("Decoration")
local Decals = require("mer.ashfall.clay.Visuals.PotteryDecals")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local Ingredients = require("mer.ashfall.clay.Ingredients")
local Artwork = require("mer.ashfall.clay.Decoration.Artwork")

---Class for handling the registration and application of clay decorations
---@class Ashfall.Clay.Decoration : Ashfall.Clay.DecorationData
---@field public registeredDecorations table<string, Ashfall.Clay.Decoration>
local Decoration = {}
Decoration.registeredDecorations = {}
local registrationOrder = {}

Decoration.DEFAULTS = {
    skillRequirement = 10,
    firingStage = "firing",
    ingredients = {},
}

---@class Ashfall.Clay.Decoration.textures
---@field raw string Path to the raw texture
---@field fired string Path to the fired texture

---Constructor data
---@class Ashfall.Clay.DecorationData
---@field id string Unique ID for the decoration
---@field name string Name of the decoration
---@field description string Description of the decoration
---@field textures Ashfall.Clay.Decoration.textures Texture paths for the decoration
---@field usesFootAccentLayout? boolean Use the foot accent layout when the pottery mesh supports it
---@field skillRequirement nil|number (Default: 10) The pottery skill needed to apply the decoration
---@field firingStage nil|Ashfall.Campfire.FiringStage (Default: "firing") The firing stage required to fire an item with this decoration applied
---@field ingredients nil|table<string, number> A table of ingredient item IDs and their required counts for applying the decoration

function Decoration.getFiringStage(finish)
    return finish and finish.firingStage == "glazing" and Campfire.STAGES.glazing or Campfire.STAGES.firing
end

---Register a new decoration
---@param decorationData Ashfall.Clay.DecorationData Data for the decoration
---@return Ashfall.Clay.Decoration The registered decoration
function Decoration.registerDecoration(decorationData)
    logger:assert(type(decorationData.id) == "string", "Decoration must have an id")
    logger:assert(type(decorationData.name) == "string", "Decoration must have a name")
    logger:assert(type(decorationData.description) == "string", "Decoration must have a description")
    logger:assert(type(decorationData.textures) == "table", "Decoration must have textures")
    logger:assert(type(decorationData.textures.raw) == "string", "Decoration textures must have a raw texture path")
    logger:assert(type(decorationData.textures.fired) == "string", "Decoration textures must have a fired texture path")


    local decoration = table.copy(decorationData)
    table.copymissing(decoration, Decoration.DEFAULTS)
    setmetatable(decoration, { __index = Decoration })

    ---@cast decoration Ashfall.Clay.Decoration

    if not Decoration.registeredDecorations[decoration.id] then
        registrationOrder[#registrationOrder + 1] = decoration.id
    end
    Decoration.registeredDecorations[decoration.id] = decoration

    Decals.register{
        id = "raw_" .. decoration.id,
        texturePath = decoration.textures.raw,
        uvIndex = 2,
        usesFootAccentLayout = decoration.usesFootAccentLayout,
    }
    Decals.register{
        id = "fired_" .. decoration.id,
        texturePath = decoration.textures.fired,
        uvIndex = 2,
        usesFootAccentLayout = decoration.usesFootAccentLayout,
    }

    return decoration
end

---Get a registered decoration by ID
---@param id string The ID of the decoration to retrieve
---@return Ashfall.Clay.Decoration|nil The decoration with the specified ID, or nil
function Decoration.getDecoration(id)
    local key, name = Artwork.parse(id)
    if key then
        -- The versioned ID travels with the individual pot, never the recipe list.
        return setmetatable({
            id = id, name = name, artwork = true, skillRequirement = Decoration.DEFAULTS.skillRequirement, ingredients = {},
        }, { __index = Decoration })
    end
    return Decoration.registeredDecorations[id]
end

---Return decorations in recipe registration order for the menu.
---@return Ashfall.Clay.Decoration[]
function Decoration.getDecorationsInOrder()
    local decorations = {}
    for i, id in ipairs(registrationOrder) do
        decorations[i] = Decoration.registeredDecorations[id]
    end
    return decorations
end

---@return Ashfall.Clay.PotteryDecals
function Decoration:getRawDecal()
    return Decals.get("raw_" .. self.id)
end

---@return Ashfall.Clay.PotteryDecals
function Decoration:getFiredDecal()
    return Decals.get("fired_" .. self.id)
end

---Apply raw decoration decal to the given scene node
---@param sceneNode niNode
function Decoration:applyRaw(sceneNode)
    local decal = self:getRawDecal()
    if decal then return decal:applyDecal(sceneNode) end
end

---Apply fired decoration decal to the given scene node
---@param sceneNode niNode
function Decoration:applyFired(sceneNode)
    local decal = self:getFiredDecal()
    if decal then return decal:applyDecal(sceneNode) end
end

--Remove raw decal
---@param sceneNode niNode
function Decoration:removeRaw(sceneNode)
    local decal = self:getRawDecal()
    if decal then decal:removeDecal(sceneNode) end
end

--Remove fired decal
---@param sceneNode niNode
function Decoration:removeFired(sceneNode)
    local decal = self:getFiredDecal()
    if decal then decal:removeDecal(sceneNode) end
end

---Check if the player has the required ingredients to apply this decoration
---@return boolean
function Decoration:playerHasIngredients()
    if not self.ingredients then return true end
    for ingredientId, count in pairs(self.ingredients) do
        local playerCount = Ingredients.getCount(ingredientId)
        if playerCount < count then
            logger:debug("Player missing ingredient %s: has %d, needs %d", ingredientId, playerCount, count)
            return false
        end
    end
    return true
end


---Remove the decoration ingredients from accessible material sources.
---@return boolean success
function Decoration:consumeIngredients()
    if not self.ingredients then return true end
    local consumed = {}
    for ingredientId, count in pairs(self.ingredients) do
        local receipt = Ingredients.withdraw(ingredientId, count)
        if not receipt then
            for _, previous in ipairs(consumed) do Ingredients.refund(previous) end
            logger:error("Failed to consume ingredient %s for decoration %s", ingredientId, self.id)
            return false
        end
        consumed[#consumed + 1] = receipt
    end
    return true
end


return Decoration
