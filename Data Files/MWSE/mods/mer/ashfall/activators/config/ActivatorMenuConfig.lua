local common = require ("mer.ashfall.common.common")
local logger = common.createLogger("activatorMenuConfig")
local itemTooltips = require("mer.ashfall.ui.itemTooltips")
local Campfire = require("mer.ashfall.camping.campfire.Campfire")
local CampfireUI = require("mer.ashfall.camping.campfire.CampfireUI")
local config = require("mer.ashfall.config").config
local useBellows = require("mer.ashfall.activators.config.menuFunctions.useBellows")

local function centerText(element)
    element.autoHeight = true
    element.autoWidth = true
    -- element.wrapText = true
    -- element.justifyText = "center"
end

---@class Ashfall.Activator.ActivatorMenuConfig
---@field name string|nil **Optional** The name shown in the tooltip when this node is looked at.
---@field menuCommands table<string, function>|nil **Optional** A table of commands to be shown in the menu.
---@field command function|nil **Optional** A function to be called when this node is activated.
---@field shiftCommand function|string|nil **Optional** A function to be called when this node is activated with the shift key pressed.
---@field tooltipExtra function|nil **Optional** A function which populates the tooltip with extra information.
---@field replaceNativeTooltip boolean|nil **Optional** Show this attachment's tooltip in place of the parent fuel tooltip when directly aimed at.

---@type table<string, Ashfall.Activator.ActivatorMenuConfig>
local ActivatorMenuConfig = {}



