local _, addon = ...
local Notes = {}
addon.ReleaseNotes = Notes

-- Newest first. Only the latest few versions are shown; full history lives in release/.
Notes.history = {
    {version = "0.2.8",
        en = "• New languages: French, Spanish, Italian, Portuguese and Russian (Russian on Russian clients).\n• A mob that counts for two quests now shows both, e.g. 'Kill 4/10' and 'Murloc Eyes · Drop 3/8', in the Mark targets window, on the nameplate and under the objective.\n• Quest items to use get a button in the navigator, also when the item sits in your bags.",
        de = "• Neue Sprachen: Französisch, Spanisch, Italienisch, Portugiesisch und Russisch (Russisch im russischen Spiel).\n• Ein Mob, der für zwei Quests zählt, zeigt jetzt beides, z. B. 'Töten 4/10' und 'Murlocaugen · Drop 3/8', im Fenster 'Ziele markieren', auf der Namensplakette und unter dem Ziel.\n• Zu benutzende Questgegenstände bekommen einen Knopf im Navigator, auch wenn der Gegenstand in der Tasche liegt.",
        fr = "• Nouvelles langues : français, espagnol, italien, portugais et russe (russe sur un client russe).\n• Un monstre qui compte pour deux quêtes affiche maintenant les deux, par ex. « Tuer 4/10 » et « Yeux de murloc · Butin 3/8 », dans la fenêtre de marquage, sur la barre de nom et sous l'objectif.\n• Les objets de quête à utiliser ont un bouton dans le navigateur, même quand l'objet est dans vos sacs.",
        es = "• Nuevos idiomas: francés, español, italiano, portugués y ruso (ruso en clientes rusos).\n• Un enemigo que cuenta para dos misiones ahora muestra ambas, p. ej. «Matar 4/10» y «Ojos de múrloc · Botín 3/8», en la ventana de marcas, en la placa de nombre y bajo el objetivo.\n• Los objetos de misión que hay que usar tienen un botón en el navegador, también si están en tus bolsas.",
        it = "• Nuove lingue: francese, spagnolo, italiano, portoghese e russo (russo sui client russi).\n• Un mostro che conta per due missioni ora mostra entrambe, ad es. \"Uccidere 4/10\" e \"Occhi di murloc · Bottino 3/8\", nella finestra dei segni, sulla targhetta e sotto l'obiettivo.\n• Gli oggetti della missione da usare hanno un pulsante nel navigatore, anche se sono nelle borse.",
        pt = "• Novos idiomas: francês, espanhol, italiano, português e russo (russo em clientes russos).\n• Um monstro que conta para duas missões agora mostra as duas, ex. \"Matar 4/10\" e \"Olhos de murloc · Saque 3/8\", na janela de marcas, na placa de nome e sob o objetivo.\n• Itens de missão a usar ganham um botão no navegador, mesmo quando estão nas bolsas.",
        ru = "• Новые языки: французский, испанский, итальянский, португальский и русский (русский — в русском клиенте).\n• Противник, который нужен для двух заданий, теперь показывает оба, напр. «Убить 4/10» и «Глаза мурлоков · Добыча 3/8», в окне меток, на табличке и под целью.\n• Предметы заданий, которые нужно использовать, получают кнопку в навигаторе, даже если лежат в сумках."},
    {version = "0.2.7",
        en = "• Smooth in cities: route planning in Undercity went from about 93 ms to 10 ms per update, quest log updates from about 330 ms to 30 ms.\n• Fewer background scans for nearby quest givers while standing still.",
        de = "• Flüssig in Städten: Die Routenplanung in Undercity sank von etwa 93 ms auf 10 ms pro Aktualisierung, Questlog-Aktualisierungen von etwa 330 ms auf 30 ms.\n• Weniger Hintergrundsuchen nach Questgebern in der Nähe, wenn du stillstehst."},
    {version = "0.2.6",
        en = "• Fixes the blocked-action message at login: FQN no longer registers the combat log, which newer clients forbid for addons. Loot reminder and respawn estimate now notice kills on nameplates and the target.\n• 'Skip this quest in FQN' is now in the quest menu ('...' or right-click on the quest title).\n• Blocked actions that name FQN are recorded in /fqn problem.",
        de = "• Behebt die Blockiert-Meldung beim Einloggen: FQN meldet sich nicht mehr beim Kampflog an, das neuere Clients Addons verbieten. Plünder-Erinnerung und Respawn-Schätzung erkennen Kills jetzt an Namensplaketten und am Ziel.\n• 'Diese Quest in FQN überspringen' ist jetzt im Questmenü ('...' oder Rechtsklick auf den Questtitel).\n• Blockierte Aktionen, die FQN nennen, stehen in /fqn problem."},
    {version = "0.2.5",
        en = "• Much smoother: route planning is about 300 times faster and quest log updates take about half the time, by remembering Questie lookups that do not change on every kill.\n• /fqn perf shows each step of the planning and of quest log updates.",
        de = "• Deutlich flüssiger: Die Routenplanung ist etwa 300-mal schneller und Questlog-Aktualisierungen brauchen etwa halb so lange, weil Questie-Abfragen gemerkt werden, die sich nicht bei jedem Kill ändern.\n• /fqn perf zeigt jeden Schritt der Planung und der Questlog-Aktualisierung."},
    {version = "0.2.4",
        en = "• Fixes the 'only available to the Blizzard UI' message: FQN no longer sets raid marks by itself; marks come from a click in the Mark targets window or its key bindings.\n• Smoother play: fewer calculations and less memory churn while the navigator is shown.",
        de = "• Behebt die Meldung 'nur für die Blizzard-Oberfläche verfügbar': FQN setzt Zielmarkierungen nicht mehr selbst; markiert wird per Klick im Fenster 'Ziele markieren' oder über dessen Tasten.\n• Flüssigeres Spielen: weniger Berechnungen und weniger Speicherumwälzung bei eingeblendetem Navigator."},
    {version = "0.2.3",
        en = "• Recommendations weigh XP per minute, the way to the turn-in, the next step, follow-ups and nearly finished quests; the tooltip explains why.\n• FQN learns your travel speed, kill pace and preferred kind of quest (/fqn learn).\n• Mark targets: clicks cycle through living quest mobs and mark with /tm; key bindings for the next quest mob and the turn-in NPC.\n• Mobs that count for several quests are shown.",
        de = "• Empfehlungen berücksichtigen EP pro Minute, den Weg zur Abgabe, den nächsten Schritt, Folgequests und fast fertige Quests; der Tooltip erklärt warum.\n• FQN lernt deine Reisegeschwindigkeit, dein Kill-Tempo und deine bevorzugte Questart (/fqn learn).\n• Ziele markieren: Klicks springen durch lebende Questmobs und markieren per /tm; Tasten für den nächsten Questmob und den Abgabe-NPC.\n• Mobs, die für mehrere Quests zählen, werden angezeigt."},
    {version = "0.2.2",
        en = "• Mark targets window: target and mark the mobs (skull) or turn-in NPC (star) of the active quest; real raid marks when you target a quest mob.\n• Quest marks with progress above quest mobs on nameplates, loot reminder, respawn estimate and danger hints.\n• All open objectives visible; quiet navigator in dungeons and raids; group sync on by default.\n• Hearthstone and turn-in hints, bag check, /fqn time, compact arrow bar, quest sounds and per-character profiles.",
        de = "• Fenster 'Ziele markieren': Mobs (Totenkopf) oder Abgabe-NPC (Stern) der aktiven Quest anvisieren und markieren; echte Zielmarkierung beim Anvisieren von Questmobs.\n• Questzeichen mit Fortschritt über Questmobs an den Namensplaketten, Plünder-Erinnerung, Respawn-Schätzung und Gefahrenhinweise.\n• Alle offenen Ziele sichtbar; unauffälliger Navigator in Dungeons und Raids; Gruppensync standardmäßig an.\n• Ruhestein- und Abgabehinweise, Taschen-Check, /fqn time, kompakte Pfeilleiste, Questtöne und Profile je Charakter."},
    {version = "0.2.1",
        en = "• All lists scroll with the mouse wheel; automatic windows open one at a time.\n• /fqn selftest checks the game interfaces; /fqn problem includes recent FQN errors.\n• Share your tour with the group, daily level goal (/fqn goal), optional minimap arrow.\n• Compass icon in the addon list and on the minimap button.",
        de = "• Alle Listen scrollen mit dem Mausrad; automatische Fenster öffnen nacheinander.\n• /fqn selftest prüft die Spielschnittstellen; /fqn problem enthält aktuelle FQN-Fehler.\n• Tour mit der Gruppe teilen, Tagesziel (/fqn goal), optionaler Pfeil am Minimap-Rand.\n• Kompass-Icon in der Addon-Liste und auf dem Minimap-Button."},
    {version = "0.2.0",
        en = "• Setup on first start, Simple/Expert mode and one tool window with an On the road group.\n• /fqn menu and minimap right-click list all commands; quest symbols replace action words; a distance bar shows progress to the target.\n• Route line on the world map, level forecast over several turn-ins and a session recap.\n• Optional group sync (off by default) shares quest progress with your party.",
        de = "• Einrichtung beim ersten Start, Einfach-/Expertenmodus und ein Werkzeugfenster mit der Gruppe Unterwegs.\n• /fqn menu und Rechtsklick auf den Minimap-Button zeigen alle Befehle; Questsymbole ersetzen Aktionswörter; ein Entfernungsbalken zeigt den Weg zum Ziel.\n• Routenlinie auf der Weltkarte, Stufenprognose über mehrere Abgaben und Sitzungsrückblick.\n• Optionaler Gruppenabgleich (standardmäßig aus) teilt Questfortschritt mit deiner Gruppe."},
    {version = "0.1.84",
        en = "• Recognize local Questie spawn neighborhoods and matching enemies you are fighting when their identity is public.\n• Death/ghost navigation prioritizes a stable corpse destination; unknown corpse data never falls back to quests.\n",
        de = "• Lokale Questie-Spawngebiete und passende Kampfgegner erkennen, soweit deren Identität öffentlich verfügbar ist.\n• Tot / als Geist hat ein stabiles Leichnam-Ziel Vorrang; unbekannte Leichnamdaten führen nicht zu Questpfeilen.\n"},
    {version = "0.1.83",
        en = "• Mixed rounds place pickups between objectives and hand-ins, with known coordinate detours and quest-log capacity.\n• Skip one pickup, remind later or hide per character; restore hidden pickups separately and undo unchanged plans.\n• Actual acceptance pauses for a target review before explicit resume.\n" .. "• Hand-ins on the way with explicit detour previews; contextual reminders and tour comparisons.\n• Bag/visited-merchant checks, clearer item actions and expandable chains.\n• Simpler navigation, grouped tools, explicit Details and content-sized panels.\n" .. "• Tour assistant: departure checks, alternatives, optional native group checks, level-up review and explicit tour revisions.\n• Optional timed previews, resettable personal targets, direct action text and difficulty words.\n" .. "• Review area tours directly; pickups must fit the round to earn a strong highlight.\n• One Next action, contextual return advice and a dismissible recap with actual quest XP.\n",
        de = "• Gemischte Runden ordnen Annahmen zwischen Zielen und Abgaben ein; bekannte Umwege und Questplätze zählen mit.\n• Annahme auslassen, später merken oder pro Charakter ausblenden; getrennt wieder aufnehmen und unveränderte Pläne rückgängig machen.\n• Nach tatsächlicher Annahme Ziele prüfen und ausdrücklich fortsetzen.\n" .. "• Abgaben unterwegs mit Umwegvorschau; passende Vormerkungen und Tourvergleiche.\n• Taschen- und Händlerprüfung, klarere Gegenstandsaktionen und aufklappbare Questketten.\n• Einfacher Navigator, gruppierte Werkzeuge, sichtbare Details und Fenster passend zum Inhalt.\n" .. "• Tourhelfer: Abreiseprüfung, Ausweichziele, freiwillige Gruppenprüfung, Aufstiegsübersicht und ausdrückliche Touränderungen.\n• Zeitlich begrenzte Vorschauen, zurücksetzbare eigene Ziele, klare Handlungstexte und Schwierigkeitswörter.\n" .. "• Gebietstouren direkt prüfen; starke Annahmeempfehlungen berücksichtigen die Runde.\n• Ein nächster Schritt, passende Rückkehrhinweise und schließbarer Rückblick mit tatsächlich erhaltenen Quest-EP.\n"},
    {version = "0.1.79",
        en = "• Reviewed outings: pickups, objectives and known hand-ins; explicit start/pause/resume.\n• Compare stable spawn areas; known access lengths influence ranking.\n• Repeatable filters, starter requirements, personal notes, map legend and clearer settings.\n",
        de = "• Geprüfte Ausflüge mit Annahmen, Zielen und bekannten Abgaben; ausdrücklich starten, pausieren und fortsetzen.\n• Stabile Spawngebiete vergleichen; bekannte Zugangswege zählen bei der Bewertung.\n• Wiederholungsfilter, Annahmevoraussetzungen, persönliche Notizen, Kartenlegende und klarere Einstellungen.\n"},
}
Notes.shown = 3

function Notes.Initialize(settings, version, existing)
    settings.showUpdateNotes = settings.showUpdateNotes ~= false
    local previous = settings.lastSeenVersion
    local pending = existing and previous ~= version and settings.showUpdateNotes
    if not existing or not settings.showUpdateNotes then settings.lastSeenVersion = version end
    return pending and version or nil
end

function Notes.Text(version, language)
    language = language or addon.L.LanguageCode
    local parts = {"Forever Quest Navigator " .. tostring(version or "")}
    for index = 1, math.min(Notes.shown, #Notes.history) do
        local entry = Notes.history[index]
        parts[#parts + 1] = entry.version .. "\n" .. (entry[language] or entry.en)
    end
    return table.concat(parts, "\n\n")
end
