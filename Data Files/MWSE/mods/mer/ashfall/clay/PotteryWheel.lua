local common = require("mer.ashfall.common.common")
local logger = common.createLogger("PotteryWheel")
local ItemInstance = require("CraftingFramework.carryableContainers.components.ItemInstance")
local UnfiredPottery = require("mer.ashfall.clay.UnfiredPottery")
local PotteryRecipe = require("mer.ashfall.clay.PotteryRecipe")
local CraftingFramework = require("CraftingFramework")
local ReferenceManager = CraftingFramework.ReferenceManager
local RawClay = require("mer.ashfall.clay.RawClay")
local Ingredients = require("mer.ashfall.clay.Ingredients")
local Temper = require("mer.ashfall.clay.Temper")
local MortarAndPestle = require("mer.ashfall.clay.MortarAndPestle")
local ShapingMenu = require("mer.ashfall.clay.ShapingMenu")
local Decals = require("mer.ashfall.clay.Visuals.PotteryDecals")
local DampVisuals = require("mer.ashfall.clay.Dampness.DampVisuals")
local ClayWorking = require("mer.ashfall.clay.ClayWorking")
---@class Ashfall.PotteryWheel: ItemInstance
---@field data Ashfall.SpinningWheelData
---@field registeredSpinningWheels table<string, boolean>
local PotteryWheel = {
    registeredSpinningWheels = {},
    ATTACH_NODE_NAME = "WHEEL_ATTACH",
    SPIN_DURATION = 10
}

---@class Ashfall.SpinningWheelData
---@field clayAmount number? Legacy clay to return on activation.
---@field isClayTempered boolean? Temper of the legacy clay.
---@field itemBeingProcessed string? Legacy interrupted shape.

local function saveBlocker()
    return false
end

local function blockSave()
    event.register("save", saveBlocker)
end

local function unblockSave()
    event.unregister("save", saveBlocker)
end


---Construct a new Spinning wheel instance
---@param reference tes3reference
---@return Ashfall.PotteryWheel|nil
function PotteryWheel:new(reference)
    if not PotteryWheel.isSpinningWheel(reference) then
        logger:warn("Reference is not a spinning wheel: %s", reference.baseObject.id)
        return nil
    end
    local potteryWheel = ItemInstance:new{
        reference = reference,
        dataKey = "Ashfall_SpinningWheel",
    }
    setmetatable(potteryWheel, self)
    self.__index = self

    return potteryWheel --[[@as Ashfall.PotteryWheel]]
end

---Return clay stored by older versions of the wheel.
function PotteryWheel:returnLegacyClay()
    if not tes3.player then return end
    local count = self.data.clayAmount or 0
    if count == 0 and self.data.itemBeingProcessed then
        local recipe = PotteryRecipe.getRecipeByRawItemId(self.data.itemBeingProcessed)
        count = recipe and recipe.clayAmount or 0
    end
    self.data.itemBeingProcessed = nil
    local returned = RawClay.returnClay(count, self.data.isClayTempered == true)
    self.data.clayAmount = returned < count and count - returned or nil
    if not self.data.clayAmount then self.data.isClayTempered = nil end
end

---@return niNode?
function PotteryWheel:getAttachNode()
    return self.reference.sceneNode
        and self.reference.sceneNode:getObjectByName(PotteryWheel.ATTACH_NODE_NAME)
end

local NormalsHack = require("mer.ashfall.clay.Util.NormalsHack")

