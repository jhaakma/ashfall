--[[
This class manages the throwing menu for pottery wheels

Layout:
┌────────────────────────────────────────────┐
│  Wheel Throwing                            │
├───────────────┬────────────────────────────┤
│ Shapes        │                            │
│ (scrollable)  │                            │
│ • Cup         │      3D Preview            │
│ • Goblet      │    (Rotating Pot)          │
│ • Bowl        │                            │
│ • ...         │                            │
├───────────────┤                            │
│ Requirements  │                            │
│ Info Panel    │                            │
├───────────────┴────────────────────────────┤

]]
---@class Ashfall.Clay.ShapingMenu : Ashfall.Clay.ShapingMenu.newParams
---@field recipeDict table<string, Ashfall.PotteryRecipe>
---@field results Ashfall.Clay.ShapingMenu.results
---@field elements Ashfall.Clay.ShapingMenu.elements
---@field previewPane CraftingFramework.PreviewPane?
local ShapingMenu = {}

local common = require("mer.ashfall.common.common")
local CraftingFramework = require("CraftingFramework")
local logger = common.createLogger("ShapingMenu")
local Decals = require("mer.ashfall.clay.Visuals.PotteryDecals")
local RawClay = require("mer.ashfall.clay.RawClay")
local Temper = require("mer.ashfall.clay.Temper")
local MortarAndPestle = require("mer.ashfall.clay.MortarAndPestle")
logger.logLevel = "TRACE"

local PreviewPane = require("CraftingFramework.components.PreviewPane")
---List of UI elements in the menu
---@class Ashfall.Clay.ShapingMenu.elements
---@field menu tes3uiElement
---@field shapeList tes3uiElement
---@field shapeButtons table<string, tes3uiElement>
---@field preview tes3uiElement
---@field requirementsStats tes3uiElement
---@field confirmButton tes3uiElement
---@field cancelButton tes3uiElement

---@class Ashfall.Clay.ShapingMenu.results
---@field selectedShapeId string
---@field tempered? boolean
---@field applyTemper? boolean

---@class Ashfall.Clay.ShapingMenu.newParams
---@field title string
---@field clayId string
---@field clayAmount? number
---@field getClaySupply? fun(): number, boolean Current matching clay count and whether it is tempered
---@field setGroundPreview? fun(recipe?: Ashfall.PotteryRecipe, tempered?: boolean): boolean
---@field recipes Ashfall.PotteryRecipe[]
---@field okayCallback fun(e: Ashfall.Clay.ShapingMenu.results)
---@field hasTemper? boolean
---@field wheel? Ashfall.PotteryWheel

---Constructor
---@param e Ashfall.Clay.ShapingMenu.newParams
---@return Ashfall.Clay.ShapingMenu
function ShapingMenu:new(e)
    logger:debug("ShapingMenu:new() called")

    local recipeDict = {}
    local methods = {}
    for _, recipe in ipairs(e.recipes) do
        recipeDict[recipe.id] = recipe
        methods[recipe.craftingMethod] = true
    end

    table.sort(e.recipes, function(a, b)
        return a.name < b.name
    end)

    local obj = {
        title = e.title,
        recipes = e.recipes,
        recipeDict = recipeDict,
        okayCallback = e.okayCallback,
        results = {},
        elements = {},
        clayId = e.clayId,
        clayAmount = e.clayAmount,
        getClaySupply = e.getClaySupply,
        setGroundPreview = e.setGroundPreview,
        hasTemper = e.hasTemper,
        wheel = e.wheel,
        shapeMethod = e.wheel and methods.hand and methods.wheel and "wheel" or nil,
        wheelHandle = e.wheel and tes3.makeSafeObjectHandle(e.wheel.reference),
    }
    setmetatable(obj, self)
    self.__index = self

    return obj
end


