--[[
    NEXUS UTILITY | EMOTES + SILENT AIM (HK) + ESP
    Rebuilt from the supplied Delta Quick and Nexus Utility sources.
    Nexus/Rayfield is the only main menu. The old chess features and
    Silent Aim V3 / HBSS target-part sizing module are not included.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TextChatService = game:GetService("TextChatService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local GENV = (getgenv and getgenv()) or _G

local PRESETS = {"wave", "cheer", "laugh", "dance", "dance2", "dance3", "point"}
local Bindings, KeyOwners = {}, {}
local AvatarEmotes, Entries = {}, {}
local MobileSelected, MobileButtons, MobilePositions = {}, {}, {}
local MobileButtonSize = 46
local MobileLocked = false
local DragState, LastDragged = nil, {}
local BindingTarget = nil
local CurrentFilter = "ALL"
local SearchQuery = ""
local SelectedEmote = "wave"
local EmoteDropdown, EmoteStatusControl, DFX_HKStatusControl = nil, nil, nil
local nexusLib, nexusWindow, nexusScreen = nil, nil, nil
local connections = {}
local mobileLayer, overlay = nil, nil
local DFX_HKState
local DFX_EspObjects = {}
local DFX_Alive = true
local RuntimeAlive = true

local function track(connection)
    if connection then connections[#connections + 1] = connection end
    return connection
end

local KEY = "NexusUtility_Emote_HK_ESP"
local previous = GENV[KEY]
if type(previous) == "table" and type(previous.teardown) == "function" then
    pcall(previous.teardown)
end
local handle = {}
GENV[KEY] = handle

local function teardown()
    if not RuntimeAlive then return end
    RuntimeAlive = false
    DFX_Alive = false
    if DFX_HKState then
        DFX_HKState.Enabled = false
        DFX_HKState.CurrentPlayer = nil
        DFX_HKState.CurrentPart = nil
    end
    for i = #connections, 1, -1 do
        pcall(function() connections[i]:Disconnect() end)
    end
    table.clear(connections)
    for plr, data in pairs(DFX_EspObjects or {}) do
        pcall(function() if data.Highlight then data.Highlight:Destroy() end end)
        pcall(function() if data.Holder then data.Holder:Destroy() end end)
        DFX_EspObjects[plr] = nil
    end
    if mobileLayer and mobileLayer.Parent then pcall(function() mobileLayer:Destroy() end) end
    if overlay and overlay.Parent then pcall(function() overlay:Destroy() end) end
    if nexusWindow then pcall(function() if not nexusWindow.unloaded then nexusWindow:Unload() end end) end
    if nexusScreen and nexusScreen.Parent then pcall(function() nexusScreen:Destroy() end) end
    if GENV[KEY] == handle then GENV[KEY] = nil end
end
handle.teardown = teardown

local function notify(title, content, duration)
    if nexusLib and type(nexusLib.Notify) == "function" then
        pcall(function()
            nexusLib:Notify({title = title or "Nexus Utility", content = content or "", duration = duration or 3})
        end)
    end
end

local function setControlText(control, value)
    if not control then return end
    local ok = pcall(function()
        if type(control.Set) == "function" then control:Set(value)
        elseif type(control.SetText) == "function" then control:SetText(value) end
    end)
    if not ok then
        pcall(function() control:Set({text = value}) end)
    end
end

local function make(tab, kind, config)
    if not tab then return nil end
    local ok, control = pcall(function()
        return tab["Create" .. kind](tab, config)
    end)
    if not ok then
        warn("[Nexus Utility] Could not create " .. tostring(kind) .. ": " .. tostring(control))
        return nil
    end
    return control
end

local function first(value)
    if type(value) == "table" then return value[1] end
    return value
end

local function getHumanoid()
    local character = LocalPlayer.Character
    if not character then return nil end
    return character:FindFirstChildOfClass("Humanoid")
end

local function sendEmoteCommand(name)
    local message = "/e " .. name
    local channels = TextChatService:FindFirstChild("TextChannels")
    if channels then
        local general = channels:FindFirstChild("RBXGeneral")
        if general and general:IsA("TextChannel") then
            local ok = pcall(function() general:SendAsync(message) end)
            if ok then return true end
        end
        for _, channel in ipairs(channels:GetChildren()) do
            if channel:IsA("TextChannel") then
                local ok = pcall(function() channel:SendAsync(message) end)
                if ok then return true end
            end
        end
    end
    local legacy = ReplicatedStorage:FindFirstChild("DefaultChatSystemChatEvents")
    local remote = legacy and legacy:FindFirstChild("SayMessageRequest")
    if remote then
        local ok = pcall(function() remote:FireServer(message, "All") end)
        if ok then return true end
    end
    return false
end

local function playEmote(name, isPreset)
    if type(name) ~= "string" or name == "" then return end
    local humanoid = getHumanoid()
    if not humanoid then
        setControlText(EmoteStatusControl, "Character not ready")
        return
    end
    task.spawn(function()
        local success, result = pcall(function()
            return humanoid:PlayEmoteAsync(name)
        end)
        if success and result then
            setControlText(EmoteStatusControl, "Playing: " .. name)
            return
        end
        if isPreset then
            if sendEmoteCommand(name) then
                setControlText(EmoteStatusControl, "Command sent: " .. name)
            else
                setControlText(EmoteStatusControl, "Chat emotes unavailable")
            end
        else
            setControlText(EmoteStatusControl, "Emote unavailable: " .. name)
        end
    end)
end

local function refreshEmoteData()
    AvatarEmotes = {}
    Entries = {}
    local humanoid = getHumanoid()
    if not humanoid then
        setControlText(EmoteStatusControl, "Character not ready")
        return
    end
    local okDescription, description = pcall(function()
        return humanoid:GetAppliedDescription()
    end)
    if okDescription and description then
        local okEmotes, data = pcall(function() return description:GetEmotes() end)
        if okEmotes and type(data) == "table" then
            for name, ids in pairs(data) do
                if type(name) == "string" and type(ids) == "table" and #ids > 0 then
                    AvatarEmotes[string.lower(name)] = true
                    Entries[#Entries + 1] = {name = name, kind = "AVATAR", preset = false}
                end
            end
        end
    end
    for _, name in ipairs(PRESETS) do
        if not AvatarEmotes[string.lower(name)] then
            Entries[#Entries + 1] = {name = name, kind = "PRESET", preset = true}
        end
    end
    table.sort(Entries, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
    if #Entries > 0 and not table.find((function()
        local names = {}
        for _, entry in ipairs(Entries) do names[#names + 1] = entry.name end
        return names
    end)(), SelectedEmote) then
        SelectedEmote = Entries[1].name
    end
end

local function filteredEmoteNames()
    local result = {}
    local query = string.lower(SearchQuery or "")
    for _, entry in ipairs(Entries) do
        local filterMatch = CurrentFilter == "ALL" or CurrentFilter == entry.kind
        local textMatch = query == "" or string.find(string.lower(entry.name), query, 1, true) ~= nil
        if filterMatch and textMatch then result[#result + 1] = entry.name end
    end
    if #result == 0 then result[1] = "(no matching emotes)" end
    return result
end

local function renderEmoteDropdown()
    if not EmoteDropdown then return end
    local options = filteredEmoteNames()
    if not table.find(options, SelectedEmote) then SelectedEmote = options[1] end
    local ok = pcall(function()
        EmoteDropdown:Refresh(options, true)
    end)
    if ok and type(EmoteDropdown.Set) == "function" then
        pcall(function() EmoteDropdown:Set(SelectedEmote) end)
    end
    setControlText(EmoteStatusControl, "Showing " .. tostring(#Entries) .. " emotes")
end

local function getSelectedEntry()
    for _, entry in ipairs(Entries) do
        if entry.name == SelectedEmote then return entry end
    end
    return nil
end

-- Mobile quick-emote layer: the controls stay available while the Nexus menu is closed.
local function renderMobileButtons()
    if not mobileLayer then return end
    for _, button in pairs(MobileButtons) do pcall(function() button:Destroy() end) end
    MobileButtons = {}
    if not mobileLayer.Enabled then return end
    local selected = {}
    for _, entry in ipairs(Entries) do
        if MobileSelected[entry.name] then selected[#selected + 1] = entry end
    end
    local camera = Workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(400, 800)
    for index, entry in ipairs(selected) do
        local name = entry.name
        local width, height = MobileButtonSize * 2.15, MobileButtonSize
        local button = Instance.new("TextButton")
        button.Name = "Mobile_" .. name
        button.Size = UDim2.fromOffset(width, height)
        local position = MobilePositions[name]
        if not position then
            position = UDim2.fromOffset(math.max(0, viewport.X - width - 12), math.max(8, viewport.Y - 105 - index * (MobileButtonSize + 8)))
            MobilePositions[name] = position
        end
        local x = math.clamp(position.X.Offset, 0, math.max(0, viewport.X - width))
        local y = math.clamp(position.Y.Offset, 0, math.max(0, viewport.Y - height))
        button.Position = UDim2.fromOffset(x, y)
        MobilePositions[name] = button.Position
        button.BackgroundColor3 = Color3.fromRGB(47, 75, 135)
        button.Text = name
        button.TextColor3 = Color3.new(1, 1, 1)
        button.TextSize = math.max(10, height * 0.24)
        button.Font = Enum.Font.GothamBold
        button.TextTruncate = Enum.TextTruncate.AtEnd
        button.ZIndex = 45
        button.Parent = mobileLayer
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 10)
        corner.Parent = button
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(100, 140, 220)
        stroke.Thickness = 1
        stroke.Parent = button
        MobileButtons[name] = button
        button.Activated:Connect(function()
            if LastDragged[name] and os.clock() < LastDragged[name] then return end
            playEmote(name, entry.preset)
        end)
        button.InputBegan:Connect(function(input)
            if MobileLocked then return end
            local inputType = input.UserInputType
            if inputType == Enum.UserInputType.Touch or inputType == Enum.UserInputType.MouseButton1 then
                DragState = {button = button, name = name, start = input.Position, startPos = button.Position, inputType = inputType, moved = false}
            end
        end)
    end
end

local function updateMobileSizes()
    for _, button in pairs(MobileButtons) do
        button.Size = UDim2.fromOffset(MobileButtonSize * 2.15, MobileButtonSize)
        button.TextSize = math.max(10, MobileButtonSize * 0.24)
    end
end

local function createMobileLayer()
    local old = PlayerGui:FindFirstChild("NexusUtilityMobileEmotes")
    if old then old:Destroy() end
    mobileLayer = Instance.new("ScreenGui")
    mobileLayer.Name = "NexusUtilityMobileEmotes"
    mobileLayer.ResetOnSpawn = false
    mobileLayer.DisplayOrder = 999
    mobileLayer.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    mobileLayer.Enabled = UserInputService.TouchEnabled
    mobileLayer.Parent = PlayerGui

    local controls = Instance.new("Frame")
    controls.Name = "MobileControls"
    controls.Size = UDim2.fromOffset(220, 42)
    controls.Position = UDim2.new(0, 12, 1, -55)
    controls.BackgroundColor3 = Color3.fromRGB(22, 27, 40)
    controls.ZIndex = 60
    controls.Parent = mobileLayer
    local controlsCorner = Instance.new("UICorner")
    controlsCorner.CornerRadius = UDim.new(0, 9)
    controlsCorner.Parent = controls

    local function makeControl(text, x, width)
        local button = Instance.new("TextButton")
        button.Size = UDim2.fromOffset(width, 32)
        button.Position = UDim2.fromOffset(x, 5)
        button.BackgroundColor3 = Color3.fromRGB(55, 75, 120)
        button.Text = text
        button.TextColor3 = Color3.new(1, 1, 1)
        button.TextSize = 11
        button.Font = Enum.Font.GothamBold
        button.ZIndex = 61
        button.Parent = controls
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 6)
        corner.Parent = button
        return button
    end
    local minus = makeControl("-", 5, 42)
    local plus = makeControl("+", 51, 42)
    local lock = makeControl("LOCK: OFF", 97, 68)
    local reset = makeControl("RESET", 169, 46)
    minus.Activated:Connect(function() MobileButtonSize = math.max(36, MobileButtonSize - 4); updateMobileSizes() end)
    plus.Activated:Connect(function() MobileButtonSize = math.min(78, MobileButtonSize + 4); updateMobileSizes() end)
    lock.Activated:Connect(function()
        MobileLocked = not MobileLocked
        lock.Text = MobileLocked and "LOCK: ON" or "LOCK: OFF"
        lock.BackgroundColor3 = MobileLocked and Color3.fromRGB(180, 65, 65) or Color3.fromRGB(55, 75, 120)
        if MobileLocked then DragState = nil end
    end)
    reset.Activated:Connect(function()
        table.clear(MobilePositions)
        renderMobileButtons()
    end)
    track(UserInputService.InputChanged:Connect(function(input)
        local data = DragState
        if not data then return end
        local touch = data.inputType == Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.Touch
        local mouse = data.inputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement
        if not touch and not mouse then return end
        local delta = input.Position - data.start
        if delta.Magnitude > 5 then
            data.moved = true
            LastDragged[data.name] = os.clock() + 0.4
        end
        if data.moved and not MobileLocked then
            local camera = Workspace.CurrentCamera
            if not camera then return end
            local viewport = camera.ViewportSize
            local button = data.button
            local x = math.clamp(data.startPos.X.Offset + delta.X, 0, math.max(0, viewport.X - button.AbsoluteSize.X))
            local y = math.clamp(data.startPos.Y.Offset + delta.Y, 0, math.max(0, viewport.Y - button.AbsoluteSize.Y))
            button.Position = UDim2.fromOffset(x, y)
            MobilePositions[data.name] = button.Position
        end
    end))
    track(UserInputService.InputEnded:Connect(function(input)
        local data = DragState
        if not data then return end
        local touch = data.inputType == Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.Touch
        local mouse = data.inputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1
        if touch or mouse then
            if data.moved then LastDragged[data.name] = os.clock() + 0.4 end
            DragState = nil
        end
    end))
end

local function addEmoteMobileButton()
    local entry = getSelectedEntry()
    if not entry then return end
    MobileSelected[entry.name] = not MobileSelected[entry.name]
    if not MobileSelected[entry.name] then MobilePositions[entry.name] = nil end
    renderMobileButtons()
    notify("Mobile Emote", entry.name .. (MobileSelected[entry.name] and " added" or " removed"), 2)
end

local function bindSelectedEmote()
    local entry = getSelectedEntry()
    if not entry then return end
    if not UserInputService.KeyboardEnabled then
        setControlText(EmoteStatusControl, "Keyboard unavailable on this device")
        return
    end
    BindingTarget = entry.name
    setControlText(EmoteStatusControl, "Press a key for " .. entry.name .. " (Esc cancels, Backspace clears)")
end

local function clearSelectedBinding()
    if not SelectedEmote then return end
    local old = Bindings[SelectedEmote]
    if old then KeyOwners[old] = nil end
    Bindings[SelectedEmote] = nil
    setControlText(EmoteStatusControl, "Key binding cleared")
end

track(UserInputService.InputBegan:Connect(function(input, processed)
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    local key = input.KeyCode.Name
    if BindingTarget then
        if key == "Escape" then
            BindingTarget = nil
            setControlText(EmoteStatusControl, "Binding cancelled")
            return
        end
        if key == "Backspace" then
            local old = Bindings[BindingTarget]
            if old then KeyOwners[old] = nil end
            Bindings[BindingTarget] = nil
            BindingTarget = nil
            setControlText(EmoteStatusControl, "Key removed")
            return
        end
        local old = Bindings[BindingTarget]
        if old then KeyOwners[old] = nil end
        local previousName = KeyOwners[key]
        if previousName then Bindings[previousName] = nil end
        Bindings[BindingTarget] = key
        KeyOwners[key] = BindingTarget
        BindingTarget = nil
        setControlText(EmoteStatusControl, "Key assigned: " .. key)
        return
    end
    if processed or UserInputService:GetFocusedTextBox() then return end
    local name = KeyOwners[key]
    if name then
        local preset = false
        for _, presetName in ipairs(PRESETS) do
            if presetName == name then preset = true break end
        end
        playEmote(name, preset)
    end
end))

-- Target and ESP state. Silent Aim V3 / hitbox expansion state is intentionally absent.
local DFX_Players = Players
local DFX_RunService = RunService
local DFX_UIS = UserInputService
local DFX_Workspace = Workspace
local DFX_LocalPlayer = LocalPlayer
local DFX_PlayerGui = PlayerGui
local DFX_State = {
    EspEnabled = false,
    EspHighlight = false,
    EspBox = true,
    EspName = true,
    EspHealth = true,
    EspHeadDot = false,
    EspHealthColor = false,
    EspTeamTarget = "Enemies",
    EspMaxDistance = 2000,
}
DFX_HKState = {
    Enabled = false,
    Methods = {Raycast = true, FireServer = false, InvokeServer = false, MouseHit = false},
    TeamTarget = "Enemies",
    TargetPart = "Head",
    Priority = "Closest",
    WallCheck = false,
    HitChance = 100,
    HeadshotChance = 100,
    FovRadius = 100,
    FovVisible = true,
    ThreeSixtyMode = false,
    TargetRange = 500,
    Prediction = 0,
    BulletTeleport = false,
    Wallbang = false,
    RemoteNames = "hit,bullet,projectile,hitscan",
    RemoteNameTokens = {"hit", "bullet", "projectile", "hitscan"},
    CurrentPlayer = nil,
    CurrentPart = nil,
    LastTargetScan = 0,
    TargetScanInterval = 0.20,
    HookReady = false,
    HookStatus = "Not initialized",
    Hotkey = Enum.KeyCode.R,
}


local function createNexusWindow()
    local urls = {
        "https://sirius.menu/gen2",
        "https://raw.githubusercontent.com/SiriusSoftwareLtd/Rayfield/main/source.lua"
    }
    local source
    for _, url in ipairs(urls) do
        local ok, result = pcall(game.HttpGet, game, url)
        if ok and type(result) == "string" and #result > 100 then
            source = result
            break
        end
    end
    if not source then error("Could not download the Nexus/Rayfield UI library") end
    local loader = loadstring or load
    if type(loader) ~= "function" then error("Executor does not provide loadstring") end
    local okLoad, lib = pcall(function() return loader(source)() end)
    if not okLoad or type(lib) ~= "table" then error("Could not initialize Rayfield: " .. tostring(lib)) end
    nexusLib = lib

    local okWindow, window = pcall(function()
        return lib:CreateWindow({
            name = "Nexus Utility",
            subtitle = "Emotes | Silent Aim (HK) | ESP",
            showName = "Nexus Utility",
            sidebarLayout = true,
            profile = "Free",
            theme = {
                AccentColor = Color3.fromRGB(165, 80, 255),
                AccentStroke = Color3.fromRGB(40, 40, 40),
                AccentGlow = 0.1,
                TextColor = Color3.fromRGB(220, 220, 220),
                BackgroundColor = Color3.fromRGB(12, 12, 12),
                ElementColor = Color3.fromRGB(20, 20, 20),
            },
            configuration = {autoSave = false, autoLoad = false, fileName = "NexusUtility_Emote_HK_ESP"},
        })
    end)
    if not okWindow or not window then error("Could not create Nexus window: " .. tostring(window)) end
    nexusWindow = window
    local okScreen, screen = pcall(function() return window.screenGui end)
    if okScreen and typeof(screen) == "Instance" and screen:IsA("ScreenGui") then nexusScreen = screen end

    local function newTab(name)
        local ok, tab = pcall(function() return window:CreateTab({name = name}) end)
        if not ok then warn("[Nexus Utility] Tab failed: " .. name .. " / " .. tostring(tab)) end
        return ok and tab or nil
    end

    local emoteTab = newTab("Emotes")
    make(emoteTab, "Section", {name = "Avatar Emotes + Presets"})
    make(emoteTab, "Input", {
        name = "Search emotes",
        placeholder = "Type part of an emote name",
        callback = function(value)
            SearchQuery = tostring(value or "")
            renderEmoteDropdown()
        end,
    })
    make(emoteTab, "Dropdown", {
        name = "Emote category",
        options = {"ALL", "AVATAR", "PRESET"},
        currentOption = CurrentFilter,
        callback = function(value)
            CurrentFilter = tostring(first(value) or "ALL")
            renderEmoteDropdown()
        end,
    })
    EmoteDropdown = make(emoteTab, "Dropdown", {
        name = "Select emote",
        options = filteredEmoteNames(),
        currentOption = SelectedEmote,
        callback = function(value)
            local selected = first(value)
            if type(selected) == "string" and selected ~= "(no matching emotes)" then SelectedEmote = selected end
        end,
    })
    EmoteStatusControl = make(emoteTab, "Text", {name = "Status", text = "Loading emotes..."})
    make(emoteTab, "Button", {name = "Play selected emote", callback = function()
        local entry = getSelectedEntry()
        if entry then playEmote(entry.name, entry.preset) else notify("Emotes", "Select a valid emote first", 2) end
    end})
    make(emoteTab, "Button", {name = "Refresh emote list", callback = function()
        refreshEmoteData()
        renderEmoteDropdown()
    end})
    make(emoteTab, "Button", {name = "Add / remove mobile button", callback = addEmoteMobileButton})
    make(emoteTab, "Button", {name = "Bind key to selected emote", callback = bindSelectedEmote})
    make(emoteTab, "Button", {name = "Clear selected emote key", callback = clearSelectedBinding})
    make(emoteTab, "Text", {name = "Mobile controls", text = "Use the floating +/- controls to resize buttons. Lock prevents dragging; Reset restores their default positions."})

    local hkTab = newTab("Silent Aim (HK)")
    make(hkTab, "Section", {name = "Silent Aim (HK)"})
    make(hkTab, "Toggle", {name = "Silent Aim HK", value = DFX_HKState.Enabled, callback = function(value)
        DFX_HKState.Enabled = value and true or false
        if not DFX_HKState.Enabled then
            DFX_HKState.CurrentPlayer = nil
            DFX_HKState.CurrentPart = nil
        end
    end})
    make(hkTab, "Toggle", {name = "Hook Workspace:Raycast", value = DFX_HKState.Methods.Raycast, callback = function(v) DFX_HKState.Methods.Raycast = v and true or false end})
    make(hkTab, "Toggle", {name = "Hook RemoteEvent:FireServer", value = DFX_HKState.Methods.FireServer, callback = function(v) DFX_HKState.Methods.FireServer = v and true or false end})
    make(hkTab, "Toggle", {name = "Hook RemoteFunction:InvokeServer", value = DFX_HKState.Methods.InvokeServer, callback = function(v) DFX_HKState.Methods.InvokeServer = v and true or false end})
    make(hkTab, "Toggle", {name = "Hook Mouse.Hit / Mouse.Target", value = DFX_HKState.Methods.MouseHit, callback = function(v) DFX_HKState.Methods.MouseHit = v and true or false end})
    local function addHKDropdown(name, options, current, setter)
        make(hkTab, "Dropdown", {name = name, options = options, currentOption = current, callback = function(value)
            local picked = first(value)
            if table.find(options, picked) then setter(picked) end
        end})
    end
    addHKDropdown("HK target part", {"Head", "HumanoidRootPart", "Torso", "Random"}, DFX_HKState.TargetPart, function(v) DFX_HKState.TargetPart = v end)
    addHKDropdown("HK team target", {"Enemies", "Teams", "All"}, DFX_HKState.TeamTarget, function(v) DFX_HKState.TeamTarget = v end)
    addHKDropdown("HK priority", {"Closest", "Closest To Crosshair", "Lowest Health"}, DFX_HKState.Priority, function(v) DFX_HKState.Priority = v end)
    make(hkTab, "Toggle", {name = "HK wall check", value = DFX_HKState.WallCheck, callback = function(v) DFX_HKState.WallCheck = v and true or false end})
    make(hkTab, "Toggle", {name = "360 degree target mode", value = DFX_HKState.ThreeSixtyMode, callback = function(v) DFX_HKState.ThreeSixtyMode = v and true or false end})
    make(hkTab, "Toggle", {name = "Show HK FOV circle", value = DFX_HKState.FovVisible, callback = function(v) DFX_HKState.FovVisible = v and true or false end})
    make(hkTab, "Toggle", {name = "Bullet teleport option", value = DFX_HKState.BulletTeleport, callback = function(v) DFX_HKState.BulletTeleport = v and true or false end})
    make(hkTab, "Toggle", {name = "Wallbang argument option", value = DFX_HKState.Wallbang, callback = function(v) DFX_HKState.Wallbang = v and true or false end})
    local function addHKNumber(name, initial, minValue, maxValue, setter)
        make(hkTab, "Input", {name = name, placeholder = tostring(initial), callback = function(raw)
            local value = tonumber(raw)
            if value then setter(math.clamp(value, minValue, maxValue)) end
        end})
    end
    addHKNumber("HK FOV radius", DFX_HKState.FovRadius, 20, 600, function(v) DFX_HKState.FovRadius = math.floor(v) end)
    addHKNumber("HK target range", DFX_HKState.TargetRange, 25, 5000, function(v) DFX_HKState.TargetRange = math.floor(v) end)
    addHKNumber("HK hit chance (%)", DFX_HKState.HitChance, 0, 100, function(v) DFX_HKState.HitChance = math.floor(v) end)
    addHKNumber("HK headshot chance (%)", DFX_HKState.HeadshotChance, 0, 100, function(v) DFX_HKState.HeadshotChance = math.floor(v) end)
    addHKNumber("HK prediction (seconds)", DFX_HKState.Prediction, 0, 0.5, function(v) DFX_HKState.Prediction = v end)
    make(hkTab, "Input", {name = "Remote name filters", placeholder = DFX_HKState.RemoteNames, callback = function(v) DFX_HKState.RemoteNames = tostring(v or "") end})
    make(hkTab, "Input", {name = "HK hotkey", placeholder = DFX_HKState.Hotkey.Name, callback = function(v)
        local keyName = string.upper((tostring(v or ""):gsub("%s+", "")))
        local keyCode = Enum.KeyCode[keyName]
        if keyCode then
            DFX_HKState.Hotkey = keyCode
            notify("Silent Aim (HK)", "Hotkey set to " .. keyCode.Name, 2)
        else
            notify("Silent Aim (HK)", "Unknown KeyCode", 2)
        end
    end})
    DFX_HKStatusControl = make(hkTab, "Text", {name = "Hook status", text = "HK hook status: initializing"})
    make(hkTab, "Text", {name = "Target status", text = "The current target is shown in Hook status while HK is enabled."})

    local espTab = newTab("ESP")
    make(espTab, "Section", {name = "ESP visuals"})
    make(espTab, "Toggle", {name = "ESP master", value = DFX_State.EspEnabled, callback = function(v) DFX_State.EspEnabled = v and true or false end})
    make(espTab, "Toggle", {name = "Highlight ESP", value = DFX_State.EspHighlight, callback = function(v) DFX_State.EspHighlight = v and true or false end})
    make(espTab, "Toggle", {name = "Box ESP", value = DFX_State.EspBox, callback = function(v) DFX_State.EspBox = v and true or false end})
    make(espTab, "Toggle", {name = "Name ESP", value = DFX_State.EspName, callback = function(v) DFX_State.EspName = v and true or false end})
    make(espTab, "Toggle", {name = "Health ESP", value = DFX_State.EspHealth, callback = function(v) DFX_State.EspHealth = v and true or false end})
    make(espTab, "Toggle", {name = "Head dot ESP", value = DFX_State.EspHeadDot, callback = function(v) DFX_State.EspHeadDot = v and true or false end})
    make(espTab, "Toggle", {name = "Color by health", value = DFX_State.EspHealthColor, callback = function(v) DFX_State.EspHealthColor = v and true or false end})
    make(espTab, "Dropdown", {name = "ESP team target", options = {"Enemies", "Teams", "All"}, currentOption = DFX_State.EspTeamTarget, callback = function(v)
        local picked = first(v)
        if picked == "Enemies" or picked == "Teams" or picked == "All" then DFX_State.EspTeamTarget = picked end
    end})
    make(espTab, "Input", {name = "ESP max distance", placeholder = tostring(DFX_State.EspMaxDistance), callback = function(v)
        local number = tonumber(v)
        if number then DFX_State.EspMaxDistance = math.clamp(math.floor(number), 100, 10000) end
    end})
    make(espTab, "Button", {name = "Unload Nexus Utility", callback = teardown})
end

-- Initial player data is ready before dropdown controls are created.
refreshEmoteData()
createMobileLayer()
local okMenu, menuError = pcall(createNexusWindow)
if not okMenu then
    warn("[Nexus Utility] UI error: " .. tostring(menuError))
    notify("Nexus Utility", "UI failed to load: " .. tostring(menuError), 5)
end
renderEmoteDropdown()

track(LocalPlayer.CharacterAdded:Connect(function()
    task.wait(1.5)
    if not RuntimeAlive then return end
    refreshEmoteData()
    renderEmoteDropdown()
    renderMobileButtons()
end))


local DFX_DefaultColor = Color3.fromRGB(165, 80, 255)
local DFX_TargetColor = Color3.fromRGB(80, 255, 130)
local DFX_EspColor = Color3.fromRGB(175, 115, 255)
DFX_EspObjects = {}
local DFX_TargetScanInterval = 0.20
local DFX_EspUpdateInterval = 0.18
local DFX_LastEspUpdate = os.clock() - DFX_EspUpdateInterval
local DFX_PlayerSnapshot, DFX_PlayerSet = {}, {}
local function DFX_AddCachedPlayer(plr)
    if plr and not DFX_PlayerSet[plr] then
        DFX_PlayerSet[plr] = true
        DFX_PlayerSnapshot[#DFX_PlayerSnapshot + 1] = plr
    end
end
local function DFX_RemoveCachedPlayer(plr)
    if not DFX_PlayerSet[plr] then return end
    DFX_PlayerSet[plr] = nil
    for index = #DFX_PlayerSnapshot, 1, -1 do
        if DFX_PlayerSnapshot[index] == plr then table.remove(DFX_PlayerSnapshot, index) break end
    end
end
track(DFX_Players.PlayerAdded:Connect(DFX_AddCachedPlayer))
for _, plr in ipairs(DFX_Players:GetPlayers()) do DFX_AddCachedPlayer(plr) end

local DFX_OverlayName = "NexusUtilityVisualOverlay"
local oldOverlay = DFX_PlayerGui:FindFirstChild(DFX_OverlayName)
if oldOverlay then pcall(function() oldOverlay:Destroy() end) end
overlay = Instance.new("ScreenGui")
overlay.Name = DFX_OverlayName
overlay.ResetOnSpawn = false
overlay.IgnoreGuiInset = true
overlay.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
overlay.DisplayOrder = 998
overlay.Parent = DFX_PlayerGui
local DFX_Overlay = overlay
local DFX_HKRing = Instance.new("Frame")
DFX_HKRing.Name = "SilentAimHKFOVRing"
DFX_HKRing.AnchorPoint = Vector2.new(0.5, 0.5)
DFX_HKRing.Position = UDim2.fromScale(0.5, 0.5)
DFX_HKRing.Size = UDim2.fromOffset(DFX_HKState.FovRadius * 2, DFX_HKState.FovRadius * 2)
DFX_HKRing.BackgroundTransparency = 1
DFX_HKRing.BorderSizePixel = 0
DFX_HKRing.Visible = false
DFX_HKRing.Parent = overlay
local ringCorner = Instance.new("UICorner")
ringCorner.CornerRadius = UDim.new(1, 0)
ringCorner.Parent = DFX_HKRing
local DFX_HKRingStroke = Instance.new("UIStroke")
DFX_HKRingStroke.Color = DFX_DefaultColor
DFX_HKRingStroke.Thickness = 1.5
DFX_HKRingStroke.Transparency = 0.1
DFX_HKRingStroke.Parent = DFX_HKRing

local function DFX_Round(instance, radius)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius or 7)
    corner.Parent = instance
    return corner
end
local function DFX_GetCharacter(plr)
    return plr and plr.Character or nil
end
local function DFX_GetHumanoid(character)
    return character and character:FindFirstChildOfClass("Humanoid") or nil
end
local function DFX_IsTeammate(plr)
    if not plr or plr == DFX_LocalPlayer then return false end
    if DFX_LocalPlayer.Neutral or plr.Neutral then return false end
    return DFX_LocalPlayer.Team ~= nil and plr.Team ~= nil and DFX_LocalPlayer.Team == plr.Team
end
local function DFX_PassesTeam(plr, mode)
    local teammate = DFX_IsTeammate(plr)
    if mode == "Teams" then return teammate end
    if mode == "All" then return true end
    return not teammate
end

    local DFX_HKWallParams = RaycastParams.new()
    DFX_HKWallParams.FilterType = Enum.RaycastFilterType.Exclude
    DFX_HKWallParams.IgnoreWater = true
    local DFX_HKMouse = DFX_LocalPlayer:GetMouse()
    local DFX_HK_LastTargetPart = nil
    local DFX_HK_InternalRaycast = false

    local function DFX_HKRefreshRemoteTokens()
        local tokens = {}
        for token in string.gmatch(string.lower(tostring(DFX_HKState.RemoteNames or "")), "[^,%s]+") do
            if #token > 0 and #token <= 48 then
                tokens[#tokens + 1] = token
                if #tokens >= 16 then break end
            end
        end
        DFX_HKState.RemoteNameTokens = tokens
    end

    local function DFX_HKRemoteMatches(remote)
        if not remote or not remote.Name then return false end
        local name = string.lower(remote.Name)
        for _, token in ipairs(DFX_HKState.RemoteNameTokens) do
            if string.find(name, token, 1, true) then
                return true
            end
        end
        return false
    end

    local function DFX_HKGetPart(plr, char)
        if not char then return nil end
        local selected
        if DFX_HKState.TargetPart == "Random" then
            if math.random(1, 100) <= DFX_HKState.HeadshotChance then
                selected = char:FindFirstChild("Head")
            else
                selected = char:FindFirstChild("HumanoidRootPart")
                    or char:FindFirstChild("UpperTorso")
                    or char:FindFirstChild("Torso")
            end
        else
            selected = char:FindFirstChild(DFX_HKState.TargetPart)
            if not selected and DFX_HKState.TargetPart == "Torso" then
                selected = char:FindFirstChild("UpperTorso")
                    or char:FindFirstChild("Torso")
            end
        end
        if not selected then selected = char:FindFirstChild("Head") end
        if not selected then selected = char:FindFirstChild("HumanoidRootPart") end
        return selected
    end

    local function DFX_HKVisible(char, position, camera)
        if not DFX_HKState.WallCheck then return true end
        if not char or not position or not camera then return false end
        local origin = camera.CFrame.Position
        local direction = position - origin
        if direction.Magnitude < 0.01 then return true end
        local localChar = DFX_LocalPlayer.Character
        DFX_HKWallParams.FilterDescendantsInstances = localChar and {localChar} or {}
        DFX_HK_InternalRaycast = true
        local ok, result = pcall(function()
            return DFX_Workspace:Raycast(origin, direction, DFX_HKWallParams)
        end)
        DFX_HK_InternalRaycast = false
        if not ok then return false end
        return result == nil or result.Instance:IsDescendantOf(char)
    end

    local function DFX_ScanTargets(camera)
        if not camera or not DFX_HKState.Enabled then return end

        local viewport = camera.ViewportSize
        local center = Vector2.new(viewport.X * 0.5, viewport.Y * 0.5)
        local cameraPosition = camera.CFrame.Position
        local radius = math.clamp(tonumber(DFX_HKState.FovRadius) or 100, 20, 600)
        local maxRange = math.clamp(tonumber(DFX_HKState.TargetRange) or 500, 25, 5000)
        local bestPlayer, bestPart, bestMetric = nil, nil, math.huge

        for _, plr in ipairs(DFX_PlayerSnapshot) do
            if plr ~= DFX_LocalPlayer and DFX_PassesTeam(plr, DFX_HKState.TeamTarget) then
                local character = DFX_GetCharacter(plr)
                local humanoid = DFX_GetHumanoid(character)
                if character and humanoid and humanoid.Health > 0 then
                    local part = DFX_HKGetPart(plr, character)
                    if part and part:IsA("BasePart") then
                        local worldDistance = (part.Position - cameraPosition).Magnitude
                        if worldDistance <= maxRange then
                            local screen, onScreen = camera:WorldToViewportPoint(part.Position)
                            local screenDistance = (Vector2.new(screen.X, screen.Y) - center).Magnitude
                            local inAimArea = DFX_HKState.ThreeSixtyMode
                                or (onScreen and screen.Z > 0 and screenDistance <= radius)
                            if inAimArea and DFX_HKVisible(character, part.Position, camera) then
                                local metric
                                if DFX_HKState.Priority == "Lowest Health" then
                                    metric = humanoid.Health
                                elseif DFX_HKState.Priority == "Closest To Crosshair" and not DFX_HKState.ThreeSixtyMode then
                                    metric = screenDistance
                                else
                                    metric = worldDistance
                                end
                                if metric < bestMetric then
                                    bestMetric = metric
                                    bestPlayer, bestPart = plr, part
                                end
                            end
                        end
                    end
                end
            end
        end

        DFX_HKState.CurrentPlayer = bestPlayer
        DFX_HKState.CurrentPart = bestPart
    end

    local function DFX_HKPredictedPosition(part)
        if not part or not part.Parent then return nil end
        local position = part.Position
        local prediction = math.clamp(tonumber(DFX_HKState.Prediction) or 0, 0, 0.5)
        if prediction > 0 then
            local velocity = part.AssemblyLinearVelocity
            position = position + velocity * prediction
        end
        return position
    end

    local function DFX_HKHitChancePass()
        local chance = math.clamp(tonumber(DFX_HKState.HitChance) or 100, 0, 100)
        if DFX_HKState.ThreeSixtyMode then return true end
        return chance >= 100 or (chance > 0 and math.random(1, 100) <= chance)
    end

    local function DFX_HKIsVectorTable(value)
        if type(value) ~= "table" then return false end
        return (rawget(value, "X") ~= nil or rawget(value, "x") ~= nil)
            and (rawget(value, "Y") ~= nil or rawget(value, "y") ~= nil)
            and (rawget(value, "Z") ~= nil or rawget(value, "z") ~= nil)
    end

    local function DFX_HKVecFromTable(value)
        return Vector3.new(
            tonumber(rawget(value, "X") or rawget(value, "x")) or 0,
            tonumber(rawget(value, "Y") or rawget(value, "y")) or 0,
            tonumber(rawget(value, "Z") or rawget(value, "z")) or 0
        )
    end

    local function DFX_HKCloneVectorTable(value, vector)
        local copy = {}
        for key, item in pairs(value) do
            local lowerKey = type(key) == "string" and string.lower(key) or key
            if lowerKey == "x" then copy[key] = vector.X
            elseif lowerKey == "y" then copy[key] = vector.Y
            elseif lowerKey == "z" then copy[key] = vector.Z
            else copy[key] = item end
        end
        return copy
    end

    local DFX_HKDirectionKeys = {direction=true, lookvector=true, dir=true, aimdirection=true}
    local DFX_HKOriginKeys = {origin=true, start=true, startpos=true, startposition=true, muzzleposition=true}
    local DFX_HKHitKeys = {hitposition=true, hitpos=true, endposition=true, endpos=true, targetposition=true}
    local DFX_HKWallKeys = {hitthroughwall=true, ignorewalls=true, wallbang=true, penetrate=true}

    local function DFX_HKRewriteValue(value, keyHint, targetPosition, hitPart, depth, visited)
        if depth > 5 then return value end
        local valueType = typeof(value)
        if valueType == "Vector3" then
            if DFX_HKDirectionKeys[keyHint] then
                local delta = targetPosition - value
                return delta.Magnitude > 0.001 and delta.Unit or value
            elseif DFX_HKOriginKeys[keyHint] then
                if DFX_HKState.BulletTeleport then
                    local delta = targetPosition - value
                    if delta.Magnitude > 2 then return targetPosition - delta.Unit * 2 end
                end
                return value
            elseif DFX_HKHitKeys[keyHint] then
                return targetPosition
            end
            return value
        elseif valueType == "CFrame" then
            if DFX_HKOriginKeys[keyHint] then
                if DFX_HKState.BulletTeleport then
                    local delta = targetPosition - value.Position
                    if delta.Magnitude > 2 then return CFrame.new(targetPosition - delta.Unit * 2) end
                end
                return value
            elseif DFX_HKHitKeys[keyHint] then
                return CFrame.new(targetPosition)
            elseif DFX_HKDirectionKeys[keyHint] or keyHint == nil then
                return CFrame.lookAt(value.Position, targetPosition)
            end
            return value
        elseif valueType == "Ray" then
            local origin = value.Origin
            if DFX_HKState.BulletTeleport then
                local delta = targetPosition - origin
                if delta.Magnitude > 2 then origin = targetPosition - delta.Unit * 2 end
            end
            local delta = targetPosition - origin
            if delta.Magnitude > 0.001 then return Ray.new(origin, delta.Unit * 1000) end
            return value
        elseif valueType == "table" then
            if DFX_HKIsVectorTable(value) then
                if DFX_HKHitKeys[keyHint] then
                    return DFX_HKCloneVectorTable(value, targetPosition)
                elseif DFX_HKDirectionKeys[keyHint] then
                    local delta = targetPosition - DFX_HKVecFromTable(value)
                    if delta.Magnitude > 0.001 then return DFX_HKCloneVectorTable(value, delta.Unit) end
                elseif DFX_HKOriginKeys[keyHint] and DFX_HKState.BulletTeleport then
                    local origin = DFX_HKVecFromTable(value)
                    local delta = targetPosition - origin
                    if delta.Magnitude > 2 then return DFX_HKCloneVectorTable(value, targetPosition - delta.Unit * 2) end
                end
                return value
            end
            if visited[value] then return value end
            visited[value] = true
            local copy, hasDirection, hasHitPosition, hasHitPart = {}, false, false, false
            for key, item in pairs(value) do
                local lowerKey = type(key) == "string" and string.lower(key) or key
                copy[key] = DFX_HKRewriteValue(item, lowerKey, targetPosition, hitPart, depth + 1, visited)
                if DFX_HKDirectionKeys[lowerKey] then hasDirection = true end
                if DFX_HKHitKeys[lowerKey] then hasHitPosition = true end
                if lowerKey == "hitpart" or lowerKey == "target" then hasHitPart = true end
            end
            if hasDirection then
                if not hasHitPosition then copy.hitPosition = targetPosition end
                if not hasHitPart then copy.hitPart = hitPart end
            end
            if DFX_HKState.Wallbang then
                for key in pairs(copy) do
                    local lowerKey = type(key) == "string" and string.lower(key) or key
                    if DFX_HKWallKeys[lowerKey] then copy[key] = true end
                end
            end
            visited[value] = nil
            return copy
        end
        return value
    end

    local function DFX_HKInstallHooks()
        local hookMeta = hookmetamethod
        local wrapClosure = newcclosure or function(fn) return fn end
        local getMethod = getnamecallmethod
        if type(hookMeta) ~= "function" or type(getMethod) ~= "function" then
            DFX_HKState.HookReady = false
            DFX_HKState.HookStatus = "Executor missing hookmetamethod or getnamecallmethod" 
            return
        end

        local oldNamecall
        local installed, installError = pcall(function()
            oldNamecall = hookMeta(game, "__namecall", wrapClosure(function(self, ...)
                local method = getMethod()
                if not DFX_HKState.Enabled or DFX_HK_InternalRaycast then
                    return oldNamecall(self, ...)
                end
                if checkcaller and checkcaller() then
                    return oldNamecall(self, ...)
                end

                local selectedPart = DFX_HKState.CurrentPart
                if not selectedPart or not selectedPart.Parent or not DFX_HKHitChancePass() then
                    return oldNamecall(self, ...)
                end
                local targetPosition = DFX_HKPredictedPosition(selectedPart)
                if not targetPosition then return oldNamecall(self, ...) end

                if method == "Raycast" and DFX_HKState.Methods.Raycast and self == DFX_Workspace then
                    local origin, direction = ...
                    if typeof(origin) ~= "Vector3" or typeof(direction) ~= "Vector3" then
                        return oldNamecall(self, ...)
                    end
                    local delta = targetPosition - origin
                    if delta.Magnitude < 0.001 then return oldNamecall(self, ...) end
                    if DFX_HKState.BulletTeleport and delta.Magnitude > 2 then
                        local newOrigin = targetPosition - delta.Unit * 2
                        return oldNamecall(self, newOrigin, delta.Unit * (delta.Magnitude + 2), select(3, ...))
                    end
                    return oldNamecall(self, origin, delta.Unit * direction.Magnitude, select(3, ...))
                end

                local remoteMethodEnabled = (method == "FireServer" and DFX_HKState.Methods.FireServer)
                    or (method == "InvokeServer" and DFX_HKState.Methods.InvokeServer)
                if remoteMethodEnabled then
                    local className = typeof(self) == "Instance" and self.ClassName or ""
                    if className ~= "RemoteEvent" and className ~= "UnreliableRemoteEvent" and className ~= "RemoteFunction" then
                        return oldNamecall(self, ...)
                    end
                    if not DFX_HKRemoteMatches(self) then return oldNamecall(self, ...) end

                    local arguments = table.pack(self, ...)
                    local target = selectedPart
                    for index = 2, arguments.n do
                        local item = arguments[index]
                        local itemType = typeof(item)
                        if itemType == "table" then
                            arguments[index] = DFX_HKRewriteValue(item, nil, targetPosition, target, 0, {})
                        elseif itemType == "Vector3" or itemType == "CFrame" or itemType == "Ray" then
                            arguments[index] = DFX_HKRewriteValue(item, "direction", targetPosition, target, 0, {})
                        end
                    end
                    return oldNamecall(unpack(arguments, 1, arguments.n))
                end
                return oldNamecall(self, ...)
            end))
        end)

        if not installed then
            DFX_HKState.HookReady = false
            DFX_HKState.HookStatus = "Namecall hook install failed: " .. tostring(installError)
            return
        end

        -- Mouse.Hit interception is optional and stays pass-through unless enabled in the HK tab.
        local oldIndex
        local indexInstalled, indexError = pcall(function()
            oldIndex = hookMeta(game, "__index", wrapClosure(function(self, key)
                if not DFX_HKState.Enabled or not DFX_HKState.Methods.MouseHit
                    or self ~= DFX_HKMouse or (checkcaller and checkcaller()) then
                    return oldIndex(self, key)
                end
                local part = DFX_HKState.CurrentPart
                if not part or not part.Parent then return oldIndex(self, key) end
                if key == "Target" then return part end
                if key == "TargetFilter" then return nil end
                local camera = DFX_Workspace.CurrentCamera
                local position = DFX_HKPredictedPosition(part)
                if not camera or not position then return oldIndex(self, key) end
                if key == "X" or key == "Y" then
                    local screen = camera:WorldToViewportPoint(position)
                    return key == "X" and screen.X or screen.Y
                end
                local origin = camera.CFrame.Position
                local delta = position - origin
                if delta.Magnitude < 0.001 then return oldIndex(self, key) end
                if key == "Hit" then return CFrame.lookAt(position, position + delta.Unit) end
                if key == "UnitRay" then return Ray.new(origin, delta.Unit) end
                return oldIndex(self, key)
            end))
        end)

        DFX_HKState.HookReady = true
        if indexInstalled then
            DFX_HKState.HookStatus = "Ready | Raycast / Remote hooks installed; Mouse.Hit optional"
        else
            DFX_HKState.HookStatus = "Ready | Namecall hook installed; Mouse.Hit hook unavailable: " .. tostring(indexError)
        end
    end

    DFX_HKRefreshRemoteTokens()
    DFX_HKState.LastRemoteNames = DFX_HKState.RemoteNames
    DFX_HKInstallHooks()
    setControlText(DFX_HKStatusControl, "HK hook status: " .. DFX_HKState.HookStatus .. " | Hotkey: " .. DFX_HKState.Hotkey.Name)

    local DFX_HKInputConnection = DFX_UIS.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed or DFX_UIS:GetFocusedTextBox() or BindingTarget then return end
        if input.KeyCode == DFX_HKState.Hotkey then
            DFX_HKState.Enabled = not DFX_HKState.Enabled
            if not DFX_HKState.Enabled then
                DFX_HKState.CurrentPlayer = nil
                DFX_HKState.CurrentPart = nil
            end
        end
    end)
    track(DFX_HKInputConnection)



-- ESP objects: one shared overlay and one throttled update loop.
    local function DFX_CreateEspObject(plr)
        local holder = Instance.new("Frame")
        holder.Name = "ESP_" .. plr.UserId
        holder.BackgroundTransparency = 1
        holder.BorderSizePixel = 0
        holder.Size = UDim2.fromOffset(1, 1)
        holder.Visible = false
        holder.Parent = DFX_Overlay

        local box = Instance.new("Frame")
        box.Name = "Box"
        box.BackgroundTransparency = 1
        box.BorderSizePixel = 0
        box.Visible = false
        box.Parent = holder
        local boxStroke = Instance.new("UIStroke")
        boxStroke.Thickness = 1.4
        boxStroke.Color = DFX_EspColor
        boxStroke.Parent = box

        local name = Instance.new("TextLabel")
        name.Name = "Name"
        name.BackgroundTransparency = 1
        name.Size = UDim2.fromOffset(220, 18)
        name.AnchorPoint = Vector2.new(0.5, 1)
        name.TextColor3 = Color3.new(1, 1, 1)
        name.TextStrokeColor3 = Color3.new(0, 0, 0)
        name.TextStrokeTransparency = 0.15
        name.Font = Enum.Font.GothamBold
        name.TextSize = 11
        name.Visible = false
        name.Parent = holder

        local healthBg = Instance.new("Frame")
        healthBg.Name = "HealthBG"
        healthBg.BackgroundColor3 = Color3.fromRGB(15, 15, 15)
        healthBg.BackgroundTransparency = 0.2
        healthBg.BorderSizePixel = 0
        healthBg.Visible = false
        healthBg.Parent = holder
        local healthFill = Instance.new("Frame")
        healthFill.Name = "HealthFill"
        healthFill.AnchorPoint = Vector2.new(0, 1)
        healthFill.Position = UDim2.new(0, 0, 1, 0)
        healthFill.Size = UDim2.new(1, 0, 1, 0)
        healthFill.BackgroundColor3 = Color3.fromRGB(70, 230, 110)
        healthFill.BorderSizePixel = 0
        healthFill.Parent = healthBg

        local headDot = Instance.new("Frame")
        headDot.Name = "HeadDot"
        headDot.Size = UDim2.fromOffset(6, 6)
        headDot.AnchorPoint = Vector2.new(0.5, 0.5)
        headDot.BackgroundColor3 = DFX_EspColor
        headDot.BorderSizePixel = 0
        headDot.Visible = false
        headDot.Parent = holder
        DFX_Round(headDot, 6)

        local data = {Holder = holder, Box = box, BoxStroke = boxStroke, Name = name, HealthBG = healthBg, HealthFill = healthFill, HeadDot = headDot, Highlight = nil, Character = nil}
        DFX_EspObjects[plr] = data
        return data
    end

    local function DFX_HideEsp(data)
        if not data then return end
        data.Holder.Visible = false
        data.Box.Visible = false
        data.Name.Visible = false
        data.HealthBG.Visible = false
        data.HeadDot.Visible = false
        if data.Highlight then
            pcall(function() data.Highlight.Enabled = false end)
        end
    end

    local function DFX_RemoveEsp(plr)
        local data = DFX_EspObjects[plr]
        if not data then return end
        if data.Highlight then pcall(function() data.Highlight:Destroy() end) end
        if data.Holder then pcall(function() data.Holder:Destroy() end) end
        DFX_EspObjects[plr] = nil
        local char = plr and plr.Character
        local oldHighlight = char and char:FindFirstChild("DeltaQuickVisualHighlight")
        if oldHighlight then pcall(function() oldHighlight:Destroy() end) end
    end

    local function DFX_HealthColor(ratio)
        ratio = math.clamp(ratio, 0, 1)
        return Color3.new(1 - ratio, ratio, 0.05)
    end

    local function DFX_UpdateEspPlayer(plr, camera)
        local data = DFX_EspObjects[plr]
        if not DFX_State.EspEnabled then
            if data then DFX_HideEsp(data) end
            return
        end
        data = data or DFX_CreateEspObject(plr)
        if not camera or plr == DFX_LocalPlayer or not DFX_PassesTeam(plr, DFX_State.EspTeamTarget) then
            DFX_HideEsp(data)
            return
        end

        local char = plr.Character
        local humanoid = DFX_GetHumanoid(char)
        local head = char and char:FindFirstChild("Head")
        local root = char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso"))
        if not (char and char.Parent and humanoid and humanoid.Health > 0 and head and root) then
            DFX_HideEsp(data)
            return
        end

        local distance = (camera.CFrame.Position - root.Position).Magnitude
        if distance > DFX_State.EspMaxDistance then
            DFX_HideEsp(data)
            return
        end

        if DFX_State.EspHighlight then
            if data.Highlight and (data.Character ~= char or data.Highlight.Parent ~= char) then
                pcall(function() data.Highlight:Destroy() end)
                data.Highlight = nil
            end
            if not data.Highlight then
                local highlight = Instance.new("Highlight")
                highlight.Name = "DeltaQuickVisualHighlight"
                highlight.Adornee = char
                highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                highlight.FillTransparency = 0.62
                highlight.OutlineTransparency = 0
                highlight.Parent = char
                data.Highlight = highlight
            end
            data.Highlight.Enabled = true
        elseif data.Highlight then
            data.Highlight.Enabled = false
        end
        data.Character = char

        local topWorld = head.Position + Vector3.new(0, math.max(0.2, head.Size.Y * 0.5 + 0.15), 0)
        local bottomWorld = root.Position - Vector3.new(0, 2.6, 0)
        local top, topOn = camera:WorldToViewportPoint(topWorld)
        local bottom, bottomOn = camera:WorldToViewportPoint(bottomWorld)
        local headScreen, headOn = camera:WorldToViewportPoint(head.Position)
        if top.Z <= 0 or bottom.Z <= 0 or not (topOn or bottomOn or headOn) then
            DFX_HideEsp(data)
            return
        end

        local height = math.clamp(math.abs(bottom.Y - top.Y), 6, 420)
        local width = math.clamp(height * 0.52, 5, 220)
        local centerX = (top.X + bottom.X) * 0.5
        local topY = math.min(top.Y, bottom.Y)
        local healthRatio = 1
        if humanoid.MaxHealth > 0 then
            healthRatio = math.clamp(humanoid.Health / humanoid.MaxHealth, 0, 1)
        end

        local color = DFX_HKState.CurrentPlayer == plr and DFX_TargetColor or DFX_EspColor
        local healthColor = DFX_HealthColor(healthRatio)
        local displayColor = DFX_State.EspHealthColor and healthColor or color

        data.Holder.Visible = true
        data.Name.Visible = DFX_State.EspName
        if DFX_State.EspName then
            data.Name.Text = string.format("%s  [%d HP]", plr.DisplayName or plr.Name, math.floor(humanoid.Health))
            data.Name.TextColor3 = displayColor
            data.Name.Position = UDim2.fromOffset(centerX, topY - 3)
        end

        data.Box.Visible = DFX_State.EspBox
        if DFX_State.EspBox then
            data.Box.Position = UDim2.fromOffset(centerX - width * 0.5, topY)
            data.Box.Size = UDim2.fromOffset(width, height)
            data.BoxStroke.Color = displayColor
        end

        data.HealthBG.Visible = DFX_State.EspHealth
        if DFX_State.EspHealth then
            data.HealthBG.Position = UDim2.fromOffset(centerX + width * 0.5 + 4, topY)
            data.HealthBG.Size = UDim2.fromOffset(4, height)
            data.HealthFill.Size = UDim2.new(1, 0, healthRatio, 0)
            data.HealthFill.BackgroundColor3 = healthColor
        end

        data.HeadDot.Visible = DFX_State.EspHeadDot and headOn and headScreen.Z > 0
        if data.HeadDot.Visible then
            data.HeadDot.Position = UDim2.fromOffset(headScreen.X, headScreen.Y)
            data.HeadDot.BackgroundColor3 = displayColor
        end

        if data.Highlight then
            data.Highlight.FillColor = displayColor
            data.Highlight.OutlineColor = Color3.new(1, 1, 1)
        end
    end

    local function DFX_UpdateEsp(camera)
        for _, plr in ipairs(DFX_PlayerSnapshot) do
            if plr ~= DFX_LocalPlayer then
                local ok = pcall(DFX_UpdateEspPlayer, plr, camera)
                if not ok and DFX_EspObjects[plr] then
                    DFX_HideEsp(DFX_EspObjects[plr])
                end
            end
        end
    end


local DFX_PlayerRemovingConnection = DFX_Players.PlayerRemoving:Connect(function(plr)
    DFX_RemoveCachedPlayer(plr)
    if DFX_HKState.CurrentPlayer == plr then
        DFX_HKState.CurrentPlayer = nil
        DFX_HKState.CurrentPart = nil
    end
    DFX_RemoveEsp(plr)
end)
track(DFX_PlayerRemovingConnection)

local DFX_LastViewportX, DFX_LastViewportY, DFX_LastHKRadius = nil, nil, nil
local DFX_LastHKVisible, DFX_LastHKTargeted, DFX_LastHKStatusText = nil, nil, nil

track(DFX_RunService.RenderStepped:Connect(function()
    if not DFX_Alive or not RuntimeAlive then return end
    local camera = DFX_Workspace.CurrentCamera
    if not camera then
        if DFX_HKRing.Visible then DFX_HKRing.Visible = false end
        DFX_LastHKVisible = nil
        return
    end

    local viewport = camera.ViewportSize
    if DFX_LastViewportX ~= viewport.X or DFX_LastViewportY ~= viewport.Y then
        DFX_LastViewportX, DFX_LastViewportY = viewport.X, viewport.Y
        DFX_HKRing.Position = UDim2.fromOffset(viewport.X * 0.5, viewport.Y * 0.5)
    end
    if DFX_LastHKRadius ~= DFX_HKState.FovRadius then
        DFX_LastHKRadius = DFX_HKState.FovRadius
        DFX_HKRing.Size = UDim2.fromOffset(DFX_HKState.FovRadius * 2, DFX_HKState.FovRadius * 2)
    end
    local hkVisible = DFX_HKState.Enabled and DFX_HKState.FovVisible and not DFX_HKState.ThreeSixtyMode
    if DFX_LastHKVisible ~= hkVisible then
        DFX_LastHKVisible = hkVisible
        DFX_HKRing.Visible = hkVisible
    end

    local now = os.clock()
    if DFX_HKState.RemoteNames ~= DFX_HKState.LastRemoteNames then
        DFX_HKRefreshRemoteTokens()
        DFX_HKState.LastRemoteNames = DFX_HKState.RemoteNames
    end
    if DFX_HKState.Enabled and now - DFX_HKState.LastTargetScan >= DFX_TargetScanInterval then
        DFX_HKState.LastTargetScan = now
        pcall(DFX_ScanTargets, camera)
    elseif not DFX_HKState.Enabled then
        DFX_HKState.CurrentPlayer = nil
        DFX_HKState.CurrentPart = nil
    end

    local targeted = DFX_HKState.CurrentPart ~= nil
    if DFX_LastHKTargeted ~= targeted then
        DFX_LastHKTargeted = targeted
        DFX_HKRingStroke.Color = targeted and DFX_TargetColor or DFX_DefaultColor
    end
    local statusText = "HK hook status: " .. DFX_HKState.HookStatus .. " | Target: " .. (DFX_HKState.CurrentPlayer and DFX_HKState.CurrentPlayer.Name or "none")
    if DFX_LastHKStatusText ~= statusText then
        DFX_LastHKStatusText = statusText
        setControlText(DFX_HKStatusControl, statusText)
    end

    if now - DFX_LastEspUpdate >= DFX_EspUpdateInterval then
        DFX_LastEspUpdate = now
        DFX_UpdateEsp(camera)
    end
end))

track(LocalPlayer.CharacterRemoving:Connect(function()
    DFX_HKState.CurrentPlayer = nil
    DFX_HKState.CurrentPart = nil
end))

print("[Nexus Utility] Emotes + Silent Aim (HK) + ESP loaded; Silent Aim V3 removed")
