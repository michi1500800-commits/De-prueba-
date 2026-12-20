--==================================================
-- NIGHTFALL HUB | Auto Block v6 (animacion M1 + hitbox + rango ajustable)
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
    M1Window = 15,        -- una animacion que se repite 2 veces en este tiempo (s) cuenta como M1
    AnimDistance = 12,    -- distancia maxima del killer para bloquear al empezar su animacion
    WatchTime = 0.6,      -- segundos que se vigila cada hitbox
    Guard = 0.15,         -- minimo entre dos pulsaciones de Block
    ESPColor = Color3.fromRGB(60, 140, 255),
    ESPTransparency = 0.7,
    Debug = false,
}

local State = {
    Enabled = false,
    ESP = true,
    Early = true,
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
    -- APRENDIZAJE Y ANTICIPACION
    -- Aprende solo cuanto tarda cada ataque (animacion -> hitbox), y el tamano y
    -- la posicion de su hitbox. Con eso bloquea ANTES de que aparezca la hitbox.
    -- La clave usa el ID de la animacion, asi que cada skin se aprende sola.
    --==================================================

    local LEARN_FOLDER = "NightfallHub"
    local LEARN_FILE = "NightfallHub/AutoBlockLearn.json"
    local Learned = {}
    local recentTracks = setmetatable({}, {__mode = "k"})
    local earlyPressed = setmetatable({}, {__mode = "k"})
    local animConns = {}
    local saveQueued = false

    -- M1 de la partida actual: se reinicia cuando aparece un killer nuevo (siguiente partida)
    local m1Keys = {}
    local playHistory = {}

    local function resetKillerM1(killer)
        local prefix = normalize(killer.Name) .. "|"

        for key in pairs(m1Keys) do
            if string.sub(key, 1, #prefix) == prefix then
                m1Keys[key] = nil
            end
        end

        for key in pairs(playHistory) do
            if string.sub(key, 1, #prefix) == prefix then
                playHistory[key] = nil
            end
        end
    end

    pcall(function()
        if isfile and isfile(LEARN_FILE) then
            local data = HttpService:JSONDecode(readfile(LEARN_FILE))
            for key, a in pairs(data) do
                if type(a) == "table" and a.w and a.s and a.o and #a.s == 3 and #a.o == 12 then
                    Learned[key] = {
                        windup = a.w,
                        count = a.n or 1,
                        size = Vector3.new(a.s[1], a.s[2], a.s[3]),
                        offset = CFrame.new(table.unpack(a.o)),
                        off = 0,
                    }
                end
            end
        end
    end)

    local function saveLearned()
        if saveQueued then return end
        saveQueued = true

        task.delay(5, function()
            saveQueued = false
            pcall(function()
                if not writefile then return end
                if makefolder and isfolder and not isfolder(LEARN_FOLDER) then
                    makefolder(LEARN_FOLDER)
                end

                local out = {}
                for key, a in pairs(Learned) do
                    out[key] = {
                        w = a.windup,
                        n = a.count,
                        s = {a.size.X, a.size.Y, a.size.Z},
                        o = {a.offset:GetComponents()},
                    }
                end
                writefile(LEARN_FILE, HttpService:JSONEncode(out))
            end)
        end)
    end

    local function commitLearn(entry, windup, size, offset)
        local key = entry.key
        local d = Learned[key]

        if not d then
            Learned[key] = {windup = windup, size = size, offset = offset, count = 1, off = 0}
        elseif math.abs(d.windup - windup) > 0.15 then
            -- no coincide con lo aprendido; si pasa seguido, se aprende de nuevo desde cero
            d.off = (d.off or 0) + 1
            if d.off >= 3 then
                Learned[key] = {windup = windup, size = size, offset = offset, count = 1, off = 0}
            else
                return
            end
        else
            local n = d.count
            d.windup = (d.windup * n + windup) / (n + 1)
            d.size = d.size:Lerp(size, 1 / (n + 1))
            d.offset = d.offset:Lerp(offset, 1 / (n + 1))
            d.count = n + 1
        end

        dbg("aprendido:", key, "windup", string.format("%.2f", Learned[key].windup), "muestras", Learned[key].count)
        saveLearned()
    end

    -- cuando sale una hitbox, mira que animacion del killer acaba de empezar y aprende de ella
    local function startLearning(part, killer, killerRoot, started)
        local list = recentTracks[killer]
        if not list then return end

        local entry = nil
        for i = #list, 1, -1 do
            local age = started - list[i].start
            if age >= 0 and age <= 1.5 then
                entry = list[i]
                break
            end
        end

        if not entry or entry.learned then return end
        entry.learned = true

        local windup = started - entry.start

        task.spawn(function()
            local maxSize = part.Size
            local offset = killerRoot.CFrame:ToObjectSpace(part.CFrame)
            local t0 = os.clock()

            while part.Parent and os.clock() - t0 < 1.0 do
                local size = part.Size
                if size.Magnitude >= maxSize.Magnitude then
                    maxSize = size
                    offset = killerRoot.CFrame:ToObjectSpace(part.CFrame)
                end
                RunService.Heartbeat:Wait()
            end

            commitLearn(entry, windup, maxSize, offset)
        end)
    end

    -- animacion M1 detectada: bloquea al empezar (o con el tiempo aprendido, si ya se conoce)
    local function scheduleEarly(killer, entry)
        if not State.Enabled or not State.Early then return end

        local data = Learned[entry.key]
        local hasTiming = data and data.count >= 2

        task.spawn(function()
            if hasTiming then
                -- el Block tarda un ping en llegar al servidor: se pulsa ese tiempo antes del golpe
                local delay = math.max(data.windup - getPing() - 0.04, 0)

                while os.clock() - entry.start < delay do
                    if not entry.track.IsPlaying then
                        dbg("anticipado cancelado (finta):", killer.Name)
                        return
                    end
                    RunService.Heartbeat:Wait()
                end

                if not entry.track.IsPlaying then
                    dbg("anticipado cancelado (finta):", killer.Name)
                    return
                end
            end

            local root = getMyRoot()
            local killerRoot = killer:FindFirstChild("HumanoidRootPart")
            if not root or not killerRoot then return end

            local margin = lagMargin(root)
            local shouldBlock = false

            if pointInRange(killerRoot.Position, root, Config.KillerReach + margin) then
                shouldBlock = true
            elseif hasTiming then
                shouldBlock = boxReachesRange(killerRoot.CFrame * data.offset, data.size, root, margin)
            else
                -- todavia no se conoce su hitbox: killer cerca y mirando hacia ti
                local offset = root.Position - killerRoot.Position
                local distance = offset.Magnitude
                if distance > 0.01 then
                    local facing = killerRoot.CFrame.LookVector:Dot(offset / distance)
                    shouldBlock = distance <= math.max(Config.AnimDistance, Config.RangeRadius + Config.KillerReach) + margin and facing > 0
                end
            end

            if shouldBlock then
                earlyPressed[killer] = os.clock()
                pressBlock("animacion M1 | " .. killer.Name)
            else
                dbg("animacion M1: el golpe no te alcanza |", killer.Name)
            end
        end)
    end

    local function onTrackPlayed(killer, track)
        local animation = track.Animation
        local id = animation and animation.AnimationId or ""
        if id == "" or track.Looped then return end

        local entry = {
            track = track,
            id = id,
            start = os.clock(),
            key = normalize(killer.Name) .. "|" .. id,
        }

        local list = recentTracks[killer]
        if not list then
            list = {}
            recentTracks[killer] = list
        end

        list[#list + 1] = entry
        while #list > 8 do
            table.remove(list, 1)
        end

        -- una animacion corta que se repite 2 veces en 7 s cuenta como M1
        if track.Length <= 2.5 then
            local times = playHistory[entry.key]
            if not times then
                times = {}
                playHistory[entry.key] = times
            end

            times[#times + 1] = entry.start
            while #times > 0 and entry.start - times[1] > Config.M1Window do
                table.remove(times, 1)
            end

            if #times >= 2 and not m1Keys[entry.key] then
                m1Keys[entry.key] = true
                dbg("M1 detectado:", entry.key)
            end
        end

        if m1Keys[entry.key] then
            scheduleEarly(killer, entry)
        end
    end

    local function hookKiller(killer, animator)
        if animConns[animator] then return end

        resetKillerM1(killer)
        animConns[animator] = animator.AnimationPlayed:Connect(function(track)
            pcall(onTrackPlayed, killer, track)
        end)

        dbg("animaciones vigiladas:", killer.Name)
    end

    local function unhookAll()
        for animator, conn in pairs(animConns) do
            conn:Disconnect()
            animConns[animator] = nil
        end
    end

    local function hookExistingKillers()
        local playersFolder = Workspace:FindFirstChild("Players")
        local killersFolder = playersFolder and playersFolder:FindFirstChild("Killers")
        if not killersFolder then return end

        for _, killer in ipairs(killersFolder:GetChildren()) do
            local animator = killer:FindFirstChildWhichIsA("Animator", true)
            if animator then
                hookKiller(killer, animator)
            end
        end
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
            local learnStarted = false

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

                if killer and killerRoot and not learnStarted then
                    learnStarted = true
                    startLearning(part, killer, killerRoot, started)
                end

                if killer and earlyPressed[killer] and os.clock() - earlyPressed[killer] < 1.0 then
                    blocked = true
                    dbg("ya bloqueado por anticipacion |", killer.Name)
                end

                if not blocked and killer and killerRoot and root then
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
        if inst:IsA("Animator") then
            local model = inst:FindFirstAncestorOfClass("Model")
            if model and model.Parent and model.Parent.Name == "Killers" then
                hookKiller(model, inst)
            end
            return
        end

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
        unhookAll()

        if value then
            blockButton = findBlockButton()
            if blockButton then
                buildCooldownLabels(blockButton)
            end
            hitboxConn = Workspace.DescendantAdded:Connect(function(inst)
                pcall(onDescendant, inst)
            end)
            hookExistingKillers()
        end
    end

    --==================================================
    -- ESP DEL RANGO (azul)
    --==================================================

    local espObjects = {}
    local espConn = nil
    local espLast = 0

    local rayParams = RaycastParams.new()
    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    rayParams.RespectCanCollide = true

    local function clearESP()
        if espConn then
            espConn:Disconnect()
            espConn = nil
        end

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

    -- altura del piso respecto a tu root (el circulo queda un poquito arriba del piso)
    local function groundOffset(root)
        rayParams.FilterDescendantsInstances = {LocalPlayer.Character}
        local result = Workspace:Raycast(root.Position, Vector3.new(0, -10, 0), rayParams)
        if result then
            return result.Position.Y - root.Position.Y + 0.2
        end
        return -2.8
    end

    local function buildESP()
        clearESP()
        if not State.ESP then return end

        local root = getMyRoot()
        if not root then return end

        local radius = Config.RangeRadius
        local parent = espParent()

        local function style(adornment, transparency)
            adornment.Adornee = root
            adornment.Color3 = Config.ESPColor
            adornment.Transparency = transparency
            adornment.AlwaysOnTop = false
            adornment.ZIndex = 1
            adornment.Parent = parent
            espObjects[#espObjects + 1] = adornment
        end

        -- disco azul acostado en el piso + borde mas marcado
        local disc = Instance.new("CylinderHandleAdornment")
        disc.Radius = radius
        disc.Height = 0.1
        style(disc, 0.75)

        local ring = Instance.new("CylinderHandleAdornment")
        ring.Radius = radius
        ring.InnerRadius = math.max(radius - 0.3, 0)
        ring.Height = 0.15
        style(ring, 0.2)

        local function place()
            local frame = CFrame.new(0, groundOffset(root), 0) * CFrame.Angles(math.rad(90), 0, 0)
            disc.CFrame = frame
            ring.CFrame = frame * CFrame.new(0, 0, -0.04)
        end

        place()

        espConn = RunService.Heartbeat:Connect(function()
            local now = os.clock()
            if now - espLast < 0.1 then return end
            espLast = now

            if root.Parent then
                pcall(place)
            end
        end)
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

    Main:AddSlider("RangeStuds", {
        Text = "Range (studs)",
        Tooltip = "Block range radius. 3.6 matches the real in-game block range.",
        Default = Config.RangeRadius,
        Min = 3,
        Max = 15,
        Rounding = 1,
        Suffix = " studs",
        Callback = function(Value)
            Config.RangeRadius = Value
            buildESP()
        end,
    })

    Main:AddToggle("EarlyBlock", {
        Text = "Early Block",
        Tooltip = "Blocks on the killer's attack animation. An animation repeated 2 times within 7s counts as M1.",
        Default = State.Early,
        Callback = function(Value)
            State.Early = Value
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