function ShapingMenu:show()

    for _, recipe in ipairs(self.recipes) do
        if not self.shapeMethod or recipe.craftingMethod == self.shapeMethod then
            self.results.selectedShapeId = self.results.selectedShapeId or recipe.id
            if self.clayAmount and recipe.clayAmount <= self.clayAmount then
                self.results.selectedShapeId = recipe.id
                break
            end
        end
    end
    local menu = self:createMenu()

    -- Title row
    local rowOne = self:createRow(menu)
    rowOne.autoHeight = true
    self:createTitle(rowOne, self.title)

    -- Main content row (shape list + requirements on left, preview on right)
    local rowTwo = self:createRow(menu)

    -- Left column contains shape list and requirements panel
    local leftColumn = self:createColumn(rowTwo)
    leftColumn.minWidth = 250
    leftColumn.heightProportional = 1.0
    self:createShapeList(leftColumn)
    self:createRequirementsStats(leftColumn)
    if self.wheel then
        self:createWheelControls(leftColumn)
    elseif not self.hasTemper then
        self:createTemperControl(leftColumn, "Ashfall:HandAddTemper")
    end

    -- Right column contains preview
    local rightColumn = self:createColumn(rowTwo)
    rightColumn.widthProportional = 1.0
    rightColumn.heightProportional = 1.0
    self:createPreview(rightColumn)

    -- Bottom row for clay type and buttons
    local rowThree = self:createRow(menu)
    rowThree.widthProportional = 1.0


    -- Right-align both buttons so a longer Shape label grows toward the left.
    local buttonContainer = rowThree:createBlock()
    buttonContainer.widthProportional = 1.0
    buttonContainer.autoHeight = true
    buttonContainer.flowDirection = "left_to_right"
    buttonContainer.childAlignX = 1.0
    self:createConfirmButton(buttonContainer)
    self:createCancelButton(buttonContainer)

    self:update()
end

function ShapingMenu:createShapeTabs(column)
    local row = self:createRow(column)
    local tabs = {}
    for _, method in ipairs({ "hand", "wheel" }) do
        local tab = row:createTextSelect{
            id = "Ashfall:PotteryShapeTab_" .. method,
            text = method == "hand" and "Hand" or "Wheel",
        }
        tab.borderRight = 12
        tab.widget.state = method == self.shapeMethod and tes3.uiState.active or tes3.uiState.normal
        tab:register("mouseClick", function()
            if method == self.shapeMethod then return end
            tabs[self.shapeMethod].widget.state = tes3.uiState.normal
            tab.widget.state = tes3.uiState.active
            self.shapeMethod = method
            self.results.selectedShapeId = nil
            for _, recipe in ipairs(self.recipes) do
                local visible = recipe.craftingMethod == method
                self.elements.shapeButtons[recipe.id].visible = visible
                if visible then
                    self.results.selectedShapeId = self.results.selectedShapeId or recipe.id
                end
            end
            local scroll = self.elements.shapeList.widget
            scroll.positionY = 0
            self:update()
            scroll:contentsChanged()
        end)
        tabs[method] = tab
    end
end

function ShapingMenu:createWheelControls(column)
    local button = self:createRow(column):createButton{ id = "Ashfall:WheelClayType", text = "Use Tempered Clay" }
    button:register("mouseClick", function()
        if self.hasTemper then self.addTemperPreferred = false end
        self.preferTemperedClay = not self.hasTemper
        self:update()
    end)
    self.elements.wheelClayType = button
    self:createTemperControl(column, "Ashfall:WheelAddTemper")
end

function ShapingMenu:createTemperControl(column, buttonId)
    local temperButton = self:createRow(column):createButton{ id = buttonId, text = "Add Temper" }
    temperButton:register("mouseClick", function()
        if not self.canAddTemper then return end
        self.addTemperPreferred = not self.applyTemper
        self.preferTemperedClay = false
        self:update()
    end)
    temperButton:register("help", function()
        local recipe = self:getRecipe(self.results.selectedShapeId)
        if recipe then
            common.helper.createTooltip{
                header = "Requires broken pottery",
                text = string.format("Broken Pottery x%d\nMortar and Pestle", recipe.clayAmount),
            }
        end
    end)
    self.elements.addTemper = temperButton
end

local function setButtonEnabled(button, enabled)
    button.disabled = not enabled
    button.widget.state = enabled and tes3.uiState.normal or tes3.uiState.disabled
end

function ShapingMenu:updateTemperSelection(recipe, canUseRaw)
    self.temperCount = recipe and Temper.getPlayerTemperCount() or 0
    self.hasMortar = recipe and MortarAndPestle.playerHasMortarAndPestle() or false
    self.canAddTemper = recipe ~= nil and canUseRaw and self.hasMortar and self.temperCount >= recipe.clayAmount
    self.applyTemper = self.canAddTemper and not self.hasTemper and self.addTemperPreferred ~= false

    local button = self.elements.addTemper
    if button then
        button.text = self.applyTemper and "Use Raw Clay" or "Add Temper"
        setButtonEnabled(button, self.canAddTemper)
    end
