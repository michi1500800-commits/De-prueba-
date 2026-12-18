--==================================================
-- NIGHTFALL HUB | Auto Block v3.1 (hitbox + rango + estado + cooldown)
-- Bloquea al instante cuando:
--   A) el killer esta dentro del rango y sale un poco de hitbox
--   B) la hitbox (ahora o ya crecida) llega al rango, este donde este el killer
-- Incluye ESP azul del rango.
--==================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local CoreGui = game:GetService("CoreGui")
local Stats = game:GetService("Stats")

local LocalPlayer = Players.LocalPlayer

--==================================================
-- AJUSTES (el rango es una capsula alrededor de tu HumanoidRootPart)
--==================================================

local Config = {
    RangeRadius = 3.6,    -- radio de la capsula (studs)
    RangeHeight = 8.5,    -- alto total de la capsula (studs)
    KillerReach = 1.5,    -- cuerpo del killer: cuenta como "dentro" si lo toca
    WatchTime = 0.6,      -- segundos que se vigila cada hitbox
    Guard = 0.15,         -- minimo entre dos pulsaciones de Block
    ESPColor = Color3.fromRGB(60, 140, 255),
    ESPTransparency = 0.7,
    Debug = false,
}

local State = {
    Enabled = false,
    ESP = true,
}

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
    Footer = "Auto Block | Forsaken",
    ToggleKeybind = Enum.KeyCode.RightControl,
    Center = true,
    AutoShow = true,
    NotifySide = "Right",
})

local Tab = Window:AddTab("Auto Block", "shield")
local Main = Tab:AddLeftGroupbox("Auto Block")

local function notify(text)
    Library:Notify({Title = "NIGHTFALL HUB", Description = tostring(text), Time = 4})
end

local function dbg(...)
    if Config.Debug then
        print("[NIGHTFALL AB]", ...)
    end
end

