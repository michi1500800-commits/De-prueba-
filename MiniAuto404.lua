-- MINI AUTO 404 (prueba aparte para John Doe)
-- Pasiva Unstoppable: si usas 404 Error mientras estas stuneado, el stun se
-- corta y despues ganas Speed I. Este script pulsa 404 Error solo cuando te
-- stunean con una de estas habilidades (detectadas por animacion + golpe):
--   Shedletsky Slash | Guest 1337 Parry | Chance One Shot
--   Jane Doe Hatchet (solo si tienes Resonance) | Two Time Backstab
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({Title = "Mini Auto 404", Footer = "John Doe test"})
local Tab = Window:AddTab("John Doe", "skull")
local box = Tab:AddLeftGroupbox("Auto 404 Error")
local sourceBox = Tab:AddRightGroupbox("Stun sources")
local toolsBox = Tab:AddRightGroupbox("Tools")
local status = box:AddLabel("Status: off", true)

local enabled = false
local connection, healthConn, charConn = nil, nil, nil
local button, lastPress = nil, 0
local meleeRange, farRange = 8, 200
local needResonance, durationMatch = true, true
local trackState = setmetatable({}, {__mode = "k"})
local events = {}                 -- habilidades de survivors vistas hace poco
local lastDamageAt, lastDamage = -10, 0
local lastText, holdUntil = "", 0
local logging = false

local function notify(text)
    Library:Notify({Title = "Auto 404", Description = text, Time = 3})
end

-- mensaje de estado; "hold" = segundos que no lo pisa otro mensaje
local function say(text, hold)
    if not hold and os.clock() < holdUntil then
        return
    end

    if hold then
        holdUntil = os.clock() + hold
    end

    if text == lastText then
        return
    end

    lastText = text
    pcall(function() status:SetText("Status: " .. text) end)
end

local function idSet(list)
    local set = {}

    for _, number in ipairs(list) do
        set["rbxassetid://" .. number] = true
    end

    return set
end

-- habilidades que te stunean (IDs sacados de tus capturas)
--   far = se da desde lejos | window = segundos que espera el golpe
--   needsResonance = solo cuenta si tienes Resonance
local Sources = {
    shedletsky = {
        name = "Shedletsky Slash", enabled = true, far = false, window = 1.2,
        ids = idSet({"116618003477002", "129350172653792"}),
        ranges = {{0.95, 1.25}},
    },
    guest1337 = {
        name = "Guest 1337 Parry", enabled = true, far = false, window = 1.2,
        ids = idSet({"72722244508749", "87259391926321"}),
        ranges = {{0.85, 1.0}, {1.4, 1.55}},
    },
    chance = {
        name = "Chance One Shot", enabled = true, far = true, window = 2.5,
        ids = idSet({"76649505662612", "133491532453922", "90499469533503"}),
        ranges = {{0.8, 1.1}},
    },
    janedoe = {
        name = "Jane Doe Hatchet", enabled = true, far = false, window = 1.5,
        needsResonance = true,
        -- solo el hacha: el cristal (4.67 s) no cuenta
        ids = idSet({"111918351126361", "139929602101552"}),
        ranges = {{0.9, 1.05}, {1.5, 1.6}},
    },
    twotime = {
        name = "Two Time Backstab", enabled = true, far = false, window = 1.2,
        ids = idSet({"100725497418533"}),
        ranges = {{1.1, 1.25}},
    },
}

local Order = {"shedletsky", "guest1337", "chance", "janedoe", "twotime"}

--==================================================
-- BOTON 404 ERROR
--==================================================

local function findButton(word)
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")

    for _, object in ipairs(playerGui and playerGui:GetDescendants() or {}) do
        if object:IsA("GuiObject") and not object:FindFirstAncestor("TouchGui") then
            local name = string.gsub(string.lower(object.Name), "%s", "")
            local text = (object:IsA("TextLabel") or object:IsA("TextButton"))
                and string.gsub(string.lower(object.Text), "%s", "") or ""

            if name == word or text == word then
                local found = object:IsA("GuiButton") and object
                    or object:FindFirstAncestorWhichIsA("GuiButton")
                    or object:FindFirstChildWhichIsA("GuiButton", true)

                if found then
                    return found
                end
            end
        end
    end

    return nil
end

