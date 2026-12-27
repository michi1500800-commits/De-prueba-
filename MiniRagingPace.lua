-- MINI AUTO RAGING PACE (prueba aparte para Slasher)
local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({Title = "Mini Raging Pace", Footer = "Forsaken test"})
local Tab = Window:AddTab("Slasher", "skull")
local box = Tab:AddLeftGroupbox("Auto Raging Pace")
local status = box:AddLabel("Status: off", true)

local enabled, running, range = false, false, 40
local button, lastPress = nil, 0

local function say(text)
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

local function press(button)
    if fireSignal(button, "Activated") > 0 then return end
    if fireSignal(button, "MouseButton1Click") > 0 then return end
    if fireSignal(button, "MouseButton1Down") > 0 then
        fireSignal(button, "MouseButton1Up")
        return
    end
    pcall(function()
        local vim = game:GetService("VirtualInputManager")
        local inset = game:GetService("GuiService"):GetGuiInset()
        local pos = button.AbsolutePosition + button.AbsoluteSize / 2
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

-- distancia al survivor vivo mas cercano
local function nearest(root)
    local folder = workspace:FindFirstChild("Players")
    local survivors = folder and folder:FindFirstChild("Survivors")
    local best = math.huge
    for _, model in ipairs(survivors and survivors:GetChildren() or {}) do
        local humanoid = model:FindFirstChildOfClass("Humanoid")
        local part = model:FindFirstChild("HumanoidRootPart")
        if humanoid and part and humanoid.Health > 0 then
            best = math.min(best, (part.Position - root.Position).Magnitude)
        end
    end
    return best
end

local function check()
    local character = LocalPlayer.Character
    local folder = character and character.Parent
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root or not folder or folder.Name ~= "Killers"
        or not string.find(character.Name, "Slasher", 1, true) then
        return say("you are not Slasher in a match")
    end

    if not button or not button.Parent then
        button = findButton("ragingpace")
    end
    if not button then return say("Raging Pace button not found") end
    if onCooldown() then return say("on cooldown") end

    local distance = nearest(root)
    if distance > range then return say("waiting for a survivor in range") end
    if os.clock() - lastPress < 2 then return end

    lastPress = os.clock()
    say("used at " .. math.floor(distance) .. " studs")
    press(button)
end

box:AddToggle("AutoRagingPace", {
    Text = "Auto Raging Pace",
    Default = false,
    Callback = function(Value)
        enabled = Value
        if not Value then return say("off") end
        if running then return end
        running = true
        task.spawn(function()
            while enabled do
                pcall(check)
                task.wait(0.25)
            end
            running = false
            say("off")
        end)
    end,
})

box:AddSlider("RagingRange", {
    Text = "Activate Range", Default = 40, Min = 10, Max = 100,
    Rounding = 0, Suffix = " studs",
    Callback = function(Value) range = Value end,
})