local ok, err = pcall(function()

    --==================================================
    -- UTILIDADES
    --==================================================

    local function normalize(text)
        return (string.lower(tostring(text)):gsub("[^%w]", ""))
    end

    local function getMyRoot()
        local character = LocalPlayer.Character
        return character and character:FindFirstChild("HumanoidRootPart")
    end

    local pingCache, pingTime = 0, 0

    local function getPing()
        local now = os.clock()
        if now - pingTime > 0.25 then
            pingTime = now
            local okPing, value = pcall(function()
                return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
            end)
            if okPing and type(value) == "number" then
                pingCache = value / 1000
            end
        end
        return pingCache
    end

    -- margen extra por ping: te mueves mientras el golpe te llega
    local function lagMargin(root)
        local v = root.AssemblyLinearVelocity
        local speed = Vector3.new(v.X, 0, v.Z).Magnitude
        return 0.5 + math.min(speed * getPing(), 3)
    end

    -- tamanos finales de hitbox ya medidos (solo lectura, del script anterior)
    local HitboxMax = {}
    pcall(function()
        if isfile and isfile("MiniBlock/Data.json") then
            local data = HttpService:JSONDecode(readfile("MiniBlock/Data.json"))
            for key, size in pairs(data.Box or {}) do
                if type(size) == "table" and #size == 3 then
                    HitboxMax[key] = Vector3.new(size[1], size[2], size[3])
                end
            end
        end
    end)

    --==================================================
    -- RANGO (capsula vertical centrada en tu root)
    --==================================================

    local function halfSegment()
        return math.max(Config.RangeHeight / 2 - Config.RangeRadius, 0)
    end

    -- un punto (por ejemplo el killer) esta dentro del rango
    local function pointInRange(point, root, extra)
        local c = root.Position
        local dy = math.max(math.abs(point.Y - c.Y) - halfSegment(), 0)
        local dx, dz = point.X - c.X, point.Z - c.Z
        return math.sqrt(dx * dx + dy * dy + dz * dz) <= Config.RangeRadius + extra
    end

    -- una caja (hitbox con su tamano) toca el rango
    local function boxReachesRange(cf, size, root, extra)
        local half = size / 2
        local c = root.Position
        local seg = halfSegment()
        local a = c - Vector3.new(0, seg, 0)
        local b = c + Vector3.new(0, seg, 0)
        local reach = Config.RangeRadius + extra

        for i = 0, 4 do
            local l = cf:PointToObjectSpace(a:Lerp(b, i / 4))
            local ox = math.max(math.abs(l.X) - half.X, 0)
            local oy = math.max(math.abs(l.Y) - half.Y, 0)
            local oz = math.max(math.abs(l.Z) - half.Z, 0)
            if ox * ox + oy * oy + oz * oz <= reach * reach then
                return true
            end
        end
        return false
    end

    --==================================================
    -- PULSAR EL BOTON BLOCK (senales de UI locales)
    --==================================================

    local blockButton = nil
    local lastPress = 0
    local warned = false

    local function guiTarget(button)
        if button:IsA("GuiButton") then
            return button
        end
        return button:FindFirstChildWhichIsA("GuiButton", true) or button
    end

    local function findBlockButton()
        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not playerGui then return nil end

        local best, bestScore = nil, 0
        for _, d in ipairs(playerGui:GetDescendants()) do
            if d:IsA("GuiObject") then
                local name = string.lower(d.Name)
                local score = 0
                if name == "block" then
                    score = d:IsA("GuiButton") and 4 or 3
                elseif string.find(name, "block", 1, true) and d:IsA("GuiButton") then
                    score = 1
                end
                if score > bestScore then
                    best, bestScore = d, score
                end
            end
        end
        return best
    end

    local function fireSignal(button, name)
        local fired = 0
        pcall(function()
            local signal = button[name]
            if getconnections then
                for _, connection in ipairs(getconnections(signal)) do
                    pcall(connection.Fire, connection)
                    fired += 1
                end
            elseif firesignal then
                firesignal(signal)
                fired += 1
            end
        end)
        return fired
    end

    local function pressButton(target)
        local button = guiTarget(target)

        if fireSignal(button, "Activated") > 0 then return end
        if fireSignal(button, "MouseButton1Click") > 0 then return end
        if fireSignal(button, "MouseButton1Down") > 0 then
            fireSignal(button, "MouseButton1Up")
            return
        end

        -- respaldo: toque/clic simulado
        pcall(function()
            local vim = game:GetService("VirtualInputManager")
            local inset = GuiService:GetGuiInset()
            local pos = button.AbsolutePosition + button.AbsoluteSize / 2
            local x, y = pos.X, pos.Y + inset.Y

            if UserInputService.TouchEnabled then
                vim:SendTouchEvent(1, 0, x, y)
                vim:SendTouchEvent(1, 2, x, y)
            else
                vim:SendMouseButtonEvent(x, y, 0, true, game, 0)
                vim:SendMouseButtonEvent(x, y, 0, false, game, 0)
            end
        end)
    end

    --==================================================
    -- ESTADO Y COOLDOWN
    --==================================================

    local cooldownLabels, cooldownFor = {}, nil
    local lastBuild = 0
    local labelState, ignoredLabels = {}, {}

    -- guarda los textos que estan junto al boton Block (ahi sale el numero del cooldown)
    local function buildCooldownLabels(button)
        cooldownLabels = {}
        cooldownFor = button
        lastBuild = os.clock()

        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not playerGui then return end

        local size = math.max(button.AbsoluteSize.X, button.AbsoluteSize.Y)
        local limit = math.clamp(size * 0.8, 50, 110)
        local center = button.AbsolutePosition + button.AbsoluteSize / 2

        for _, d in ipairs(playerGui:GetDescendants()) do
            if (d:IsA("TextLabel") or d:IsA("TextButton")) and d ~= button then
                local textCenter = d.AbsolutePosition + d.AbsoluteSize / 2
                if (textCenter - center).Magnitude <= limit
                    and string.lower(d.Text) ~= "block" then
                    cooldownLabels[#cooldownLabels + 1] = d
                end
            end
        end

        dbg("textos junto al Block:", #cooldownLabels)
    end

    -- true + segundos restantes si el Block esta en cooldown
    local function blockOnCooldown(button)
        local now = os.clock()

        if cooldownFor ~= button or (#cooldownLabels == 0 and now - lastBuild > 3) then
            buildCooldownLabels(button)
        end

        local value = nil

        for _, label in ipairs(cooldownLabels) do
            if label.Parent and label.Visible and label.TextTransparency < 1
                and not ignoredLabels[label] then

                -- solo cuenta un numero solo con "s" opcional ("26" o "26s"); nada de "70 ms", "44 fps", etc.
                local text = string.lower((string.gsub(label.Text, "%s", "")))
                local numberText = string.match(text, "^(%d+%.?%d*)s?$")
                local n = numberText and tonumber(numberText)

                if n and n > 0 and n <= 120 then
                    local state = labelState[label]

                    if not state then
                        state = {value = n, changed = now, seen = now}
                        labelState[label] = state
                    else
                        -- un cooldown solo baja; si sube enseguida es otro contador (ping, fps...)
                        if n > state.value + 0.5 and now - state.seen < 2 then
                            ignoredLabels[label] = true
                            dbg("texto ignorado (no es cooldown):", label.Text)
                            state = nil
                        elseif n ~= state.value then
                            state.value = n
                            state.changed = now
                        end

                        if state then
                            state.seen = now
                        end
                    end

                    -- un numero que no baja en 3 s tampoco es un cooldown
                    if state and now - state.changed <= 3 and not value then
                        value = n
                    end
                else
                    labelState[label] = nil
                end
            end
        end

        if value then
            return true, value
        end
        return false
    end

    -- puedes actuar: vivo y sin stun
    local function canAct()
        local character = LocalPlayer.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")

        if not humanoid or humanoid.Health <= 0 then
            return false, "estas muerto"
        end

        for _, name in ipairs({"Stunned", "Stun", "IsStunned"}) do
            if character:GetAttribute(name) == true or humanoid:GetAttribute(name) == true then
                return false, "estas stuneado"
            end
        end

        return true
    end

    local function pressBlock(reason)
        local now = os.clock()
        if now - lastPress < Config.Guard then
            dbg("ignorado (ya se bloqueo hace un momento):", reason)
            return
        end

        local alive, why = canAct()
        if not alive then
            dbg("no bloquea:", why)
            return
        end

        if not blockButton or not blockButton.Parent then
            blockButton = findBlockButton()
        end

        if not blockButton then
            if not warned then
                warned = true
                notify("No se encontro el boton Block.")
            end
            return
        end

        local cooling, left = blockOnCooldown(blockButton)
        if cooling then
            dbg("no bloquea: Block en cooldown (" .. tostring(left) .. " s)")
            return
        end

        lastPress = now
        local button = blockButton

        dbg("BLOCK ->", reason)

        task.spawn(function()
            pcall(pressButton, button)
        end)
    end

    --==================================================
    -- DETECCION POR HITBOX
    --==================================================

    local hitboxConn = nil
    local hitboxSeen = setmetatable({}, {__mode = "k"})

    -- killer dueno de la hitbox (por antepasado, o el mas cercano a ella)
    local function hitboxOwner(part)
        local playersFolder = Workspace:FindFirstChild("Players")
        local killersFolder = playersFolder and playersFolder:FindFirstChild("Killers")
        local survivorsFolder = playersFolder and playersFolder:FindFirstChild("Survivors")

        if survivorsFolder and part:IsDescendantOf(survivorsFolder) then
            return nil
        end
        if not killersFolder then
            return nil
        end

        local model = part:FindFirstAncestorOfClass("Model")
        while model do
            if model.Parent == killersFolder then
                return model, model:FindFirstChild("HumanoidRootPart")
            end
            model = model:FindFirstAncestorOfClass("Model")
        end

        local best, bestRoot, bestDistance = nil, nil, 14
        for _, killer in ipairs(killersFolder:GetChildren()) do
            local killerRoot = killer:FindFirstChild("HumanoidRootPart")
            if killerRoot then
                local distance = (killerRoot.Position - part.Position).Magnitude
                if distance < bestDistance then
                    best, bestRoot, bestDistance = killer, killerRoot, distance
                end
            end
        end
        return best, bestRoot
    end

    local function watchHitbox(part)
        if hitboxSeen[part] then return end
        hitboxSeen[part] = true

        task.spawn(function()
            local started = os.clock()
            local lastSize, lastTime = part.Size, started
            local growth = Vector3.new(0, 0, 0)
            local blocked = false
            local confirm = 0
            local lastReason = "sin killer"

            -- se revisa YA (sin esperar un frame) y luego cada Heartbeat
            while not blocked and part.Parent and State.Enabled
                and os.clock() - started <= Config.WatchTime do

                local now = os.clock()
                local size = part.Size
                local dt = now - lastTime

                -- cuanto crece la hitbox por segundo (nunca negativo)
                if dt > 0.004 then
                    local rate = (size - lastSize) / dt
                    growth = Vector3.new(math.max(rate.X, 0), math.max(rate.Y, 0), math.max(rate.Z, 0))
                    lastSize, lastTime = size, now
                end

                local killer, killerRoot = hitboxOwner(part)
                local root = getMyRoot()

                if killer and killerRoot and root then
                    local margin = lagMargin(root)

                    -- A) el killer esta dentro del rango: bloquea con el primer pedacito de hitbox
                    if pointInRange(killerRoot.Position, root, Config.KillerReach + margin) then
                        blocked = true
                        pressBlock("killer en rango | " .. killer.Name)

                    -- B) la hitbox ya toca el rango
                    elseif boxReachesRange(part.CFrame, size, root, margin) then
                        blocked = true
                        pressBlock("hitbox toca el rango | " .. killer.Name)

                    -- C) la hitbox va a llegar al rango (tamano esperado);
                    -- aqui se pide confirmarlo 2 frames seguidos para no gastar el Block en fintas
                    else
                        local look = math.clamp(getPing() + 0.1, 0.05, 0.4)
                        local expected = size + growth * look
                        local learned = HitboxMax[normalize(killer.Name) .. "|" .. part.Name]

                        if learned then
                            expected = Vector3.new(
                                math.max(expected.X, learned.X),
                                math.max(expected.Y, learned.Y),
                                math.max(expected.Z, learned.Z)
                            )
                        end

                        if boxReachesRange(part.CFrame, expected, root, margin) then
                            confirm += 1
                            lastReason = "llegaria al rango pero no se confirmo (finta?)"

                            if confirm >= 2 then
                                blocked = true
                                pressBlock("hitbox llegara al rango | " .. killer.Name)
                            end
                        else
                            confirm = 0
                            lastReason = "la hitbox no llega al rango"
                        end
                    end
                end

                if not blocked then
                    RunService.Heartbeat:Wait()
                end
            end

            if not blocked then
                dbg("hitbox descartada:", lastReason)
            end
        end)
    end

    local function onDescendant(inst)
        if not inst:IsA("BasePart") then return end
        if not string.find(string.lower(inst.Name), "hitbox", 1, true) then return end

        local character = LocalPlayer.Character
        if character and inst:IsDescendantOf(character) then return end

        watchHitbox(inst)
    end

    local function setEnabled(value)
        State.Enabled = value
        warned = false

        if hitboxConn then
            hitboxConn:Disconnect()
            hitboxConn = nil
        end

        if value then
            blockButton = findBlockButton()
            if blockButton then
                buildCooldownLabels(blockButton)
            end
            hitboxConn = Workspace.DescendantAdded:Connect(function(inst)
                pcall(onDescendant, inst)
            end)
        end
    end

    --==================================================
    -- ESP DEL RANGO (azul)
    --==================================================

    local espObjects = {}

    local function clearESP()
        for _, object in ipairs(espObjects) do
            pcall(function() object:Destroy() end)
        end
        table.clear(espObjects)
    end

    local function espParent()
        local okParent, parent = pcall(function()
            return (gethui and gethui()) or CoreGui
        end)
        return okParent and parent or CoreGui
    end

    local function buildESP()
        clearESP()
        if not State.ESP then return end

        local root = getMyRoot()
        if not root then return end

        local radius = Config.RangeRadius
        local seg = halfSegment()
        local parent = espParent()

        local function style(adornment)
            adornment.Adornee = root
            adornment.Color3 = Config.ESPColor
            adornment.Transparency = Config.ESPTransparency
            adornment.AlwaysOnTop = true
            adornment.ZIndex = 1
            adornment.Parent = parent
            espObjects[#espObjects + 1] = adornment
        end

        -- capsula = cilindro vertical + dos esferas
        if seg > 0 then
            local cylinder = Instance.new("CylinderHandleAdornment")
            cylinder.Radius = radius
            cylinder.Height = seg * 2
            cylinder.CFrame = CFrame.Angles(math.rad(90), 0, 0)
            style(cylinder)
        end

        for _, sign in ipairs({1, -1}) do
            local sphere = Instance.new("SphereHandleAdornment")
            sphere.Radius = radius
            sphere.CFrame = CFrame.new(0, sign * seg, 0)
            style(sphere)
        end
    end

    local charConn = LocalPlayer.CharacterAdded:Connect(function(character)
        character:WaitForChild("HumanoidRootPart", 10)
        task.wait()
        buildESP()
    end)

    --==================================================
    -- UI
    --==================================================

    Main:AddToggle("AutoBlock", {
        Text = "Auto Block",
        Tooltip = "Blocks instantly when a killer hitbox is about to reach your block range, or the killer is inside it.",
        Default = false,
        Callback = function(Value)
            setEnabled(Value)
        end,
    })

    Main:AddToggle("RangeESP", {
        Text = "Range ESP",
        Tooltip = "Shows your block range in blue.",
        Default = State.ESP,
        Callback = function(Value)
            State.ESP = Value
            buildESP()
        end,
    })

    Main:AddToggle("Debug", {
        Text = "Debug",
        Tooltip = "Prints why it blocked or didn't block to the console.",
        Default = Config.Debug,
        Callback = function(Value)
            Config.Debug = Value
        end,
    })

    pcall(function()
        Library:OnUnload(function()
            setEnabled(false)
            clearESP()
            charConn:Disconnect()
        end)
    end)

    buildESP()
end)

if not ok then
    warn("NIGHTFALL HUB: " .. tostring(err))
end
