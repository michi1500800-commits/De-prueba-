--==================================================
-- NIGHTFALL HUB | Auto Block (base limpia)
-- Solo queda el Auto Block; lo demas fue eliminado.
--==================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local Stats = game:GetService("Stats")

local LocalPlayer = Players.LocalPlayer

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
local Timing = Tab:AddRightGroupbox("Timing & Filters")
local Tools = Tab:AddRightGroupbox("Menu")

local GuestGroup = Main
local GuestTiming = Timing

local guestOk, guestErr = pcall(function()


    local function notify(text)
        Library:Notify({Title = "NIGHTFALL HUB", Description = tostring(text), Time = 4})
    end

    --==================================================
    -- AJUSTES
    --==================================================

    local Settings = {
        BlockEnabled = false,
        Debug = false,
        StrictM1 = true,       -- solo bloquea M1 (IDs conocidos/aprendidos)

        BlockRange = 15,       -- distancia maxima del killer
        BlockDelay = 0,        -- retraso fijo en modo reactivo
        BlockGuard = 0.5,      -- minimo entre dos pulsaciones
        DetectWindow = 0.35,   -- ventana desde que empieza el golpe
        WallCheck = true,
        FacingCheck = true,
        LagComp = true,        -- compensa el ping en los filtros (rango y direccion)

        -- golpes muy rapidos (c00lkidd...): sin filtro de direccion, mas rango
        FastAttacks = true,
        FastHit = 0.30,        -- si el impacto medido es <= a esto, es rapido
        FastLength = 0.5,      -- sin impacto medido: M1 que dura <= a esto es rapido

        -- Timing de impacto (Perfect Block): espera al momento del golpe
        PreciseTiming = false,
        DefaultHit = 0.25,     -- impacto (s) si aun no se midio ese golpe
        BlockLead = 0.1,       -- adelanto antes del impacto
        PingComp = true,       -- resta tu ping para que el Block llegue a tiempo

        AttackIds = {
            ["rbxassetid://18885909645"] = true,     -- c00lkidd
            ["rbxassetid://126830014841198"] = true, -- Slasher
            ["rbxassetid://105458270463374"] = true, -- John Doe
            ["rbxassetid://83829782357897"] = true,  -- 1x1x1x1
            ["rbxassetid://106538427162796"] = true, -- Noli
            ["rbxassetid://122709416391891"] = true, -- Sixer
            ["rbxassetid://88451353906104"] = true,  -- Nosferatu
            ["rbxassetid://123172382755876"] = true, -- Azure
        },

        IgnoreIds = {
            ["rbxassetid://18885919947"] = true,
            ["rbxassetid://85591573377728"] = true,
        },

        LearnEnabled = true,
        LearnUses = 2,
        LearnWindow = 12,
        LearnTolerance = 0.2,
        MaxM1Length = 1.05,    -- un M1 nunca dura mas que esto (el mas largo conocido: 0.97 s)
        LearnOnHit = false,

        M1Length = {
            ["c00lkidd"] = 0.37, ["slasher"] = 0.75, ["johndoe"] = 0.93,
            ["1x1x1x1"] = 0.90, ["noli"] = 0.92, ["sixer"] = 0.92,
            ["nosferatu"] = 0.97, ["azure"] = 0.92,
        },
    }

    local AttackWords = {
        "slash", "punch", "stab", "attack", "m1", "swing", "strike",
        "claw", "bite", "chop", "basic",
    }

    local IgnoreWords = {
        "idle", "walk", "run", "sprint", "jump", "fall", "climb",
        "stun", "hurt", "death", "emote", "dance", "spawn", "intro",
        "victory", "taunt", "behead", "gashing", "raging", "infection",
        "entangle", "charge", "dash", "trap", "footprint", "404", "mass",
        "eye", "rejuvenate",
    }

    local blockConn, healthConn, charConn = nil, nil, nil
    local trackState = setmetatable({}, {__mode = "k"})
    local blockButton = nil
    local lastPress = 0
    local warned = false
    local useLog = {}

    --==================================================
    -- DATOS GUARDADOS
    --==================================================

    local DataFolder = "MiniBlock"
    local DataFile = DataFolder .. "/Data.json"
    local Learned, HitTimes = {}, {}
    local HitboxMax = {}       -- [killer|nombre de hitbox] = {x, y, z} (tamano final aprendido)
    local hitboxKillers = {}   -- killers cuyo M1 ya sabemos detectar por hitbox

    local saveQueued = false

    -- agrupa los guardados: como mucho una escritura de archivo por segundo
    local function saveData()
        if saveQueued then return end
        saveQueued = true

        task.delay(1, function()
            saveQueued = false

            pcall(function()
                if makefolder and isfolder and not isfolder(DataFolder) then
                    makefolder(DataFolder)
                end
                writefile(DataFile, HttpService:JSONEncode({M1 = Learned, Hit = HitTimes, Box = HitboxMax}))
            end)
        end)
    end

    pcall(function()
        if isfile and isfile(DataFile) then
            local data = HttpService:JSONDecode(readfile(DataFile))
            for id, name in pairs(data.M1 or {}) do
                Learned[id] = name
                Settings.AttackIds[id] = true
            end
            for id, seconds in pairs(data.Hit or {}) do
                HitTimes[id] = seconds
            end
            for key, size in pairs(data.Box or {}) do
                if type(size) == "table" and #size == 3 then
                    HitboxMax[key] = size
                    local name = string.match(key, "^(.-)|")
                    if name then hitboxKillers[name] = true end
                end
            end
        end
    end)


    --==================================================
    -- UTILIDADES
    --==================================================

    local function normalize(text)
        return (string.lower(tostring(text)):gsub("[^%w]", ""))
    end

    local function killerKey(killer)
        local text = normalize(killer.Name)
        for _, key in ipairs({"Character", "CharacterName", "Role", "Class", "Killer"}) do
            local value = killer:GetAttribute(key)
            if type(value) == "string" then
                text = text .. " " .. normalize(value)
            end
        end
        return text
    end

    local function getMyRoot()
        local character = LocalPlayer.Character
        return character and character:FindFirstChild("HumanoidRootPart")
    end

    local function getKillers()
        local list = {}
        local playersFolder = Workspace:FindFirstChild("Players")
        local killers = playersFolder and playersFolder:FindFirstChild("Killers")
        if killers then
            for _, model in ipairs(killers:GetChildren()) do
                list[#list + 1] = model
            end
        end
        return list
    end

    local pingCache, pingTime = 0, 0

    -- ping en segundos, medido como mucho 4 veces por segundo
    local function getPing()
        local now = os.clock()

        if now - pingTime > 0.25 then
            pingTime = now

            local ok, value = pcall(function()
                return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
            end)

            if ok and type(value) == "number" then
                pingCache = value / 1000
            end
        end

        return pingCache
    end

    --==================================================
    -- PULSAR EL BOTON BLOCK
    -- (senales de UI locales; no se usa FireServer ni remotes)
    --==================================================

    local function guiTarget(button)
        if button:IsA("GuiButton") then
            return button
        end
        return button:FindFirstChildWhichIsA("GuiButton", true) or button
    end

    local function findBlockButton()
        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not playerGui then
            return nil
        end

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

    -- usa solo la primera senal que tenga conexiones del juego
    local function pressButton(target)
        local button = guiTarget(target)

        if fireSignal(button, "Activated") > 0 then return "Activated" end
        if fireSignal(button, "MouseButton1Click") > 0 then return "MouseButton1Click" end

        if fireSignal(button, "MouseButton1Down") > 0 then
            fireSignal(button, "MouseButton1Up")
            return "MouseButton1Down"
        end

        -- respaldo: toque/clic simulado con VirtualInputManager
        pcall(function()
            local vim = game:GetService("VirtualInputManager")
            local inset = game:GetService("GuiService"):GetGuiInset()
            local pos = button.AbsolutePosition + button.AbsoluteSize / 2
            local x, y = pos.X, pos.Y + inset.Y

            if UserInputService.TouchEnabled then
                vim:SendTouchEvent(1, 0, x, y)
                task.wait(0.03)
                vim:SendTouchEvent(1, 2, x, y)
            else
                vim:SendMouseButtonEvent(x, y, 0, true, game, 0)
                task.wait()
                vim:SendMouseButtonEvent(x, y, 0, false, game, 0)
            end
        end)

        return "simulado"
    end

    local function pressBlock(wait)
        local now = os.clock()
        if now - lastPress < Settings.BlockGuard then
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

        lastPress = now
        local button = blockButton

        local function run()
            local ok, method = pcall(pressButton, button)
            if Settings.Debug then
                print("[BLOCK] pulsado via", ok and method or ("error: " .. tostring(method)))
            end
        end

        if wait <= 0 then
            task.spawn(run)
        else
            task.delay(wait, run)
        end
    end


    --==================================================
    -- DETECCION DE ATAQUE (M1)
    --==================================================

    local function isActionTrack(track)
        local priority = track.Priority
        return not track.Looped
            and priority ~= Enum.AnimationPriority.Core
            and priority ~= Enum.AnimationPriority.Idle
            and priority ~= Enum.AnimationPriority.Movement
    end

    local function isAttackTrack(track)
        local animation = track.Animation

        if animation then
            if Settings.IgnoreIds[animation.AnimationId] then return false end
            if Settings.AttackIds[animation.AnimationId] then return true end
        end

        -- modo estricto: sin ID de M1 conocido/aprendido NO se bloquea (nada de adivinar por nombre)
        if Settings.StrictM1 then
            return false
        end

        local text = string.lower((animation and animation.Name or "") .. " " .. track.Name)

        for _, word in ipairs(IgnoreWords) do
            if string.find(text, word, 1, true) then return false end
        end
        for _, word in ipairs(AttackWords) do
            if string.find(text, word, 1, true) then return true end
        end
        return false
    end

    local function isFacing(killerRoot, myRoot)
        local direction = myRoot.Position - killerRoot.Position
        direction = Vector3.new(direction.X, 0, direction.Z)
        if direction.Magnitude < 0.1 then
            return true
        end
        -- con ping alto el giro del killer te llega tarde: se acepta un angulo mayor
        local threshold = 0.2

        if Settings.LagComp then
            threshold = 0.2 - math.clamp(getPing() * 5, 0, 0.5)
        end

        return killerRoot.CFrame.LookVector:Dot(direction.Unit) > threshold
    end

    local RayParams = RaycastParams.new()
    RayParams.FilterType = Enum.RaycastFilterType.Exclude
    RayParams.RespectCanCollide = true

    local rayCharacter, rayFolder = nil, nil

    -- la lista de ignorados solo se reconstruye si cambia el personaje o la carpeta
    local function wallBetween(myRoot, killerRoot)
        local character = LocalPlayer.Character
        local playersFolder = Workspace:FindFirstChild("Players")

        if character ~= rayCharacter or playersFolder ~= rayFolder then
            rayCharacter, rayFolder = character, playersFolder

            local ignore = {}
            if character then ignore[#ignore + 1] = character end
            if playersFolder then ignore[#ignore + 1] = playersFolder end
            RayParams.FilterDescendantsInstances = ignore
        end

        return Workspace:Raycast(
            myRoot.Position, killerRoot.Position - myRoot.Position, RayParams
        ) ~= nil
    end

    local function checkAttack(killerRoot, myRoot, relaxed)
        local distance = (killerRoot.Position - myRoot.Position).Magnitude
        local range = Settings.BlockRange + (relaxed and 3 or 0)

        -- con ping alto ves al killer donde estaba hace un momento (mas lejos)
        if Settings.LagComp then
            local velocity = killerRoot.AssemblyLinearVelocity
            local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude

            range = range + math.min(speed * getPing(), 6)
        end

        if distance > range then
            return false, string.format("lejos (%.1f studs)", distance)
        end
        if Settings.FacingCheck and not relaxed and not isFacing(killerRoot, myRoot) then
            return false, "no te mira"
        end
        if Settings.WallCheck and wallBetween(myRoot, killerRoot) then
            return false, "hay pared"
        end
        return true
    end

    --==================================================
    -- APRENDER M1 DE SKINS NUEVAS
    --==================================================

    local function m1Reference(killer, duration)
        local key = killerKey(killer)
        for name, length in pairs(Settings.M1Length) do
            if string.find(key, name, 1, true) then
                return length
            end
        end
        -- killer/skin desconocido: vale la de cualquier M1 conocido que dure casi lo mismo
        for _, length in pairs(Settings.M1Length) do
            if math.abs(duration - length) <= Settings.LearnTolerance then
                return length
            end
        end
        return nil
    end

    -- true si la duracion encaja con el M1 normal de ese killer
    -- (descarta habilidades aprendidas por error como si fueran M1)
    local function m1LengthOk(killer, track)
        local key = killerKey(killer)
        local reference = nil

        for name, length in pairs(Settings.M1Length) do
            if string.find(key, name, 1, true) then
                reference = length
                break
            end
        end

        local duration = track.Length / math.max(track.Speed, 0.01)

        if duration > Settings.MaxM1Length then
            return false
        end

        if not reference then
            return true
        end

        return math.abs(duration - reference) <= Settings.LearnTolerance + 0.1
    end

    -- nil = podria ser un M1 nuevo; si no, devuelve el motivo
    local function learnReject(killer, track)
        local animation = track.Animation
        local id = animation and animation.AnimationId

        if not id then return "sin ID" end
        if Settings.AttackIds[id] then return "ya es M1" end
        if Settings.IgnoreIds[id] then return "ignorada" end
        if not isActionTrack(track) then return "prioridad/bucle" end

        local duration = track.Length / math.max(track.Speed, 0.01)

        -- demasiado larga para ser un M1 = habilidad
        if duration > Settings.MaxM1Length then
            return string.format("muy larga (%.2f s)", duration)
        end

        local reference = m1Reference(killer, duration)

        if not reference then return "sin M1 de referencia" end
        if math.abs(duration - reference) > Settings.LearnTolerance then
            return string.format("dura %.2f y su M1 %.2f", duration, reference)
        end

        local text = string.lower(animation.Name .. " " .. track.Name)
        for _, word in ipairs(IgnoreWords) do
            if string.find(text, word, 1, true) then return "nombre ignorado" end
        end
        return nil
    end

    local function learnM1(id, killerName, how)
        Settings.AttackIds[id] = true
        Learned[id] = killerName
        saveData()
        print("M1 APRENDIDO (" .. how .. "):", killerName, "|", id)
        notify("M1 aprendido: " .. killerName)
    end

    local function countUse(killer, track, st)
        if learnReject(killer, track) then
            return
        end

        local id = track.Animation.AnimationId
        local now = os.clock()
        local log = useLog[id]

        if not log then
            log = {}
            useLog[id] = log
        end

        log[#log + 1] = now
        while #log > 0 and now - log[1] > Settings.LearnWindow do
            table.remove(log, 1)
        end

        if #log >= Settings.LearnUses then
            useLog[id] = nil
            st.attack = true
            learnM1(id, killer.Name, "repeticion")
        end
    end

    -- al recibir dano: aprende el M1 y mide en que segundo pega
    local lastHitLog = 0

    local function onDamaged(drop)
        local now = os.clock()
        if now - lastHitLog < 0.3 then return end

        local root = getMyRoot()
        if not root then return end

        local best, bestDistance = nil, math.huge

        for track, st in pairs(trackState) do
            local killerRoot = st.killer and st.killer:FindFirstChild("HumanoidRootPart")

            if killerRoot and track.IsPlaying and now - st.started <= 1.4 then
                local distance = (killerRoot.Position - root.Position).Magnitude
                local candidate = st.attack
                    or (not Settings.StrictM1 and learnReject(st.killer, track) == nil)

                if candidate and distance <= Settings.BlockRange + 6 and distance < bestDistance then
                    best, bestDistance = track, distance
                end
            end
        end

        if not best then return end

        local st = trackState[best]
        local id = best.Animation and best.Animation.AnimationId
        if not id then return end

        lastHitLog = now
        local hitAt = now - st.started

        print(string.format(
            "GOLPE RECIBIDO: %s | %s | impacto a %.2f s | dist %.1f | -%.0f vida",
            st.killer.Name, id, hitAt, bestDistance, drop
        ))

        if not st.attack and Settings.LearnEnabled and Settings.LearnOnHit then
            st.attack = true
            learnM1(id, st.killer.Name, "golpe recibido")
        end

        -- promedio de los impactos medidos
        local old = HitTimes[id]
        local value = old and (old + hitAt) / 2 or hitAt
        HitTimes[id] = math.floor(value * 100 + 0.5) / 100
        saveData()
    end


    --==================================================
    -- MOTOR DEL AUTO BLOCK
    --==================================================

    -- golpes muy rapidos: el impacto llega casi al empezar la animacion, no hay
    -- tiempo para esperar a que el killer 'cuadre' de frente
    local function isFastAttack(track)
        if not Settings.FastAttacks then
            return false
        end

        local animation = track.Animation
        local id = animation and animation.AnimationId
        local hit = id and HitTimes[id]

        if hit then
            return hit <= Settings.FastHit
        end

        return track.Length / math.max(track.Speed, 0.01) <= Settings.FastLength
    end

    -- Timing de impacto: espera al golpe, y SOLO bloquea si al llegar ese
    -- momento la animacion sigue, el killer esta cerca, te mira y no hay pared
    local function scheduleTimed(killerRoot, track, st)
        st.handled = true

        local animation = track.Animation
        local hit = (animation and HitTimes[animation.AnimationId]) or Settings.DefaultHit
        local lead = Settings.BlockLead + (Settings.PingComp and getPing() or 0)
        local wait = math.max(hit - lead - (os.clock() - st.started), 0)

        task.delay(wait, function()
            if not Settings.BlockEnabled then return end

            if not track.IsPlaying then
                if Settings.Debug then print("[BLOCK] finta: golpe cancelado") end
                return
            end

            local root = getMyRoot()
            if not root or not killerRoot.Parent then return end

            local ok, reason = checkAttack(killerRoot, root, isFastAttack(track))
            if not ok then
                if Settings.Debug then print("[BLOCK] finta descartada:", reason) end
                return
            end

            pressBlock(0)
        end)
    end

    local function evaluateAttack(killerRoot, track, st, root, now)
        -- si ya conocemos la hitbox del M1 de este killer, solo ella decide:
        -- la animacion sola es facil de bait (finta que cancela antes de pegar)
        if hitboxKillers[normalize(st.killer.Name)] then
            st.handled = true
            return
        end

        if now - st.started <= Settings.DetectWindow then
            if Settings.PreciseTiming then
                scheduleTimed(killerRoot, track, st)
                return
            end

            local fast = isFastAttack(track)
            local ok, reason = checkAttack(killerRoot, root, fast)
            if ok then
                st.handled = true
                if Settings.Debug then
                    print(string.format(
                        "[BLOCK] golpe detectado: %s%s | a %.3f s del inicio | ping %.0f ms",
                        st.killer.Name, fast and " (rapido)" or "", now - st.started, getPing() * 1000
                    ))
                end
                pressBlock(math.clamp(Settings.BlockDelay, 0, 0.5))
            else
                st.reason = reason
            end
        elseif not st.reported then
            st.reported = true
            if Settings.Debug then
                print("[BLOCK] sin bloquear:", st.killer.Name, "|", st.reason or "?")
            end
        end
    end

    local animConns = {}
    local hookedAnimators = setmetatable({}, {__mode = "k"})

    -- registra (o reutiliza) el estado de una animacion de killer
    local function registerTrack(killer, track, now)
        local position = track.TimePosition
        local st = trackState[track]

        -- animacion nueva, o repetida (el tiempo vuelve a 0)
        if not st or position < st.position - 0.1 then
            st = {
                started = now - position,
                position = position,
                killer = killer,
                handled = false,
                reported = false,
                attack = isAttackTrack(track)
                    and (not Settings.StrictM1 or m1LengthOk(killer, track)),
            }
            trackState[track] = st

            if Settings.Debug then
                print("[BLOCK] anim:", killer.Name, "|",
                    track.Animation and track.Animation.AnimationId or "?",
                    "| largo:", string.format("%.2f", track.Length),
                    "| M1:", tostring(st.attack))
            end

            if Settings.LearnEnabled and not st.attack then
                countUse(killer, track, st)
            end
        end

        st.position = position

        return st
    end

    -- AnimationPlayed avisa en el mismo instante en que llega la animacion,
    -- sin esperar al siguiente frame (importa con ping alto o pocos FPS)
    local function hookAnimator(killer, animator)
        if hookedAnimators[animator] then return end

        hookedAnimators[animator] = true

        animConns[#animConns + 1] = animator.AnimationPlayed:Connect(function(track)
            pcall(function()
                if not (Settings.BlockEnabled or Settings.LearnEnabled) then return end
                if not isActionTrack(track) then return end

                local killerRoot = killer:FindFirstChild("HumanoidRootPart")
                local root = getMyRoot()

                if not killerRoot or not root then return end

                local now = os.clock()
                local st = registerTrack(killer, track, now)

                if st.attack and Settings.BlockEnabled and not st.handled then
                    evaluateAttack(killerRoot, track, st, root, now)
                end
            end)
        end)
    end

    -- lista de killers ya preparada (modelo, raiz, animator): se rehace 2 veces
    -- por segundo en vez de buscar todo en cada frame
    local killerCache = {}
    local lastRefresh = 0
    local lastLearnScan = 0
    local NEAR_MARGIN = 12   -- por encima del rango: lag, modo rapido y killers que embisten

    local function refreshKillers(now)
        lastRefresh = now

        local list = {}
        local playersFolder = Workspace:FindFirstChild("Players")
        local folder = playersFolder and playersFolder:FindFirstChild("Killers")

        if folder then
            for _, killer in ipairs(folder:GetChildren()) do
                local humanoid = killer:FindFirstChildOfClass("Humanoid")
                local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
                local killerRoot = killer:FindFirstChild("HumanoidRootPart")

                if killerRoot and animator then
                    list[#list + 1] = {model = killer, root = killerRoot, animator = animator}
                    hookAnimator(killer, animator)
                end
            end
        end

        killerCache = list

        -- olvida las animaciones que ya no suenan
        for track in pairs(trackState) do
            if not track.IsPlaying then
                trackState[track] = nil
            end
        end
    end

    local function scanTracks(entry, root, now, evaluate)
        for _, track in ipairs(entry.animator:GetPlayingAnimationTracks()) do
            if isActionTrack(track) then
                local st = registerTrack(entry.model, track, now)

                if evaluate and st.attack and Settings.BlockEnabled and not st.handled then
                    evaluateAttack(entry.root, track, st, root, now)
                end
            end
        end
    end

    -- respaldo por frame: reintenta los filtros durante la ventana de deteccion.
    -- Solo mira a los killers cercanos; el resto solo se escanea (10 veces por
    -- segundo) para aprender M1 nuevos.
    local function blockStep()
        local now = os.clock()

        if now - lastRefresh > 0.5 then
            refreshKillers(now)
        end

        local root = getMyRoot()
        if not root then return end

        local learnDue = Settings.LearnEnabled and now - lastLearnScan > 0.1

        if learnDue then
            lastLearnScan = now
        end

        local nearLimit = Settings.BlockRange + NEAR_MARGIN
        local myPosition = root.Position

        for _, entry in ipairs(killerCache) do
            local killerRoot = entry.root

            if killerRoot.Parent and entry.animator.Parent then
                local near = Settings.BlockEnabled
                    and (killerRoot.Position - myPosition).Magnitude <= nearLimit

                if near then
                    scanTracks(entry, root, now, true)
                elseif learnDue then
                    scanTracks(entry, root, now, false)
                end
            end
        end
    end

    --==================================================
    -- DETECCION POR HITBOX (siempre activa, sin opcion en la UI)
    -- Bloquea en cuanto aparece la hitbox de un killer, sin esperar a que termine
    -- de crecer, pero SOLO si la prediccion dice que te va a pegar de verdad
    -- (tamano final esperado, tu posicion y tu movimiento). Si no te alcanza lo
    -- descarta, y si crece hacia ti sigue vigilandola un momento.
    --==================================================

    local hitboxConn = nil
    local hitboxSeen = setmetatable({}, {__mode = "k"})
    local HITBOX_WATCH = 0.45   -- segundos que se vigila una hitbox que aun no te alcanza

    -- killer dueno de la hitbox: por antepasado, o el killer mas cercano a ella
    local function hitboxOwner(part)
        local playersFolder = Workspace:FindFirstChild("Players")
        local killersFolder = playersFolder and playersFolder:FindFirstChild("Killers")
        local survivorsFolder = playersFolder and playersFolder:FindFirstChild("Survivors")

        if survivorsFolder and part:IsDescendantOf(survivorsFolder) then
            return nil
        end

        if killersFolder then
            local model = part:FindFirstAncestorOfClass("Model")
            while model do
                if model.Parent == killersFolder then
                    return model, model:FindFirstChild("HumanoidRootPart")
                end
                model = model:FindFirstAncestorOfClass("Model")
            end
        end

        local best, bestRoot, bestDistance = nil, nil, 14

        for _, killer in ipairs(getKillers()) do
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

    -- en modo M1 Only solo cuenta si ese killer esta haciendo un M1 conocido
    local function killerDoingM1(killer)
        for track, st in pairs(trackState) do
            if st.killer == killer and st.attack and track.IsPlaying then
                return true
            end
        end
        return false
    end

    -- Prediccion: la hitbox (con el tamano que va a tener) te alcanza si tu cuerpo,
    -- ahora o en el instante del impacto (por tu velocidad y ping), cae dentro de ella.
    -- Asi un golpe que pasa de largo o una finta lejana no gastan el Block.
    local function hitboxWillHit(part, root, size)
        local velocity = root.AssemblyLinearVelocity
        local flat = Vector3.new(velocity.X, 0, velocity.Z)
        local ping = getPing()
        local look = math.clamp(ping + 0.1, 0.05, 0.4)
        local margin = 1.5      -- el ancho de tu cuerpo

        if Settings.LagComp then
            margin = margin + math.min(flat.Magnitude * ping, 3)
        end

        local half = size / 2
        local cf = part.CFrame

        local function inside(position)
            local p = cf:PointToObjectSpace(position)
            return math.abs(p.X) <= half.X + margin
                and math.abs(p.Y) <= half.Y + 3
                and math.abs(p.Z) <= half.Z + margin
        end

        if inside(root.Position) then
            return true, "dentro"
        end

        if inside(root.Position + flat * look) then
            return true, "te metes"
        end

        return false, "no te alcanza"
    end

    local function watchHitbox(part)
        if hitboxSeen[part] then return end
        hitboxSeen[part] = true

        task.spawn(function()
            local started = os.clock()
            local lastSize, lastTime = part.Size, started
            local growth = Vector3.new(0, 0, 0)
            local maxSize = part.Size
            local blocked, isM1, key, lastReason = false, false, nil, "sin killer"

            while part.Parent and os.clock() - started <= HITBOX_WATCH do
                local now = os.clock()
                local size = part.Size
                local dt = now - lastTime

                -- cuanto esta creciendo la hitbox (por segundo, nunca negativo)
                if dt > 0.004 then
                    local rate = (size - lastSize) / dt
                    growth = Vector3.new(math.max(rate.X, 0), math.max(rate.Y, 0), math.max(rate.Z, 0))
                    lastSize, lastTime = size, now
                end

                maxSize = Vector3.new(
                    math.max(maxSize.X, size.X), math.max(maxSize.Y, size.Y), math.max(maxSize.Z, size.Z)
                )

                local killer, killerRoot = hitboxOwner(part)

                if killer and killerRoot then
                    local name = normalize(killer.Name)
                    local m1 = killerDoingM1(killer)

                    key = name .. "|" .. part.Name

                    if m1 then
                        isM1 = true
                        hitboxKillers[name] = true
                    end

                    local root = getMyRoot()

                    if root and not blocked and Settings.BlockEnabled then
                        -- una hitbox ya es el golpe: no se espera a que el killer te mire
                        local ok, reason = checkAttack(killerRoot, root, true)

                        if ok and Settings.StrictM1 and not m1 then
                            ok, reason = false, "no es un M1 conocido"
                        end

                        if ok then
                            -- tamano esperado: el actual + lo que va a crecer, o el final ya aprendido
                            local look = math.clamp(getPing() + 0.1, 0.05, 0.4)
                            local expected = size + growth * look
                            local learned = HitboxMax[key]

                            if learned then
                                expected = Vector3.new(
                                    math.max(expected.X, learned[1]),
                                    math.max(expected.Y, learned[2]),
                                    math.max(expected.Z, learned[3])
                                )
                            end

                            ok, reason = hitboxWillHit(part, root, expected)

                            if ok then
                                if Settings.Debug then
                                    print(string.format(
                                        "[BLOCK] hitbox: %s | %s | %s | a %.3f s | dist %.1f",
                                        killer.Name, part.Name, reason, now - started,
                                        (killerRoot.Position - root.Position).Magnitude
                                    ))
                                end

                                blocked = true
                                pressBlock(0)
                            end
                        end

                        lastReason = reason
                    end
                end

                RunService.Heartbeat:Wait()
            end

            if not blocked and Settings.Debug and Settings.BlockEnabled then
                print("[BLOCK] hitbox descartada (bait?):", lastReason)
            end

            -- aprende el tamano final de la hitbox de este M1 para predecir mejor la proxima
            if key and isM1 then
                local old = HitboxMax[key]
                local x = math.floor(maxSize.X * 10 + 0.5) / 10
                local y = math.floor(maxSize.Y * 10 + 0.5) / 10
                local z = math.floor(maxSize.Z * 10 + 0.5) / 10

                if not old or x > old[1] or y > old[2] or z > old[3] then
                    HitboxMax[key] = {
                        math.max(x, old and old[1] or 0),
                        math.max(y, old and old[2] or 0),
                        math.max(z, old and old[3] or 0),
                    }
                    saveData()
                end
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

    local function refreshLoop()
        useLog = {}
        table.clear(trackState)

        for _, connection in ipairs(animConns) do
            connection:Disconnect()
        end

        animConns = {}
        table.clear(hookedAnimators)
        killerCache = {}
        lastRefresh = 0

        if blockConn then
            blockConn:Disconnect()
            blockConn = nil
        end

        if Settings.BlockEnabled or Settings.LearnEnabled then
            blockConn = RunService.Heartbeat:Connect(function()
                pcall(blockStep)
            end)
        end

        if hitboxConn then
            hitboxConn:Disconnect()
            hitboxConn = nil
        end

        if Settings.BlockEnabled then
            hitboxConn = Workspace.DescendantAdded:Connect(function(inst)
                pcall(onDescendant, inst)
            end)
        end
    end

    -- vigila tu vida (para aprender M1 y medir el impacto)
    local lastHealth = 0

    local function watchHealth(character)
        if healthConn then
            healthConn:Disconnect()
            healthConn = nil
        end

        local humanoid = character:WaitForChild("Humanoid", 10)
        if not humanoid then return end

        lastHealth = humanoid.Health

        healthConn = humanoid.HealthChanged:Connect(function(health)
            local drop = lastHealth - health
            lastHealth = health
            if drop > 1 then
                pcall(onDamaged, drop)
            end
        end)
    end

    if LocalPlayer.Character then
        task.spawn(watchHealth, LocalPlayer.Character)
    end
    charConn = LocalPlayer.CharacterAdded:Connect(function(character)
        task.spawn(watchHealth, character)
    end)

    GuestGroup:AddToggle("GuestAutoBlock", {
        Text = "Auto Block",
        Tooltip = "Presses Block when a nearby killer starts a basic attack (M1).",
        Default = false,
        Callback = function(Value)
            Settings.BlockEnabled = Value
            warned = false
            refreshLoop()
        end,
    })

    GuestGroup:AddToggle("GuestStrictM1", {
        Text = "M1 Only",
        Tooltip = "Only blocks known or learned M1 animations that last as long as that killer's normal M1. Ignores abilities.",
        Default = Settings.StrictM1,
        Callback = function(Value) Settings.StrictM1 = Value end,
    })

    GuestGroup:AddToggle("GuestLearnOnHit", {
        Text = "Learn On Hit",
        Tooltip = "Off by default: abilities can hit you too and might be learned as an M1 by mistake.",
        Default = Settings.LearnOnHit,
        Callback = function(Value) Settings.LearnOnHit = Value end,
    })

    GuestGroup:AddToggle("GuestLearnM1", {
        Text = "Skin Scanner [Killer]",
        Tooltip = "Learns the M1 of new skins when the animation repeats or when you get hit. Saved in MiniBlock/Data.json.",
        Default = Settings.LearnEnabled,
        Callback = function(Value)
            Settings.LearnEnabled = Value
            refreshLoop()
        end,
    })

    GuestGroup:AddSlider("GuestMaxM1Length", {
        Text = "M1 Max Duration (s)",
        Default = Settings.MaxM1Length, Min = 0.5, Max = 1.5, Rounding = 2,
        Callback = function(Value) Settings.MaxM1Length = Value end,
    })

    GuestGroup:AddSlider("GuestBlockRange", {
        Text = "Block Range (studs)",
        Default = Settings.BlockRange, Min = 5, Max = 15, Rounding = 0,
        Callback = function(Value) Settings.BlockRange = Value end,
    })

    GuestGroup:AddSlider("GuestBlockDelay", {
        Text = "Block Delay (s)",
        Default = Settings.BlockDelay, Min = 0, Max = 0.5, Rounding = 2,
        Callback = function(Value) Settings.BlockDelay = Value end,
    })

    GuestTiming:AddToggle("GuestPreciseTiming", {
        Text = "Precise Timing",
        Tooltip = "Waits for the moment of impact and only blocks if the killer is still swinging, close and facing you. Impact time is measured when you get hit.",
        Default = false,
        Callback = function(Value) Settings.PreciseTiming = Value end,
    })

    GuestTiming:AddToggle("GuestPingComp", {
        Text = "Ping Compensation",
        Tooltip = "Presses Block earlier based on your ping so it reaches the server in time.",
        Default = Settings.PingComp,
        Callback = function(Value) Settings.PingComp = Value end,
    })

    GuestTiming:AddSlider("GuestBlockLead", {
        Text = "Block Lead (s)",
        Default = Settings.BlockLead, Min = 0, Max = 0.3, Rounding = 2,
        Callback = function(Value) Settings.BlockLead = Value end,
    })

    GuestTiming:AddToggle("GuestFastAttacks", {
        Text = "Fast Attack Mode",
        Tooltip = "For very fast M1s: doesn't wait for the killer to face you and widens the range slightly, so Block fires instantly.",
        Default = Settings.FastAttacks,
        Callback = function(Value) Settings.FastAttacks = Value end,
    })

    GuestTiming:AddToggle("GuestLagComp", {
        Text = "Lag Compensation",
        Tooltip = "With high ping the killer looks farther away and turns late. Widens range and angle so filters don't delay Block.",
        Default = Settings.LagComp,
        Callback = function(Value) Settings.LagComp = Value end,
    })

    GuestTiming:AddToggle("GuestFacingCheck", {
        Text = "Face Check",
        Default = Settings.FacingCheck,
        Callback = function(Value) Settings.FacingCheck = Value end,
    })

    GuestTiming:AddToggle("GuestWallCheck", {
        Text = "Wall Check",
        Default = Settings.WallCheck,
        Callback = function(Value) Settings.WallCheck = Value end,
    })

Tools:AddButton("Unload Script", function()
    Library:Unload()
end)

pcall(function()
    Library:OnUnload(function()
        Settings.BlockEnabled = false
        Settings.LearnEnabled = false
        refreshLoop()
        if healthConn then healthConn:Disconnect() end
        if charConn then charConn:Disconnect() end
    end)
end)

refreshLoop()
end)

if not guestOk then
    warn("NIGHTFALL HUB: " .. tostring(guestErr))
end
