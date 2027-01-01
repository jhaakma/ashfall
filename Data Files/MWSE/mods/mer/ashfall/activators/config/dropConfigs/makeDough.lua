local Baking = require("mer.ashfall.clay.Baking")
local LiquidContainer = require("mer.ashfall.liquid.LiquidContainer")

return {
    dropText = function() return "Make Dough" end,
    canDrop = function(target, item, itemData)
        return Baking.canMixDough(LiquidContainer.createFromInventory(item, itemData))
    end,
    onDrop = Baking.dropOnFlour,
}
