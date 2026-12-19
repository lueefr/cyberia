local fs = require("fs")
local json = require("json")
local logger = require("logger")
local settings = require("settings")
local utils = require("utils")

local downloads = {}
local states = {}
local is_windows = package.config:sub(1, 1) == "\\"

local function trim(value)
    if type(value) ~= "string" then
        return ""
    end

    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function shell_quote(value)
    return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function powershell_quote(value)
    return "'" .. tostring(value):gsub("'", "''") .. "'"
end

local function read_file(path)
    if not path then
        return nil
    end

    local content = utils.read_file(path)
    return content
end

local function write_file(path, content)
    local ok, err = utils.write_file(path, content)
    if not ok then
        logger:error("Cyberia could not write " .. path .. ": " .. tostring(err))
        return false
    end

    return true
end

local function remove_file(path)
    if path and fs.exists(path) then
        pcall(fs.remove, path)
    end
end

local function cache_directory()
    if is_windows then
        local base = utils.getenv("LOCALAPPDATA") or utils.getenv("TEMP") or "."
        return fs.join(base, "Cyberia", "cache")
    end

    local base = utils.getenv("XDG_CACHE_HOME")
    if not base or base == "" then
        base = fs.join(utils.getenv("HOME") or ".", ".cache")
    end

    return fs.join(base, "cyberia")
end

local function create_paths(appid)
    local root = cache_directory()
    local ok, err = fs.create_directories(root)
    if not ok then
        return nil, "Could not create cache directory: " .. tostring(err)
    end

    local prefix = fs.join(root, "cyberia-" .. tostring(appid))
    return {
        prefix = prefix,
        archive = prefix .. ".zip",
        download_script = prefix .. (is_windows and "-download.ps1" or "-download.sh"),
        download_progress = prefix .. "-download.progress",
        download_http = prefix .. "-download.http",
        download_exit = prefix .. "-download.exit",
        download_pid = prefix .. "-download.pid",
        install_script = prefix .. (is_windows and "-install.ps1" or "-install.sh"),
        install_stdout = prefix .. "-install.stdout",
        install_stderr = prefix .. "-install.stderr",
        install_exit = prefix .. "-install.exit",
        install_pid = prefix .. "-install.pid"
    }
end

local function run_detached(script_path)
    local command

    if is_windows then
        command = 'cmd.exe /C start "" /B powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' ..
            script_path .. '"'
    else
        command = "nohup sh " .. shell_quote(script_path) .. " >/dev/null 2>&1 </dev/null &"
    end

    local output, exit_code = utils.exec(command)
    if exit_code ~= nil and tonumber(exit_code) ~= 0 then
        return false, "Could not start worker: " .. tostring(output or exit_code)
    end

    return true
end

local function download_script(paths, url, api_key)
    if is_windows then
        local lines = {
            "$ErrorActionPreference = 'Continue'",
            "[System.IO.File]::WriteAllText(" .. powershell_quote(paths.download_pid) .. ", [string]$PID)",
            "& curl.exe --location --silent --show-error --progress-bar --proto '=http,https' --proto-redir '=http,https' --connect-timeout 15 --output " ..
                powershell_quote(paths.archive) .. " --write-out '%{http_code}' --user-agent 'cyberia-v2' " ..
                (api_key ~= "" and ("--header " .. powershell_quote("Authorization: Bearer " .. api_key) .. " ") or "") ..
                powershell_quote(url) .. " 1> " .. powershell_quote(paths.download_http) ..
                " 2> " .. powershell_quote(paths.download_progress),
            "$exitCode = $LASTEXITCODE",
            "if ($null -eq $exitCode) { $exitCode = 1 }",
            "[System.IO.File]::WriteAllText(" .. powershell_quote(paths.download_exit) .. ", [string]$exitCode)"
        }

        return table.concat(lines, "\r\n")
    end

    local command = "curl --location --silent --show-error --progress-bar --proto '=http,https' " ..
        "--proto-redir '=http,https' --connect-timeout 15 --output " .. shell_quote(paths.archive) ..
        " --write-out '%{http_code}' --user-agent 'cyberia-v2' " ..
        (api_key ~= "" and ("--header " .. shell_quote("Authorization: Bearer " .. api_key) .. " ") or "") ..
        shell_quote(url)

    local lines = {
        "#!/bin/sh",
        command .. " > " .. shell_quote(paths.download_http) .. " 2> " .. shell_quote(paths.download_progress) .. " &",
        "child=$!",
        "printf '%s' \"$child\" > " .. shell_quote(paths.download_pid),
        "wait \"$child\"",
        "result=$?",
        "printf '%s' \"$result\" > " .. shell_quote(paths.download_exit)
    }

    return table.concat(lines, "\n")
