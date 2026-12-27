-- global variables
LastTime = nil
ProjectName = "Untitled"
PluginVer = "2.3.0"
Sprite = nil
SpriteListener = nil
WindowsHelper = nil
CliWarned = false

-- initialization
AsepriteVer = app.version

-- types
--
---@class Heartbeat
---@field entity string
---@field time number
---@field project string|nil
---@field branch string|nil
---@field is_write boolean|nil
---@field lineno integer|nil
---@field cursorpos integer|nil
---@field lines_in_file integer|nil
---@field plugin string|nil

local function newHeartbeat(opts)
    return {
        entity = opts.entity,
        time = opts.time,
        project = opts.project,
        branch = opts.branch,
        is_write = opts.is_write,
        lineno = opts.lineno,
        cursorpos = opts.cursorpos,
        lines_in_file = opts.lines_in_file,
        plugin = opts.plugin,
    }
end

-- utils
local function getUserDirPath()
    if app.os then
        if app.os.name == "Windows" then
            return os.getenv("USERPROFILE")
        else
            return os.getenv("HOME")
        end
    else
        -- weird but can happen on some strange linux builds
        return os.getenv("HOME")
    end
end

local function fileExists(name)
    local f = io.open(name, "rb")
    return f ~= nil and io.close(f)
end

local function quoteArg(arg)
    arg = tostring(arg)
    if app.os and app.os.name == "Windows" then
        return '"' .. arg:gsub('["\r\n]', "") .. '"'
    end
    -- single quotes stop the shell from expanding anything & executing malicious code
    return "'" .. arg:gsub("'", "'\\''") .. "'"
end
-- end utils

-- windows specific utils
local function windowsStartHelper(wakatimeCliPath)
    if WindowsHelper ~= nil then
        return
    end

    local scriptPath = debug.getinfo(1, "S").source:sub(2)
    local scriptDir = scriptPath:match("(.+[\\/])")
    local helperPath = scriptDir .. "windows-helper.ps1"

    if not fileExists(helperPath) then
        app.alert("wakatime: Windows helper script not found: " .. helperPath)
        return
    end

    local cmd = string.format(
        'powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%s" "%s"',
        helperPath,
        wakatimeCliPath
    )

    local handle = io.popen(cmd, "w")

    if handle == nil then
        app.alert("wakatime: Failed to start the windows helper")
        return
    end

    WindowsHelper = handle
end

local function windowsStopHelperAfterProblem()
    app.alert("wakatime: The Windows helper appears to have encountered an error. Attempting to restart it...")

    local ok, exitType, exitCode = WindowsHelper:close()
    if not ok then
        app.alert(
            string.format(
                "wakatime: Failed to close the Windows helper (error: %s, code: %s).",
                tostring(exitType),
                tostring(exitCode)
            )
        )
    end

    WindowsHelper = nil
end

local function windowsTransmitArguments(wakatimeCliPath, arguments)
    windowsStartHelper(wakatimeCliPath)
    if WindowsHelper == nil then
        return
    end

    local ok, err, code = WindowsHelper:write(string.format("%s\n", arguments))
    if not ok then
        app.alert(
            string.format(
                "wakatime: Failed to send data to the Windows helper (error: %s, code: %s).",
                tostring(err),
                tostring(code)
            )
        )
        windowsStopHelperAfterProblem()
        return
    end

    local flushed, flushErr, flushCode = WindowsHelper:flush()
    if not flushed then
        app.alert(
            string.format(
                "wakatime: Failed to flush data to the Windows helper (error: %s, code: %s).",
                tostring(flushErr),
                tostring(flushCode)
            )
        )
        windowsStopHelperAfterProblem()
    end
end
-- end windows specific utils

local function isSpriteValid()
    return Sprite ~= nil and app.sprite ~= nil and Sprite == app.sprite
end

local function getWakatimeCliPath()
    -- wakatime-cli is in the .wakatime folder in the user's home directory, and has a wakatime-cli-* pattern
    -- hackatime-cli is also in said folder, but has a hackatime-cli-* pattern

    local userDir = getUserDirPath()
    local wakatimeDir = userDir .. app.fs.pathSeparator .. ".wakatime"
    local files = app.fs.listFiles(wakatimeDir)

    local hackatimeCliPath = nil
    local wakatimeCliPath = nil

    for _, file in ipairs(files) do
        if not file:match("%.zip$") then
            if file:match("^hackatime%-cli") then
                hackatimeCliPath = hackatimeCliPath or (wakatimeDir .. app.fs.pathSeparator .. file)
            elseif file:match("^wakatime%-cli") then
                wakatimeCliPath = wakatimeCliPath or (wakatimeDir .. app.fs.pathSeparator .. file)
            end
        end
    end

    -- prefer hackatime-cli if it is installed
    if hackatimeCliPath ~= nil then
        return hackatimeCliPath
    end
    return wakatimeCliPath
end

