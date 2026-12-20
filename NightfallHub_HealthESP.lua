--==================================================
-- NIGHTFALL HUB | Health ESP
-- Barra de vida sobre la cabeza de cada jugador, con el estilo de tu interfaz:
-- barra verde con borde oscuro, brillo arriba y el texto "100/100".
--==================================================

local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

--==================================================
-- AJUSTES
--==================================================

local Config = {
    Width = 70,             -- ancho de la barra (pixeles)
    Height = 12,            -- alto de la barra (pixeles)
    TextSize = 10,
    Scale = 1,              -- multiplicador de tamano (tambien hay slider en el menu)
    HeightOffset = 2.2,     -- studs por encima de la cabeza
    MaxDistance = 500,      -- distancia maxima a la que se ve la barra (studs)
    ColorByHealth = true,   -- verde -> amarillo -> rojo segun la vida (false = siempre verde)
}

local State = {Enabled = false}

--==================================================
-- OBSIDIAN UI
--==================================================

local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"

local success, Library = pcall(function()
    return loadstring(game:HttpGet(repo .. "Library.lua"))()
end)

if not success or not Library then
    warn("NIGHTFALL HUB: No se pudo cargar Obsidian.")
    return
end

local Window = Library:CreateWindow({
    Title = "NIGHTFALL HUB",
    Footer = "Health ESP | Forsaken",
    ToggleKeybind = Enum.KeyCode.RightControl,
    Center = true,
    AutoShow = true,
    NotifySide = "Right",
})

local Tab = Window:AddTab("ESP", "eye")
local Main = Tab:AddLeftGroupbox("Health ESP")