end

function ShapingMenu:updateWheelClay()
    local recipe = self:getRecipe(self.results.selectedShapeId)
    local lots = RawClay.getPlayerClayLots()
    local needed = recipe and recipe.clayAmount or 1
    local canUseRaw = lots.rawCount >= needed
    local canUseTempered = lots.temperedCount >= needed
    self.hasTemper = canUseTempered and (not canUseRaw or self.preferTemperedClay == true)
    self:updateTemperSelection(recipe, canUseRaw)

    local available = self.hasTemper and canUseTempered or not self.hasTemper and canUseRaw
    self.previewMissing = self:setWorldPreview(recipe, self.hasTemper or self.applyTemper) == false
    self.wheelClayAvailable = available
    local button = self.elements.wheelClayType
    if button then
        button.visible = canUseTempered and canUseRaw
        button.text = self.hasTemper and "Use Raw Clay" or "Use Tempered Clay"
    end
    return lots
end

function ShapingMenu:createCancelButton(row)
    logger:debug("ShapingMenu:createCancelButton() called")
    local cancelButton = row:createButton{ id = "Ashfall:ShapingMenuCancelButton", text = "Cancel" }
    cancelButton:register("mouseClick", function()
        logger:debug("Cancel button clicked, closing menu")
        -- Clean up preview pane before destroying menu
        if self.previewPane then
            self.previewPane:destroy()
            self.previewPane = nil
        end
        local menu = tes3ui.findMenu("Ashfall:ShapingMenu")
        if menu then
            menu:destroy()
            tes3ui.leaveMenuMode()
        end
    end)
    self.elements.cancelButton = cancelButton
    return cancelButton
end



function ShapingMenu:createConfirmButton(row)
    logger:debug("ShapingMenu:createConfirmButton() called")
    local confirmButton = row:createButton{ id = "Ashfall:ShapingMenuConfirmButton", text = "Shape" }
    confirmButton.autoWidth = true
    confirmButton:register("mouseClick", function()
        logger:debug("Confirm button clicked")

        -- Resolve current supplies before committing to the action the button showed.
        CraftingFramework.MaterialStorage.clearNearbyMaterialsCache()
        local lots = self:updateClaySelection()
        local requirementsMet = self:checkRequirements(lots)
        if not requirementsMet or confirmButton.text ~= self:getConfirmButtonText(requirementsMet) then
            self:updateDisplay(lots, requirementsMet)
            return
        end

        -- Clean up preview pane before destroying menu
        if self.previewPane then
            self.previewPane:destroy()
            self.previewPane = nil
        end
        local menu = tes3ui.findMenu("Ashfall:ShapingMenu")
        if menu then
            -- Keep the selected frozen mesh attached for the shaping action.
            self.keepWorldPreview = self.okayCallback ~= nil
            menu:destroy()
            tes3ui.leaveMenuMode()
            if self.okayCallback then
                local results = {
                    selectedShapeId = self.results.selectedShapeId,
                    tempered = self.hasTemper == true,
                    applyTemper = self.applyTemper == true,
                }
                self.okayCallback(results)
            end
        end
    end)
    self.elements.confirmButton = confirmButton
    return confirmButton
end


function ShapingMenu:createRequirementsStats(column)
    logger:debug("ShapingMenu:createRequirementsStats() called")

    local statsPane = column:createBlock{ id = "Ashfall:PotteryRequirementsStatsPane" }
    statsPane.widthProportional = 1.0
    statsPane.autoHeight = true
    statsPane.minHeight = 120
    statsPane.flowDirection = "top_to_bottom"
    statsPane.paddingAllSides = 8

    self:createTitle(statsPane, "Requirements")

    self.elements.requirementsStats = statsPane
    return statsPane
end

