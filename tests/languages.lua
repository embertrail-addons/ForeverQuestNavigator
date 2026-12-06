-- Client locale, bundled languages and their aliases.
return function(test, equal, near, mockUI, loadAddon, noOp)
    test("German UI uses the client locale and preserves quest text", function()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({
            CreateFrame = createFrame,
            CreateFont = createFont,
            UIParent = {},
            GetLocale = function() return "deDE" end,
        }, { __index = _G })
        local localized = loadAddon(env, false)
        equal(localized.L.QuestNumber:format(42), "Quest 42")
        equal(localized.L.LevelAboveOne:format(1), "1 Stufe über dir")
        equal(localized.L.LevelAboveMany:format(2), "2 Stufen über dir")
        local tooltipText
        env.GameTooltip = {
            SetOwner = noOp,
            SetText = function(_, text) tooltipText = text end,
            Show = noOp,
            IsOwned = function() return false end,
        }
        local tracker = localized.CreateQuestTracker({ x = 0, y = 0, opacityPercent = 80, environmentExpanded = true }, {}, "0.1.54")
        local content = tracker.content
        tracker:Render({ id = 42, title = "Test der Lehre", level = 30 }, "Räuber getötet: 0/8", {},
            {}, false, nil, "Questziel", nil, nil, nil, { localized.L.QuestXPLevelUp:format(250, 31) })
        tracker:RenderNearbyOffers({ { title = "Frostrache", yards = 60 } })
        equal(content.labels[1].text, "[30] Test der Lehre")
        equal(content.labels[2].text, "Räuber getötet: 0/8")
        equal(content.labels[5].text, "−  Zum Annehmen (1)")
        equal(content.labels[9].text, "~250 EP · Stufe 31 bei Abgabe möglich")
        equal(tracker.settingsButton.width, 20)
        tracker.settingsButton.scripts.OnEnter(tracker.settingsButton)
        equal(tooltipText, "Einstellungen")
        equal(tracker.routeMap.text, "Karte")
        env.GetLocale = function() return "frFR" end
        equal(loadAddon(env, false).L.Settings, "Réglages")
        env.GetLocale = function() return "koKR" end
        equal(loadAddon(env, false).L.Settings, "Settings")
        localized.SetLanguage("deDE")
        equal(localized.L.Settings, "Einstellungen")
        localized.SetLanguage("auto")
        equal(localized.L.Settings, "Settings")
    end)

    test("Bundled languages load, follow client aliases and keep Russian to Russian clients", function()
        local _, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "ruRU" end }, { __index = _G })
        local russian = loadAddon(env, false)
        equal(russian.L.Settings, "Настройки")
        equal(russian.LanguageAvailable("ruRU"), true)
        for _, code in ipairs({ "frFR", "esES", "itIT", "ptBR" }) do
            equal(russian.LanguageAvailable(code), true)
            russian.SetLanguage(code)
            equal(russian.L.QuestNumber:format(7):find("7", 1, true) ~= nil, true)
        end
        russian.SetLanguage("itIT")
        equal(russian.L.Settings, "Impostazioni")
        env.GetLocale = function() return "esMX" end
        equal(loadAddon(env, false).L.Settings, "Ajustes")
        env.GetLocale = function() return "ptPT" end
        equal(loadAddon(env, false).L.Settings, "Configurações")
        env.GetLocale = function() return "enUS" end
        local english = loadAddon(env, false)
        equal(english.LanguageAvailable("ruRU"), false)
        english.SetLanguage("ruRU")
        equal(english.L.Settings, "Settings")
    end)
end
