--==================================================
-- NIGHTFALL HUB | Slash Aimlock (Shedletsky)
-- Fija al killer: gira tu CUERPO y la CAMARA hacia el al mismo tiempo,
-- para que el Slash salga justo hacia el.
-- Se activa con un boton flotante (arrastrable).
--==================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

--==================================================
-- AJUSTES
--==================================================

local Config = {
    MaxDistance = 40,     -- distancia maxima al killer para fijarlo (studs)
    AimHeight = 0.5,      -- a que altura del killer apunta (studs sobre su root)
    ButtonSize = 58,      -- tamano del boton flotante (pixeles)
    AccentColor = Color3.fromRGB(60, 140, 255),
}

local State = {
    Enabled = false,   -- funcion activa (boton flotante visible)
    Locked = false,    -- fijando al killer ahora mismo
}

local BIND_NAME = "NightfallSlashAimlock"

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
    Footer = "Slash Aimlock | Forsaken",
    ToggleKeybind = Enum.KeyCode.RightControl,
    Center = true,
    AutoShow = true,
    NotifySide = "Right",
})

local Tab = Window:AddTab("Shedletsky", "crosshair")
local Main = Tab:AddLeftGroupbox("Slash Aimlock")

local ok, err = pcall(function()

    --==================================================
    -- OBJETIVO
    --==================================================

    local currentTarget = nil

    local function killersFolder()
        local playersFolder = Workspace:FindFirstChild("Players")
        return playersFolder and playersFolder:FindFirstChild("Killers")
    end

    local function validTarget(model, root)
        if not model or not model.Parent then return false end

        local humanoid = model:FindFirstChildOfClass("Humanoid")
        local killerRoot = model:FindFirstChild("HumanoidRootPart")
        if not humanoid or humanoid.Health <= 0 or not killerRoot then return false end

        return (killerRoot.Position - root.Position).Magnitude <= Config.MaxDistance
    end

    -- el killer mas cercano dentro de la distancia maxima
    local function pickTarget(root)
        local folder = killersFolder()
        if not folder then return nil end

        local best, bestDistance = nil, Config.MaxDistance

        for _, killer in ipairs(folder:GetChildren()) do
            local killerRoot = killer:FindFirstChild("HumanoidRootPart")
            local humanoid = killer:FindFirstChildOfClass("Humanoid")

            if killerRoot and humanoid and humanoid.Health > 0 then
                local distance = (killerRoot.Position - root.Position).Magnitude
                if distance < bestDistance then
                    best, bestDistance = killer, distance
                end
            end
        end

        return best
    end

    --==================================================
    -- FIJAR: cuerpo + camara a la vez (cada frame, despues del script de camara del juego)
    --==================================================

    local function step()
        local camera = Workspace.CurrentCamera
        local character = LocalPlayer.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        local root = character and character:FindFirstChild("HumanoidRootPart")

        if not camera or not humanoid or not root or humanoid.Health <= 0 then return end

        -- mantiene el mismo killer mientras siga siendo valido
        if not validTarget(currentTarget, root) then
            currentTarget = pickTarget(root)
        end

        local targetRoot = currentTarget and currentTarget:FindFirstChild("HumanoidRootPart")
        if not targetRoot then
            humanoid.AutoRotate = true
            return
        end

        local targetPos = targetRoot.Position + Vector3.new(0, Config.AimHeight, 0)

        -- CUERPO: gira hacia el killer (solo horizontal)
        humanoid.AutoRotate = false
        local flat = Vector3.new(targetPos.X, root.Position.Y, targetPos.Z)
        if (flat - root.Position).Magnitude > 0.1 then
            root.CFrame = CFrame.lookAt(root.Position, flat)
        end

        -- CAMARA: se queda detras de tu personaje, mirando al killer
        local focus = camera.Focus.Position
        local distance = math.clamp((camera.CFrame.Position - focus).Magnitude, 4, 25)
        local toTarget = targetPos - focus

        if toTarget.Magnitude > 0.1 then
            local direction = toTarget.Unit
            local cameraPos = focus - direction * distance
            camera.CFrame = CFrame.lookAt(cameraPos, cameraPos + direction)
        end
    end

    local buttonRef = nil

    local function updateButton()
        if not buttonRef then return end

        if State.Locked then
            buttonRef.Text = "LOCKED"
            buttonRef.BackgroundColor3 = Config.AccentColor
        else
            buttonRef.Text = "LOCK"
            buttonRef.BackgroundColor3 = Color3.fromRGB(10, 20, 48)
        end
    end

    local function setLocked(value)
        State.Locked = value
        currentTarget = nil

        pcall(function() RunService:UnbindFromRenderStep(BIND_NAME) end)

        if value then
            RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 1, step)
        else
            -- devuelve el giro normal del personaje
            local character = LocalPlayer.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            if humanoid then
                humanoid.AutoRotate = true
            end
        end

        updateButton()
    end

    --==================================================
    -- BOTON FLOTANTE (arrastrable)
    --==================================================

    local screenGui = nil
    local uiConns = {}

    local function guiParent()
        local okParent, parent = pcall(function()
            return (gethui and gethui()) or CoreGui
        end)
        return okParent and parent or CoreGui
    end

    local function destroyButton()
        for _, connection in ipairs(uiConns) do
            connection:Disconnect()
        end
        table.clear(uiConns)

        if screenGui then
            pcall(function() screenGui:Destroy() end)
            screenGui = nil
        end
        buttonRef = nil
    end

    local function createButton()
        destroyButton()

        screenGui = Instance.new("ScreenGui")
        screenGui.Name = "NightfallSlashLock"
        screenGui.ResetOnSpawn = false
        screenGui.IgnoreGuiInset = true
        screenGui.DisplayOrder = 50
        screenGui.Parent = guiParent()

        local button = Instance.new("TextButton")
        button.Name = "LockButton"
        button.Size = UDim2.fromOffset(Config.ButtonSize, Config.ButtonSize)
        button.Position = UDim2.new(1, -(Config.ButtonSize + 30), 0.4, 0)
        button.AutoButtonColor = false
        button.BackgroundTransparency = 0.1
        button.BorderSizePixel = 0
        button.Font = Enum.Font.GothamBold
        button.TextSize = 12
        button.TextColor3 = Color3.new(1, 1, 1)
        button.Parent = screenGui

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(1, 0)
        corner.Parent = button

        local stroke = Instance.new("UIStroke")
        stroke.Color = Config.AccentColor
        stroke.Thickness = 2
        stroke.Parent = button

        buttonRef = button
        updateButton()

        -- arrastrar con el dedo; un toque corto activa/desactiva el lock
        local dragging, moved = false, false
        local dragStart, startPos

        uiConns[#uiConns + 1] = button.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then

                dragging, moved = true, false
                dragStart = input.Position
                startPos = button.Position

                local changed
                changed = input.Changed:Connect(function()
                    if input.UserInputState == Enum.UserInputState.End then
                        changed:Disconnect()
                        dragging = false
                        if not moved then
                            setLocked(not State.Locked)
                        end
                    end
                end)
            end
        end)

        uiConns[#uiConns + 1] = UserInputService.InputChanged:Connect(function(input)
            if not dragging then return end

            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseMovement then

                local delta = input.Position - dragStart
                if delta.Magnitude > 8 then
                    moved = true
                end

                if moved then
                    button.Position = UDim2.new(
                        startPos.X.Scale, startPos.X.Offset + delta.X,
                        startPos.Y.Scale, startPos.Y.Offset + delta.Y
                    )
                end
            end
        end)
    end

    local function setEnabled(value)
        State.Enabled = value

        if value then
            createButton()
        else
            setLocked(false)
            destroyButton()
        end
    end

    --==================================================
    -- UI
    --==================================================

    Main:AddToggle("SlashAimlock", {
        Text = "Slash Aimlock",
        Tooltip = "Shows a floating LOCK button. While locked, your body and camera follow the nearest killer.",
        Default = false,
        Callback = function(Value)
            setEnabled(Value)
        end,
    })

    Main:AddSlider("SlashLockDistance", {
        Text = "Max distance",
        Default = Config.MaxDistance,
        Min = 10,
        Max = 100,
        Rounding = 0,
        Suffix = " studs",
        Callback = function(Value)
            Config.MaxDistance = Value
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
