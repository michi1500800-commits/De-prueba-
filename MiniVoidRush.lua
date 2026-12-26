-- MINI VOID RUSH (prueba aparte para Noli)
local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()

local Window = Library:CreateWindow({
    Title = "Mini Void Rush",
    Footer = "Forsaken test",
})
local Tab = Window:AddTab("Noli", "crosshair")

;(function()
    local Run = game:GetService("RunService")
    local Input = game:GetService("UserInputService")
    local enabled, chain, mode, range = false, true, "Nearest", 50
    local button, lastFind, hooks = nil, 0, {}
    local rushing = false
    local BIND = "NightfallVoidRush"

    local function playingNoli()
        local character = LocalPlayer.Character
        local folder = character and character.Parent
        return folder and folder.Name == "Killers"
            and string.find(character.Name, "Noli", 1, true) ~= nil
    end

    -- camino libre: ni pared, ni carro, ni nada solido en medio
    local function clearPath(from, to)
        local playersFolder = workspace:FindFirstChild("Players")
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = {LocalPlayer.Character, playersFolder}
        params.RespectCanCollide = true
        local direction = to - from
        local flat = Vector3.new(direction.X, 0, direction.Z)
        if flat.Magnitude < 0.1 then return true end
        local side = flat.Unit:Cross(Vector3.yAxis) * 2.5

        -- tres carriles (izquierda, centro, derecha) a tres alturas
        for _, offset in ipairs({Vector3.zero, side, -side}) do
            for _, height in ipairs({-1.5, 0, 1.5}) do
                local start = from + offset + Vector3.new(0, height, 0)
                if workspace:Raycast(start, direction, params) then
                    return false
                end
            end
        end

        return workspace:Spherecast(from, 2, direction, params) == nil
    end

    local function pickTarget(root, ignore)
        local playersFolder = workspace:FindFirstChild("Players")
        local survivors = playersFolder and playersFolder:FindFirstChild("Survivors")
        if not survivors then return nil end

        local best, bestScore = nil, math.huge

        for _, model in ipairs(survivors:GetChildren()) do
            local humanoid = model:FindFirstChildOfClass("Humanoid")
            local part = model:FindFirstChild("HumanoidRootPart")

            if model ~= ignore and humanoid and part and humanoid.Health > 0 then
                local distance = (part.Position - root.Position).Magnitude
                if distance <= range and clearPath(root.Position, part.Position) then
                    local score = mode == "Lowest HP" and humanoid.Health or distance
                    if score < bestScore then
                        best, bestScore = model, score
                    end
                end
            end
        end

        return best
    end

    local function press()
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
            vim:SendTouchEvent(7, 0, pos.X, pos.Y + inset.Y)
            vim:SendTouchEvent(7, 2, pos.X, pos.Y + inset.Y)
        end)
    end

    local function stop()
        rushing = false
        pcall(function() Run:UnbindFromRenderStep(BIND) end)
    end

    local ignoreUntil = 0

    -- vuelve a pulsar Void Rush para cortarlo
    local function cancel()
        ignoreUntil = os.clock() + 1
        stop()
        press()
    end

    -- apunta al objetivo mientras dura el rush
    local function startRush()
        if rushing or not enabled or not playingNoli()
            or os.clock() < ignoreUntil then return end

        local character = LocalPlayer.Character
        local root = character:FindFirstChild("HumanoidRootPart")
        local target = root and pickTarget(root)
        if not target then return end

        rushing = true
        local started = os.clock()
        local health = target.Humanoid.Health
        local hit = nil
        local badSince = nil

        Run:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 1, function()
            local elapsed = os.clock() - started
            local velocity = root.AssemblyLinearVelocity
            local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude

            if not enabled or not root.Parent or elapsed > 5
                or (elapsed > 1.8 and speed < 30) then
                return stop()
            end

            local humanoid = target and target:FindFirstChildOfClass("Humanoid")
            local part = target and target:FindFirstChild("HumanoidRootPart")

            -- le pegaste: pasar al siguiente survivor
            if humanoid and chain and not hit and humanoid.Health < health then
                hit = target
                -- si no hay otro dentro del rango, va por el mismo
                local following = pickTarget(root, hit)
                local same = hit:FindFirstChild("HumanoidRootPart")
                if not following and humanoid.Health > 0 and same
                    and (same.Position - root.Position).Magnitude <= range then
                    following = hit
                end
                if not following then return stop() end
                target = following
                health = following.Humanoid.Health
                started = os.clock()
                task.delay(0.9, function()
                    if rushing then press() end
                    hit = nil
                end)
                return
            end

            if not part or not humanoid or humanoid.Health <= 0 then return stop() end

            local flat = Vector3.new(part.Position.X, root.Position.Y, part.Position.Z)
            -- si ya va corriendo y el giro falla o aparece una pared, cancelar
            local offset = flat - root.Position
            if speed > 30 and not hit and offset.Magnitude > 8 then
                local moving = Vector3.new(velocity.X, 0, velocity.Z).Unit
                if not clearPath(root.Position, part.Position) then
                    return cancel()
                end
                if moving:Dot(offset.Unit) < 0.5 then
                    badSince = badSince or os.clock()
                    if os.clock() - badSince > 0.4 then
                        return cancel()
                    end
                else
                    badSince = nil
                end
            end

            root.CFrame = CFrame.lookAt(root.Position, flat)

            local camera = workspace.CurrentCamera
            camera.CFrame = CFrame.lookAt(camera.CFrame.Position, part.Position)
        end)
    end

    local function unhook()
        for _, connection in ipairs(hooks) do connection:Disconnect() end
        table.clear(hooks)
        button = nil
    end

    -- busca el boton "Void Rush" y avisa cuando lo tocas
    local function findButton()
        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not playerGui then return end

        for _, object in ipairs(playerGui:GetDescendants()) do
            local name = string.lower(object.Name)
            local label = (object:IsA("TextLabel") or object:IsA("TextButton"))
                and string.lower(object.Text) or ""
            name = string.gsub(name, "%s", "")

            if object:IsA("GuiObject") and (string.find(name, "voidrush", 1, true)
                or string.find(label, "void rush", 1, true)) then
                local found = object:IsA("GuiButton") and object
                    or object:FindFirstAncestorWhichIsA("GuiButton")
                    or object:FindFirstChildWhichIsA("GuiButton", true)

                if found then
                    unhook()
                    button = found
                    table.insert(hooks, found.InputBegan:Connect(function(input)
                        if input.UserInputType == Enum.UserInputType.Touch
                            or input.UserInputType == Enum.UserInputType.MouseButton1 then
                            startRush()
                        end
                    end))
                    return
                end
            end
        end
    end

    local box = Tab:AddLeftGroupbox("Mini Void Rush")
    local status = box:AddLabel("Status: off", true)

    -- dice en el menu que esta detectando
    local function report()
        local text = "off"
        if enabled then
            if not playingNoli() then
                text = "you are not Noli in a match"
            elseif not button or not button.Parent then
                text = "Void Rush button not found"
            else
                local root = LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local target = root and pickTarget(root)
                text = rushing and "steering..."
                    or target and ("ready, target: " .. target.Name)
                    or "no survivor in range with clear path"
            end
        end
        pcall(function() status:SetText("Status: " .. text) end)
    end

    box:AddButton("Test steer (no button)", function()
        if not enabled then
            Library:Notify("Turn on Auto Void Rush first")
            return
        end
        startRush()
    end)

    box:AddToggle("AutoVoidRush", {
        Text = "Auto Void Rush",
        Tooltip = "Tap Void Rush and it steers to a survivor with a clear path.",
        Default = false,

        Callback = function(Value)
            enabled = Value
            if not Value then
                stop()
                unhook()
                report()
                return
            end

            task.spawn(function()
                while enabled do
                    if playingNoli() and (not button or not button.Parent)
                        and os.clock() - lastFind > 1.5 then
                        lastFind = os.clock()
                        pcall(findButton)
                    end
                    pcall(report)
                    task.wait(0.5)
                end
            end)
        end,
    })

    box:AddDropdown("VoidRushTarget", {
        Text = "Target",
        Values = {"Nearest", "Lowest HP"},
        Default = 1,
        Callback = function(Value) mode = Value end,
    })

    box:AddSlider("VoidRushRange", {
        Text = "Max Range",
        Default = 50,
        Min = 10,
        Max = 50,
        Rounding = 0,
        Suffix = " studs",
        Callback = function(Value) range = Value end,
    })

    box:AddToggle("VoidRushChain", {
        Text = "Chain Targets",
        Default = true,
        Callback = function(Value) chain = Value end,
    })
end)()

