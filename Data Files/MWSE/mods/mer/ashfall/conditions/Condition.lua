local Parent = require("mer.ashfall.objects.Object")

---@class Ashfall.Condition.State
---@field text string The text to show when the player enters this state
---@field min number The minimum condition value where this state is active
---@field max number The maximum condition value where this state is active
---@field spell? string|function The spell to apply when the player enters this state
---@field effects? table The effects to apply when the player enters this state
---@field sound? string The sound to play when the player enters this state

---@class Ashfall.Condition : Ashfall.Object
---@field id string
---@field default string
---@field showMessageOption string The id of the mcm config option which governs whether to show messages for this condition
---@field enableOption string The id of the mcm config option which governs whether this condition is enabled
---@field states table<string, Ashfall.Condition.State> A table of states for this condition
---@field minDebuffState number The lowest state where debuffs are applied. Used for calculating the stat multiplier
---@field min number The minimum value for this condition
---@field max number The maximum value for this condition
---@field getCurrentStateMessage? fun(self: Ashfall.Condition):string A function that returns the message to show when the player enters the current state
---@field conditionChanged? fun(self: Ashfall.Condition, state: Ashfall.Condition.State) A function that is called when the player enters a new state
---@field hasSpell? fun(self: Ashfall.Condition):boolean A function that returns whether the player has the spell for the current state
local Condition = Parent:new()
local config = require("mer.ashfall.config").config
Condition.type = "Condition"
Condition.fields = {
    id = true,
    default = true,
    showMessageOption = true,
    enableOption = true,
    states = true,
    minDebuffState = true,
    min = true,
    max = true,
    getCurrentStateMessage = true,
    conditionChanged = true,
    hasSpell = true,
}

---@return Ashfall.Condition
function Condition:new(data)
    return Parent.new(self, data)
end

function Condition:scaleSpellValues()
    local state = self:getCurrentStateData()
    local spell = self:getCurrentSpellObj(state)
    if not spell then return end
    if not state.effects then return end

    for _, stateEffect in ipairs(state.effects) do
        for _, spellEffect in ipairs(spell.effects) do
            local idMatches = spellEffect.id == stateEffect.id
            local attributeMatches = stateEffect.attribute == nil or spellEffect.attribute == stateEffect.attribute
            local hasAmount = stateEffect.amount ~= nil

            local doScale = idMatches
                and attributeMatches
                and hasAmount
            if doScale then
                --For drain/fortify attributes, we scale according
                --to the player's base amount.
                if stateEffect.attribute then
                    local baseAttr = tes3.mobilePlayer.attributes[stateEffect.attribute + 1].base
                    spellEffect.min = math.ceil(baseAttr * stateEffect.amount)
                    spellEffect.max = spellEffect.min
                elseif stateEffect.id == tes3.effect.fortifyFatigue then
                    local baseFatigue = tes3.mobilePlayer.fatigue.base
                    spellEffect.min = math.ceil(baseFatigue * stateEffect.amount)
                    spellEffect.max = spellEffect.min
                end
            end
        end
    end

end

function Condition:isActive()
    return (
        self.enableOption == nil or config[self.enableOption] == true
    )
end

function Condition:conditionChanged(newState)
    self:showUpdateMessages()
    self:playConditionSound()
    self:updateConditionEffects(newState)
end

function Condition:showUpdateMessages(message)
    if (
        self:isActive() and
        ( tes3.player.data.Ashfall.fadeBlock ~= true ) and
        ( self.showMessageOption == nil or config[self.showMessageOption] == true )
    ) then
        message = message or self:getCurrentStateMessage()
        if message then
            tes3.messageBox(message)
        end
    end
end

function Condition:playConditionSound()
    if not self:isActive() then return end
    local sound = self:getCurrentStateData().sound
    if sound then
        tes3.playSound{ sound = sound }
    end
end

function Condition:getCurrentStateMessage()
    return string.format("You are %s.", self:getCurrentStateData().text )
end

function Condition:getCurrentStateData()
    return self.states[self:getCurrentState()]
end

function Condition:getCurrentSpellObj(stateData)
    stateData = stateData or self:getCurrentStateData()
    local spellId =  type(stateData.spell) == "function" and stateData.spell() or stateData.spell
    if spellId then
        return tes3.getObject(spellId)
    end
end

--[[
    Returns the current state ID the player is in for this condition
]]
function Condition:getCurrentState()
    local currentValue = self:getValue()
    currentValue = math.clamp(currentValue, self.min, self.max)

    --Fast path: this runs once per condition per ~10Hz tick, and the value usually
    --drifts within the same state band between ticks. If it's still STRICTLY inside the
    --previously resolved state's range, no other (boundary-sharing) state can match, so
    --return the cached id and skip re-scanning self.states. Exact boundary values fall
    --through to the full scan, preserving its order-dependent overlap tie-break exactly.
    local cachedId = self._stateCache
    if cachedId then
        local cached = self.states[cachedId]
        if cached and cached.min < currentValue and currentValue < cached.max then
            return cachedId
        end
    end

    local currentState = self.default
    for id, values in pairs (self.states) do
        if values.min <= currentValue and currentValue <= values.max then
            currentState = id
        end
    end
    self._stateCache = currentState
    return currentState
end

function Condition:isAffected(stateData)
    stateData = stateData or self:getCurrentStateData()
    return tes3.player.mobile:isAffectedByObject(self:getCurrentSpellObj(stateData))
end

function Condition:updateConditionEffects(currentState)
    if tes3ui.menuMode() then return end
    currentState = currentState or self:getCurrentState()
    for state, stateData in pairs(self.states) do
        local isCurrentState = ( currentState == state )
        local spell = self:getCurrentSpellObj(stateData)
        if spell then
            local hasCondition = self:isAffected(stateData)
            if isCurrentState and self:isActive() then
                self:scaleSpellValues()
                --if not hasCondition then
                    tes3.addSpell({ reference = tes3.player, spell = spell })
                --end
            else
                if hasCondition then
                    tes3.addSpell({ reference = tes3.player, spell = spell })
                    tes3.removeSpell({ reference = tes3.player, spell = spell })
                end
            end
        end
    end
end

function Condition:getValue()
    if not tes3.player or not tes3.player.data.Ashfall then
        return 0
    end
    return tes3.player.data.Ashfall[self.id] or 0
end


function Condition:setValue(newVal)
    if not tes3.player or not tes3.player.data.Ashfall then
        return false
    end
    tes3.player.data.Ashfall[self.id] = math.clamp(newVal, self.min, self.max)
    return tes3.player.data.Ashfall[self.id]
end

function Condition:getStatMultiplier()
    if self.minDebuffState then
        local minVal =  self.states[self.minDebuffState].min
        local value = math.max(self:getValue(), minVal)
        return math.remap(value, minVal, self.max, 1.0, 0.0)
    end
end

return Condition