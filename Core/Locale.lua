local _, addon = ...
-- English and German live in Locales/enUS.lua and Locales/deDE.lua (loaded before this file).
local english = addon.BaseTexts.enUS
local german = setmetatable(addon.BaseTexts.deDE, { __index = english })

addon.L = {}

-- Language tables: English is the base; every other language falls back to it per text.
-- Further languages live in Locales/<code>.lua and register themselves.
local tables = {enUS = english, deDE = german}
-- Language names in their own language, in menu order.
addon.Languages = {{code = "deDE", name = "Deutsch"}, {code = "enUS", name = "English"}}
-- Client locales that share a translation.
local aliases = {enGB = "enUS", esMX = "esES", ptPT = "ptBR"}
-- Languages whose letters only the matching client's fonts can draw (Cyrillic).
local clientOnly = {ruRU = true}

local function Client() return GetLocale and GetLocale() or "enUS" end

-- Can this language be chosen on this client? (Russian needs a Russian client for its fonts.)
function addon.LanguageAvailable(code)
    if not tables[code] then return false end
    return not clientOnly[code] or (aliases[Client()] or Client()) == code
end

function addon.SetLanguage(language)
    addon.languageSetting = language
    if not (language and addon.LanguageAvailable(language)) then
        local client = Client()
        language = aliases[client] or client
    end
    setmetatable(addon.L, { __index = tables[language] or english })
end

-- Called by Locales/<code>.lua.
function addon.RegisterLocale(code, name, texts)
    tables[code] = setmetatable(texts, { __index = english })
    addon.Languages[#addon.Languages + 1] = {code = code, name = name}
    addon.SetLanguage(addon.languageSetting)
end

addon.SetLanguage()
