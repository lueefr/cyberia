local logger = require("logger")
local millennium = require("millennium")
local settings = require("settings")

require("rpc_functions")

local function on_load()
    settings.load()
    logger:info("Cyberia loaded with Millennium " .. millennium.version())
    millennium.ready()
end

local function on_unload()
    logger:info("Cyberia unloaded")
end

return {
    on_load = on_load,
    on_unload = on_unload
}
