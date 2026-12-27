-- MINI WALL GRAB v2 (prueba aparte para The Stalker)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({Title = "Mini Wall Grab", Footer = "v3"})
local Tab = Window:AddTab("Stalker", "skull")
local box = Tab:AddLeftGroupbox("Auto Wall Grab")

local enabled, slam, mode = false, true, "Nearest"
local busy, session, ignoreUntil = false, 0, 0
local grabButton, hook = nil, nil
local status = box:AddLabel("Status: off", true)
local AIM = "NightfallWallGrab"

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
            if score < bestScore then best, bestScore = part, score end
        end
    end
    return best
end

---------------------------------------------------------- botones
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

------------------------------------------- leer la mira del centro
local cross = {}

local function shown(object)
    while object and object:IsA("GuiObject") do
        if not object.Visible then return false end
        object = object.Parent
    end
    return object and object:IsA("ScreenGui") and object.Enabled
end

local function colorName(color)
    local r, g, b = color.R, color.G, color.B
    if g > 0.75 and r < 0.4 and b < 0.4 then return "green" end
    if r > 0.75 and g > 0.5 and b < 0.4 then return "yellow" end
    if r > 0.75 and g < 0.35 and b < 0.35 then return "red" end
end

-- guarda las piezas pequenas que estan en el centro de la pantalla
local function findCross()
    table.clear(cross)
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    local size = workspace.CurrentCamera.ViewportSize
    local inset = game:GetService("GuiService"):GetGuiInset()
    local center = size / 2 - inset
    for _, object in ipairs(playerGui and playerGui:GetDescendants() or {}) do
        if object:IsA("Frame") or object:IsA("ImageLabel") then
            local s = object.AbsoluteSize
            local middle = object.AbsolutePosition + s / 2
            if s.X < 80 and s.Y < 80 and (middle - center).Magnitude < 90 then
                table.insert(cross, object)
            end
        end
    end
end

local function crossState()
    for _, object in ipairs(cross) do
        if object.Parent and shown(object) then
            local found = nil
            if object:IsA("ImageLabel") and object.ImageTransparency < 0.9 then
                found = colorName(object.ImageColor3)
            end
            if not found and object.BackgroundTransparency < 0.9 then
                found = colorName(object.BackgroundColor3)
            end
            if found then return found end
        end
    end
    return "none"
end

------------------------------------------------------------ camara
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

-- paredes cercanas (sin invisibles), las que mas acercan primero
local function findWalls(root, target, visited)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {LocalPlayer.Character, workspace:FindFirstChild("Players")}
    params.RespectCanCollide = true
    local origin = root.Position + Vector3.new(0, 1.5, 0)
    local list = {}

    for yaw = 0, 345, 15 do
        for _, pitch in ipairs({0, 15, 35, 55}) do
            local direction = (CFrame.Angles(0, math.rad(yaw), 0)
                * CFrame.Angles(math.rad(pitch), 0, 0)).LookVector
            local hit = workspace:Raycast(origin, direction * 150, params)
            if hit and hit.Normal.Y < 0.3 and hit.Distance > 6
                and (hit.Instance:IsA("Terrain") or hit.Instance.Transparency < 0.9) then
                local repeated = false
                for _, spot in ipairs(visited) do
                    if (hit.Position - spot).Magnitude < 14 then repeated = true end
                end
                if not repeated then
                    local score = target
                        and (hit.Position - target.Position).Magnitude + hit.Distance * 0.2
                        or hit.Distance
                    table.insert(list, {point = hit.Position, score = score})
                end
            end
        end
    end

    table.sort(list, function(x, y) return x.score < y.score end)
    return list
end

