--==================================================
-- NIGHTFALL HUB | Slash Aimlock v4 (Shedletsky)
-- Se fija SOLO cuando usas la habilidad Slash: gira tu CUERPO y la CAMARA hacia
-- el killer mas cercano al mismo tiempo, y se suelta solo despues de un momento.
-- Detecta el Slash de dos formas:
--   1) tocas / clicas el boton de Slash
--   2) aparece el cooldown del Slash (sirve tambien si lo usas con teclado)
--==================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

--==================================================
-- AJUSTES
--==================================================

local Config = {
    MaxDistance = 40,   -- distancia maxima al killer para fijarlo (studs)
    AimHeight = 0.5,    -- a que altura del killer apunta (studs sobre su root)
    LockTime = 1.2,     -- cuanto tiempo se queda fijado despues de usar Slash (segundos)
    Debug = false,
}

local State = {
    Enabled = false,    -- funcion activa
    Locked = false,     -- fijando al killer ahora mismo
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

local function notify(text)
    Library:Notify({Title = "NIGHTFALL HUB", Description = tostring(text), Time = 4})
end

local function dbg(...)
    if Config.Debug then
        print("[NIGHTFALL SLASH]", ...)
    end
end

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

    local lockUntil = 0
    local setLocked

    local function step()
        -- se suelta solo cuando pasa el tiempo
        if os.clock() >= lockUntil then
            setLocked(false)
            return
        end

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

    setLocked = function(value)
        if State.Locked == value then return end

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
            dbg("lock terminado")
        end
    end

    local lastTrigger = 0

    local function triggerLock(reason)
        if not State.Enabled then return end

        local now = os.clock()
        if now - lastTrigger < 1 then return end
        lastTrigger = now

        lockUntil = now + Config.LockTime
        dbg("Slash detectado:", reason)

        if not State.Locked then
            setLocked(true)
        end
    end

    --==================================================
    -- DETECTAR EL USO DEL SLASH
    --==================================================

    local slashContainer = nil
    local cooldownLabels = {}
    local lastFind, lastBuild = 0, 0
    local lastCooling = nil
    local warnedMissing = false
    local enabledAt = 0
    local pollConn, inputConn = nil, nil

    -- palabras de OTRAS habilidades/botones: sirven para no subir hasta el panel de todas las habilidades
    local OTHER_ABILITIES = {"chicken", "punch", "block", "charge", "sprint", "tripmine", "clone"}

    local function matchesOther(item)
        local text = ""
        if item:IsA("TextLabel") or item:IsA("TextButton") then
            text = string.lower(item.Text)
        end
        local name = string.lower(item.Name)

        for _, word in ipairs(OTHER_ABILITIES) do
            if string.find(name, word, 1, true) or string.find(text, word, 1, true) then
                return true
            end
        end
        return false
    end

    local function mentionsOther(object)
        if matchesOther(object) then return true end

        for _, d in ipairs(object:GetDescendants()) do
            if matchesOther(d) then
                return true
            end
        end
        return false
    end

    -- busca el objeto "Slash" y sube a su contenedor (el boton completo), sin pasar al panel de todas las habilidades
    local function findSlashButton()
        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not playerGui then return nil end

        local found, bestScore = nil, 0

        for _, d in ipairs(playerGui:GetDescendants()) do
            if d:IsA("GuiObject") then
                local name = string.lower(d.Name)
                local text = ""
                if d:IsA("TextLabel") or d:IsA("TextButton") then
                    text = string.lower(d.Text)
                end

                local score = 0
                if name == "slash" then
                    score = d:IsA("GuiButton") and 4 or 3
                elseif text == "slash" then
                    score = 2
                end

                if score > bestScore then
                    found, bestScore = d, score
                end
            end
        end

        if not found then return nil end

        local container = found
        while container.Parent and container.Parent:IsA("GuiObject") do
            if mentionsOther(container.Parent) then break end
            container = container.Parent
        end

        return container, found
    end

    -- textos que estan dentro del boton (ahi sale el numero del cooldown)
    local function buildCooldownLabels()
        cooldownLabels = {}
        lastBuild = os.clock()

        if not slashContainer then return end

        local function add(item)
            if (item:IsA("TextLabel") or item:IsA("TextButton")) and string.lower(item.Text) ~= "slash" then
                cooldownLabels[#cooldownLabels + 1] = item
            end
        end

        add(slashContainer)
        for _, d in ipairs(slashContainer:GetDescendants()) do
            add(d)
        end

        dbg("textos dentro del Slash:", #cooldownLabels)
    end

    -- segundos de cooldown si hay uno visible (solo cuenta un numero, con "s" opcional)
    local function cooldownLeft()
        for _, label in ipairs(cooldownLabels) do
            if label.Parent and label.Visible and label.TextTransparency < 1 then
                local text = string.lower((string.gsub(label.Text, "%s", "")))
                local n = tonumber(string.match(text, "^(%d+%.?%d*)s?$") or "")
                if n and n > 0 and n <= 120 then
                    return n
                end
            end
        end
        return nil
    end

    local function refreshSlash()
        lastFind = os.clock()

        local container, raw = findSlashButton()
        if container and container ~= slashContainer then
            slashContainer = container
            buildCooldownLabels()
            lastCooling = nil
            warnedMissing = false
            dbg("Slash:", raw:GetFullName(), "| contenedor:", container:GetFullName(), "| tamano:", container.AbsoluteSize)
        end
    end

    -- tocaste o clicaste el boton de Slash (Roblox dice que objetos hay bajo el dedo)
    local function touchedSlash(position)
        if not slashContainer or not slashContainer.Parent then return false end

        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not playerGui then return false end

        local inset = GuiService:GetGuiInset().Y

        -- la posicion del input puede venir con o sin el margen superior de Roblox
        for _, y in ipairs({position.Y, position.Y - inset}) do
            for _, object in ipairs(playerGui:GetGuiObjectsAtPosition(position.X, y)) do
                if object == slashContainer or object:IsDescendantOf(slashContainer) then
                    return true
                end
            end
        end

        return false
    end

    local wasPlaying, roundStart = false, 0

    -- en partida = estas vivo, dentro de los survivors y hay un killer en el mapa
    -- (en el lobby no hay killer; si estas muerto tampoco cuenta)
    local function inRound()
        local character = LocalPlayer.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if not humanoid or humanoid.Health <= 0 then return false end

        local playersFolder = Workspace:FindFirstChild("Players")
        local survivors = playersFolder and playersFolder:FindFirstChild("Survivors")
        local killers = playersFolder and playersFolder:FindFirstChild("Killers")
        if not survivors or not killers then return false end

        if not character:IsDescendantOf(survivors) then return false end

        return #killers:GetChildren() > 0
    end

    local function poll()
        local now = os.clock()

        -- cuando empieza una partida nueva, se reinicia el aviso
        local playing = inRound()
        if playing and not wasPlaying then
            roundStart = now
            warnedMissing = false
        end
        wasPlaying = playing

        if (not slashContainer or not slashContainer.Parent) and now - lastFind > 1.5 then
            slashContainer = nil
            refreshSlash()
        end

        -- el aviso solo sale si ya estas en partida, vivo, y llevas unos segundos sin que aparezca el boton
        if playing and not slashContainer and not warnedMissing and now - roundStart > 6 then
            warnedMissing = true
            notify("No encontre el boton de Slash. ¿Estas jugando Shedletsky?")
        end

        if not slashContainer then return end

        if #cooldownLabels == 0 and now - lastBuild > 3 then
            buildCooldownLabels()
        end

        -- el cooldown acaba de aparecer = se uso el Slash (por ejemplo con teclado)
        local left = cooldownLeft()
        local cooling = left ~= nil

        if lastCooling == nil then
            lastCooling = cooling
        else
            if cooling and not lastCooling and left >= 3 then
                triggerLock("cooldown")
            end
            lastCooling = cooling
        end
    end

    local function onInput(input)
        if not State.Enabled then return end

        local kind = input.UserInputType
        if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1 then return end

        local position = Vector2.new(input.Position.X, input.Position.Y)

        if Config.Debug then
            -- muestra que botones de habilidad hay bajo tu dedo (para ver si es el Slash)
            local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
            if playerGui then
                for _, object in ipairs(playerGui:GetGuiObjectsAtPosition(position.X, position.Y)) do
                    local path = object:GetFullName()
                    if string.find(string.lower(path), "ability", 1, true) then
                        dbg("toque sobre:", path)
                    end
                end
            end
        end

        if touchedSlash(position) and not cooldownLeft() then
            triggerLock("boton")
        end
    end

    local function setEnabled(value)
        State.Enabled = value

        if pollConn then
            pollConn:Disconnect()
            pollConn = nil
        end
        if inputConn then
            inputConn:Disconnect()
            inputConn = nil
        end

        if value then
            enabledAt = os.clock()
            warnedMissing = false
            slashContainer = nil
            lastCooling = nil
            refreshSlash()

            pollConn = RunService.Heartbeat:Connect(function()
                pcall(poll)
            end)
            inputConn = UserInputService.InputBegan:Connect(function(input)
                pcall(onInput, input)
            end)
        else
            setLocked(false)
        end
    end

    --==================================================
    -- UI
    --==================================================

    Main:AddToggle("SlashAimlock", {
        Text = "Slash Aimlock",
        Tooltip = "Locks your body and camera on the nearest killer only while you use Slash.",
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

    Main:AddSlider("SlashLockTime", {
        Text = "Lock time",
        Default = Config.LockTime,
        Min = 0.5,
        Max = 3,
        Rounding = 1,
        Suffix = " s",
        Callback = function(Value)
            Config.LockTime = Value
        end,
    })

    Main:AddToggle("SlashDebug", {
        Text = "Debug",
        Tooltip = "Prints when Slash is detected to the console.",
        Default = false,
        Callback = function(Value)
            Config.Debug = Value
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
