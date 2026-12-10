local _, addon = ...
-- Map of the navigator state S (Core/Bootstrap.lua): every field belongs to one named area.
-- New fields go here first; tests/test_state_schema.py fails for unlisted or unused ones.
local Schema = {areas = {}, insights = {}, comfort = {}}
addon.StateSchema = Schema

-- navigation: What the navigator shows and where it guides: shown quest, manual choices, detours, direction.
Schema.areas.navigation = {
    "activeDirection", "arrivalState", "avoidedObjectives", "campAvoidance", "combatQuestID",
    "detourMeasurement", "distanceOrder", "flight", "heldQuest", "manualQuestID", "markedQuestID",
    "measurableQuestIDs", "movementState", "navigationSnapshot", "objectiveLock", "outing",
    "previousObjectives", "questMeasurements", "refreshPending", "shownQuests", "skipOrder",
    "skippedQuestIDs", "temporaryDetour", "temporaryFeedback", "timelineOrder"
}
-- quests: Quest data of the current refresh: eligible quests, markers, destinations, chains, offers, notes.
Schema.areas.quests = {
    "eligibleQuests", "killMarkers", "nearbyOffers", "objectiveDistances", "objectiveMarkers",
    "questCapacity", "questDestinations", "questJourneys", "questMarkers", "questNotes", "routeChains",
    "seenRecommendedOffers", "targetCorrections", "turnInLocations", "valueModel"
}
-- map: Maps and places: target maps, saved access points, the zone atlas.
Schema.areas.map = {
    "atlasDriver", "atlasRunner", "distanceMaps", "passedAccessPoints", "playerZoneID", "questTargetMaps",
    "savedAccessPoints"
}
-- session: Settings, session record, profiles and the planning workspace.
Schema.areas.session = {"accountProfile", "session", "settings", "workspace"}
-- ui: Frames and pages created by the navigator.
Schema.areas.ui = {
    "atlasPage", "chainsPage", "minimapButton", "questLogButton", "questLogDetails",
    "questieReadyRegistered", "questieTrackerMenuHooked", "settingsCategory", "targetMarks", "tracker", "uiCheckWaiting"
}
-- insights: Short-lived memory of hints, caches and learned values (S.insights.*).
Schema.areas.insights = {"insights"}
-- comfort: Comfort hints (S.comfort.*, Core/NavigatorComfort.lua).
Schema.areas.comfort = {"comfort"}

-- S.insights.* (short-lived memory, caches and learned values).
Schema.insights = {
    "blockedQuestID", "chainCache", "collector", "combatMarkers", "dangerWarned", "effortState",
    "engagement", "excursion", "expandedChains", "groupAdvice", "hadSettings", "hearthAt", "hearthHint",
    "hearthText", "hearthTurnIns", "hiddenOffers", "hintsAt", "instance", "knownVendors", "lastLevel",
    "helpMarkers", "helping", "lastTurnIn", "laterQuests", "navi", "naviFlight", "naviGlow", "naviOff", "naviPicked", "objectiveProgress", "field", "timeBudget", "landingPick", "pace", "leftInstance", "levelHold", "levelReport", "marksCache", "mateMobs",
    "newlyAccepted", "noteRevision", "offerRecap", "offerSuppressed", "offersAt", "offersPosition",
    "pendingLevel", "pickupPlanning", "presence", "previousCamps", "previousQuestIDs", "questCycle",
    "questDataVersion", "questKinds", "roundLedger", "sharedCounts", "sharedItems", "sharedMemory",
    "soonCache", "sound", "speedState", "syncScheduled", "tourMinutes", "turnInMarkers", "turnInUntil",
    "updateVersion"
}
-- S.comfort.* (comfort hints).
Schema.comfort = {"innHinted", "adviceShown", "dungeonLevel",
    "bagWarned", "characterAt", "comfortAt", "deathHinted", "dungeonPrepNoticed", "hearthZones",
    "knownQuestIDs", "leftoverDue", "leftoverSeen", "log", "logWasFull", "timerStage", "wasResting"
}

-- Area of a top-level field, or nil.
function Schema.Area(field)
    for area, names in pairs(Schema.areas) do
        for _, name in ipairs(names) do if name == field then return area end end
    end
end
