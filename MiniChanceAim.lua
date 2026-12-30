-- MINI CHANCE AIMLOCK (prueba aparte)
-- Aimlock del One Shot de Chance, rehecho desde cero:
--   * limite fijo: 90 studs
--   * reacciona al instante (AnimationPlayed, sin esperar ciclos)
--   * prediccion con velocidad suavizada: si el killer frena o gira,
--     apunta a donde esta; de cerca casi no predice
--   * sin temblor: AutoRotate apagado y sin velocidad angular
--   * snap final: en los ultimos milisegundos apunta a la posicion mas fresca
--   * Skin Scanner interno (aprende el ID de cada skin de Chance)
-- Todo se ajusta con sliders, menos el largo minimo/maximo del Skin Scanner
-- (esos van fijos en el codigo).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

--==================================================
-- VALORES FIJOS (no son opciones)
--==================================================

local MAX_RANGE = 90          -- studs: limite del Aimlock (slider)
local MIN_LENGTH = 0.8        -- largo minimo de una animacion de disparo (fijo)
local MAX_LENGTH = 1.1        -- largo maximo de una animacion de disparo (fijo)
local EXTRA_TIME = 0.15       -- se sigue apuntando un poco despues de la animacion
local SNAP_WINDOW = 0.15      -- ultimos segundos antes del disparo: snap fresco
local MAX_LEAD = 0.6          -- maximo que se predice hacia adelante (s)
local CLOSE_NO_PREDICT = 8    -- de mas cerca que esto no se predice
local CLOSE_FULL_PREDICT = 33 -- a partir de aqui se predice completo
local MIN_SPEED = 3           -- por debajo de esto se considera quieto
local HISTORY_TIME = 0.24     -- ventana para medir la velocidad
local DEFAULT_LENGTH = 1.0    -- si el largo tarda en cargar
local predictionOn = true
local snapOn = true

local DATA_FILE = "NightfallChanceAim.json"

-- IDs conocidos del One Shot (inicio). El final y el Coin Flip nunca cuentan.
local ShotIds = {
    ["rbxassetid://133491532453922"] = true,
}

local BlockedIds = {
    ["rbxassetid://88851377209988"] = true, -- Coin Flip
    ["rbxassetid://90499469533503"] = true, -- One Shot final
}

--==================================================
-- ESTADO
--==================================================

local enabled = false
local lockEnd = 0
local lockStart = 0
local lockLength = DEFAULT_LENGTH
local lockTarget = nil
local lockRoot = nil
local locking = false
local savedAutoRotate = nil
local connections = {}
local histories = setmetatable({}, {__mode = "k"})
local armedUntil = 0
local sightings = {}

local Window = Library:CreateWindow({Title = "Mini Chance Aimlock", Footer = "Forsaken test"})
local Tab = Window:AddTab("Chance", "crosshair")
local Box = Tab:AddLeftGroupbox("Aimlock")
local status = Box:AddLabel("Status: off", true)
local lastText = ""

local function say(text)
    if text ~= lastText then
        lastText = text
        pcall(function() status:SetText("Status: " .. text) end)
    end
end

--==================================================
-- SKIN SCANNER (interno)
--==================================================