local function updateSprite(bypass_timer, is_write)
    if isSpriteValid() and (not LastTime or LastTime < os.time() - 120 or bypass_timer) then
        -- unsaved sprites have a placeholder name like "Sprite-0001", so check that the file exists
        if not app.fs.isFile(Sprite.filename) then
            return
        end

        -- create the heartbeat
        local heartbeat = newHeartbeat({
            entity = Sprite.filename,
            time = os.time(),
            project = ProjectName,
            lineno = GetCurrentLine(),
            cursorpos = GetCursorPos(),
            lines_in_file = GetSpriteHeight(),
            plugin = string.format(
                "Aseprite/%s (%s-none-none) aseprite-wakatime/%s",
                AsepriteVer.major .. "." .. AsepriteVer.minor,
                (app.os and app.os.name) or "Unknown",
                PluginVer
            ),
            is_write = is_write or false,
        })

        -- send the heartbeat
        SendHeartbeat(heartbeat)
        if not bypass_timer then
            LastTime = os.time()
        end
    end
end

function SendHeartbeat(heartbeat)
    local wakatimeCliPath = getWakatimeCliPath()
    if not wakatimeCliPath then
        -- only warn once per session
        if not CliWarned then
            CliWarned = true
            app.alert("Wakatime CLI not found. Please ensure it is installed in the .wakatime folder.")
        end
        return
    end

    local arguments = string.format(
        '--language Aseprite --category designing --plugin %s --time %d --project %s --lineno %d --lines-in-file %d --entity %s',
        quoteArg(heartbeat.plugin),
        heartbeat.time,
        quoteArg(heartbeat.project),
        heartbeat.lineno,
        heartbeat.lines_in_file,
        quoteArg(heartbeat.entity)
    )
    if heartbeat.is_write then
        arguments = arguments .. " --write"
    end

    if app.os and app.os.name == "Windows" then
        windowsTransmitArguments(wakatimeCliPath, arguments)
    else
        local cmd = string.format("%s %s", quoteArg(wakatimeCliPath), arguments)
        os.execute(cmd .. " &")
    end
end

local function registerSprite()
    -- if the sprite changed, or we didn't have one
    if app.sprite ~= Sprite then
        -- remove old listener first
        if SpriteListener and Sprite then
            -- accessing a closed sprite throws an error, and its listeners are already gone
            pcall(function()
                Sprite.events:off(SpriteListener)
            end)
        end
        SpriteListener = nil

        -- update current sprite
        Sprite = app.sprite

        if Sprite then
            -- send heartbeat for new sprite
            updateSprite(true, false)

            -- register listener for any changes
            SpriteListener = Sprite.events:on("change", function()
                -- bypass timer to send heartbeat immediately
                updateSprite(false, false)
            end)
        end
    end
end

function CurrentFile()
    if isSpriteValid() then
        return Sprite.filename or "Untitled"
    else
        return "No File"
    end
end

function GetSpriteHeight()
    if isSpriteValid() then
        return Sprite.height
    else
        return 0
    end
end

function GetCursorPos()
    local cel = app.cel
    if cel == nil then
        return 0
    else
        return cel.position.x
    end
end

function GetCurrentLine()
    local cel = app.cel
    if cel == nil then
        return 0
    else
        return cel.position.y
    end
end

function SetProjectName(plugin)
    local dlg = Dialog({
        title = "Set Project Name",
    })
    if not dlg then
        app.alert("Failed to create dialog.")
        return
    end
    dlg:entry({
        id = "projectName",
        label = "Wakatime project name",
        text = ProjectName,
    })
    dlg:button({
        id = "ok",
        text = "OK",
        onclick = function()
            local newName = dlg.data.projectName
            if newName ~= "" then
                ProjectName = newName
                if plugin then
                    plugin.preferences.projectName = ProjectName
                end
                dlg:close()
            else
                app.alert("Project name cannot be empty.")
            end
        end,
    })
    dlg:button({
        id = "cancel",
        text = "Cancel",
        onclick = function()
            dlg:close()
        end,
    })
    dlg:show({ wait = true })
end

function init(plugin)
    AsepriteVer = app.version

    plugin:newCommand({
        id = "setProjectName",
        title = "Set wakatime project name",
        group = "palette_generation",
        onclick = function()
            SetProjectName(plugin)
        end,
    })

    if plugin.preferences.projectName and plugin.preferences.projectName ~= "" then
        ProjectName = plugin.preferences.projectName
    else
        ProjectName = "Untitled"
        plugin.preferences.projectName = ProjectName
    end

    if ProjectName == "Untitled" then
        app.alert(
            "Don't forget to set your project name for accurate tracking. "
            .. "Access it via the burger menu -> Set wakatime project name."
        )
    end

    registerSprite()

    -- Send Heartbeat on save
    app.events:on("aftercommand", function(ev)
        if ev.name == "SaveFile" or ev.name == "SaveFileAs" then
            local spr = app.sprite
            -- isModified is still true if the user cancelled the Save As dialog
            if spr and spr.filename ~= "" and not spr.isModified then
                updateSprite(true, true)
            end
        end
    end)

    local timer = Timer({
        interval = 2.0,
        ontick = function()
            registerSprite()
        end,
    })
    timer:start()
end

return {
    init = init,
}