local ok, err = pcall(function()

    --==================================================
    -- ESTILO DE LA BARRA
    --==================================================

    local function guiParent()
        local okParent, parent = pcall(function()
            return (gethui and gethui()) or CoreGui
        end)
        return okParent and parent or CoreGui
    end

    local function round(object)
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(1, 0)
        corner.Parent = object
    end

    -- colores del relleno (arriba claro, abajo mas oscuro) segun la vida
    local function healthColors(ratio)
        local top, mid, bottom

        if not Config.ColorByHealth or ratio > 0.6 then
            top = Color3.fromRGB(150, 255, 60)
            mid = Color3.fromRGB(85, 250, 15)
            bottom = Color3.fromRGB(25, 215, 5)
        elseif ratio > 0.3 then
            top = Color3.fromRGB(255, 235, 90)
            mid = Color3.fromRGB(255, 200, 20)
            bottom = Color3.fromRGB(225, 150, 0)
        else
            top = Color3.fromRGB(255, 120, 100)
            mid = Color3.fromRGB(255, 50, 40)
            bottom = Color3.fromRGB(200, 20, 15)
        end

        return ColorSequence.new({
            ColorSequenceKeypoint.new(0, top),
            ColorSequenceKeypoint.new(0.5, mid),
            ColorSequenceKeypoint.new(1, bottom),
        })
    end

    --==================================================
    -- BARRAS
    --==================================================

    local bars = {}          -- personaje -> {gui, conns}
    local playerConns = {}   -- jugador -> conexion de CharacterAdded
    local addedConn = nil

    local function removeBar(character)
        local bar = bars[character]
        if not bar then return end
        bars[character] = nil

        for _, connection in ipairs(bar.conns) do
            connection:Disconnect()
        end
        pcall(function() bar.gui:Destroy() end)
    end

    local function createBar(character)
        if bars[character] then return end

        local humanoid = character:WaitForChild("Humanoid", 5)
        local head = character:WaitForChild("Head", 5) or character:FindFirstChild("HumanoidRootPart")
        if not humanoid or not head or not State.Enabled or bars[character] then return end

        local gui = Instance.new("BillboardGui")
        gui.Name = "NightfallHealthESP"
        gui.Adornee = head
        gui.AlwaysOnTop = true
        gui.Size = UDim2.fromOffset(Config.Width * Config.Scale, Config.Height * Config.Scale)
        gui.StudsOffsetWorldSpace = Vector3.new(0, Config.HeightOffset, 0)
        gui.MaxDistance = Config.MaxDistance
        gui.ResetOnSpawn = false
        gui.Parent = guiParent()

        -- marco: borde oscuro con un filo verde por fuera
        local back = Instance.new("Frame")
        back.Name = "Back"
        back.Size = UDim2.fromScale(1, 1)
        back.BackgroundColor3 = Color3.fromRGB(0, 62, 0)
        back.BorderSizePixel = 0
        back.Parent = gui
        round(back)

        local edge = Instance.new("UIStroke")
        edge.Color = Color3.fromRGB(22, 170, 22)
        edge.Thickness = 1
        edge.Parent = back

        -- hueco: lo que se ve cuando falta vida
        local inner = Instance.new("Frame")
        inner.Name = "Inner"
        inner.Size = UDim2.new(1, -4, 1, -4)
        inner.Position = UDim2.fromOffset(2, 2)
        inner.BackgroundColor3 = Color3.fromRGB(10, 38, 10)
        inner.BorderSizePixel = 0
        inner.ClipsDescendants = true
        inner.Parent = back
        round(inner)

        -- relleno con degradado vertical
        local fill = Instance.new("Frame")
        fill.Name = "Fill"
        fill.Size = UDim2.fromScale(1, 1)
        fill.BackgroundColor3 = Color3.new(1, 1, 1)
        fill.BorderSizePixel = 0
        fill.Parent = inner
        round(fill)

        local gradient = Instance.new("UIGradient")
        gradient.Rotation = 90
        gradient.Color = healthColors(1)
        gradient.Parent = fill

        -- brillo de arriba
        local shine = Instance.new("Frame")
        shine.Name = "Shine"
        shine.Size = UDim2.new(1, -8, 0.28, 0)
        shine.Position = UDim2.new(0, 4, 0.08, 0)
        shine.BackgroundColor3 = Color3.new(1, 1, 1)
        shine.BackgroundTransparency = 0.72
        shine.BorderSizePixel = 0
        shine.Parent = fill
        round(shine)

        -- texto "100/100" blanco con borde negro
        local label = Instance.new("TextLabel")
        label.Name = "Value"
        label.Size = UDim2.fromScale(1, 1)
        label.BackgroundTransparency = 1
        label.Font = Enum.Font.FredokaOne
        label.TextSize = math.max(math.floor(Config.TextSize * Config.Scale + 0.5), 6)
        label.TextColor3 = Color3.new(1, 1, 1)
        label.ZIndex = 5
        label.Parent = back

        local outline = Instance.new("UIStroke")
        outline.Color = Color3.new(0, 0, 0)
        outline.Thickness = 1.5
        outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
        outline.Parent = label

        local conns = {}
        bars[character] = {gui = gui, conns = conns, label = label}

        local function update()
            local maxHealth = math.max(humanoid.MaxHealth, 1)
            local health = math.clamp(humanoid.Health, 0, maxHealth)
            local ratio = health / maxHealth

            fill.Size = UDim2.fromScale(ratio, 1)
            label.Text = string.format("%d/%d", math.ceil(health), math.ceil(maxHealth))
            gradient.Color = healthColors(ratio)
            gui.Enabled = health > 0
        end

        update()

        conns[#conns + 1] = humanoid.HealthChanged:Connect(update)
        conns[#conns + 1] = humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(update)
        conns[#conns + 1] = character.AncestryChanged:Connect(function(_, parent)
            if not parent then
                removeBar(character)
            end
        end)
    end

    local function trackPlayer(player)
        if player == LocalPlayer then return end

        local function onCharacter(character)
            task.spawn(createBar, character)
        end

        if player.Character then
            onCharacter(player.Character)
        end

        playerConns[player] = player.CharacterAdded:Connect(onCharacter)
    end

    local function setEnabled(value)
        State.Enabled = value

        if addedConn then
            addedConn:Disconnect()
            addedConn = nil
        end

        for player, connection in pairs(playerConns) do
            connection:Disconnect()
            playerConns[player] = nil
        end

        for character in pairs(bars) do
            removeBar(character)
        end

        if not value then return end

        for _, player in ipairs(Players:GetPlayers()) do
            trackPlayer(player)
        end
        addedConn = Players.PlayerAdded:Connect(trackPlayer)
    end

    --==================================================
    -- UI
    --==================================================

    Main:AddToggle("HealthESP", {
        Text = "Health ESP",
        Tooltip = "Shows a health bar above every player.",
        Default = false,
        Callback = function(Value)
            setEnabled(Value)
        end,
    })

    Main:AddSlider("HealthESPSize", {
        Text = "Bar size",
        Default = Config.Scale,
        Min = 0.5,
        Max = 2,
        Rounding = 1,
        Suffix = "x",
        Callback = function(Value)
            Config.Scale = Value

            for _, bar in pairs(bars) do
                bar.gui.Size = UDim2.fromOffset(Config.Width * Value, Config.Height * Value)
                bar.label.TextSize = math.max(math.floor(Config.TextSize * Value + 0.5), 6)
            end
        end,
    })

    pcall(function()
        Library:OnUnload(function()
            setEnabled(false)
        end)
    end)
end)

if not ok then
    warn("NIGHTFALL HUB: " .. tostring(err))
end
