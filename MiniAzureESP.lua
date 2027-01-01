-- MINI AZURE ESP (prueba aparte)
-- ESP para las plantas del killer Azure (Seeker Bulb, Stigmatize).
--   * una sola pasada al mapa al activarlo y luego solo objetos nuevos
--   * si la planta desaparece, el ESP se quita
--   * si el juego borra el resaltado, se vuelve a crear
--   * circulo opcional con el radio de activacion (el real no se conoce:
--     se ajusta con el slider)
-- Los nombres exactos de los modelos no estan confirmados, asi que:
--   * la lista de palabras es amplia
--   * "New Only" (activado) solo marca lo que aparece DESPUES de activar el
--     ESP, para no marcar las plantas decorativas del mapa: activalo al
--     empezar la ronda
--   * "Discover" anota todo lo nuevo que aparece en el mapa, para sacar
--     el nombre real de las plantas

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local LocalPlayer = Players.LocalPlayer

local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

--==================================================
-- AJUSTES
--==================================================

-- palabras (en minusculas) que identifican una planta de Azure
local Keywords = {
    "seeker", "stigmat", "azure", "plant", "bloom", "bulb", "vine",
    "flower", "sprout", "thorn", "petal", "bud", "tentacle",
}

-- nombres que NO son plantas de Azure (ej: LightBulb)
local Exclude = {"light", "lamp", "neon", "ceiling", "street", "effectrange"}

local Settings = {
    Enabled = false,
    NewOnly = true,
    Highlight = true,
    ShowDistance = true,
    ShowRange = false,
    RangeRadius = 25,
    TextSize = 13,
    Color = Color3.fromRGB(180, 80, 255),
}

--==================================================
-- DETECCION (indexada una vez + objetos nuevos)
--==================================================

local tracked = {}   -- objeto -> true
local objects = {}   -- objeto -> adornos
local nameCache = {}
local connection
local generation = 0

local function nameMatches(name)
    local result = nameCache[name]

    if result == nil then
        local lower = string.lower(name)
        result = false

        for _, word in ipairs(Exclude) do
            if string.find(lower, word, 1, true) then
                nameCache[name] = false
                return false
            end
        end

        for _, word in ipairs(Keywords) do
            if string.find(lower, word, 1, true) then
                result = true
                break
            end
        end

        nameCache[name] = result
    end

    return result
end

local function validType(object)
    return object:IsA("Model") or object:IsA("BasePart")
end

-- los personajes (killer y survivors) nunca son plantas
local function inCharacters(object)
    local folder = Workspace:FindFirstChild("Players")

    return folder ~= nil and object:IsDescendantOf(folder)
end

local function consider(object)
    if tracked[object] or not nameMatches(object.Name) or not validType(object)
        or inCharacters(object) then
        return
    end

    -- no marcar tambien las piezas de adentro de una planta
    local parent = object.Parent

    while parent and parent ~= Workspace do
        if tracked[parent] or (validType(parent) and nameMatches(parent.Name)) then
            return
        end

        parent = parent.Parent
    end

    tracked[object] = true
end

local function index()
    for _, object in ipairs(Workspace:GetDescendants()) do
        consider(object)
    end
end

--==================================================
-- ADORNOS
--==================================================

local function remove(object)
    local data = objects[object]

    if data then
        for _, key in ipairs({"Highlight", "Billboard", "Ring"}) do
            if data[key] then
                pcall(function() data[key]:Destroy() end)
            end
        end

        objects[object] = nil
    end
end

local function stop()
    if connection then
        connection:Disconnect()
        connection = nil
    end

    for object in pairs(objects) do
        remove(object)
    end

    table.clear(tracked)
end

local function rootOf(object)
    if object:IsA("BasePart") then
        return object
    end

    return object.PrimaryPart or object:FindFirstChildWhichIsA("BasePart", true)
end

local function build(object)
    local root = rootOf(object)

    if not root then
        return nil
    end

    remove(object)

    local highlight = Instance.new("Highlight")
    highlight.Name = "AzureESPHighlight"
    highlight.FillTransparency = 0.75
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.Adornee = object
    highlight.Archivable = false
    highlight.Parent = object

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "AzureESPLabel"
    billboard.Adornee = root
    billboard.AlwaysOnTop = true
    billboard.Size = UDim2.fromOffset(200, 50)
    billboard.StudsOffset = Vector3.new(0, 3, 0)
    billboard.MaxDistance = math.huge
    billboard.Archivable = false
    billboard.Parent = root

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamBold
    label.TextStrokeTransparency = 0.4
    label.Archivable = false
    label.Parent = billboard

    local data = {
        Highlight = highlight,
        Billboard = billboard,
        Label = label,
        Root = root,
        LastText = "",
    }

    objects[object] = data

    return data