function ShapingMenu:createPreview(previewContainer)
    logger:debug("ShapingMenu:createPreview() called")


    local title = self:createTitle(previewContainer, "Preview")
    title.borderAllSides = 8

    local block = previewContainer:createBlock{ id = "Ashfall:PotteryPreviewBlock" }
    block.widthProportional = 1.0
    block.autoHeight = true
    block.autoWidth = true
    block.paddingAllSides = 20

    -- Create PreviewPane instance (keeping it square)
    self.previewPane = PreviewPane:new({
        width = 350,
        height = 350,
        parentElement = block,
    })
    self.previewPane:create()

    self.elements.preview = previewContainer
    return previewContainer
end



---@param column tes3uiElement
function ShapingMenu:createShapeList(column)
    logger:debug("ShapingMenu:createShapeList() called")

    local shapeListBlock = column:createBlock{ id = "Ashfall:PotteryShapeListBlock" }
    shapeListBlock.widthProportional = 1.0
    shapeListBlock.heightProportional = 1.0
    shapeListBlock.autoHeight = true
    shapeListBlock.autoWidth = true
    shapeListBlock.flowDirection = "top_to_bottom"
    shapeListBlock.paddingLeft = 8
    shapeListBlock.paddingRight = 8

    self:createTitle(shapeListBlock, "Shapes")
    if self.shapeMethod then self:createShapeTabs(shapeListBlock) end

    local shapeList = shapeListBlock:createVerticalScrollPane{ id = "Ashfall:PotteryShapeList" }
    shapeList.widthProportional = 1.0
    shapeList.minHeight = 150
    shapeList.maxHeight = 300


    local shapeButtons = {}
    for _, recipe in ipairs(self.recipes) do
        local shapeButton = shapeList:createTextSelect{
             id = "Ashfall:PotteryShapeButton_" .. recipe.id,
             text = recipe.name
        }
        shapeButtons[recipe.id] = shapeButton
        shapeButton.visible = not self.shapeMethod or recipe.craftingMethod == self.shapeMethod

        -- All shapes can be previewed. Only confirmation spends clay.
        shapeButton:register("mouseClick", function()
            if not shapeButton.visible then return end
            logger:debug("Selected shape: %s", recipe.id)
            self.results.selectedShapeId = recipe.id
            self:update()
        end)
    end


    self.elements.shapeList = shapeList
    self.elements.shapeButtons = shapeButtons
    return shapeList
end


---@param row tes3uiElement
---@param text string
---@return tes3uiElement
function ShapingMenu:createTitle(row, text)
    logger:debug("ShapingMenu:createTitle() called")
    local title = row:createLabel{ text = text }
    title.autoHeight = true
    title.widthProportional = 1.0
    title.justifyText = "left"
    title.wrapText = true
    title.color = tes3ui.getPalette("header_color")
    title.borderTop = 6
    return title
end


function ShapingMenu:createRow(menu)
    logger:debug("ShapingMenu:createRow() called")
    local row = menu:createBlock{ id = "Ashfall:ShapingMenuRow" }
    row.flowDirection = "left_to_right"
    row.widthProportional = 1.0
    row.autoWidth = true
    row.autoHeight = true
    return row
end


function ShapingMenu:createColumn(row)
    logger:debug("ShapingMenu:createColumn() called")
    local column = row:createThinBorder{ id = "Ashfall:ShapingMenuColumn" }
    column.flowDirection = "top_to_bottom"
    column.autoWidth = true
    column.autoHeight = true

    return column
end


function ShapingMenu:createMenu()
    logger:debug("ShapingMenu:createMenu() called")
    local menu = tes3ui.createMenu{ id = "Ashfall:ShapingMenu", fixedFrame = true }
    tes3ui.enterMenuMode(menu.id)

    menu.absolutePosAlignX = (self.wheel or self.setGroundPreview) and 0.85 or 0.5
    menu.absolutePosAlignY = 0.5
    menu:getContentElement().paddingAllSides = 12
    self.elements.menu = menu
    if self.wheel or self.setGroundPreview then
        menu:registerBefore("destroy", function()
            if not self.keepWorldPreview then self:setWorldPreview() end
        end)
    end
    return menu
end

-------------------
--Update functions
-------------------


function ShapingMenu:setWorldPreview(recipe, tempered)
    if self.wheel then
        if not self.wheelHandle:valid() then return false end
        return self.wheel:setPreviewClay(recipe, tempered)
    end
    if self.setGroundPreview then return self.setGroundPreview(recipe, tempered) end