local function fireSignal(target, name)
    local fired = 0

    pcall(function()
        local signal = target[name]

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

local function press(target)
    if fireSignal(target, "Activated") > 0 then return end
    if fireSignal(target, "MouseButton1Click") > 0 then return end

    if fireSignal(target, "MouseButton1Down") > 0 then
        fireSignal(target, "MouseButton1Up")

        return
    end

    pcall(function()
        local vim = game:GetService("VirtualInputManager")
        local inset = game:GetService("GuiService"):GetGuiInset()
        local pos = target.AbsolutePosition + target.AbsoluteSize / 2

        vim:SendTouchEvent(8, 0, pos.X, pos.Y + inset.Y)
        vim:SendTouchEvent(8, 2, pos.X, pos.Y + inset.Y)
    end)
end

-- numero visible dentro del boton = todavia en cooldown
local function onCooldown()
    for _, object in ipairs(button:GetDescendants()) do
        if object:IsA("TextLabel") and object.Visible
            and object.TextTransparency < 1 and tonumber(object.Text) then
            return true
        end
    end

    return false
end

--==================================================
-- DETECCION
--==================================================

local function normalize(text)
    return (string.lower(tostring(text)):gsub("[^%w]", ""))
end

local function truthy(value)
    return value == true
        or (type(value) == "number" and value > 0)
        or (type(value) == "string" and value ~= "" and value ~= "false" and value ~= "0")
end

local function johnDoeRoot()
    local character = LocalPlayer.Character
    local folder = character and character.Parent
    local root = character and character:FindFirstChild("HumanoidRootPart")

    if root and folder and folder.Name == "Killers"
        and string.find(normalize(character.Name), "johndoe", 1, true) then
        return root
    end

    return nil
end

-- a que survivor pertenece el modelo (por nombre o atributos del personaje)
local function survivorDef(model)
    local key = normalize(model.Name)

    for _, attribute in ipairs({"Character", "CharacterName", "Role", "Class"}) do
        local value = model:GetAttribute(attribute)

        if type(value) == "string" then
            key = key .. " " .. normalize(value)
        end
    end

    for _, id in ipairs(Order) do
        if string.find(key, id, 1, true) then
            return Sources[id]
        end
    end

    return nil
end

local function isActionTrack(track)
    local priority = track.Priority

    return not track.Looped
        and priority ~= Enum.AnimationPriority.Core
        and priority ~= Enum.AnimationPriority.Idle
        and priority ~= Enum.AnimationPriority.Movement
end

-- true si la animacion es una de las habilidades de ese survivor
local function matches(def, track)
    local animation = track.Animation
    local id = animation and animation.AnimationId

    if id and def.ids[id] then
        return true
    end

    -- skins nuevas: otro ID pero la misma duracion
    if durationMatch and track.Length > 0 then
        for _, range in ipairs(def.ranges) do
            if track.Length >= range[1] and track.Length <= range[2] then
                return true
            end
        end
    end

    return false
end

-- tienes Resonance? se busca en atributos, valores y en la interfaz
local function hasResonance()
    local character = LocalPlayer.Character

    for _, source in ipairs({character, LocalPlayer}) do
        if source then
            for name, value in pairs(source:GetAttributes()) do
                if string.find(string.lower(name), "resonance", 1, true)
                    and truthy(value) then
                    return true
                end
            end

            for _, child in ipairs(source:GetDescendants()) do
                if string.find(string.lower(child.Name), "resonance", 1, true) then
                    if not child:IsA("ValueBase") or truthy(child.Value) then
                        return true
                    end
                end
            end
        end
    end

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")

    for _, object in ipairs(playerGui and playerGui:GetDescendants() or {}) do
        if object:IsA("GuiObject") and object.Visible then
            local text = string.lower(object.Name)

            if object:IsA("TextLabel") or object:IsA("TextButton") then
                text = text .. " " .. string.lower(object.Text)
            end

            if string.find(text, "resonance", 1, true) then
                return true
            end
        end
    end

    return false
end

-- estas stuneado? (atributo "stun" activo o sin poder moverte)
local function stunnedNow()
    local character = LocalPlayer.Character

    if not character then
        return false
    end

    for _, source in ipairs({character, LocalPlayer}) do
        for name, value in pairs(source:GetAttributes()) do
            if string.find(string.lower(name), "stun", 1, true) and truthy(value) then
                return true
            end
        end
    end

    local humanoid = character:FindFirstChildOfClass("Humanoid")

    return humanoid ~= nil and humanoid.WalkSpeed <= 1
end

-- vigila tu vida: un golpe = bajada de vida
local function watchHealth(character)
    if healthConn then
        healthConn:Disconnect()
        healthConn = nil
    end

    local humanoid = character:WaitForChild("Humanoid", 10)

    if not humanoid then
        return
    end

    local last = humanoid.Health

    healthConn = humanoid.HealthChanged:Connect(function(health)
        local drop = last - health
        last = health

        if drop >= 0.5 then
            lastDamageAt = os.clock()
            lastDamage = drop
        end
    end)
end

local function trigger(event)
    if os.clock() - lastPress < 2 then
        return
    end

    if not button or not button.Parent then
        button = findButton("404error") or findButton("404")
    end

    if not button then
        return say("404 Error button not found", 3)
    end

    if onCooldown() then
        return say("404 on cooldown (" .. event.def.name .. ")", 2)
    end

    lastPress = os.clock()
    say("used 404 after " .. event.def.name, 4)
    press(button)
end

local function step()
    local root = johnDoeRoot()

    if not root then
        return say("you are not John Doe in a match")
    end

    local folder = workspace:FindFirstChild("Players")
    local survivors = folder and folder:FindFirstChild("Survivors")

    if not survivors then
        return say("no survivors found")
    end

    say("waiting for a stun")

    local now = os.clock()
    local seen = {}

    -- 1) habilidades de survivors que acaban de empezar
    for _, model in ipairs(survivors:GetChildren()) do
        local def = survivorDef(model)
        local part = model:FindFirstChild("HumanoidRootPart")
        local humanoid = model:FindFirstChildOfClass("Humanoid")
        local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")

        if def and def.enabled and part and animator and humanoid.Health > 0 then
            local distance = (part.Position - root.Position).Magnitude
            local limit = def.far and farRange or meleeRange

            for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
                if isActionTrack(track) then
                    seen[track] = true

                    local position = track.TimePosition
                    local st = trackState[track]

                    if not st or position < st.position - 0.1 then
                        st = {started = now - position, position = position, decided = false}
                        trackState[track] = st
                    end

                    st.position = position

                    if not st.decided then
                        if matches(def, track) then
                            st.decided = true

                            if distance <= limit then
                                events[#events + 1] = {def = def, time = now, distance = distance}

                                if logging then
                                    print(string.format("ABILIDAD: %s a %.1f studs",
                                        def.name, distance))
                                end
                            end
                        elseif now - st.started > 0.5 then
                            st.decided = true
                        end
                    end
                end
            end
        end
    end

    for track in pairs(trackState) do
        if not seen[track] then
            trackState[track] = nil
        end
    end

    -- 2) olvida las habilidades que ya no pueden haberte golpeado
    for i = #events, 1, -1 do
        if now - events[i].time > events[i].def.window then
            table.remove(events, i)
        end
    end

    if #events == 0 then
        return
    end

    -- 3) te golpearon / estas stuneado?
    if not (now - lastDamageAt < 0.3 or stunnedNow()) then
        return
    end

    -- 4) fue por una habilidad de la lista (el hacha, solo con Resonance)
    for i = #events, 1, -1 do
        local event = events[i]

        if not (event.def.needsResonance and needResonance) or hasResonance() then
            events = {}

            return trigger(event)
        end
    end