end

local function friendlyName(object)
    local lower = string.lower(object.Name)

    if string.find(lower, "seeker", 1, true) then
        return "Seeker Bulb"
    elseif string.find(lower, "stigmat", 1, true) then
        return "Stigmatize"
    end

    return object.Name
end

local function updateRing(data)
    if not Settings.ShowRange then
        if data.Ring then
            data.Ring:Destroy()
            data.Ring = nil
        end

        return
    end

    if not (data.Ring and data.Ring.Parent) then
        local ring = Instance.new("CylinderHandleAdornment")
        ring.Name = "AzureESPRange"
        ring.Adornee = data.Root
        ring.AlwaysOnTop = true
        ring.ZIndex = 1
        ring.Height = 0.15
        ring.InnerRadius = 0
        ring.Transparency = 0.6
        ring.Archivable = false
        ring.CFrame = CFrame.new(0, -data.Root.Size.Y / 2 + 0.1, 0)
            * CFrame.Angles(math.pi / 2, 0, 0)
        ring.Parent = data.Root
        data.Ring = ring
        data.RingColor = nil
    end

    if data.Ring.Radius ~= Settings.RangeRadius then
        data.Ring.Radius = Settings.RangeRadius
    end

    if data.RingColor ~= Settings.Color then
        data.RingColor = Settings.Color
        data.Ring.Color3 = Settings.Color
    end
end

local function update(object, myRoot)
    local data = objects[object]

    if not (data and data.Highlight.Parent and data.Billboard.Parent
        and data.Root.Parent) then
        data = build(object)

        if not data then
            return
        end
    end

    local text = friendlyName(object)

    if Settings.ShowDistance and myRoot then
        text = text .. "\n[" .. math.floor(
            (data.Root.Position - myRoot.Position).Magnitude) .. "m]"
    end

    if text ~= data.LastText then
        data.LastText = text
        data.Label.Text = text
    end

    if data.Color ~= Settings.Color then
        data.Color = Settings.Color
        data.Highlight.FillColor = Settings.Color
        data.Highlight.OutlineColor = Settings.Color
        data.Label.TextColor3 = Settings.Color
    end

    if data.Highlight.Enabled ~= Settings.Highlight then
        data.Highlight.Enabled = Settings.Highlight
    end

    if data.Label.TextSize ~= Settings.TextSize then
        data.Label.TextSize = Settings.TextSize
    end

    updateRing(data)
end

local function tick()
    local character = LocalPlayer.Character
    local myRoot = character and character:FindFirstChild("HumanoidRootPart")

    for object in pairs(tracked) do
        if object:IsDescendantOf(Workspace) then
            update(object, myRoot)
        else
            tracked[object] = nil
            remove(object)
        end
    end

    for object in pairs(objects) do
        if not tracked[object] then
            remove(object)
        end
    end
end

local function setEnabled(value)
    Settings.Enabled = value
    generation = generation + 1
    stop()

    if not value then
        return
    end

    local mine = generation

    if not Settings.NewOnly then
        index()
    end

    connection = Workspace.DescendantAdded:Connect(consider)

    task.spawn(function()
        while Settings.Enabled and generation == mine do
            pcall(tick)
            task.wait(0.4)
        end
    end)
end

--==================================================
-- DISCOVER: anota lo nuevo que aparece en el mapa
--==================================================

local discovering = false
local discovered = {}      -- nombre -> {class, path, count}
local discoveredOrder = {}
local discoverConnection

-- solo se descarta lo que no sirve para identificar plantas
local NoiseClasses = {
    Attachment = true, Weld = true, WeldConstraint = true, Motor6D = true,
    Camera = true, Terrain = true,
}

local totalSeen, inCharacterCount, noiseCount = 0, 0, 0

