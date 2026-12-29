-- MINI AUTO 404 v6 (prueba aparte para John Doe)
-- El juego marca el stun con el atributo "Stunned" y quien te pego con
-- "RecentAttacker". Con eso ya no hacen falta animaciones ni distancias.
local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({Title = "Mini Auto 404", Footer = "v6"})
local Tab = Window:AddTab("John Doe", "skull")
local box = Tab:AddLeftGroupbox("Auto 404 Error")
local sourceBox = Tab:AddRightGroupbox("Stun sources")
local status = box:AddLabel("Status: off", true)

local enabled = false
local running, onlyListed, lastStun = false, true, false
local button = nil

local early, durationMatch = true, true
local logAnims = false
local ignored = {}                 -- animaciones del cristal
local lastJane, guestFirst = nil, nil
local hadDissonant = false
local meleeRange, farRange = 10, 200
local trackState = setmetatable({}, {__mode = "k"})
local Order = {"shedletsky", "guest1337", "chance", "janedoe", "twotime"}
-- IDs y duraciones de las habilidades que stunean
local Sources = {
    shedletsky = {name = "Shedletsky", enabled = true,
        ids = {"116618003477002", "129350172653792"}, ranges = {{0.95, 1.25}}},
    guest1337 = {name = "Guest 1337", enabled = true,
        ids = {"72722244508749", "87259391926321"}, ranges = {{0.85, 1.0}, {1.4, 1.55}}},
    chance = {name = "Chance", enabled = true, far = true,
        ids = {"76649505662612", "133491532453922", "90499469533503"}, ranges = {{0.8, 1.1}}},
    janedoe = {name = "Jane Doe", enabled = true, exactOnly = true,
        ids = {"111918351126361", "139929602101552"}, ranges = {{0.9, 1.05}, {1.5, 1.6}}},
    twotime = {name = "Two Time", enabled = true,
        ids = {"100725497418533"}, ranges = {{1.1, 1.25}}},
}

local lastText, holdUntil = "", 0

local function say(text, hold)
    if not hold and os.clock() < holdUntil then return end
    if hold then holdUntil = os.clock() + hold end
    if text == lastText then return end
    lastText = text
    print("[Auto404] " .. text)
    pcall(function() status:SetText("Status: " .. text) end)
end

local function normalize(text)
    return (string.lower(tostring(text)):gsub("[^%w]", ""))
end

local function isJohnDoe(character)
    return character and character.Parent and character.Parent.Name == "Killers"
        and string.find(normalize(character.Name), "johndoe", 1, true) ~= nil
end

-- que survivor de la lista es el que te pego
local function attackerSource(name)
    local folder = workspace:FindFirstChild("Players")
    local survivors = folder and folder:FindFirstChild("Survivors")

    for _, model in ipairs(survivors and survivors:GetChildren() or {}) do
        local player = Players:GetPlayerFromCharacter(model)

        if (player and player.Name == name) or model:GetAttribute("Username") == name then
            local key = normalize(model.Name)
            for _, id in ipairs(Order) do
                if string.find(key, id, 1, true) then
                    return Sources[id]
                end
            end
            return nil
        end
    end

    return nil
end

------------------------------------------------------------ boton
local function findButton()
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    for _, object in ipairs(playerGui and playerGui:GetDescendants() or {}) do
        if object:IsA("GuiObject") and not object:FindFirstAncestor("TouchGui") then
            local name = normalize(object.Name)
            local text = (object:IsA("TextLabel") or object:IsA("TextButton"))
                and normalize(object.Text) or ""

            if string.find(name, "404", 1, true) or string.find(text, "404", 1, true) then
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

------------------------------------------------ igual que Raging Pace
local function pressOnStun(character)
    local attacker = tostring(character:GetAttribute("RecentAttacker"))
    local source = attackerSource(attacker)

    if onlyListed then
        if not source then return say("stun by " .. attacker .. ": not in list", 4) end
        if not source.enabled then return say(source.name .. " is turned off", 4) end
    end

    if not button then return say("stunned, but 404 button not found", 4) end

    local before = character:GetAttribute("AbilityLastUsed")

    for _ = 1, 10 do
        press(button)
        task.wait(0.15)
        if character:GetAttribute("AbilityLastUsed") ~= before then
            return say("404 USED while stunned", 5)
        end
        if character:GetAttribute("Stunned") ~= true then break end
    end

    say("stunned, pressed, but 404 did not activate", 5)
end

------------------------------------------- antes de que te peguen
local function matches(source, track)
    local animation = track.Animation
    local id = animation and animation.AnimationId or ""
    for _, number in ipairs(source.ids) do
        if id == "rbxassetid://" .. number then return true end
    end
    if durationMatch and not source.exactOnly then
        for _, range in ipairs(source.ranges) do
            if track.Length >= range[1] and track.Length <= range[2] then
                return true
            end
        end
    end
    return false
end

