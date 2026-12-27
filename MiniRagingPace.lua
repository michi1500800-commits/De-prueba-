-- MINI AUTO RAGING PACE v2 (prueba aparte para Slasher)
-- Se activa cuando un survivor usa su habilidad (no por distancia).
-- Las animaciones de Forsaken se llaman todas "Animation", asi que se
-- detectan por ID (capturados en partida) y, para skins nuevas, por duracion.
--   Shedletsky: Slash | Guest 1337: Charge, Punch, Parry | Two Time: Backstab
--   Jane Doe: Crystal, Hatchet | Chance: One Shot | Dusekkar: Plasma Ray
--   Veeronica: Skateboard
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({Title = "Mini Raging Pace", Footer = "Forsaken test"})
local Tab = Window:AddTab("Slasher", "skull")
local box = Tab:AddLeftGroupbox("Auto Raging Pace")
local triggerBox = Tab:AddRightGroupbox("Triggers")
local farBox = Tab:AddRightGroupbox("From far")
local status = box:AddLabel("Status: off", true)

local enabled = false
local connection = nil
local button, lastPress = nil, 0
local meleeRange, farRange = 40, 200
local extraIds = {}
local durationMatch = true
local trackState = setmetatable({}, {__mode = "k"})
local lastText, holdUntil = "", 0

local function idSet(list)
    local set = {}

    for _, number in ipairs(list) do
        set["rbxassetid://" .. number] = true
    end

    return set
end

-- habilidades que activan Raging Pace (IDs sacados de tus capturas).
--   far = se activa desde lejos (Far range) | ranges = duraciones en segundos
--   que sirven para detectar skins nuevas aunque su ID sea otro.
local Triggers = {
    shedletsky = {
        name = "Shedletsky Slash", enabled = true, far = false,
        ids = idSet({"116618003477002", "129350172653792"}),
        ranges = {{0.95, 1.25}},
    },
    guest1337 = {
        name = "Guest 1337 Charge/Punch/Parry", enabled = true, far = false,
        ids = idSet({"72722244508749", "87259391926321"}),
        ranges = {{0.85, 1.0}, {1.4, 1.55}},
    },
    twotime = {
        name = "Two Time Backstab", enabled = true, far = false,
        ids = idSet({"100725497418533"}),
        ranges = {{1.1, 1.25}},
    },
    janedoe = {
        name = "Jane Doe Crystal/Hatchet", enabled = true, far = false,
        ids = idSet({"111918351126361", "106527725058030", "139929602101552"}),
        ranges = {{0.9, 1.05}, {1.5, 1.6}, {4.6, 4.75}},
    },
    chance = {
        name = "Chance One Shot", enabled = true, far = true,
        ids = idSet({"76649505662612", "133491532453922", "90499469533503"}),
        -- el One Shot dura entre estos segundos (Coin Flip y Hat Fix duran menos)
        ranges = {{0.8, 1.1}},
    },
    dusekkar = {
        name = "Dusekkar Plasma Ray", enabled = true, far = true,
        ids = idSet({"77894750279891"}),
        ranges = {{1.9, 2.05}},
    },
    veeronica = {
        name = "Veeronica Skateboard", enabled = true, far = false,
        ids = idSet({"97256863558942", "126661781025394"}),
        ranges = {{0.85, 0.95}, {0.45, 0.55}},
    },
}

local Order = {
    "shedletsky", "guest1337", "twotime", "janedoe",
    "chance", "dusekkar", "veeronica",
}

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
                if found then return found end
            end
        end
    end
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
        if object:IsA("TextLabel") and object.Visible and object.TextTransparency < 1
            and tonumber(object.Text) then
            return true
        end
    end
    return false
end

--==================================================
-- DETECCION DE LA HABILIDAD DEL SURVIVOR
--==================================================

local function normalize(text)
    return (string.lower(tostring(text)):gsub("[^%w]", ""))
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
            return Triggers[id], id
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

-- true si la animacion es una habilidad de ese survivor
local function matches(def, track)
    local animation = track.Animation
    local id = animation and animation.AnimationId

    if id and (def.ids[id] or extraIds[id]) then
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

local function trigger(def, distance)
    if os.clock() - lastPress < 2 then
        return
    end

    if not button or not button.Parent then
        button = findButton("ragingpace")
    end

    if not button then
        return say("Raging Pace button not found", 3)
    end

    if onCooldown() then
        return say("on cooldown (" .. def.name .. ")", 2)
    end

    lastPress = os.clock()
    say(string.format("used: %s at %d studs", def.name, math.floor(distance)), 4)
    press(button)
end

local function slasherRoot()
    local character = LocalPlayer.Character
    local folder = character and character.Parent
    local root = character and character:FindFirstChild("HumanoidRootPart")

    if root and folder and folder.Name == "Killers"
        and string.find(character.Name, "Slasher", 1, true) then
        return root
    end

    return nil
end