end

local function install_script(paths, executable)
    if is_windows then
        local lines = {
            "$ErrorActionPreference = 'Continue'",
            "[System.IO.File]::WriteAllText(" .. powershell_quote(paths.install_pid) .. ", [string]$PID)",
            "try {",
            "  & " .. powershell_quote(executable) .. " " .. powershell_quote(paths.archive) ..
                " 1> " .. powershell_quote(paths.install_stdout) .. " 2> " .. powershell_quote(paths.install_stderr),
            "  $exitCode = $LASTEXITCODE",
            "  if ($null -eq $exitCode) { $exitCode = 0 }",
            "} catch {",
            "  [System.IO.File]::WriteAllText(" .. powershell_quote(paths.install_stderr) .. ", [string]$_)",
            "  $exitCode = 1",
            "}",
            "[System.IO.File]::WriteAllText(" .. powershell_quote(paths.install_exit) .. ", [string]$exitCode)"
        }

        return table.concat(lines, "\r\n")
    end

    local invocation
    if executable:match("%.sh$") then
        invocation = "sh " .. shell_quote(executable) .. " " .. shell_quote(paths.archive)
    else
        invocation = shell_quote(executable) .. " " .. shell_quote(paths.archive)
    end

    local lines = {
        "#!/bin/sh",
        invocation .. " > " .. shell_quote(paths.install_stdout) .. " 2> " .. shell_quote(paths.install_stderr) .. " &",
        "child=$!",
        "printf '%s' \"$child\" > " .. shell_quote(paths.install_pid),
        "wait \"$child\"",
        "result=$?",
        "printf '%s' \"$result\" > " .. shell_quote(paths.install_exit)
    }

    return table.concat(lines, "\n")
end

local function launch_worker(script_path, script_content)
    if not write_file(script_path, script_content) then
        return false, "Could not create the download worker"
    end

    return run_detached(script_path)
end

local function read_pid(path)
    local pid = tonumber(trim(read_file(path) or ""))
    if pid and pid > 0 then
        return math.floor(pid)
    end

    return nil
end

local function stop_worker(pid_path)
    local pid = read_pid(pid_path)
    if not pid then
        return
    end

    if is_windows then
        utils.exec("taskkill /PID " .. tostring(pid) .. " /T /F >NUL 2>&1")
    else
        utils.exec("kill -TERM " .. tostring(pid) .. " >/dev/null 2>&1")
    end
end

local function read_percent(path)
    local content = read_file(path) or ""
    local percent

    for value in content:gmatch("([%d%.]+)%%") do
        local parsed = tonumber(value)
        if parsed then
            percent = parsed
        end
    end

    return percent and math.max(0, math.min(100, math.floor(percent))) or 0
end

local function valid_zip(path)
    local file = io.open(path, "rb")
    if not file then
        return false
    end

    local magic = file:read(4) or ""
    file:close()

    return magic == "PK\003\004" or magic == "PK\005\006" or magic == "PK\007\008"
end

local function fail_state(state, message)
    state.status = "failed"
    state.success = false
    state.error = tostring(message or "Unknown error")
    remove_file(state._paths.archive)
    logger:error("Cyberia app " .. tostring(state.appid) .. " failed: " .. state.error)
end

