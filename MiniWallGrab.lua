-- MINI WALL GRAB (prueba aparte para The Stalker)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({Title = "Mini Wall Grab", Footer = "Forsaken test"})
local Tab = Window:AddTab("Stalker", "skull")
local box = Tab:AddLeftGroupbox("Auto Wall Grab")

local enabled, slam, mode = false, true, "Nearest"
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

-- rayo que ignora paredes invisibles
local function cast(origin, direction)
    local params = mapParams()
    local ignore = params.FilterDescendantsInstances
    for _ = 1, 6 do
        local hit = workspace:Raycast(origin, direction, params)
        if not hit then return nil end
        local part = hit.Instance
        if part:IsA("Terrain") or part.Transparency < 0.9 then
            return hit
        end
        -- invisible: es un limite del mapa, no se usa
        return nil
    end
end

local function nearSpot(point, spots, radius)
    for _, spot in ipairs(spots) do
        if (point - spot).Magnitude < radius then return true end
    end
    return false
end

-- la mejor pared de CADA direccion (36), ordenadas por cercania al survivor
local function findSurfaces(root, target, visited)
    local origin = root.Position + Vector3.new(0, 1.5, 0)
    local now = target and (target.Position - root.Position).Magnitude or 0
    local list = {}

    for yaw = 0, 350, 10 do
        local best = nil
        for _, pitch in ipairs({-8, 0, 8, 18, 30, 45, 58}) do
            local direction = (CFrame.Angles(0, math.rad(yaw), 0)
                * CFrame.Angles(math.rad(pitch), 0, 0)).LookVector
            local hit = cast(origin, direction * 150)

            if hit and hit.Normal.Y < 0.3 and hit.Distance > 6
                and not nearSpot(hit.Position, visited, 14) then
                local score = hit.Distance * 0.2
                if target then
                    local after = (hit.Position - target.Position).Magnitude
                    score += after + (after < now - 6 and 0 or 200)
                else
                    score = hit.Distance
                end
                if not best or score < best.score then
                    best = {point = hit.Position, score = score}
                end
            end
        end
        if best then table.insert(list, best) end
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
        local focus = camera.Focus.Position
        local distance = (camera.CFrame.Position - focus).Magnitude
        local direction = (point - focus).Unit
        camera.CFrame = CFrame.lookAt(focus - direction * distance, point)
    end)
end

local function release()
    pcall(function() RunService:UnbindFromRenderStep(AIM) end)
end

-- APRENDER EL RAYO ----------------------------------------
local samples, indicator = {}, nil

local function readColor(object)
    if not object.Parent then return nil end
    if object:IsA("Beam") then
        return object.Enabled and object.Color.Keypoints[1].Value or nil
    elseif object:IsA("BasePart") then
        return object.Transparency < 1 and object.Color or nil
    elseif object:IsA("Highlight") then
        return object.Enabled and object.FillColor or nil
    end
    return nil
end

-- todo lo que podria ser el indicador de la habilidad
local function snapshot()
    local found = {}
    local character = LocalPlayer.Character
    for _, object in ipairs(workspace:GetDescendants()) do
        if object:IsA("Beam") or object:IsA("Highlight")
            or (object:IsA("BasePart") and (object:IsDescendantOf(workspace.CurrentCamera)
                or (character and object:IsDescendantOf(character)))) then
            local color = readColor(object)
            if color then found[object:GetFullName()] = {object = object, color = color} end
        end
    end
    return found
end

local function gap(a, b)
    return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B)
end

-- el indicador es lo que MAS cambia de color entre verde y amarillo
local function learn()
    if not samples.green or not samples.yellow then return end
    local bestGap = 0.25
    indicator = nil
    for name, green in pairs(samples.green) do
        local yellow = samples.yellow[name]
        if yellow and gap(green.color, yellow.color) > bestGap then
            bestGap = gap(green.color, yellow.color)
            indicator = {name = name, object = green.object,
                green = green.color, yellow = yellow.color}
        end
    end
    say(indicator and ("learned: " .. indicator.name)
        or "could not learn, save both again")
end

local function findIndicator()
    if not indicator then return nil end
    if indicator.object and indicator.object.Parent then return indicator.object end
    local found = snapshot()[indicator.name]
    indicator.object = found and found.object
    return indicator.object
end

-- "green", "other" o "none"
local function beamState()
    local object = findIndicator()
    local color = object and readColor(object)
    if not color then return "none" end
    if gap(color, indicator.green) < 0.2 then return "green" end
    return "other"
end

local session = 0

local function run()
    local root = myRoot()
    if busy or not enabled or not root or os.clock() < ignoreUntil then return end
    if not indicator then
        return say("first save GREEN and YELLOW")
    end
    busy = true
    session += 1
    local mine = session

    local function alive()
        return enabled and session == mine and root.Parent
    end

    local ok, problem = pcall(function()
        task.wait(0.15)
        indicator.object = nil
        local visited, leaps, lastSeen = {}, 0, os.clock()

        -- sin limite: para al tocar Wall Grab o si el rayo desaparece 5s
        while alive() and os.clock() - lastSeen < 5 do
            local target = pickTarget(root)

            if leaps > 0 and slam and target
                and (target.Position - root.Position).Magnitude < 25 then
                say("ground slam")
                aim(target.Position - Vector3.new(0, 3, 0))
                task.wait(0.15)
                press(attackButton)
                task.wait(0.1)
                break
            end

            local surfaces = findSurfaces(root, target, visited)
            local jumped = false

            for _, surface in ipairs(surfaces) do
                if not alive() or os.clock() - lastSeen >= 5 then break end
                aim(surface.point)
                task.wait(0.14)
                local state = beamState()
                if state ~= "none" then lastSeen = os.clock() end

                -- verde dos veces seguidas: saltar ya
                if state == "green" then
                    task.wait(0.04)
                    if beamState() == "green" then
                        local before = root.Position
                        press(attackButton)
                        task.wait(0.1)
                        release()

                        local started = os.clock()
                        task.wait(0.2)
                        while alive() and os.clock() - started < 1.8
                            and root.AssemblyLinearVelocity.Magnitude > 4 do
                            task.wait()
                        end

                        table.insert(visited, surface.point)
                        if #visited > 8 then table.remove(visited, 1) end
                        if (root.Position - before).Magnitude > 5 then
                            leaps += 1
                            say("leap " .. leaps)
                        end
                        lastSeen = os.clock()
                        jumped = true
                        break
                    end
                end
            end

            if not jumped then
                -- nada nuevo: olvidar los puntos visitados
                release()
                table.clear(visited)
                task.wait(0.1)
            end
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

    if not busy and os.clock() > ignoreUntil and (indicator or not (samples.green or samples.yellow)) then
        say(not grabButton and "Wall Grab button not found"
            or not attackButton and "Slash button not found"
            or not indicator and "save GREEN and YELLOW first"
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

local function save(kind)
    say("aim at a " .. string.upper(kind) .. " spot, saving in 5s")
    task.spawn(function()
        task.wait(5)
        samples[kind] = snapshot()
        say(kind .. " saved")
        learn()
    end)
end

box:AddButton("1. Save GREEN color", function() save("green") end)
box:AddButton("2. Save YELLOW color", function() save("yellow") end)

box:AddToggle("WallSlam", {
    Text = "Auto Ground Slam", Default = true,
    Callback = function(Value) slam = Value end,
})

box:AddButton("Test (activate Wall Grab first)", function()
    task.spawn(run)
end)
