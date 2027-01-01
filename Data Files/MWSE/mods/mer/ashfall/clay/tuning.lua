-- Shared balance settings for pottery. Recipe-specific values live in clay/config.lua.
return {
    nearbyIngredients = { maxDistance = 1000, searchAllContainers = true },
    drying = { radiantRange = 180, radiantFraction = 0.2, maxRadiantHeat = 4 },
    damage = {
        safeWetClayHeat = 5,
        minimumDampnessAtRisk = 0.1,
        moistureHeatRange = 10,
        underfireDeficitScale = 1.5,
        underfireDeficitExponent = 3,
        underfireProgressRisk = 0.25,
        underfireTemperFactor = 0.5,
        openKilnRiskMultiplier = 2,
        removalShock = {
            minimumDropRatio = 0.55,
            fallbackQuality = 0.5,
            temperFactor = 0.8,
            maximumChance = 0.95,
            damageFactor = 0.8,
            roughQualityFactor = 1.1,
            qualityReduction = 0.2,
        },
    },
    value = {
        craftsmanshipBonus = 2,
        finishMarkup = 1.2,
        crackedFactor = 0.25,
    },
    iconOrientation = { x = -27, y = 0, z = -25 },
    decoration = { hoursPassed = 0.2, fadeSeconds = 2, practiceMultiplier = 0.5 },
}