local function find_accela()
    local configured = trim(settings.get().accela_location)
    if configured ~= "" and fs.exists(configured) then
        return configured
    end

    if is_windows then
        local appdata = utils.getenv("APPDATA") or ""
        local localappdata = utils.getenv("LOCALAPPDATA") or ""
        local program_files = utils.getenv("PROGRAMFILES") or ""
        local program_files_x86 = utils.getenv("PROGRAMFILES(X86)") or ""
        local home = utils.getenv("USERPROFILE") or ""

        local candidates = {
            fs.join(appdata, "ACCELA", "ACCELA.exe"),
            fs.join(localappdata, "ACCELA", "ACCELA.exe"),
            fs.join(program_files, "ACCELA", "ACCELA.exe"),
            fs.join(program_files_x86, "ACCELA", "ACCELA.exe"),
            fs.join(home, "Desktop", "ACCELA.exe"),
            fs.join(home, "Documents", "ACCELA.exe")
        }

        for _, path in ipairs(candidates) do
            if path ~= "" and fs.exists(path) then
                return path
            end
        end

        local output = utils.exec("where ACCELA.exe")
        local found = trim((output or ""):match("([^\r\n]+)") or "")
        if found ~= "" and fs.exists(found) then
            return found
        end
    else
        local home = utils.getenv("HOME") or "."
        local root = fs.join(home, ".local", "share", "ACCELA")
        local candidates = {
            fs.join(root, "run.sh"),
            fs.join(root, "ACCELA")
        }

        for _, path in ipairs(candidates) do
            if fs.exists(path) then
                return path
            end
        end

        local output = utils.exec("command -v ACCELA")
        local found = trim((output or ""):match("([^\r\n]+)") or "")
        if found ~= "" and fs.exists(found) then
            return found
        end
    end

    return nil
end

local function start_install(state)
    local executable = find_accela()
    if not executable then
        fail_state(state, "ACCELA was not found. Set its executable path in Cyberia Settings.")
        return false
    end

    state.status = "installing"
    state.bytesRead = 100
    state.totalBytes = 100
    state._install_executable = executable

    local paths = state._paths
    remove_file(paths.install_exit)
    remove_file(paths.install_pid)
    remove_file(paths.install_stdout)
    remove_file(paths.install_stderr)

    local ok, err = launch_worker(paths.install_script, install_script(paths, executable))
    if not ok then
        fail_state(state, err)
        return false
    end

    logger:info("Cyberia started ACCELA for app " .. tostring(state.appid))
    return true
end

local function start_next_api(state)
    local apis = state._api_list or {}

    for index = (state._api_index or 0) + 1, #apis do
        local api = apis[index]
        if type(api) == "table" and api.enabled ~= false then
            local name = trim(api.name)
            local template = trim(api.url)
            if name ~= "" and template:match("^https?://") then
                local url = template:gsub("<appid>", tostring(state.appid))
                local api_key = trim(api.api_key)

                state._api_index = index
                state.currentApi = name
                state.status = "checking"
                state.bytesRead = 0
                state.totalBytes = 100
                state.error = nil

                local paths = state._paths
                remove_file(paths.download_exit)
                remove_file(paths.download_http)
                remove_file(paths.download_progress)
                remove_file(paths.download_pid)
                remove_file(paths.archive)

                local ok, err = launch_worker(
                    paths.download_script,
                    download_script(paths, url, api_key)
                )

                if ok then
                    state.status = "downloading"
                    logger:info("Cyberia trying API '" .. name .. "' for app " .. tostring(state.appid))
                    return true
                end

                logger:warn("Cyberia could not start API '" .. name .. "': " .. tostring(err))
            end
        end
    end

    fail_state(state, "The game was not available from any enabled API.")
    return false
end