end

--==================================================
-- HERRAMIENTAS
--==================================================

-- foto de tu estado: atributos de tu personaje/jugador, vida y velocidad
local function snapshot()
    local map = {}
    local character = LocalPlayer.Character

    for _, source in ipairs({character, LocalPlayer}) do
        if source then
            for name, value in pairs(source:GetAttributes()) do
                map[source.Name .. "." .. name] = tostring(value)
            end
        end
    end

    local humanoid = character and character:FindFirstChildOfClass("Humanoid")

    if humanoid then
        map["Humanoid.WalkSpeed"] = tostring(math.floor(humanoid.WalkSpeed * 10) / 10)
        map["Humanoid.PlatformStand"] = tostring(humanoid.PlatformStand)
        map["Humanoid.Health"] = tostring(math.floor(humanoid.Health))
    end

    return map
end

-- imprime TODO lo que cambia en tu personaje: mientras corre, haz que te
-- stunen con cada habilidad y mira que atributo o valor cambia
local function logStatus(seconds)
    if logging then
        return
    end

    logging = true
    print("===== LOG DE ESTADO (John Doe) =====")
    notify("Log de " .. seconds .. " s: deja que te stunen.")

    task.spawn(function()
        local prev = snapshot()
        local finish = os.clock() + seconds

        while os.clock() < finish do
            local current = snapshot()

            for key, value in pairs(current) do
                if prev[key] ~= value then
                    print(string.format("%s: %s -> %s", key, tostring(prev[key]), value))
                end
            end

            for key in pairs(prev) do
                if current[key] == nil then
                    print(key .. ": desaparecio")
                end
            end

            prev = current
            task.wait(0.1)
        end

        print("===== FIN DEL LOG =====")
        notify("Log terminado: mira la consola.")
        logging = false
    end)
