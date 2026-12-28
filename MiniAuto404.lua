-- MINI AUTO 404 v3 (prueba aparte para John Doe)
-- El juego marca el stun con el atributo "Stunned" y quien te pego con
-- "RecentAttacker". Con eso ya no hacen falta animaciones ni distancias.
local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({Title = "Mini Auto 404", Footer = "v3"})
local Tab = Window:AddTab("John Doe", "skull")
local box = Tab:AddLeftGroupbox("Auto 404 Error")
local sourceBox = Tab:AddRightGroupbox("Stun sources")
local status = box:AddLabel("Status: off", true)

local enabled = false
local running, onlyListed, lastStun = false, true, false
local button = nil

local Order = {"shedletsky", "guest1337", "chance", "janedoe", "twotime"}
local Sources = {
    shedletsky = {name = "Shedletsky", enabled = true},
    guest1337 = {name = "Guest 1337", enabled = true},
    chance = {name = "Chance", enabled = true},
    janedoe = {name = "Jane Doe", enabled = true},
    twotime = {name = "Two Time", enabled = true},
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

for _, id in ipairs(Order) do
    local source = Sources[id]
    sourceBox:AddToggle("Source_" .. id, {
        Text = source.name,
        Default = true,
        Callback = function(Value) source.enabled = Value end,
    })
end

pcall(function() Library:OnUnload(function() enabled = false end) end)