local function discover(object)
    totalSeen = totalSeen + 1

    if NoiseClasses[object.ClassName] then
        noiseCount = noiseCount + 1
        return
    end

    if inCharacters(object) then
        inCharacterCount = inCharacterCount + 1
        return
    end

    local key = object.Name .. "|" .. object.ClassName
    local entry = discovered[key]

    if entry then
        entry.count = entry.count + 1
        return
    end

    discovered[key] = {
        name = object.Name,
        class = object.ClassName,
        path = object:GetFullName(),
        count = 1,
    }
    discoveredOrder[#discoveredOrder + 1] = key
end

local function printDiscovered()
    local lines = {
        "===== AZURE ESP: NEW OBJECTS =====",
        string.format("seen: %d | in characters: %d | noise: %d | listed: %d",
            totalSeen, inCharacterCount, noiseCount, #discoveredOrder),
    }

    for i, key in ipairs(discoveredOrder) do
        if i > 200 then
            lines[#lines + 1] = "... (" .. (#discoveredOrder - 200) .. " more)"
            break
        end

        local entry = discovered[key]
        lines[#lines + 1] = string.format("%s | %s | x%d | %s",
            entry.name, entry.class, entry.count, entry.path)
    end

    lines[#lines + 1] = "===== END ====="

    local text = table.concat(lines, "\n")
    print(text)

    pcall(function()
        setclipboard(text)
    end)

    Library:Notify({
        Title = "Azure ESP",
        Description = #discoveredOrder .. " names saved (console + clipboard).",
        Time = 3,
    })
end

--==================================================
-- INTERFAZ
--==================================================

local Window = Library:CreateWindow({Title = "Mini Azure ESP", Footer = "Forsaken test"})
local Tab = Window:AddTab("Azure", "flower-2")
local Box = Tab:AddLeftGroupbox("Azure Plants")
local Style = Tab:AddRightGroupbox("Style")

Box:AddToggle("AzureESP", {
    Text = "ESP [Azure Plants]",
    Tooltip = "Marks Azure's plants (Seeker Bulb, Stigmatize).",
    Default = false,
    Callback = setEnabled,
})

Box:AddToggle("AzureNewOnly", {
    Text = "New Only",
    Default = true,
    Tooltip = "Only marks objects that appear AFTER the ESP is on (skips map decoration). Turn the ESP on at the start of the round.",
    Callback = function(Value) Settings.NewOnly = Value end,
})

Box:AddToggle("AzureShowRange", {
    Text = "Show Range",
    Default = false,
    Tooltip = "Draws a circle on the floor around each plant.",
    Callback = function(Value) Settings.ShowRange = Value end,
})

Box:AddSlider("AzureRangeRadius", {
    Text = "Range Radius", Default = Settings.RangeRadius, Min = 5, Max = 80,
    Rounding = 0, Suffix = " studs",
    Tooltip = "The real activation radius is not confirmed: adjust it here.",
    Callback = function(Value) Settings.RangeRadius = Value end,
})

Box:AddButton({
    Text = "Print tracked plants",
    Func = function()
        local count = 0

        for object in pairs(tracked) do
            count = count + 1
            print("[AzureESP] " .. object:GetFullName())
        end

        print("[AzureESP] tracked: " .. count)
        Library:Notify({
            Title = "Azure ESP",
            Description = count .. " plants tracked (see console).",
            Time = 3,
        })
    end,
})

local DiscoverBox = Tab:AddLeftGroupbox("Discover")

DiscoverBox:AddToggle("AzureDiscover", {
    Text = "Discover New Objects",
    Default = false,
    Tooltip = "Records the name of every new object that appears in the map. Turn it on before Azure places plants.",
    Callback = function(Value)
        discovering = Value

        if discoverConnection then
            discoverConnection:Disconnect()
            discoverConnection = nil
        end

        if Value then
            discoverConnection = game.DescendantAdded:Connect(discover)
        end
    end,
})

DiscoverBox:AddButton({
    Text = "Print / copy discovered",
    Func = printDiscovered,
})

DiscoverBox:AddButton({
    Text = "Clear discovered",
    Func = function()
        discovered = {}
        discoveredOrder = {}
        totalSeen, inCharacterCount, noiseCount = 0, 0, 0
    end,
})

Style:AddToggle("AzureHighlight", {
    Text = "Body Highlight", Default = true,
    Callback = function(Value) Settings.Highlight = Value end,
})

Style:AddToggle("AzureDistance", {
    Text = "Show Distance", Default = true,
    Callback = function(Value) Settings.ShowDistance = Value end,
})

Style:AddSlider("AzureTextSize", {
    Text = "Text Size", Default = Settings.TextSize, Min = 8, Max = 24,
    Rounding = 0,
    Callback = function(Value) Settings.TextSize = Value end,
})

Style:AddLabel("Plant Color"):AddColorPicker("AzureColor", {
    Default = Settings.Color,
    Title = "Plant Color",
    Callback = function(Value) Settings.Color = Value end,
})

pcall(function()
    Library:OnUnload(function()
        Settings.Enabled = false
        generation = generation + 1
        stop()

        if discoverConnection then
            discoverConnection:Disconnect()
        end
    end)
end)