end

-- imprime donde podria estar Resonance / el stun (atributos, valores, interfaz)
local function debugStatus()
    print("===== DEBUG ESTADO =====")
    print("Soy John Doe:", johnDoeRoot() ~= nil)
    print("Resonance detectado:", hasResonance())
    print("Stuneado ahora:", stunnedNow())

    local character = LocalPlayer.Character
    local words = {"stun", "resonance", "status", "effect", "buff", "debuff"}
    local count = 0

    local function matchesWords(text)
        text = string.lower(text)

        for _, word in ipairs(words) do
            if string.find(text, word, 1, true) then
                return true
            end
        end

        return false
    end

    for _, source in ipairs({character, LocalPlayer}) do
        if source then
            for name, value in pairs(source:GetAttributes()) do
                print("attr", source.Name .. "." .. name, "=", value)
            end

            for _, child in ipairs(source:GetDescendants()) do
                if matchesWords(child.Name) and count < 40 then
                    count += 1
                    print("objeto:", child:GetFullName(), child.ClassName)
                end
            end
        end
    end

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")

    for _, object in ipairs(playerGui and playerGui:GetDescendants() or {}) do
        if count < 80 and object:IsA("GuiObject") and matchesWords(object.Name) then
            count += 1
            print("interfaz:", object:GetFullName(), object.ClassName,
                "visible:", tostring(object.Visible))
        end
    end

    print("========================")
end

--==================================================
-- INTERFAZ
--==================================================

box:AddToggle("Auto404", {
    Text = "Auto 404 Error",
    Tooltip = "Pulsa 404 Error cuando te stunean con una de las habilidades de la lista.",
    Default = false,
    Callback = function(Value)
        enabled = Value

        if connection then
            connection:Disconnect()
            connection = nil
        end

        events = {}

        for track in pairs(trackState) do
            trackState[track] = nil
        end

        if not Value then
            return say("off", 0.01)
        end

        connection = RunService.Heartbeat:Connect(function()
            pcall(step)
        end)
    end,
})

box:AddSlider("MeleeRange", {
    Text = "Ability range", Default = 8, Min = 3, Max = 30,
    Rounding = 0, Suffix = " studs",
    Tooltip = "Slash, parry, Hatchet y Backstab solo cuentan dentro de esta distancia.",
    Callback = function(Value) meleeRange = Value end,
})

box:AddSlider("FarRange", {
    Text = "One Shot range", Default = 200, Min = 50, Max = 300,
    Rounding = 0, Suffix = " studs",
    Tooltip = "El One Shot de Chance cuenta desde lejos.",
    Callback = function(Value) farRange = Value end,
})

box:AddToggle("NeedResonance", {
    Text = "Hatchet needs Resonance",
    Default = true,
    Tooltip = "El hacha de Jane Doe solo cuenta si tienes Resonance. Si no lo detecta, apagalo.",
    Callback = function(Value) needResonance = Value end,
})

box:AddToggle("DurationMatch", {
    Text = "Match by duration (skins)",
    Default = true,
    Tooltip = "Tambien cuenta animaciones con la misma duracion que las capturadas (skins con otro ID).",
    Callback = function(Value) durationMatch = Value end,
})

for _, id in ipairs(Order) do
    local def = Sources[id]

    sourceBox:AddToggle("Source_" .. id, {
        Text = def.name,
        Default = def.enabled,
        Callback = function(Value)
            def.enabled = Value
        end,
    })
end

toolsBox:AddButton({
    Text = "Log my status changes (30 s)",
    Func = function()
        logStatus(30)
    end,
})

toolsBox:AddButton({
    Text = "Debug status (console)",
    Func = function()
        debugStatus()
        notify("Debug enviado a la consola.")
    end,
})

if LocalPlayer.Character then
    task.spawn(watchHealth, LocalPlayer.Character)
end

charConn = LocalPlayer.CharacterAdded:Connect(function(character)
    task.spawn(watchHealth, character)
end)

pcall(function()
    Library:OnUnload(function()
        if connection then connection:Disconnect() end
        if healthConn then healthConn:Disconnect() end
        if charConn then charConn:Disconnect() end
    end)
end)