local function saveLearned()
    pcall(function()
        local list = {}

        for id in pairs(ShotIds) do
            list[#list + 1] = id
        end

        writefile(DATA_FILE, HttpService:JSONEncode(list))
    end)
end

pcall(function()
    if isfile and isfile(DATA_FILE) then
        for _, id in ipairs(HttpService:JSONDecode(readfile(DATA_FILE))) do
            if not BlockedIds[id] then
                ShotIds[id] = true
            end
        end
    end
end)

local function holdingItem()
    local character = LocalPlayer.Character

    return character ~= nil and character:FindFirstChildOfClass("Tool") ~= nil
end

local function lengthOk(length)
    return length >= MIN_LENGTH and length <= MAX_LENGTH
end

-- aprende el ID si la animacion es un disparo: dura lo correcto, no es un
-- objeto, y o bien acabas de tocar el boton One Shot o se repite
local function tryLearn(id, track)
    if ShotIds[id] or BlockedIds[id] or holdingItem() then
        return
    end

    if track.Looped or not lengthOk(track.Length) then
        return
    end

    local priority = track.Priority

    if priority == Enum.AnimationPriority.Core
        or priority == Enum.AnimationPriority.Idle
        or priority == Enum.AnimationPriority.Movement then
        return
    end

    sightings[id] = (sightings[id] or 0) + 1

    if os.clock() <= armedUntil or sightings[id] >= 2 then
        ShotIds[id] = true
        saveLearned()
        print("[ChanceAim] learned shot animation: " .. id
            .. string.format(" (%.2f s)", track.Length))
    end
end

-- engancha el boton "One Shot" para saber cuando lo tocas
local hooked = setmetatable({}, {__mode = "k"})

local function hookButtons()
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")

    for _, object in ipairs(playerGui and playerGui:GetDescendants() or {}) do
        if object:IsA("GuiButton") and not hooked[object] then
            local name = string.gsub(string.lower(object.Name), "[%s_]", "")
            local text = object:IsA("TextButton")
                and string.gsub(string.lower(object.Text), "[%s_]", "") or ""

            if name == "oneshot" or text == "oneshot" then
                hooked[object] = true
                table.insert(connections, object.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.Touch
                        or input.UserInputType == Enum.UserInputType.MouseButton1 then
                        armedUntil = os.clock() + 3
                    end
                end))
            end
        end
    end
end

--==================================================
-- OBJETIVO Y PREDICCION
--==================================================

local function isChance(character)
    return character ~= nil
        and character.Parent ~= nil
        and character.Parent.Name == "Survivors"
        and string.find(character.Name, "Chance", 1, true) ~= nil
end