end

function ShapingMenu:updateClaySelection()
    if self.wheel then
        return self:updateWheelClay()
    end
    if self.getClaySupply then
        self.clayAmount, self.hasTemper = self.getClaySupply()
    end
    local recipe = self:getRecipe(self.results.selectedShapeId)
    if self.elements.addTemper then
        self:updateTemperSelection(recipe, not self.hasTemper and recipe ~= nil and recipe.clayAmount <= self.clayAmount)
    end
    self.previewMissing = self:setWorldPreview(recipe, self.hasTemper or self.applyTemper) == false
end

function ShapingMenu:update()
    logger:debug("ShapingMenu:update() called")
    local lots = self:updateClaySelection()
    self:updateDisplay(lots, self:checkRequirements(lots))
end

function ShapingMenu:updateDisplay(lots, requirementsMet)
    self:updateConfirmButton(requirementsMet)
    if lots or self.getClaySupply then self:updateShapeButtons(lots, requirementsMet) end
    self:updateRequirementsStats()
    self:updatePreview()
    self.elements.menu:updateLayout()
end

function ShapingMenu:updateShapeButtons(lots, selectedRequirementsMet)
    local wheelReady = lots and self.wheelHandle:valid() and not self.wheel:isAnimating()
    for _, recipe in ipairs(self.recipes) do
        local canShape
        if recipe.id == self.results.selectedShapeId then
            canShape = selectedRequirementsMet
        elseif lots then
            canShape = wheelReady and recipe:canCraft()
                and (lots.rawCount >= recipe.clayAmount or lots.temperedCount >= recipe.clayAmount)
        else
            canShape = self.clayAmount >= recipe.clayAmount and recipe:canCraft()
        end
        -- The disabled text color leaves the row selectable for its preview and requirements.
        self.elements.shapeButtons[recipe.id].widget.state = canShape and tes3.uiState.normal or tes3.uiState.disabled
    end
end

function ShapingMenu:updatePreview()
    if not self.previewPane then
        logger:warn("PreviewPane not found, cannot update")
        return
    end

    if not self.results.selectedShapeId then
        logger:debug("No shape selected, hiding preview")
        self.previewPane:updatePreview(nil)
        return
    end

    -- Find the selected recipe
    local recipe = self:getRecipe(self.results.selectedShapeId)

    if not recipe then
        logger:warn("Recipe not found for shape: %s", self.results.selectedShapeId)
        self.previewPane:updatePreview(nil)
        return
    end

    -- Get the item object for the recipe result
    local item = tes3.getObject(recipe.id)
    if not item then
        logger:warn("Item not found for recipe: %s", recipe.id)
        self.previewPane:updatePreview(nil)
        return
    end

    ---@type CraftingFramework.PreviewPane.PreviewData
    local previewData = {
        item = item,
        rotationAxis = 'z', -- Pottery items typically rotate around Z axis
    }

    logger:debug("Updating preview with item: %s", item.id)
    self.previewPane:updatePreview(previewData)

    local nifBlock = self.previewPane:getNifElement()
    local node = nifBlock and nifBlock.sceneNode
    if not node then return end
    if self.hasTemper or self.applyTemper then
        local decals = Decals.get("temper")
        if decals then decals:applyDecal(node) end
    end
    if recipe.previewPitchOffset then
        local pitch = tes3matrix33.new()
        pitch:toRotationX(math.rad(recipe.previewPitchOffset))
        node.rotation = pitch * node.rotation
        self.previewPane:rotate(0)
    end
end

function ShapingMenu:checkRequirements(lots)
    --Check if both shape and clay type are selected
    if not self.results.selectedShapeId then
        return false
    end

    local recipe = self:getRecipe(self.results.selectedShapeId)
    if not recipe then
        logger:warn("Recipe not found for selected shape: %s", self.results.selectedShapeId)
        return false
    end

    if self.applyTemper and (Temper.getPlayerTemperCount() < recipe.clayAmount
        or not MortarAndPestle.playerHasMortarAndPestle()) then return false end
    if self.previewMissing and (recipe.craftingMethod == "wheel" or recipe.animationMesh) then return false end
    if self.wheel then
        if not self.wheelHandle:valid() or self.wheel:isAnimating() then return false end
        lots = lots or RawClay.getPlayerClayLots()
        local available = self.hasTemper and lots.temperedCount or lots.rawCount
        return available >= recipe.clayAmount and recipe:canCraft()
    end
    return recipe.clayAmount <= self.clayAmount and recipe:canCraft()
