local fs = require("fs")
local json = require("json")
local logger = require("logger")
local millennium = require("millennium")
local utils = require("utils")

local settings = {}

local DEFAULT_API_LIST = {
    {
        name = "Morrenus",
        url = "https://manifest.morrenus.xyz/api/v1/manifest/<appid>",
        api_key = "",
        enabled = true
    }
}

local function trim(value)
    if type(value) ~= "string" then
        return ""
    end

    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function decode_settings(content)
    if type(content) ~= "string" or content == "" then
        return nil
    end

    local ok, data = pcall(json.decode, content)
    if ok and type(data) == "table" then
        return data
    end

    return nil
end

local function load_legacy_settings()
    local backend_path = utils.get_backend_path()
    if backend_path then
        local legacy_path = fs.join(backend_path, "settings.json")
        local content = utils.read_file(legacy_path)
        local data = decode_settings(content)
        if data then
            return data
        end
    end

    return nil
end

local function load_default_settings()
    local ok, content = pcall(millennium.assets.read, "resources/settings.default.json")
    if ok then
        local data = decode_settings(content)
        if data then
            return data
        end
    end

    return { api_list = DEFAULT_API_LIST, accela_location = "" }
end

local function normalize_api_list(value)
    local result = {}
    if type(value) ~= "table" then
        return result
    end

    for _, api in ipairs(value) do
        if type(api) == "table" then
            local name = trim(api.name)
            local url = trim(api.url)
            local api_key = trim(api.api_key)

            if name ~= "" and url:match("^https?://") then
                table.insert(result, {
                    name = name,
                    url = url,
                    api_key = api_key,
                    enabled = api.enabled ~= false
                })
            end
        end
    end

    return result
end

function settings.load()
    local api_list = millennium.config.get("api_list")
    local accela_location = millennium.config.get("accela_location")

    if type(api_list) ~= "table" then
        local legacy = load_legacy_settings()
        if legacy and type(legacy.api_list) == "table" then
            api_list = normalize_api_list(legacy.api_list)
            accela_location = trim(legacy.accela_location)
            logger:info("Cyberia imported existing backend/settings.json configuration")
        else
            local defaults = load_default_settings()
            api_list = normalize_api_list(defaults.api_list)
            accela_location = trim(defaults.accela_location)
        end

        millennium.config.set("api_list", api_list)
    end

    if type(accela_location) ~= "string" then
        accela_location = ""
    end
    millennium.config.set("accela_location", accela_location)

    return {
        api_list = normalize_api_list(api_list),
        accela_location = accela_location
    }
end

function settings.get()
    local api_list = millennium.config.get("api_list")
    local accela_location = millennium.config.get("accela_location")

    if type(api_list) ~= "table" then
        return settings.load()
    end

    return {
        api_list = normalize_api_list(api_list),
        accela_location = type(accela_location) == "string" and accela_location or ""
    }
end

function settings.save_json(settings_json)
    if type(settings_json) ~= "string" then
        return json.encode({ success = false, error = "Invalid settings payload" })
    end

    local ok, data = pcall(json.decode, settings_json)
    if not ok or type(data) ~= "table" then
        return json.encode({ success = false, error = "Invalid settings JSON" })
    end

    local api_list = normalize_api_list(data.api_list)
    local accela_location = trim(data.accela_location)

    millennium.config.set("api_list", api_list)
    millennium.config.set("accela_location", accela_location)

    return json.encode({ success = true })
end

function settings.to_json()
    return json.encode({
        success = true,
        settings = settings.get()
    })
end

return settings
