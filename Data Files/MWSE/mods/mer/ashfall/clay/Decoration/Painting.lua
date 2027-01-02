local common = require("mer.ashfall.common.common")
local Decoration = require("mer.ashfall.clay.Decoration.Decoration")
local Decals = require("mer.ashfall.clay.Visuals.PotteryDecals")
local Ingredients = require("mer.ashfall.clay.Ingredients")
local Artwork = require("mer.ashfall.clay.Decoration.Artwork")
local Painting = {}

-- An unmarked stack can also contain individual pieces with their own data.
-- Never fall back to a different piece if the selected one has left the stack.
local function carried(pottery)
    local stack = tes3.player.object.inventory:findItemStack(pottery.item)
    if not stack then return false end
    local variables = stack.variables or {}
    if not pottery.dataHolder then return #variables < stack.count end
    for _, data in pairs(variables) do
        if data == pottery.dataHolder then return true end
    end
    return false
end

function Painting.register(painter)
    return function(pottery)
        local potteryRecipe = pottery:getRecipe()
        local layout = potteryRecipe and potteryRecipe.artworkLayout
        if not layout then return end
        -- Older painters only know the plate and amphora slip windows.
        if layout == "jug" and not (painter.supportedLayouts and painter.supportedLayouts.jug) then return end
        local inventory = not pottery.reference
        local handle
        if inventory then
            if not painter.supportsInventory or not pottery.item.mesh or not carried(pottery)
                or not Decals.paintUV(tes3.loadMesh(pottery.item.mesh, false)) then return end
        else
            if not Decals.paintUV(pottery.reference.sceneNode) then return end
            handle = tes3.makeSafeObjectHandle(pottery.reference)
        end
        local function check()
            if inventory then
                if not carried(pottery) then return "Vessel unavailable" end
            elseif not handle:valid() or not pottery.reference or pottery.reference.deleted
                or not Decals.paintUV(pottery.reference.sceneNode) then return "Vessel unavailable" end
            if pottery:hasDecoration() then return "Already decorated" end
            if not pottery:dryEnoughToDecorate() then return "Too damp" end
            local skill = Decoration.DEFAULTS.skillRequirement
            if common.skills.pottery.current < skill then return "Requires Pottery " .. skill end
            return painter.requirement()
        end

        local function requirements(style)
            local rows = {}
            if style.front == style.back then
                return { { text = "Choose two different colors", met = false } }
            end
            for _, color in ipairs{ style.front, style.back } do
                if color.ingredient then
                    local item = tes3.getObject(color.ingredient)
                    local count = Ingredients.getCount(color.ingredient)
                    rows[#rows+1] = { text = ("%s  %d/1"):format(item.name, count), met = count > 0 }
                end
            end
            return rows
        end

        local function apply(work)
            local id = Artwork.makeId(work.style, work.pattern, layout, work.key)
            local finish = Decoration.getDecoration(id)
            work.valid = function()
                if check() or not finish or not work.hasSupplies() then return false end
                for _, row in ipairs(requirements(work.style)) do
                    if not row.met then return false end
                end
                return finish:getRawDecal() and finish:getFiredDecal()
            end
            work.pay = function()
                local paid = {}
                for _, color in ipairs{ work.style.front, work.style.back } do
                    if color.ingredient then
                        local receipt = Ingredients.withdraw(color.ingredient, 1)
                        if not receipt then
                            Ingredients.refund(paid)
                            return false
                        end
                        for _, debit in ipairs(receipt) do paid[#paid+1] = debit end
                    end
                end
                if inventory then
                    -- Delay splitting a plain stack until capture and payment succeed.
                    if not carried(pottery) then
                        Ingredients.refund(paid)
                        return false
                    end
                    if not pottery.dataHolder then
                        pottery.dataHolder = tes3.addItemData{ to = tes3.player, item = pottery.item, updateGUI = false }
                        if not pottery.dataHolder then
                            Ingredients.refund(paid)
                            return false
                        end
                    end
                end
                return true
            end
            if not work.valid() then
                work.discard()
                tes3.messageBox(check() or "Unable to apply the artwork.")
                return
            end
            pottery:decorate(id, work)
        end

        local function open()
            local reason = check()
            if reason then tes3.messageBox(reason) return end
            painter.open{
                patterns = Artwork.patterns,
                colors = Artwork.colors, layout = layout, wrap = Artwork.wrap,
                requirements = requirements, apply = apply,
            }
        end
        return {
            text = "Create Artwork",
            callback = function() timer.delayOneFrame(open) end,
            enableRequirements = function() return check() == nil end,
            tooltipDisabled = function() return { text = check() } end,
        }
    end
end

return Painting