local function poll_download(state)
    local paths = state._paths
    state.bytesRead = read_percent(paths.download_progress)
    state.totalBytes = 100

    local exit_content = read_file(paths.download_exit)
    if not exit_content then
        return
    end

    local exit_code = tonumber(trim(exit_content)) or 1
    local http_content = read_file(paths.download_http) or ""
    local http_code = http_content:match("(%d%d%d)")

    if state.cancelRequested then
        remove_file(paths.archive)
        state.status = "cancelled"
        state.success = false
        return
    end

    if exit_code ~= 0 or http_code ~= "200" then
        logger:warn(
            "Cyberia API '" .. tostring(state.currentApi) .. "' returned HTTP " ..
            tostring(http_code or "unknown") .. " (curl " .. tostring(exit_code) .. ")"
        )
        remove_file(paths.archive)
        start_next_api(state)
        return
    end

    state.status = "processing"
    if not valid_zip(paths.archive) then
        logger:warn("Cyberia API '" .. tostring(state.currentApi) .. "' did not return a ZIP archive")
        remove_file(paths.archive)
        start_next_api(state)
        return
    end

    start_install(state)
end

local function poll_install(state)
    local exit_content = read_file(state._paths.install_exit)
    if not exit_content then
        return
    end

    local exit_code = tonumber(trim(exit_content)) or 1
    if exit_code == 0 then
        state.status = "done"
        state.success = true
        state.api = state.currentApi
        state.bytesRead = 100
        state.totalBytes = 100
        remove_file(state._paths.archive)
        logger:info("Cyberia installed app " .. tostring(state.appid) .. " using API '" .. tostring(state.api) .. "'")
        return
    end

    local detail = trim(read_file(state._paths.install_stderr) or "")
    if detail == "" then
        detail = "ACCELA exited with code " .. tostring(exit_code)
    end

    fail_state(state, "ACCELA installation failed: " .. detail)
end

local function public_state(state)
    local result = {}
    for key, value in pairs(state) do
        if key:sub(1, 1) ~= "_" and type(value) ~= "table" then
            result[key] = value
        end
    end

    return result
end

function downloads.start_add(appid)
    appid = tonumber(appid)
    if not appid or appid < 1 or appid % 1 ~= 0 then
        return json.encode({ success = false, error = "Invalid app ID" })
    end

    local existing = states[appid]
    if existing and (
        existing.status == "queued" or
        existing.status == "checking" or
        existing.status == "downloading" or
        existing.status == "processing" or
        existing.status == "installing"
    ) then
        return json.encode({ success = true, alreadyRunning = true })
    end

    local paths, path_error = create_paths(appid)
    if not paths then
        return json.encode({ success = false, error = path_error })
    end

    local current_settings = settings.get()
    local state = {
        appid = appid,
        status = "queued",
        success = false,
        currentApi = nil,
        bytesRead = 0,
        totalBytes = 100,
        _paths = paths,
        _api_list = current_settings.api_list,
        _api_index = 0,
        cancelRequested = false
    }

    states[appid] = state
    start_next_api(state)

    if state.status == "failed" then
        return json.encode({ success = false, error = state.error })
    end

    return json.encode({ success = true })
end

function downloads.get_status(appid)
    appid = tonumber(appid)
    if not appid or appid < 1 or appid % 1 ~= 0 then
        return json.encode({ success = false, error = "Invalid app ID" })
    end

    local state = states[appid]
    if not state then
        return json.encode({ success = true, state = {} })
    end

    if state.cancelRequested then
        remove_file(state._paths.archive)
        state.status = "cancelled"
    elseif state.status == "downloading" then
        poll_download(state)
    elseif state.status == "installing" then
        poll_install(state)
    end

    return json.encode({
        success = true,
        state = public_state(state)
    })
end

function downloads.cancel(appid)
    appid = tonumber(appid)
    if not appid or appid < 1 or appid % 1 ~= 0 then
        return json.encode({ success = false, error = "Invalid app ID" })
    end

    local state = states[appid]
    if not state or state.status == "done" or state.status == "failed" or state.status == "cancelled" then
        return json.encode({ success = true, message = "Nothing to cancel" })
    end

    state.cancelRequested = true
    if state.status == "installing" then
        stop_worker(state._paths.install_pid)
    else
        stop_worker(state._paths.download_pid)
    end

    state.status = "cancelled"
    state.success = false
    remove_file(state._paths.archive)
    logger:info("Cyberia cancellation requested for app " .. tostring(appid))

    return json.encode({ success = true })
end

return downloads
