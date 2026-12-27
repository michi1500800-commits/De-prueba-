-- MINI WALL GRAB (prueba aparte para The Stalker)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({Title = "Mini Wall Grab", Footer = "Forsaken test"})
local Tab = Window:AddTab("Stalker", "skull")
local box = Tab:AddLeftGroupbox("Auto Wall Grab")

local enabled, slam, mode, maxLeaps = false, true, "Nearest", 3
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

-- todas las paredes y techos cercanos, de la mejor a la peor
local function findSurfaces(root, target)
    local params = mapParams()
    local origin = root.Position + Vector3.new(0, 1.5, 0)
    local forward = workspace.CurrentCamera.CFrame.LookVector
    local baseYaw = math.atan2(-forward.X, -forward.Z)
    local list = {}

    for yaw = 0, 345, 15 do
        for _, pitch in ipairs({0, 12, 28, 45, 68}) do
            local direction = (CFrame.Angles(0, baseYaw + math.rad(yaw), 0)
                * CFrame.Angles(math.rad(pitch), 0, 0)).LookVector
            local hit = workspace:Raycast(origin, direction * 150, params)

            if hit and hit.Normal.Y < 0.3 and hit.Distance > 5 then
                -- la mas cercana, con preferencia hacia el survivor
                local score = hit.Distance
                if target then
                    score += (hit.Position - target.Position).Magnitude * 0.8
                end
                table.insert(list, {point = hit.Position, score = score})
            end
        end
    end

    table.sort(list, function(x, y) return x.score < y.score end)
    return list
end

-- la misma forma de pulsar que Auto Slash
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
    if not button or not button.Parent then return end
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

local AIM = "NightfallWallGrab"

local function aim(point)
    pcall(function() RunService:UnbindFromRenderStep(AIM) end)
    RunService:BindToRenderStep(AIM, Enum.RenderPriority.Camera.Value + 1, function()
        local camera = workspace.CurrentCamera
        camera.CFrame = CFrame.lookAt(camera.CFrame.Position, point)
    end)
end

local function release()
    pcall(function() RunService:UnbindFromRenderStep(AIM) end)
end

-- el rayo de la habilidad: verde = se puede trepar
local function findBeams()
    local beams = {}
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    for _, object in ipairs(workspace:GetDescendants()) do
        if object:IsA("Beam") and object.Enabled and root then
            local start = object.Attachment0
            if object:IsDescendantOf(character)
                or object:IsDescendantOf(workspace.CurrentCamera)
                or (start and (start.WorldPosition - root.Position).Magnitude < 8) then
                table.insert(beams, object)
            end
        end
    end
    return beams
end

-- "green", "other" o nil si no se ve ningun rayo
local function beamState(beams)
    local state = nil
    for _, beam in ipairs(beams) do
        if beam.Parent and beam.Enabled then
            local color = beam.Color.Keypoints[1].Value
            if color.G > 0.55 and color.R < 0.6 and color.B < 0.7 then
                return "green"
            end
            state = "other"
        end
    end
    return state
end

local session = 0

local function run()
    local root = myRoot()
    if busy or not enabled or not root or os.clock() < ignoreUntil then return end
    busy = true
    session += 1
    local mine = session

    local function alive()
        return enabled and session == mine and root.Parent
    end

    local ok, problem = pcall(function()
        task.wait(0.1)
        local beams = findBeams()

        for leap = 1, maxLeaps do
            if not alive() then return end
            local target = pickTarget(root)

            if leap > 1 and slam and target then
                local offset = target.Position - root.Position
                if Vector3.new(offset.X, 0, offset.Z).Magnitude < 30 then break end
            end

            local surfaces = findSurfaces(root, target)
            if not surfaces[1] then return say("no wall in range") end

            -- probar las mejores hasta que el rayo salga verde
            local chosen = false
            for i = 1, math.min(#surfaces, 10) do
                if not alive() then return end
                aim(surfaces[i].point)
                RunService.RenderStepped:Wait()
                RunService.RenderStepped:Wait()
                if beamState(beams) ~= "other" then
                    chosen = true
                    break
                end
            end
            if not chosen then return say("no green wall") end

            say("leap " .. leap)
            press(attackButton)
            task.wait(0.1)
            release()

            -- esperar a despegar y aterrizar
            local started = os.clock()
            task.wait(0.2)
            while alive() and os.clock() - started < 1.5
                and root.AssemblyLinearVelocity.Magnitude > 4 do
                task.wait()
            end
        end

        local target = pickTarget(root)
        if slam and alive() and target
            and (target.Position - root.Position).Magnitude < 90 then
            say("ground slam")
            aim(target.Position - Vector3.new(0, 3, 0))
            RunService.RenderStepped:Wait()
            RunService.RenderStepped:Wait()
            press(attackButton)
            task.wait(0.1)
        end
    end)

    release()
    if not ok then say("error: " .. tostring(problem)) end
    ignoreUntil = os.clock() + 0.5
    busy = false
end

-- segundo toque en Wall Grab = soltarse, asi que se detiene
local function onGrabTap()
    if busy then
        session += 1
        ignoreUntil = os.clock() + 1.5
    else
        task.spawn(run)
    end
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
                    onGrabTap()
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
    Text = "Max Leaps", Default = 3, Min = 1, Max = 6, Rounding = 0,
    Callback = function(Value) maxLeaps = Value end,
})

box:AddToggle("WallSlam", {
    Text = "Auto Ground Slam", Default = true,
    Callback = function(Value) slam = Value end,
})

box:AddButton("Test (activate Wall Grab first)", function()
    task.spawn(run)
end)
