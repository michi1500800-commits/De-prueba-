-- MINI AUTO 404 v2 (prueba aparte para John Doe)
-- El juego marca el stun con el atributo "Stunned" y quien te pego con
-- "RecentAttacker". Con eso ya no hacen falta animaciones ni distancias.
local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({Title = "Mini Auto 404", Footer = "v2"})
local Tab = Window:AddTab("John Doe", "skull")
local box = Tab:AddLeftGroupbox("Auto 404 Error")
local sourceBox = Tab:AddRightGroupbox("Stun sources")
local status = box:AddLabel("Status: off", true)

local enabled, busy = false, false
local connections = {}
local button = nil

local Order = {"shedletsky", "guest1337", "chance", "janedoe", "twotime"}
local Sources = {
    shedletsky = {name = "Shedletsky", enabled = true},
    guest1337 = {name = "Guest 1337", enabled = true},
    chance = {name = "Chance", enabled = true},
    janedoe = {name = "Jane Doe", enabled = true},
    twotime = {name = "Two Time", enabled = true},
}

local function say(text)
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

            if name == "404error" or text == "404error" then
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

------------------------------------------------------------ stun
local function onStunned(character)
    if not enabled or busy or character:GetAttribute("Stunned") ~= true then return end
    busy = true

    local ok, problem = pcall(function()
        task.wait() -- deja que se actualice RecentAttacker
        local attacker = tostring(character:GetAttribute("RecentAttacker"))
        local source = attackerSource(attacker)

        if not source then return say("stun by " .. attacker .. ": not in list") end
        if not source.enabled then return say(source.name .. " is turned off") end

        if not button or not button.Parent then
            button = findButton()
        end
        if not button then return say("404 Error button not found") end

        local before = character:GetAttribute("AbilityLastUsed")
        say("stunned by " .. source.name .. ", pressing 404")

        -- insiste mientras sigas stuneado, hasta que el juego lo registre
        for _ = 1, 6 do
            press(button)
            task.wait(0.2)
            if character:GetAttribute("AbilityLastUsed") ~= before then
                return say("404 USED after " .. source.name)
            end
            if character:GetAttribute("Stunned") ~= true then break end
        end

        say("pressed, but the game did not use 404 (cooldown?)")
    end)

    if not ok then say("error: " .. tostring(problem)) end
    busy = false
end

local function disconnect()
    for _, connection in ipairs(connections) do connection:Disconnect() end
    table.clear(connections)
end

box:AddToggle("Auto404", {
    Text = "Auto 404 Error",
    Default = false,
    Callback = function(Value)
        enabled = Value
        disconnect()
        if not Value then return say("off") end

        local watched = nil

        local function watch()
            local character = LocalPlayer.Character
            if not isJohnDoe(character) then
                return say("you are not John Doe in a match")
            end
            if character == watched then return end
            watched = character
            button = nil
            table.insert(connections,
                character:GetAttributeChangedSignal("Stunned"):Connect(function()
                    task.spawn(onStunned, character)
                end))
            say("ready, waiting for a stun")
        end

        local running = true
        table.insert(connections, {Disconnect = function() running = false end})
        task.spawn(function()
            while running do
                pcall(watch)
                task.wait(0.5)
            end
        end)
    end,
})

for _, id in ipairs(Order) do
    local source = Sources[id]
    sourceBox:AddToggle("Source_" .. id, {
        Text = source.name,
        Default = true,
        Callback = function(Value) source.enabled = Value end,
    })
end

pcall(function() Library:OnUnload(disconnect) end)