-- devuelve el survivor que acaba de empezar un ataque contra ti
local function incoming(character)
    local root = character:FindFirstChild("HumanoidRootPart")
    local folder = workspace:FindFirstChild("Players")
    local survivors = folder and folder:FindFirstChild("Survivors")
    if not root or not survivors then return nil end

    local found = nil

    for _, model in ipairs(survivors:GetChildren()) do
        local key = normalize(model.Name)
        local source = nil
        for _, id in ipairs(Order) do
            if string.find(key, id, 1, true) then source = Sources[id] end
        end

        local part = model:FindFirstChild("HumanoidRootPart")
        local humanoid = model:FindFirstChildOfClass("Humanoid")
        local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")

        -- con un objeto en la mano la animacion no es un ataque
        local item = model:FindFirstChildOfClass("Tool")

        if source and source.enabled and part and animator and not item
            and humanoid.Health > 0
            and (part.Position - root.Position).Magnitude
                <= (source.far and farRange or meleeRange) then
            for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
                local priority = track.Priority
                if not track.Looped and track.Length > 0
                    and priority ~= Enum.AnimationPriority.Core
                    and priority ~= Enum.AnimationPriority.Idle
                    and priority ~= Enum.AnimationPriority.Movement then
                    local seen = trackState[track]
                    local position = track.TimePosition
                    -- solo al principio de la animacion, y una sola vez
                    if (not seen or position < seen - 0.1) and position < 0.35 then
                        local animation = track.Animation
                        local id = animation and animation.AnimationId or "?"
                        local now = os.clock()

                        if logAnims then
                            print(string.format("[Anim] %s %s %.2fs",
                                source.name, id, track.Length))
                        end

                        if matches(source, track) and not ignored[id] then
                            if source == Sources.guest1337 then
                                -- 1a animacion = bloqueo, 2a distinta = parry
                                if guestFirst and guestFirst.id ~= id
                                    and now - guestFirst.time < 3 then
                                    found = source
                                    guestFirst = nil
                                else
                                    guestFirst = {id = id, time = now}
                                end
                            else
                                if source == Sources.janedoe then
                                    lastJane = {id = id, time = now}
                                end
                                found = source
                            end
                        end
                    end
                    trackState[track] = position
                end
            end
        end
    end

    return found
end

local function pressEarly(character, source)
    if not button then return say("404 button not found", 4) end

    local before = character:GetAttribute("AbilityLastUsed")
    press(button)
    task.wait(0.2)

    if character:GetAttribute("AbilityLastUsed") ~= before then
        say("404 USED before " .. source.name .. " hit", 5)
    else
        say(source.name .. " attacked, 404 did not activate (cooldown?)", 4)
    end
end

local function check()
    local character = LocalPlayer.Character
    if not isJohnDoe(character) then
        lastStun = false
        return say("you are not John Doe in a match")
    end

    if not button or not button.Parent then
        button = findButton()
    end

    local stunned = character:GetAttribute("Stunned") == true

    -- el cristal te pone Dissonant: esa animacion ya no cuenta
    local dissonant = character:GetAttribute("Dissonant") ~= nil
    if dissonant and not hadDissonant and lastJane
        and os.clock() - lastJane.time < 2.5 then
        ignored[lastJane.id] = true
        print("[Auto404] crystal animation ignored: " .. lastJane.id)
    end
    hadDissonant = dissonant

    if early and not stunned then
        local source = incoming(character)
        if source then return pressEarly(character, source) end
    end

    if stunned and not lastStun then
        lastStun = true
        pressOnStun(character)
    else
        lastStun = stunned
        say(button and "ready, waiting for a stun" or "404 button not found")
    end
end

box:AddToggle("Auto404", {
    Text = "Auto 404 Error",
    Default = false,
    Callback = function(Value)
        enabled = Value
        if not Value then return say("off", 0.1) end
        if running then return end
        running = true
        task.spawn(function()
            while enabled do
                local ok, problem = pcall(check)
                if not ok then say("error: " .. tostring(problem), 3) end
                task.wait(0.05)
            end
            running = false
        end)
    end,
})

box:AddToggle("Early", {
    Text = "Press before the hit",
    Default = true,
    Callback = function(Value) early = Value end,
})

box:AddSlider("MeleeRange", {
    Text = "Ability range", Default = 10, Min = 3, Max = 30,
    Rounding = 0, Suffix = " studs",
    Callback = function(Value) meleeRange = Value end,
})

box:AddSlider("FarRange", {
    Text = "Chance range", Default = 200, Min = 20, Max = 300,
    Rounding = 0, Suffix = " studs",
    Callback = function(Value) farRange = Value end,
})

box:AddToggle("DurationMatch", {
    Text = "Match skins by duration",
    Default = true,
    Callback = function(Value) durationMatch = Value end,
})

box:AddToggle("OnlyListed", {
    Text = "Only listed survivors",
    Default = true,
    Callback = function(Value) onlyListed = Value end,
})

box:AddButton("Test 404 button (no stun)", function()
    button = button and button.Parent and button or findButton()
    if not button then return say("404 button not found", 4) end
    say("test: pressing " .. button.Name, 4)
    press(button)
end)

sourceBox:AddToggle("LogAnims", {
    Text = "Log animations (console)",
    Default = false,
    Callback = function(Value) logAnims = Value end,
})

for _, id in ipairs(Order) do
    local source = Sources[id]
    sourceBox:AddToggle("Source_" .. id, {
        Text = source.name,
        Default = true,
        Callback = function(Value) source.enabled = Value end,
    })
end

pcall(function() Library:OnUnload(function() enabled = false end) end)