-- solo killers de verdad (los clones de Noli no son de ningun jugador)
local function killerRoots()
    local folder = workspace:FindFirstChild("Players")
    local killers = folder and folder:FindFirstChild("Killers")
    local result = {}

    for _, model in ipairs(killers and killers:GetChildren() or {}) do
        if model:IsA("Model") and Players:GetPlayerFromCharacter(model) then
            local part = model:FindFirstChild("HumanoidRootPart")

            if part then
                result[#result + 1] = part
            end
        end
    end

    return result
end

-- guarda las posiciones recientes de cada killer para medir su velocidad
local function record()
    local now = os.clock()

    for _, part in ipairs(killerRoots()) do
        local history = histories[part]

        if not history then
            history = {}
            histories[part] = history
        end

        history[#history + 1] = {t = now, p = part.Position}

        while #history > 2 and now - history[1].t > HISTORY_TIME * 1.5 do
            table.remove(history, 1)
        end
    end
end

-- velocidad suavizada; si el killer frena o cambia de direccion, cero
local function velocityOf(part)
    local history = histories[part]

    if not history or #history < 4 then
        return Vector3.zero
    end

    local now = os.clock()
    local first, middle = nil, nil
    local last = history[#history]

    for _, sample in ipairs(history) do
        if now - sample.t <= HISTORY_TIME then
            first = first or sample

            if not middle and sample.t >= first.t + (last.t - first.t) / 2 then
                middle = sample
            end
        end
    end

    if not first or not middle or last.t - first.t < 0.08
        or middle.t - first.t < 0.03 or last.t - middle.t < 0.03 then
        return Vector3.zero
    end

    local v1 = (middle.p - first.p) / (middle.t - first.t)
    local v2 = (last.p - middle.p) / (last.t - middle.t)

    v1 = Vector3.new(v1.X, 0, v1.Z)
    v2 = Vector3.new(v2.X, 0, v2.Z)

    if v1.Magnitude < MIN_SPEED or v2.Magnitude < MIN_SPEED then
        return Vector3.zero
    end

    -- iba hacia un lado y ahora va hacia otro: no se predice
    if v1.Unit:Dot(v2.Unit) < 0.75 then
        return Vector3.zero
    end

    return v2
end

local function pickTarget(root)
    local best, bestDistance = nil, MAX_RANGE

    for _, part in ipairs(killerRoots()) do
        local distance = (part.Position - root.Position).Magnitude

        if distance <= bestDistance then
            best, bestDistance = part, distance
        end
    end

    return best
end

local function aimPoint(root, target, now)
    local distance = (target.Position - root.Position).Magnitude
    local remaining = math.max(0, lockStart + lockLength - now)
    local ping = LocalPlayer:GetNetworkPing()
    local snapping = snapOn and remaining <= SNAP_WINDOW

    if not predictionOn then
        return target.Position
    end

    -- snap final: solo se compensa el ping con la posicion mas fresca
    local lead = snapping and ping or (remaining + ping)
    lead = math.min(lead, MAX_LEAD)

    -- de cerca casi no se predice (ahi se pasaba de largo)
    local span = math.max(CLOSE_FULL_PREDICT - CLOSE_NO_PREDICT, 1)
    local scale = math.clamp((distance - CLOSE_NO_PREDICT) / span, 0, 1)

    return target.Position + velocityOf(target) * lead * scale
end

--==================================================
-- BLOQUEO DEL CUERPO (sin temblor)
--==================================================

local function releaseLock()
    locking = false
    lockTarget = nil

    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")

    if humanoid and savedAutoRotate ~= nil then
        humanoid.AutoRotate = savedAutoRotate
    end

    savedAutoRotate = nil
    say("waiting for One Shot")
end

local function applyLock()
    if not locking then
        return
    end

    local now = os.clock()
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")

    if now > lockEnd or not root or not lockTarget or not lockTarget.Parent then
        return releaseLock()
    end

    local point = aimPoint(root, lockTarget, now)
    local flat = Vector3.new(point.X, root.Position.Y, point.Z)

    if (flat - root.Position).Magnitude > 0.1 then
        root.CFrame = CFrame.lookAt(root.Position, flat)
    end

    -- sin giros residuales: eso era el temblor
    root.AssemblyAngularVelocity = Vector3.zero
end

local function startLock(length)
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")

    if not root or not humanoid then
        return
    end

    local target = pickTarget(root)

    if not target then
        return say("no killer within " .. MAX_RANGE .. " studs")
    end

    if savedAutoRotate == nil then
        savedAutoRotate = humanoid.AutoRotate
    end

    humanoid.AutoRotate = false

    lockTarget = target
    lockStart = os.clock()
    lockLength = length
    lockEnd = lockStart + length + EXTRA_TIME
    locking = true

    say(string.format("locking (%d studs)",
        math.floor((target.Position - root.Position).Magnitude)))
end

--==================================================
-- DETECCION DEL DISPARO
--==================================================

local function onTrack(track)
    local animation = track.Animation
    local id = animation and animation.AnimationId

    if not id or id == "" or BlockedIds[id] then
        return
    end

    task.spawn(function()
        -- el largo puede tardar unos frames en cargar
        local waited = 0

        while track.Length <= 0 and waited < 0.3 do
            waited += task.wait()
        end

        tryLearn(id, track)

        if ShotIds[id] and enabled and isChance(LocalPlayer.Character)
            and not holdingItem() then
            local length = track.Length > 0 and track.Length or DEFAULT_LENGTH

            startLock(length)
        end
    end)
end

local animatorConnection

local function hookCharacter(character)
    if animatorConnection then
        animatorConnection:Disconnect()
        animatorConnection = nil
    end

    task.spawn(function()
        local humanoid = character:WaitForChild("Humanoid", 10)
        local animator = humanoid and humanoid:WaitForChild("Animator", 10)

        if animator then
            animatorConnection = animator.AnimationPlayed:Connect(onTrack)
        end
    end)
end

if LocalPlayer.Character then
    hookCharacter(LocalPlayer.Character)
end

table.insert(connections, LocalPlayer.CharacterAdded:Connect(hookCharacter))

--==================================================
-- BUCLES
--==================================================

table.insert(connections, RunService.Heartbeat:Connect(function()
    record()
    applyLock()
end))

table.insert(connections, RunService.RenderStepped:Connect(applyLock))

task.spawn(function()
    while not Library.Unloaded do
        pcall(hookButtons)
        task.wait(2)
    end
end)

--==================================================
-- INTERFAZ (solo el interruptor)
--==================================================

Box:AddToggle("ChanceAimlock", {
    Text = "Chance Aimlock",
    Tooltip = "Aims the One Shot at the nearest killer (max 90 studs).",
    Default = false,
    Callback = function(Value)
        enabled = Value

        if not Value then
            releaseLock()
            return say("off")
        end

        say("waiting for One Shot")
    end,
})

local TargetBox = Tab:AddRightGroupbox("Targeting")
local PredictBox = Tab:AddRightGroupbox("Prediction")
local TimingBox = Tab:AddLeftGroupbox("Timing")

TargetBox:AddSlider("CA_MaxRange", {
    Text = "Max Range", Default = MAX_RANGE, Min = 20, Max = 150,
    Rounding = 0, Suffix = " studs",
    Tooltip = "Killers farther than this are ignored.",
    Callback = function(Value) MAX_RANGE = Value end,
})

PredictBox:AddToggle("CA_Prediction", {
    Text = "Prediction", Default = true,
    Tooltip = "Leads the shot using the killer's smoothed speed.",
    Callback = function(Value) predictionOn = Value end,
})

PredictBox:AddSlider("CA_MaxLead", {
    Text = "Max Lead", Default = MAX_LEAD, Min = 0.1, Max = 1.5,
    Rounding = 2, Suffix = " s",
    Tooltip = "Most time ahead that is predicted.",
    Callback = function(Value) MAX_LEAD = Value end,
})

PredictBox:AddSlider("CA_CloseNoPredict", {
    Text = "No Prediction Under", Default = CLOSE_NO_PREDICT, Min = 0, Max = 40,
    Rounding = 0, Suffix = " studs",
    Tooltip = "Closer than this it aims at where the killer is.",
    Callback = function(Value) CLOSE_NO_PREDICT = Value end,
})

PredictBox:AddSlider("CA_CloseFullPredict", {
    Text = "Full Prediction Over", Default = CLOSE_FULL_PREDICT, Min = 5, Max = 80,
    Rounding = 0, Suffix = " studs",
    Tooltip = "From this distance on the prediction is complete.",
    Callback = function(Value) CLOSE_FULL_PREDICT = Value end,
})

PredictBox:AddSlider("CA_MinSpeed", {
    Text = "Min Killer Speed", Default = MIN_SPEED, Min = 0, Max = 20,
    Rounding = 1, Suffix = " studs/s",
    Tooltip = "Slower than this the killer counts as standing still.",
    Callback = function(Value) MIN_SPEED = Value end,
})

PredictBox:AddSlider("CA_HistoryTime", {
    Text = "Speed Window", Default = HISTORY_TIME, Min = 0.1, Max = 0.6,
    Rounding = 2, Suffix = " s",
    Tooltip = "How much recent movement is used to measure speed.",
    Callback = function(Value) HISTORY_TIME = Value end,
})

TimingBox:AddToggle("CA_Snap", {
    Text = "Final Snap", Default = true,
    Tooltip = "In the last moments before the shot it re-aims with the freshest position.",
    Callback = function(Value) snapOn = Value end,
})

TimingBox:AddSlider("CA_SnapWindow", {
    Text = "Snap Window", Default = SNAP_WINDOW, Min = 0.03, Max = 0.4,
    Rounding = 2, Suffix = " s",
    Callback = function(Value) SNAP_WINDOW = Value end,
})

TimingBox:AddSlider("CA_ExtraTime", {
    Text = "Extra Time", Default = EXTRA_TIME, Min = 0, Max = 0.6,
    Rounding = 2, Suffix = " s",
    Tooltip = "How long it keeps aiming after the animation ends.",
    Callback = function(Value) EXTRA_TIME = Value end,
})

pcall(function()
    Library:OnUnload(function()
        enabled = false
        releaseLock()

        if animatorConnection then
            animatorConnection:Disconnect()
        end

        for _, connection in ipairs(connections) do
            connection:Disconnect()
        end
    end)
end)
