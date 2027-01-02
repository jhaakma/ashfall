local common = require("mer.ashfall.common.common")
local Recipe = require("mer.ashfall.clay.PotteryRecipe")
local Decoration = require("mer.ashfall.clay.Decoration.Decoration")
local Decals = require("mer.ashfall.clay.Visuals.PotteryDecals")
local Capture = require("mer.ashfall.clay.Visuals.PotteryIconCapture")
local needsTooltips = require("mer.ashfall.ui.needsTooltips")
local logger = common.createLogger("PotteryIcons")
local PotteryIcons = {}
local defaultAngles = require("mer.ashfall.clay.tuning").iconOrientation
local icons = {}
local retryAfter = {}

-- Read existing data directly so drawing a tile never creates item data or splits a stack.
local function getDecals(raw, recipe, data)
    local decals = {}
    local piece = data[raw and "Ashfall_UnfiredPottery" or "Ashfall_FiredPottery"] or {}
    -- Fired pottery remembers temper for durability but only raw clay shows it.
    if raw and data.Ashfall_Temper and data.Ashfall_Temper.ashfallTemper then
        table.insert(decals, Decals.get("temper"))
    end
    local decoration = Decoration.getDecoration(piece.decorationId)
    if decoration then
        table.insert(decals, raw and decoration:getRawDecal() or decoration:getFiredDecal())
    end
    if piece.cracked then
        table.insert(decals, Decals.getCrackDecal(piece.crackVariant, recipe))
    end
    return decals
end

-- Inventory rows carry item data. World tooltips have a reference even when
-- MWSE doesn't supply item data for the object under the crosshair.
function PotteryIcons.getTexture(item, itemData, reference)
    if reference then item = reference.baseObject end
    if not item or not item.supportsLuaData then return end
    local raw = Recipe.getRecipeByRawItemId(item.id)
    local recipe = raw or Recipe.getRecipeByFiredItemId(item.id)
    if not recipe or recipe.isBasic or not item.mesh then return end

    local instance = reference and reference.itemData or itemData
    local data = instance and instance.data or {}
    local decals = getDecals(raw, recipe, data)
    local angles = recipe.iconOrientation or {}
    local override = angles[raw and "raw" or "fired"] or {}
    local orientation = {
        x = override.x or angles.x or defaultAngles.x,
        y = override.y or angles.y or defaultAngles.y,
        z = override.z or angles.z or defaultAngles.z,
    }
    local key = table.concat({ item.mesh:lower(), orientation.x, orientation.y, orientation.z }, "|")
    for _, decal in ipairs(decals) do
        key = key .. "|" .. decal.id
        if decal.border then key = key .. "|" .. decal.border.id end
    end
    if not icons[key] then
        -- World tooltips rebuild every frame. Back off briefly if the renderer
        -- is unavailable, then let the next request retry the same appearance.
        if retryAfter[key] and os.clock() < retryAfter[key] then return end
        local ok, icon = pcall(Capture.capture, item.mesh, decals, orientation)
        if not ok or not icon then
            retryAfter[key] = os.clock() + 2
            if not ok then logger:warn("Could not render %s: %s", key, icon) end
            return
        end
        retryAfter[key] = nil
        icons[key] = icon
    end
    return icons[key]
end

local function setImage(image, texture)
    if image and texture and image.texture ~= texture then
        image.texture = texture
    end
end

-- Inventory, contents, barter and the dragged tile share these native images.
-- Leave the parent and its separate liquid gauge intact.
---@param e itemTileUpdatedEventData
function PotteryIcons.onItemTileUpdated(e)
    local image = e.element:findChild("itemTile_icon")
    if not image then return end
    local texture = PotteryIcons.getTexture(e.item, e.itemData)
    if not texture then return end
    setImage(image, texture)
    setImage(e.element:findChild("itemTile_shadow"), texture)
end

---@param e uiObjectTooltipEventData
function PotteryIcons.onObjectTooltip(e)
    local image = e.tooltip and e.tooltip:findChild("HelpMenu_icon")
    if image then
        setImage(image, PotteryIcons.getTexture(e.object, e.itemData, e.reference))
    end
end

-- Ashfall builds its own header when the native HelpMenu isn't visible.
function PotteryIcons.onActivatorTooltip(e)
    local block = e.tooltip:findChild("Ashfall:activatorTooltipIconBlock")
    if block and e.reference then
        setImage(block.children[1], PotteryIcons.getTexture(nil, nil, e.reference))
    end
end

local selectionPending = false
local function updateSelection(menu)
    selectionPending = false
    local scroll = menu:findChild("MenuInventorySelect_scrollpane")
    local pane = scroll and scroll:findChild("PartScrollPane_pane")
    if not pane then return end
    for _, row in ipairs(pane.children) do
        local image = row:findChild("MenuInventorySelect_icon_brick")
        if image then
            local item = row:getPropertyObject("MenuInventorySelect_object")
            local itemData = row:getPropertyObject("MenuInventorySelect_extra", "tes3itemData")
            local texture = PotteryIcons.getTexture(item, itemData)
            if texture then
                setImage(image, texture)
                setImage(row:findChild("MenuInventorySelect_shadow_brick"), texture)
            end
            if item and Recipe.getRecipeByFiredItemId(item.id) then
                needsTooltips.ensureWaterGauge{ item = item, itemData = itemData, element = image }
            end
        end
    end
end

function PotteryIcons.onInventorySelect(e)
    updateSelection(e.element)
end

function PotteryIcons.onSelectionFiltered()
    local menu = tes3ui.findMenu("MenuInventorySelect")
    if menu then updateSelection(menu) end
end

-- Direct MWSE refreshes replace all rows without a menu update event. Coalesce
-- the per-item callbacks. Initial activation and UI Expansion finish immediately.
function PotteryIcons.onFilterInventorySelect(e)
    if selectionPending or not e.item then return end
    local id = e.item.id
    if not (Recipe.getRecipeByRawItemId(id) or Recipe.getRecipeByFiredItemId(id)) then return end
    selectionPending = true
    timer.delayOneFrame(function()
        if not selectionPending then return end
        selectionPending = false
        PotteryIcons.onSelectionFiltered()
    end, timer.real)
end

local quickSlots = { "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" }

local function updateQuickMenu(menu)
    for index, name in ipairs(quickSlots) do
        local key = tes3.getQuickKey{ slot = index }
        local item, itemData = key:getItem()
        if item then
            local slot = menu:findChild("MenuQuick_Quick_" .. name)
            local texture = slot and PotteryIcons.getTexture(item, itemData)
            if texture then
                -- Only replace images for the bound item, never the key label or frame.
                local path = ("icons\\" .. item.icon):lower():gsub("/", "\\")
                for element in table.traverse{slot} do
                    if element.contentPath and element.contentPath:lower():gsub("/", "\\") == path then
                        setImage(element, texture)
                    end
                end
            end
        end
    end
end

function PotteryIcons.onQuickMenu(e)
    updateQuickMenu(e.element)
    if e.newlyCreated then
        local menu = e.element
        menu:registerAfter("update", function() updateQuickMenu(menu) end)
    end
end

return PotteryIcons
