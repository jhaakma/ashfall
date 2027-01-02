local common = require("mer.ashfall.common.common")
local logger = common.createLogger("PotteryBreaking")
local PotteryRecipe = require("mer.ashfall.clay.PotteryRecipe")
local RawClay = require("mer.ashfall.clay.RawClay")
local PotteryDecals = require("mer.ashfall.clay.Visuals.PotteryDecals")

---Module for handling pottery breaking mechanics shared between unfired and fired pottery
---@class Ashfall.PotteryBreaking
local PotteryBreaking = {
    POTTERY_COLLECTED = 4,
}

local crackVariants = { "cracks", "crack-branch", "crack-rim", "crack-crossgrain", "crack-fork" }
local largeCrackVariants = { "crack-wide-branch", "crack-wide-split", "crack-wide-rimfall", "crack-wide-shear" }

---Crack a pottery item, setting cracked status and applying visual effects
---@param reference tes3reference The pottery reference to crack
---@param data table The pottery data containing cracked status
---@param shouldNotifyPlayer boolean Whether to play sound effects for the player
function PotteryBreaking.crackPottery(reference, data, shouldNotifyPlayer)
    if not reference then
        logger:warn("PotteryBreaking.crackPottery() called but no reference present")
        return
    end
    if data.cracked then
        logger:warn("PotteryBreaking.crackPottery() called but pottery is already cracked")
        return
    end
    local id = reference.baseObject.id
    local recipe = PotteryRecipe.getRecipeByRawItemId(id) or PotteryRecipe.getRecipeByFiredItemId(id)
    local variants = recipe and recipe.largeCracks and largeCrackVariants or crackVariants
    data.crackVariant = variants[math.random(#variants)]
    data.cracked = true
    logger:trace("PotteryBreaking.crackPottery() called - pottery has cracked")

    if shouldNotifyPlayer then
        tes3.playSound{
            soundPath = "ashfall/potcrack.wav",
        }
    end

    PotteryBreaking.setDecals(reference, data)
end

---Set decals on pottery based on its state
---@param reference tes3reference The pottery reference
---@param data table The pottery data containing cracked status
function PotteryBreaking.setDecals(reference, data)
    if not reference then
        logger:warn("PotteryBreaking.setDecals() called but no reference present")
        return
    end

    if data.cracked then
        logger:debug("Applying cracked decal to pottery: %s", reference.id)
        local id = reference.baseObject.id
        local recipe = PotteryRecipe.getRecipeByRawItemId(id) or PotteryRecipe.getRecipeByFiredItemId(id)
        local cracks = PotteryDecals.getCrackDecal(data.crackVariant, recipe)
        if cracks then
            cracks:applyDecal(reference.sceneNode)
        end
    end
end

---Break a pottery item, replacing it with an animated broken clay activator.
---@param e { reference: tes3reference, recipe: Ashfall.PotteryRecipe|nil, shouldNotifyPlayer: boolean, decals: nil|Ashfall.Clay.PotteryDecals[] }
---@return boolean replaced
function PotteryBreaking.breakPottery(e)
    local reference = e.reference
    if not reference or reference.deleted then return false end

    local recipe = e.recipe
    if not recipe then return false end
    local brokenId = recipe.brokenId
    if recipe.rawBrokenId and reference.baseObject.id:lower() == recipe.id:lower() then
        brokenId = recipe.rawBrokenId
    end
    if not brokenId then return false end

    local brokenActivator
    local ok, failure = pcall(function()
        brokenActivator = assert(tes3.createReference{
            object = brokenId,
            position = reference.position,
            orientation = reference.orientation,
            cell = reference.cell,
            scale = reference.scale,
        }, "Could not place broken pottery")
        local decalIds = {}
        for _, decal in ipairs(e.decals or {}) do
            decal:applyDecal(brokenActivator.sceneNode)
            decalIds[#decalIds + 1] = decal.id
        end
        if brokenActivator.supportsLuaData and #decalIds > 0 then
            brokenActivator.data.ashfallBrokenPotteryDecals = decalIds
        end
        brokenActivator.hasNoCollision = true
        tes3.playAnimation{
            reference = brokenActivator,
            group = tes3.animationGroup.idle2,
            startFlag = tes3.animationStartFlag.immediate,
            loopCount = 0,
        }
        reference:delete()
    end)
    if not reference.deleted then
        if brokenActivator and not brokenActivator.deleted then brokenActivator:delete() end
        logger:error("Could not shatter %s: %s", reference.baseObject.id, failure or "Source was not deleted")
        return false
    end
    if not ok then logger:error("Shatter cleanup failed for %s: %s", brokenId, failure) end
    if e.shouldNotifyPlayer then tes3.playSound{ soundPath = "ashfall/potbreak.wav" } end
    return true
end

---Check if a reference is a broken pottery activator
---@param ref tes3reference
---@return boolean
function PotteryBreaking.isBrokenActivator(ref)
    return PotteryRecipe.registeredBrokenActivators[ref.baseObject.id:lower()] ~= nil
end

function PotteryBreaking.onBrokenReferenceActivated(e)
    local reference = e.reference
    if not reference.supportsLuaData or not PotteryBreaking.isBrokenActivator(reference) then return end
    local itemData = reference.itemData
    local ids = itemData and itemData.data.ashfallBrokenPotteryDecals
    if not ids then return end
    for _, id in ipairs(ids) do
        local decal = PotteryDecals.get(id)
        if decal then decal:applyDecal(reference.sceneNode) end
    end
end

---Handle activation of broken pottery activators
---Adds broken clay to player inventory and removes the activator
---@param e activateEventData
---@return boolean|nil False to block activation
function PotteryBreaking.onActivateBroken(e)
    if not PotteryBreaking.isBrokenActivator(e.target) then
        return
    end
    if e.target.tempData.ashfallShardsCollected then return false end
    e.target.tempData.ashfallShardsCollected = true
    local handle = tes3.makeSafeObjectHandle(e.target)

    tes3.addItem{
        reference = tes3.player,
        item = RawClay.brokenClayId,
        count = PotteryBreaking.POTTERY_COLLECTED,
        showMessage = true
    }
    timer.delayOneFrame(function()
        local ref = handle:getObject()
        if ref then ref:delete() end
    end)
    return false
end

---When hitting fired clay with a blunt weapon, crack or break it
function PotteryBreaking.onHit(target)
    if not target then return end
    -- Lazy require to avoid circular dependency
    local FiredPottery = require("mer.ashfall.clay.FiredPottery")

    if not FiredPottery.isFiredItem(target.baseObject) then
        return
    end

    logger:trace("Fired pottery hit detected")
    local pottery = FiredPottery:new{ reference = target }
    if not pottery then
        logger:error("Failed to create FiredPottery instance for hit pottery: " .. target.baseObject.id)
        return
    end

    -- If already cracked, break it. Otherwise, crack it.
    if pottery.data.cracked then
        logger:trace("Pottery is already cracked, breaking it")
        local recipe = PotteryRecipe.getRecipeByFiredItemId(target.baseObject.id)
        PotteryBreaking.breakPottery{
            reference = target,
            recipe = recipe,
            shouldNotifyPlayer = true,
            decals = pottery:getDecals(),
        }
    else
        logger:trace("Pottery is not cracked, cracking it")
        PotteryBreaking.crackPottery(target, pottery.data, true)
    end
end

function PotteryBreaking.initialise()
    event.register("referenceActivated", PotteryBreaking.onBrokenReferenceActivated)
    event.register(tes3.event.attackHit, function(e)
        if e.reference == tes3.player then
            PotteryBreaking.onHit(tes3.getPlayerTarget())
        end
    end)
end

return PotteryBreaking