ActivatorMenuConfig.nodeMapping = {

    ACTIVATE_DOOR = {
        name = "Door",
        command = function(ref)
            logger:debug("Activating Door")
            local isOpen = ref.data and ref.data.ashfallDoorIsOpen
            if isOpen then
                logger:trace("Door is open, closing")
                tes3.playSound{
                    sound = "ashfall_door_close",
                    reference = tes3.player,
                    loop = false,
                }
                tes3.playAnimation {
                    reference = ref,
                    group = tes3.animationGroup.idle9,
                    startFlag = tes3.animationStartFlag.normal,
                    loopCount = 0,
                }
                ref.data.ashfallDoorIsOpen = false
            else
                logger:trace("Door is closed, opening")
                tes3.playSound{
                    sound = "ashfall_door_open",
                    reference = tes3.player,
                    loop = false,
                }
                tes3.playAnimation {
                    reference = ref,
                    group = tes3.animationGroup.idle8,
                    startFlag = tes3.animationStartFlag.normal,
                    loopCount = 0,
                }
                ref.data.ashfallDoorIsOpen = true
            end
        end
    },
    ASHFALL_WATER_CLEAN = {
        name = "Water (Clean)",
        command = function()
            event.trigger("Ashfall:WaterMenu")
        end
    },
    ASHFALL_WATER_DIRTY = {
        name = "Water (Dirty)",
        command = function()
            event.trigger("Ashfall:WaterMenu", { waterType = "dirty" })
        end
    },
    ASHFALL_STOVE = {
        menuCommands = {
            "pickupCooker"
        }
    },
    ASHFALL_FIREBASE = {
        menuCommands = {
            -- --actions
            "lightFire",
            -- --attach
             "addFirewood",
             "addSupports",
             "placeUtensil",
            -- --destroy
            "extinguish",
            "destroy",

        },
        tooltipExtra = CampfireUI.createTooltip,
    },
    ASHFALL_OVEN = {
        menuCommands = { "lightFire", "addFirewood", "extinguish", "disassemble" },
        tooltipExtra = CampfireUI.createTooltip,
    },
    ASHFALL_KILN =  {
        menuCommands = {

            -- --actions
            "lightFire",
            -- --attach
            "addFirewood",
            "placeUtensil",
            "openKiln",
            "closeKiln",
            -- --destroy
            "extinguish",
            "disassemble",
        },
        tooltipExtra = CampfireUI.createTooltip,
    },
    ASHFALL_GRILLER = {
        name = "Grill",
        menuCommands = {
            "pickup"
        }
    },
    DROP_GROUND_UTENSIL = {
        menuCommands = {
            -- --actions
            "lightFire",
            -- --attach
             "addFirewood",
             "addSupports",
             "placeUtensil",
            -- --destroy
            -- "extinguish",
            "destroy",

        },
        tooltipExtra = CampfireUI.createTooltip,
    },

    COOKING_POT = {
        idPath = "utensilId",
        menuCommands = {
            --actions
            "drink",
            "eatStew",
            "companionEatStew",
            "douse",
            "addIngredient",
            "fillContainer",
            "addWater",
            --attach
            "addLadle",
            "emptyContainer",
            --remove
            "removeUtensil",
            "removeLadle",
            "pickup",
        },
        shiftCommand = "removeUtensil",
        tooltipExtra = function(reference, tooltip)
            itemTooltips.addItemTooltips{
                item = reference.object,
                itemData = reference.itemData,
                reference = reference,
                tooltip = tooltip
            }
        end,
    },
    KETTLE = {
        idPath  = "utensilId",
        menuCommands = {
            --actions
            "drink",
            "douse",
            "brewTea",
            "fillContainer",
            "addWater",
            "emptyContainer",
            --attach
            "addLadle",
            --remove
            "removeUtensil",
            "pickup",
        },
        shiftCommand = "removeUtensil",

        tooltipExtra = function(reference, tooltip)
            itemTooltips.addItemTooltips{
                item = reference.object,
                itemData = reference.itemData,
                reference = reference,
                tooltip = tooltip
            }
        end,
    },
    SWITCH_LADLE = {
        name = "Ladle",
        menuCommands = {
            "removeLadle",
        },
        shiftCommand = "removeLadle"
    },
    ATTACH_GRILL = {
        idPath = "grillId",
        menuCommands = {
            "removeGrill",
        },
        shiftCommand = "removeGrill"
    },
    ATTACH_BELLOWS = {
        idPath = "bellowsId",
        replaceNativeTooltip = true,
        menuCommands = {
            useBellows,
            "removeBellows",
        },
        shiftCommand = useBellows,
        tooltipExtra = function(reference, tooltip)
            if useBellows.showRequirements(reference) and useBellows.enableRequirements(reference) then
                local keyCode = config.modifierHotKey.keyCode
                local modifier = (keyCode == tes3.scanCode.lShift or keyCode == tes3.scanCode.rShift)
                    and "Shift" or common.helper.getModifierKeyString()
                local bellowsLabel = tooltip:createLabel({ text = modifier .. "+Activate to use" })
                centerText(bellowsLabel)
            end
        end,
    },
    DROP_HANG_UTENSIL = {
        name = "Supports",
        idPath = "supportsId",
        menuCommands = {
            --attach
            "hangUtensil",
            --remove
            "removeUtensil",
            "removeSupports",
        },
        shiftCommand = "removeSupports"
    },


    --tea warmer
    TEA_WARMER = {
        tooltipExtra = function(teaWarmer, tooltip)
            local fuelLevel = teaWarmer.data.fuelLevel or 0
            if fuelLevel > 0 then
                local fuelLabel = tooltip:createLabel{
                    text = string.format("Fuel: %.1f hours", fuelLevel )
                }
                centerText(fuelLabel)
            end
        end,
    },

    DROP_WOODSTACK = {
        name = "Wood Stack",
        menuCommands = {
            "addToWoodStack",
            "takeFromWoodStack",
        },
        tooltipExtra = function(ref, tooltip)
            if not ref.data then return end
            local WoodStack = require("mer.ashfall.items.woodStack")
            if ref.data.woodAmount then
                local label = tooltip:createLabel{
                    text = string.format("Firewood: %d/%d", ref.data.woodAmount, WoodStack.getCapacity(ref.object.id ))
                }
                centerText(label)
            end
        end,
        shiftCommand = "takeFromWoodStack",
    },
}
return ActivatorMenuConfig
