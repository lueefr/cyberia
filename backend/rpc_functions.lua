local json = require("json")
local logger = require("logger")
local millennium = require("millennium")
local settings = require("settings")
local downloads = require("downloads")
local utils = require("utils")

---@ffi
---@return string
function getSettings()
    return settings.to_json()
end

---@ffi
---@param settingsJson string
---@return string
function saveSettings(settingsJson)
    return settings.save_json(settingsJson)
end

---@ffi
---@param appid number
---@return string
function startAddViaCyberia(appid)
    return downloads.start_add(appid)
end

---@ffi
---@param appid number
---@return string
function getAddViaCyberiaStatus(appid)
    return downloads.get_status(appid)
end

---@ffi
---@param appid number
---@return string
function cancelAddViaCyberia(appid)
    return downloads.cancel(appid)
end

---@ffi
---@param message string
---@return string
function log(message)
    logger:info("[WebView] " .. tostring(message))
    return json.encode({ success = true })
end

---@ffi
---@return string
function getFontBase64()
    local ok, font = pcall(millennium.assets.read, "resources/fonts/TrixieCyrG.ttf")
    if not ok or type(font) ~= "string" then
        logger:warn("Could not load the Cyberia font resource")
        return ""
    end

    return utils.base64_encode(font)
end

logger:info("Cyberia RPC functions registered")