-- A wheel mesh can have several forming stages, each with its own morph.
-- Keep the loaded lump's original normals and only update visible morphs.
function PotteryWheel.prepareNormals(mesh)
    local stages = {}
    for shape in table.traverse{ mesh } do
        if shape:isInstanceOfType(tes3.niType.NiTriShape) then
            local controller = shape.controller
            while controller do
                if controller.active and controller:isInstanceOfType(tes3.niType.NiGeomMorpherController) then
                    local update = NormalsHack.prepare(shape.data, shape.name == "Forming Clay")
                    stages[#stages + 1] = { shape = shape, update = update }
                    break
                end
                controller = controller.nextController
            end
        end
    end
    assert(#stages > 0, "Missing wheel animation geometry")
    return function()
        for _, stage in ipairs(stages) do
            if not stage.shape.appCulled then
                stage.update()
                stage.shape.data:markAsChanged()
            end
        end
    end
end

-- Each preview owns its geometry. Pause before attachment so no time elapses
-- while the menu is open and a previous spin cannot supply the starting pose.
local function createPreview(recipe)
    local path = recipe.animationMesh
    if recipe.craftingMethod == "hand" then
        path = recipe.clayAmount > 1 and "ashfall\\clay\\clay_base_2.nif" or "ashfall\\clay\\clay_base.nif"
    end
    assert(type(path) == "string" and path ~= "", "Missing pottery preview path")
    local mesh = assert(tes3.loadMesh(path, false), "Missing pottery preview mesh")
    local controllers = {}
    local fixNormals
    if recipe.craftingMethod == "wheel" then
        fixNormals = PotteryWheel.prepareNormals(mesh)
        fixNormals()
    end
    for node in table.traverse{ mesh } do
        local controller = node.controller
        while controller do
            if controller.active then
                controllers[#controllers + 1] = controller
                controller.active = false
            end
            controller = controller.nextController
        end
    end
    mesh.name = "Ashfall_ClayMesh"
    DampVisuals.update(mesh, 1.0)
    return { mesh = mesh, id = recipe.id, controllers = controllers, fixNormals = fixNormals, tempered = false }
end

---@param recipe? Ashfall.PotteryRecipe
---@param tempered? boolean
function PotteryWheel:setPreviewClay(recipe, tempered)
    local attachNode = self:getAttachNode()
    if not attachNode then return false end
    local previous = attachNode:getObjectByName("Ashfall_ClayMesh")
    local preview = self.preview
    if not recipe or not preview or preview.id ~= recipe.id or preview.mesh ~= previous then
        if previous then attachNode:detachChild(previous) end
        self.preview = nil
        if recipe then
            local ok, result = pcall(createPreview, recipe)
            if ok then
                preview = result
                self.preview = preview
                attachNode:attachChild(preview.mesh)
            else
                logger:error("Cannot preview %s: %s", recipe.id, result)
            end
        end
    end
    if self.preview and preview.tempered ~= tempered then
        local decal = Decals.get("temper")
        if tempered then decal:applyDecal(preview.mesh) else decal:removeDecal(preview.mesh) end
        preview.tempered = tempered
    end
    attachNode:update()
    attachNode:updateEffects()
    return self.preview ~= nil
end

function PotteryWheel:attachAnimNode(recipe, tempered)
    assert(self:setPreviewClay(recipe, tempered), "Missing wheel preview")
    local preview = self.preview
    self.preview = nil
    preview.mesh.name = "Ashfall_ClayAnimMesh"
    for _, controller in ipairs(preview.controllers) do controller.active = true end
    return preview.fixNormals
end

function PotteryWheel:spin()
    tes3.playSound{
        soundPath = "ashfall\\wheel.wav",
        reference = self.reference,
    }
    tes3.playAnimation{
        reference = self.reference,
        group = tes3.animationGroup.idle2,
        loopCount = 0,
        startFlag = tes3.animationStartFlag.immediate
    }
end

function PotteryWheel:removeAnimNode()
    logger:debug("Removing clay animation mesh from spinning wheel: %s", self.reference.id)
    local attachNode = self:getAttachNode()
    if attachNode then
        local animMesh = attachNode:getObjectByName("Ashfall_ClayAnimMesh")
        if animMesh then
            attachNode:detachChild(animMesh)
            attachNode:update()
            attachNode:updateEffects()
        end
    else
        logger:warn("Spinning wheel attach node not found: %s", self.reference.id)
    end
end

function PotteryWheel:getAttachNodeGlobalPosition()
    local attachNode = self:getAttachNode()
    if attachNode then
        local niPos = attachNode.worldTransform.translation
        return tes3vector3.new(niPos.x, niPos.y, niPos.z)
    end
    logger:error("Spinning wheel attach node not found: %s", self.reference.id)
    return self.reference.position:copy()
end

local function takeShapingMaterials(count, tempered, applyTemper)
    if applyTemper and not MortarAndPestle.playerHasMortarAndPestle() then
        tes3.messageBox("You need a mortar and pestle to add temper.")
        return false
    end
    local taken, clay = RawClay.takePlayerClay(count, tempered)
    if not taken then
        tes3.messageBox("You no longer have enough matching clay.")
        return false
    end
    local shards
    if applyTemper then
        taken, shards = Temper.consume(count)
        if not taken then
            Ingredients.refund(clay)
            tes3.messageBox("You no longer have enough broken pottery to add temper.")
            return false
        end
    end
    return function()
        Ingredients.refund(shards)
        Ingredients.refund(clay)
    end
end

---Block saving until an inventory-backed shape is finished or refunded.
function PotteryWheel:trackShape(refund, applyTemper, cleanup)
    local active = true
    local finish, invalidated, loaded
    finish = function(success, changedSave)
        if not active then return end
        active = false
        event.unregister("objectInvalidated", invalidated)
        event.unregister("loaded", loaded)
        unblockSave()
        cleanup(changedSave)
        if changedSave then return end
        if not success then
            refund()
        elseif applyTemper then
            common.skills.pottery:exercise(2)
        end
    end
    invalidated = function(e)
        if e.object == self.reference then finish(false, false) end
    end
    loaded = function() finish(false, true) end
    self:setAnimatingState(true)
    blockSave()
    event.register("objectInvalidated", invalidated)
    event.register("loaded", loaded)
    return finish, function() return active end
end

function PotteryWheel:createShapedPottery(recipe, tempered)
    local ok, result = pcall(function()
        return UnfiredPottery.createPotteryRef{
            objectId = recipe.id,
            cell = self.reference.cell,
            position = self:getAttachNodeGlobalPosition(),
            orientation = self.reference.orientation,
            tempered = tempered,
        }
    end)
    if not ok then
        logger:error("Could not finish shaping %s: %s", recipe.id, result)
        return nil
    end
    return result
end

function PotteryWheel:startSpinning(recipe, tempered, applyTemper)
    if self:isAnimating() or recipe.craftingMethod ~= "wheel" or not recipe:canCraft() then
        if self.preview then self:setPreviewClay() end
        return
    end
    local ok, fixNormals = pcall(self.attachAnimNode, self, recipe, tempered or applyTemper)
    if not ok then
        logger:error("Cannot start pottery wheel: %s", fixNormals)
        self:removeAnimNode()
        return
    end
    local refund = takeShapingMaterials(recipe.clayAmount, tempered, applyTemper)
    if not refund then
        self:removeAnimNode()
        return
    end

    local completionTimer
    local handle = tes3.makeSafeObjectHandle(self.reference)
    local finish = self:trackShape(refund, applyTemper, function(changedSave)
        event.unregister("simulate", fixNormals)
        if changedSave then return end
        if completionTimer then completionTimer:cancel() end
        if handle:valid() then
            self:setAnimatingState(false)
            self:removeAnimNode()
        end
        if tes3.mobilePlayer then common.helper.enableControls() end
    end)
    common.helper.disableControls()
    tes3.mobilePlayer.mouseLookDisabled = false
    local spun, failure = pcall(self.spin, self)
    if not spun then
        logger:error("Could not start shaping %s: %s", recipe.id, failure)
        finish(false, false)
        return
    end
    event.register("simulate", fixNormals)
    completionTimer = timer.start{
        type = timer.real,
        duration = PotteryWheel.SPIN_DURATION,
        callback = function()
            completionTimer = nil
            local pottery = self:createShapedPottery(recipe, tempered or applyTemper)
            finish(not not pottery, false)
            if pottery then common.skills.pottery:exercise(recipe.difficulty) end
        end,
    }
end

function PotteryWheel:startHandShaping(recipe, tempered, applyTemper)
    local canStart = not self:isAnimating() and recipe.craftingMethod == "hand" and recipe:canCraft()
    local refund = canStart and takeShapingMaterials(recipe.clayAmount, tempered, applyTemper)
    if not refund then
        if self.preview then self:setPreviewClay() end
        return
    end
    local handle = tes3.makeSafeObjectHandle(self.reference)
    local finish, isActive = self:trackShape(refund, applyTemper, function(changedSave)
        if changedSave or not handle:valid() then return end
        self:setAnimatingState(false)
        if self.preview then self:setPreviewClay() end
    end)
    local ok, started = pcall(ClayWorking.shapeByHand, self.reference, recipe, function()
        if not isActive() then return end
        local pottery = recipe:canCraft() and self:createShapedPottery(recipe, tempered or applyTemper)
        finish(not not pottery, false)
        return pottery
    end)
    if not ok then logger:error("Could not start shaping %s: %s", recipe.id, started) end
    if not ok or not started then finish(false, false) end
end

function PotteryWheel:setAnimatingState(isAnimating)
    self.reference.tempData.Ashfall_SpinningWheel_isAnimating = isAnimating
end

function PotteryWheel:isAnimating()
    return self.reference.tempData.Ashfall_SpinningWheel_isAnimating
end

---Open the clay molding menu for this spinning wheel
function PotteryWheel:openMoldingMenu()
    self:returnLegacyClay()
    local handle = tes3.makeSafeObjectHandle(self.reference)
    local recipes = PotteryRecipe.getAllRecipesByMethod("wheel")
    for _, recipe in ipairs(PotteryRecipe.getAllRecipesByMethod("hand")) do
        table.insert(recipes, recipe)
    end
    ShapingMenu:new{
        title = "Pottery Wheel",
        wheel = self,
        clayId = RawClay.rawClayId,
        recipes = recipes,
        okayCallback = function(results)
            timer.delayOneFrame(function()
                if not handle:valid() then return end
                local recipe = PotteryRecipe.getRecipeByRawItemId(results.selectedShapeId)
                if not recipe then
                    self:setPreviewClay()
                    logger:error("No recipe found for selected shape id: %s", results.selectedShapeId)
                    return
                end
                if recipe.craftingMethod == "hand" then
                    self:startHandShaping(recipe, results.tempered, results.applyTemper)
                else
                    self:startSpinning(recipe, results.tempered, results.applyTemper)
                end
            end)
        end,
    }:show()

end

ReferenceManager:new{
    requirements = function(_, reference) return PotteryWheel.isSpinningWheel(reference) end,
    onActivated = function(_, reference)
        local wheel = PotteryWheel:new(reference)
        if not wheel or wheel:isAnimating() then return end
        wheel:returnLegacyClay()
        wheel:setPreviewClay()
        tes3.playAnimation{
            reference = reference,
            group = tes3.animationGroup.idle,
            startFlag = tes3.animationStartFlag.immediate,
        }
    end,
}

---@type craftingFrameworkMenuButtonData[]
PotteryWheel.buttons = {
    {
        text = "Shape",
        showRequirements = function(e)
            local wheel = PotteryWheel:new(e.reference)
            return wheel and not wheel:isAnimating()
        end,
        callback = function(e)
            local wheel = PotteryWheel:new(e.reference)
            if wheel and not wheel:isAnimating() then wheel:openMoldingMenu() end
        end,
    },
}

---Check if a reference is a registered spinning wheel
---@param reference tes3reference
---@return boolean
function PotteryWheel.isSpinningWheel(reference)
    return PotteryWheel.registeredSpinningWheels[reference.baseObject.id:lower()] ~= nil
end

---Register a spinning wheel by id
---@param id string
function PotteryWheel.registerSpinningWheel(id)
    PotteryWheel.registeredSpinningWheels[id:lower()] = true
    CraftingFramework.Indicator.register{ objectId = id }
    logger:info("Registered spinning wheel: %s", id)
end


return PotteryWheel