----------------------------------------------------------- mini IA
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
        task.wait(0.3)
        local jumpButton = findButton("jump")
        if not jumpButton then return say("Jump button not found") end
        findCross()

        local visited, lastSeen, stuck = {}, os.clock(), 0

        -- distancia sin contar la altura
        local function flatDistance(a, b)
            return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
        end

        -- donde pega de verdad la mira del centro
        local function aimedPoint()
            local camera = workspace.CurrentCamera
            local params = RaycastParams.new()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = {LocalPlayer.Character}
            local hit = workspace:Raycast(camera.CFrame.Position,
                camera.CFrame.LookVector * 400, params)
            return hit and hit.Position
        end

        -- true si saltar ahi te acerca al survivor
        local function closer(point)
            local target = pickTarget(root)
            if not target or not point then return false end
            return flatDistance(point, target.Position)
                < flatDistance(root.Position, target.Position) - 6
        end

        -- apunta, lee la mira y salta si esta en verde
        local function try(point, slamming)
            aim(point)
            task.wait(0.12)
            local state = crossState()
            if state == "none" then
                findCross()
                state = crossState()
            end
            if state ~= "none" then lastSeen = os.clock() end
            say("crosshair: " .. state)

            if state ~= "green" and not (slamming and state == "yellow") then
                return false
            end

            -- no saltar a lo loco: solo si acerca (o para salir de un atasco)
            if not slamming and stuck < 2 and not closer(aimedPoint()) then
                return false
            end

            press(jumpButton)
            task.wait(0.1)
            release()
            local started = os.clock()
            task.wait(0.2)
            while alive() and os.clock() - started < 1.8
                and root.AssemblyLinearVelocity.Magnitude > 4 do
                task.wait()
            end
            lastSeen = os.clock()
            return true
        end

        -- persigue hasta llegar, tocar Wall Grab otra vez o 6s sin mira
        while alive() and os.clock() - lastSeen < 6 do
            local target = pickTarget(root)
            if not target then return say("no survivor") end

            -- ya llegaste: Ground Slam y se acabo
            if flatDistance(root.Position, target.Position) < 35 then
                if slam then
                    try(target.Position - Vector3.new(0, 3, 0), true)
                end
                say("arrived")
                break
            end

            local jumped = false
            local walls = findWalls(root, target, visited)
            for i = 1, math.min(#walls, 16) do
                if not alive() then break end
                if try(walls[i].point) then
                    table.insert(visited, walls[i].point)
                    if #visited > 8 then table.remove(visited, 1) end
                    jumped = true
                    break
                end
            end

            -- gira empezando hacia el survivor y abriendo a los lados
            if not jumped then
                local offset = target.Position - root.Position
                local base = math.atan2(-offset.X, -offset.Z)
                for _, turn in ipairs({0, 20, -20, 40, -40, 65, -65, 90, -90}) do
                    for _, height in ipairs({8, 30, 50}) do
                        if jumped or not alive() then break end
                        local look = (CFrame.Angles(0, base + math.rad(turn), 0)
                            * CFrame.Angles(math.rad(height), 0, 0)).LookVector
                        jumped = try(root.Position + look * 60)
                    end
                    if jumped or not alive() then break end
                end
            end

            if jumped then
                stuck = 0
            else
                stuck += 1
                table.clear(visited)
                if stuck > 3 then
                    say("no way to get closer")
                    break
                end
            end
        end
    end)

    release()
    if not ok then say("error: " .. tostring(problem)) end
    ignoreUntil = os.clock() + 0.5
    busy = false
end

local function refresh()
    if not myRoot() then return say("you are not The Stalker in a match") end
    if not grabButton or not grabButton.Parent then
        if hook then hook:Disconnect() hook = nil end
        grabButton = findButton("wallgrab")
        if not grabButton then return say("Wall Grab button not found") end
        hook = grabButton.InputBegan:Connect(function(input)
            if input.UserInputType ~= Enum.UserInputType.Touch
                and input.UserInputType ~= Enum.UserInputType.MouseButton1 then
                return
            end
            if busy then
                session += 1
                ignoreUntil = os.clock() + 1.5
            else
                task.spawn(run)
            end
        end)
        say("ready, tap Wall Grab")
    end
end

box:AddToggle("AutoWallGrab", {
    Text = "Auto Wall Grab",
    Default = false,
    Callback = function(Value)
        enabled = Value
        if not Value then
            session += 1
            if hook then hook:Disconnect() hook = nil end
            grabButton = nil
            release()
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

box:AddToggle("WallSlam", {
    Text = "Auto Ground Slam", Default = true,
    Callback = function(Value) slam = Value end,
})