local function step()
    local root = slasherRoot()

    if not root then
        return say("you are not Slasher in a match")
    end

    local folder = workspace:FindFirstChild("Players")
    local survivors = folder and folder:FindFirstChild("Survivors")

    if not survivors then
        return say("no survivors found")
    end

    say("waiting for a survivor ability")

    local now = os.clock()
    local seen = {}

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

                    -- animacion nueva, o la misma repetida (el tiempo vuelve a 0)
                    if not st or position < st.position - 0.1 then
                        st = {started = now - position, position = position, decided = false}
                        trackState[track] = st
                    end

                    st.position = position

                    -- el largo puede tardar unos frames en cargar: se decide
                    -- en cuanto coincide o a los 0.5 s
                    if not st.decided then
                        if matches(def, track) then
                            st.decided = true

                            if distance <= limit then
                                trigger(def, distance)
                            else
                                say(string.format("%s too far (%d studs)",
                                    def.name, math.floor(distance)), 2)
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
end

--==================================================
-- CAPTURA: imprime las animaciones de los survivors
--==================================================

local capturing = false

local function capture(seconds)
    if capturing then
        return
    end

    capturing = true
    print("===== CAPTURA DE ANIMACIONES DE SURVIVORS =====")
    Library:Notify({
        Title = "Raging Pace",
        Description = "Capturando " .. seconds .. " s: usa las habilidades.",
        Time = 3,
    })

    task.spawn(function()
        local prev = {}
        local finish = os.clock() + seconds

        while os.clock() < finish do
            local folder = workspace:FindFirstChild("Players")
            local survivors = folder and folder:FindFirstChild("Survivors")
            local current = {}

            for _, model in ipairs(survivors and survivors:GetChildren() or {}) do
                local humanoid = model:FindFirstChildOfClass("Humanoid")
                local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")

                for _, track in ipairs(animator and animator:GetPlayingAnimationTracks() or {}) do
                    current[track] = true

                    if not prev[track] and isActionTrack(track) then
                        task.spawn(function()
                            local waited = 0

                            while track.Length <= 0 and waited < 0.4 do
                                waited += task.wait()
                            end

                            local animation = track.Animation
                            local def = survivorDef(model)

                            print(string.format(
                                "%s | %s | %s | %.2f s | %s | activa: %s",
                                model.Name,
                                animation and animation.Name or track.Name,
                                animation and animation.AnimationId or "?",
                                track.Length,
                                tostring(track.Priority),
                                tostring(def and matches(def, track) or false)
                            ))
                        end)
                    end
                end
            end

            prev = current
            task.wait()
        end

        print("===== FIN DE LA CAPTURA =====")
        Library:Notify({Title = "Raging Pace", Description = "Captura terminada: mira la consola.", Time = 3})
        capturing = false
    end)
end

--==================================================
-- INTERFAZ
--==================================================

box:AddToggle("AutoRagingPace", {
    Text = "Auto Raging Pace",
    Tooltip = "Usa Raging Pace cuando un survivor usa su habilidad.",
    Default = false,
    Callback = function(Value)
        enabled = Value

        if connection then
            connection:Disconnect()
            connection = nil
        end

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
    Text = "Ability range", Default = 40, Min = 10, Max = 100,
    Rounding = 0, Suffix = " studs",
    Tooltip = "Las habilidades cuerpo a cuerpo solo activan dentro de esta distancia.",
    Callback = function(Value) meleeRange = Value end,
})

box:AddSlider("FarRange", {
    Text = "Far range", Default = 200, Min = 50, Max = 300,
    Rounding = 0, Suffix = " studs",
    Tooltip = "Las habilidades marcadas en From far (One Shot, Plasma Ray...) activan hasta esta distancia.",
    Callback = function(Value) farRange = Value end,
})

box:AddToggle("DurationMatch", {
    Text = "Match by duration (skins)",
    Default = true,
    Tooltip = "Tambien activa con animaciones de la misma duracion que las capturadas (skins con otro ID). Apagalo si activa de mas.",
    Callback = function(Value) durationMatch = Value end,
})

box:AddInput("ExtraIds", {
    Text = "Extra animation IDs",
    Default = "",
    Placeholder = "ej: 123456789, 987654321",
    Finished = true,
    Tooltip = "IDs separados por coma (solo los numeros). Esa animacion activa en cualquier survivor de la lista.",
    Callback = function(Value)
        extraIds = {}

        for number in string.gmatch(Value or "", "%d+") do
            extraIds["rbxassetid://" .. number] = true
        end
    end,
})

box:AddButton({
    Text = "Capture survivor animations (30 s)",
    Func = function()
        capture(30)
    end,
})

for _, id in ipairs(Order) do
    local def = Triggers[id]

    triggerBox:AddToggle("Trigger_" .. id, {
        Text = def.name,
        Default = def.enabled,
        Callback = function(Value)
            def.enabled = Value
        end,
    })

    farBox:AddToggle("Far_" .. id, {
        Text = def.name,
        Default = def.far,
        Callback = function(Value)
            def.far = Value
        end,
    })
end

pcall(function()
    Library:OnUnload(function()
        if connection then
            connection:Disconnect()
        end
    end)
end)
