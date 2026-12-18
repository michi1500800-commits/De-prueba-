--==================================================
-- TICKET SCAN (diagnostico, no cambia nada del juego)
-- 1) Ejecutalo.  2) Abre el minijuego de los 3 regalos (I, II, III).
-- 3) Mira la consola (F9). Solo ESCUCHA y lee: no pulsa nada ni envia nada.
-- Copia todo lo que salga con el prefijo [SCAN] y mandamelo.
--==================================================

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local Words = {"gift", "ticket", "candy", "golden", "regalo", "present", "prize", "reward"}
local log = {}

local function out(...)
    local parts = table.pack(...)
    for i = 1, parts.n do parts[i] = tostring(parts[i]) end
    local line = "[SCAN] " .. table.concat(parts, " ")
    print(line)
    log[#log + 1] = line
end

local function hit(text)
    text = string.lower(tostring(text))
    for _, w in ipairs(Words) do
        if string.find(text, w, 1, true) then return true end
    end
    return false
end

local function describe(inst)
    local extra = {}
    if inst:IsA("TextLabel") or inst:IsA("TextButton") then
        extra[#extra + 1] = 'text="' .. inst.Text .. '"'
    end
    if inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
        extra[#extra + 1] = "image=" .. inst.Image
    end
    if inst:IsA("GuiObject") then
        extra[#extra + 1] = "visible=" .. tostring(inst.Visible)
    end
    for k, v in pairs(inst:GetAttributes()) do
        extra[#extra + 1] = k .. "=" .. tostring(v)
    end
    if inst:IsA("ValueBase") then
        extra[#extra + 1] = "value=" .. tostring(inst.Value)
    end
    return inst:GetFullName() .. " (" .. inst.ClassName .. ") " .. table.concat(extra, " | ")
end

-- 1) foto de la interfaz relacionada
local function dumpGui(reason)
    out("===== GUI (" .. reason .. ") =====")
    for _, d in ipairs(PlayerGui:GetDescendants()) do
        if hit(d.Name) or ((d:IsA("TextLabel") or d:IsA("TextButton")) and hit(d.Text)) then
            out(describe(d))
        end
    end
    out("===== FIN GUI =====")
end

-- 2) cambios en vivo (atributos, textos, objetos nuevos)
local watched = setmetatable({}, {__mode = "k"})

local function watch(inst)
    if watched[inst] then return end
    watched[inst] = true

    pcall(function()
        inst.AttributeChanged:Connect(function(name)
            out("attr", inst:GetFullName(), name, "=", tostring(inst:GetAttribute(name)))
        end)
    end)

    if inst:IsA("ValueBase") then
        pcall(function()
            inst.Changed:Connect(function(v)
                out("value", inst:GetFullName(), "=", tostring(v))
            end)
        end)
    end

    if inst:IsA("TextLabel") or inst:IsA("TextButton") then
        pcall(function()
            inst:GetPropertyChangedSignal("Text"):Connect(function()
                if hit(inst.Text) or hit(inst.Name) then
                    out("text", inst:GetFullName(), '="' .. inst.Text .. '"')
                end
            end)
        end)
    end
end

for _, d in ipairs(PlayerGui:GetDescendants()) do
    if hit(d.Name) or d:IsA("ValueBase") then watch(d) end
end

PlayerGui.DescendantAdded:Connect(function(d)
    if hit(d.Name) then
        out("nuevo", describe(d))
        watch(d)
    end
end)

-- 3) eventos que manda el servidor (solo escucha, no hookea nada)
local listened = 0

for _, r in ipairs(ReplicatedStorage:GetDescendants()) do
    if r:IsA("RemoteEvent") then
        listened += 1
        pcall(function()
            r.OnClientEvent:Connect(function(...)
                local args = table.pack(...)
                local text = {}
                for i = 1, math.min(args.n, 8) do
                    local v = args[i]
                    if type(v) == "table" then
                        local ok, json = pcall(function()
                            return game:GetService("HttpService"):JSONEncode(v)
                        end)
                        text[i] = ok and json or "<table>"
                    else
                        text[i] = tostring(v)
                    end
                end
                out("remote", r:GetFullName(), table.concat(text, " , "))
            end)
        end)
    end
end

out("escuchando", listened, "remotes. Abre el minijuego ahora.")
dumpGui("inicio")

task.delay(20, function() dumpGui("20 s despues") end)

-- boton para copiar todo
task.spawn(function()
    task.wait(45)
    local text = table.concat(log, "\n")
    if setclipboard then
        pcall(setclipboard, text)
        print("[SCAN] 45 s: copie el resultado al portapapeles (" .. #log .. " lineas).")
    else
        print("[SCAN] 45 s: tu executor no puede copiar; copia la consola a mano.")
    end
end)
