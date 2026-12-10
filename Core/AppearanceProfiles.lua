local _, addon = ...
local Profiles = {}
addon.AppearanceProfiles = Profiles
Profiles.order = {"minimal", "standard", "detailed", "accessible"}
function Profiles.Snapshot(settings)
    local snapshot = {}
    for _, key in ipairs({"fontPercent", "opacityPercent", "trackerWidth", "trackerMaxHeight", "navigatorView",
        "detailMode", "showQuestXP", "highContrast", "acceptedRows", "offerRows", "theme", "reducedColors"}) do snapshot[key] = settings[key] end
    return snapshot
end
function Profiles.Restore(snapshot, settings, catalog)
    local count = 0
    for _, entry in ipairs(catalog or {}) do
        if snapshot[entry.key] ~= nil and settings[entry.key] ~= snapshot[entry.key] then
            entry.control:SetValue(snapshot[entry.key]) count = count + 1
        end
    end
    return count
end
Profiles.presets = {
    minimal = {detailMode = "compact", acceptedRows = 2, offerRows = 2, fontPercent = 100,
        opacityPercent = 80, showScreenArrow = true, showQuestXP = false, highContrast = false},
    standard = {detailMode = "detailed", acceptedRows = 2, offerRows = 3, fontPercent = 100,
        opacityPercent = 80, showScreenArrow = true, showQuestXP = true, highContrast = false},
    detailed = {detailMode = "detailed", acceptedRows = 5, offerRows = 5, fontPercent = 110,
        opacityPercent = 80, showScreenArrow = true, showQuestXP = true, highContrast = false},
    -- Large text, strong contrast and colours that work for colour vision deficiencies.
    accessible = {detailMode = "detailed", acceptedRows = 2, offerRows = 3, fontPercent = 130,
        opacityPercent = 95, showScreenArrow = true, showQuestXP = true, highContrast = true, colorPalette = "contrast",
        largeControls = true},
}
function Profiles.Changes(profile, settings, catalog)
    local values, changes = Profiles.presets[profile], {}
    if not values then return changes end
    for _, entry in ipairs(catalog) do
        if values[entry.key] ~= nil and settings[entry.key] ~= values[entry.key] then
            changes[#changes + 1] = {key = entry.key, name = entry.name, before = settings[entry.key],
                after = values[entry.key], control = entry.control}
        end
    end
    return changes
end
function Profiles.Apply(profile, settings, catalog, history)
    local changes = Profiles.Changes(profile, settings, catalog)
    for _, change in ipairs(changes) do change.control:SetValue(change.after) end
    if history and #changes > 0 then
        history:Push(addon.L.UndoProfile, function()
            for _, change in ipairs(changes) do if settings[change.key] ~= change.after then return false end end
            for _, change in ipairs(changes) do change.control:SetValue(change.before) end
            return true
        end)
    end
    return #changes
end