end

function ShapingMenu:getRecipe(id)
    return self.recipeDict[id]
end

function ShapingMenu:updateRequirementsStats()
    logger:debug("ShapingMenu:updateRequirementsStats() called")
    local stats = self.elements.requirementsStats
    if not stats then
        logger:warn("Requirements stats element not found, cannot update")
        return
    end

    stats:destroyChildren()

    --Shape selected
    if self.results.selectedShapeId then
        local recipe = self:getRecipe(self.results.selectedShapeId)
        if recipe then
            ---@cast recipe Ashfall.PotteryRecipe

            local clayObject = tes3.getObject(self.clayId)
            if not clayObject then
                logger:warn("Clay object not found: %s", self.clayId)
                return
            end

            local shapeLabel = stats:createLabel{ text = "Requirements:" }
            shapeLabel.color = tes3ui.getPalette(tes3.palette.headerColor)

            local clayName = self.hasTemper and "Tempered Clay" or "Raw Clay"
            local clayText = string.format("%s x%s", clayName, recipe.clayAmount)
            if self.getClaySupply then
                clayText = string.format("%s (%d available)", clayText, self.clayAmount)
            end
            local clayLabel = stats:createLabel{ text = clayText }

            local hasClay = self.clayAmount and recipe.clayAmount <= self.clayAmount
            if self.wheel then
                if not self.wheelClayAvailable then
                    clayLabel.color = tes3ui.getPalette(tes3.palette.disabledColor)
                    stats:createLabel{ text = "More matching clay needed" }
                end
            elseif not hasClay then
                clayLabel.color = tes3ui.getPalette(tes3.palette.disabledColor)
            end

            if self.elements.addTemper and (self.applyTemper or not self.canAddTemper and not self.hasTemper) then
                local shardLabel = stats:createLabel{
                    text = string.format("Broken Pottery x%d (%d available)", recipe.clayAmount, self.temperCount),
                }
                if self.temperCount < recipe.clayAmount then
                    shardLabel.color = tes3ui.getPalette(tes3.palette.disabledColor)
                end
                if not self.hasMortar then
                    local mortarLabel = stats:createLabel{ text = "Mortar and Pestle needed" }
                    mortarLabel.color = tes3ui.getPalette(tes3.palette.disabledColor)
                end
            end

            local difficulty = recipe.difficulty or 0
            local currentSkill = common.skills.pottery.current
            local skillLabel = stats:createLabel{ text = string.format("Pottery Skill: %s/%s", currentSkill, difficulty) }

            if currentSkill < difficulty then
                skillLabel.color = tes3ui.getPalette(tes3.palette.disabledColor)
            end

        else
            local promptLabel = stats:createLabel{ text = "Select a shape to see requirements." }
            promptLabel.widthProportional = 1.0
            promptLabel.wrapText = true
        end
    else
        local promptLabel = stats:createLabel{ text = "Select a shape to see requirements." }
        promptLabel.widthProportional = 1.0
        promptLabel.wrapText = true
    end

end


function ShapingMenu:getConfirmButtonText(requirementsMet)
    if not requirementsMet then return "Shape" end
    local recipe = self:getRecipe(self.results.selectedShapeId)
    local byHand = not self.wheel or recipe.craftingMethod == "hand"
    if self.applyTemper then
        return byHand and "Temper and Shape by Hand" or "Temper and Shape"
    end
    if self.hasTemper then
        return byHand and "Shape Tempered Clay by Hand" or "Shape Tempered Clay"
    end
    return byHand and "Shape by Hand Without Temper" or "Shape Without Temper"
end

function ShapingMenu:updateConfirmButton(requirementsMet)
    logger:debug("ShapingMenu:updateConfirmButton() called")
    local confirmButton = self.elements.confirmButton
    if not confirmButton then
        logger:warn("Confirm button not found, cannot update")
        return
    end

    confirmButton.text = self:getConfirmButtonText(requirementsMet)
    setButtonEnabled(confirmButton, requirementsMet)
end


return ShapingMenu
