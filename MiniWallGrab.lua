-- MINI WALL GRAB (prueba aparte para The Stalker)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({Title = "Mini Wall Grab", Footer = "Forsaken test"})
local Tab = Window:AddTab("Stalker", "skull")
local box = Tab:AddLeftGroupbox("Auto Wall Grab")

local enabled, slam, mode, maxLeaps = false, true, "Nearest", 2
local busy, ignoreUntil = false, 0
local grabButton, attackButton, hook = nil, nil, nil
local status = box:AddLabel("Status: off", true)

local function say(text)
    pcall(function() status:SetText("Status: " .. text) end)
end

local function myRoot()
    local character = LocalPlayer.Character
    local folder = character and character.Parent
    if not folder or folder.Name ~= "Killers"
        or not string.find(character.Name, "Stalker", 1, true) then
        return nil
    end
    return character:FindFirstChild("HumanoidRootPart")
end

local function mapParams()
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {LocalPlayer.Character, workspace:FindFirstChild("Players")}
    params.RespectCanCollide = true
    return params
end

local function pickTarget(root)
    local folder = workspace:FindFirstChild("Players")
    local survivors = folder and folder:FindFirstChild("Survivors")
    local best, bestScore = nil, math.huge

    for _, model in ipairs(survivors and survivors:GetChildren() or {}) do
        local humanoid = model:FindFirstChildOfClass("Humanoid")
        local part = model:FindFirstChild("HumanoidRootPart")
        if humanoid and part and humanoid.Health > 0 then
            local score = mode == "Lowest HP" and humanoid.Health
                or (part.Position - root.Position).Magnitude
            if score < bestScore then
                best, bestScore = part, score
            end
        end
    end

    return best
end

-- busca una pared o techo que te deje mas cerca del objetivo
local function findSurface(root, target)
    local params = mapParams()
    local origin = root.Position + Vector3.new(0, 1.5, 0)
    local best, bestScore = nil, (target.Position - root.Position).Magnitude - 8

    for yaw = 0, 345, 15 do
        for _, pitch in ipairs({0, 10, 22, 35, 50, 70}) do
            local direction = (CFrame.Angles(0, math.rad(yaw), 0)
                * CFrame.Angles(math.rad(pitch), 0, 0)).LookVector
            local hit = workspace:Raycast(origin, direction * 150, params)

            -- normal.Y bajo = pared o techo (no piso)
            if hit and hit.Normal.Y < 0.3 and hit.Distance > 8 then
                local score = (hit.Position - target.Position).Magnitude
                    + hit.Distance * 0.15
                if score < bestScore then
                    best, bestScore = hit.Position, score
                end
            end
        end
    end

    return best
end

local function press(button)
    if not button or not button.Parent then return end
    if firesignal then
        pcall(firesignal, button.Activated)
        pcall(firesignal, button.MouseButton1Click)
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

-- gira la camara al punto y ataca
local function aimAndAttack(point)
    local name = "NightfallWallGrab"
    RunService:BindToRenderStep(name, Enum.RenderPriority.Camera.Value + 1, function()
        local camera = workspace.CurrentCamera
        camera.CFrame = CFrame.lookAt(camera.CFrame.Position, point)
    end)
    task.wait(0.12)
    press(attackButton)
    task.wait(0.15)
    RunService:UnbindFromRenderStep(name)
end

-- espera a que termine el salto
local function waitLanding(root)
    task.wait(0.25)
    local started = os.clock()
    while enabled and root.Parent and os.clock() - started < 2
        and root.AssemblyLinearVelocity.Magnitude > 4 do
        task.wait(0.05)
    end
end

local function run()
    local root = myRoot()
    if busy or not enabled or not root or os.clock() < ignoreUntil then return end
    busy = true

    local ok, problem = pcall(function()
        task.wait(0.3)
        for leap = 1, maxLeaps do
            local target = pickTarget(root)
            if not target or not enabled then return say("no survivor") end

            local offset = target.Position - root.Position
            local flat = Vector3.new(offset.X, 0, offset.Z).Magnitude

            -- ya arriba y cerca: Ground Slam
            if leap > 1 and slam and flat < 45 then break end

            local point = findSurface(root, target)
            if not point then
                if leap == 1 then return say("no wall gets you closer") end
                break
            end

            say("leap " .. leap)
            aimAndAttack(point)
            waitLanding(root)
        end

        local target = pickTarget(root)
        if slam and enabled and target then
            say("ground slam")
            aimAndAttack(target.Position - Vector3.new(0, 3, 0))
        end
    end)

    if not ok then say("error: " .. tostring(problem)) end
    ignoreUntil = os.clock() + 1
    busy = false
end

local function findButton(word)
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    for _, object in ipairs(playerGui and playerGui:GetDescendants() or {}) do
        if object:IsA("GuiObject") then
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

local function refresh()
    if not myRoot() then return say("you are not The Stalker in a match") end

    if not grabButton or not grabButton.Parent then
        if hook then hook:Disconnect() hook = nil end
        grabButton = findButton("wallgrab")
        if grabButton then
            hook = grabButton.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.Touch
                    or input.UserInputType == Enum.UserInputType.MouseButton1 then
                    run()
                end
            end)
        end
    end
    if not attackButton or not attackButton.Parent then
        attackButton = findButton("slash")
    end

    if not busy and os.clock() > ignoreUntil then
        say(not grabButton and "Wall Grab button not found"
            or not attackButton and "Slash button not found"
            or "ready, tap Wall Grab")
    end
end

box:AddToggle("AutoWallGrab", {
    Text = "Auto Wall Grab",
    Default = false,
    Callback = function(Value)
        enabled = Value
        if not Value then
            if hook then hook:Disconnect() hook = nil end
            grabButton = nil
            return say("off")
        end
        task.spawn(function()
            while enabled do
                pcall(refresh)
                task.wait(0.5)
            end
        end)
    end,
})

box:AddDropdown("WallTarget", {
    Text = "Target", Values = {"Nearest", "Lowest HP"}, Default = 1,
    Callback = function(Value) mode = Value end,
})

box:AddSlider("WallLeaps", {
    Text = "Max Leaps", Default = 2, Min = 1, Max = 4, Rounding = 0,
    Callback = function(Value) maxLeaps = Value end,
})

box:AddToggle("WallSlam", {
    Text = "Auto Ground Slam", Default = true,
    Callback = function(Value) slam = Value end,
})

box:AddButton("Test (activate Wall Grab first)", function()
    task.spawn(run)
end)
