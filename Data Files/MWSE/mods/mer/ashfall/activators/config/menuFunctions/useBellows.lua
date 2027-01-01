local Bellows = require ("mer.ashfall.camping.Bellows")
return  {
    text = "Use",
    showRequirements = function(reference)
        return Bellows.hasBellows(reference) and Bellows.getAttachNode(reference) ~= nil
    end,
    enableRequirements = function(reference)
        return not Bellows.isAnimating(reference)
    end,
    tooltipDisabled = { text = "Wait for the bellows to finish pumping." },
    callback = Bellows.use
}