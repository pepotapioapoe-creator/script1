--[[
    ZVOLT MINI — TP + NOCLIP (edición celular / Delta)
    ==================================================
    Solo lo que pediste, nada más:
      • 📍 TP al toque  → actívalo y TOCA el mapa: apareces ahí
                          (en celular con el dedo, en PC con click)
      • 👥 TP a jugador → lista del server, tocas un nombre y viajas hacia él
      • 👻 Noclip       → atraviesas paredes (al apagarlo restaura las colisiones)

    HUD: botón ⚡ flotante chiquito y arrastrable + un panel mini que se abre al lado.

    COMPAT DELTA:
      • Espera a que el juego cargue y a que exista LocalPlayer (Delta inyecta
        a veces antes de tiempo y el script moría en silencio).
      • Todo el arranque va protegido: si algo falla, se muestra el error en
        pantalla en vez de morir callado.
      • Parent de la GUI con fallback (PlayerGui → CoreGui).
]]

--// Servicios base
local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService     = game:GetService("TweenService")

--// ESPERA DE CARGA (causa #1 de "no se ejecuta" en Delta)
if not game:IsLoaded() then
    pcall(function() game.Loaded:Wait() end)
end

--// ESPERA DE LOCALPLAYER (causa #2: a veces aún es nil al inyectar)
local localPlayer = Players.LocalPlayer
if not localPlayer then
    localPlayer = Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
end

--// Tema
local COLOR_BG  = Color3.fromRGB(12, 12, 18)
local COLOR_ROW = Color3.fromRGB(24, 24, 36)
local COLOR_TXT = Color3.fromRGB(240, 240, 250)
local COLOR_SUB = Color3.fromRGB(150, 150, 170)
local ACCENT    = Color3.fromRGB(0, 242, 255)
local OFF       = Color3.fromRGB(32, 32, 48)
local FONT   = Enum.Font.GothamMedium
local FONT_B = Enum.Font.GothamBold

--// Estado
local st = { tapTp = false, noclip = false }
local savedCollide = {} -- [BasePart] = CanCollide original (para restaurar al apagar noclip)
local dead = false

--// Helpers
local function myRoot() local c = localPlayer.Character return c and c:FindFirstChild("HumanoidRootPart") end
local function tween(o, i, p) pcall(function() TweenService:Create(o, i or TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), p):Play() end) end
local function corner(o, r) local c = Instance.new("UICorner") c.CornerRadius = UDim.new(0, r or 10) c.Parent = o return c end
local function stroke(o, col, t) local s = Instance.new("UIStroke") s.Color = col s.Thickness = t or 1 s.Parent = o return s end
-- compat: algunos builds viejos no traen table.clear
local function wipe(t)
    if table.clear then table.clear(t) else for k in pairs(t) do t[k] = nil end end
end

--// Parent seguro de GUIs (Delta a veces tarda en crear PlayerGui)
local function parentGui(g)
    local ok = pcall(function() g.Parent = localPlayer:WaitForChild("PlayerGui", 20) end)
    if ok and g.Parent then return true end
    local ok2 = pcall(function() g.Parent = game:GetService("CoreGui") end)
    if ok2 and g.Parent then return true end
    pcall(function() g.Parent = localPlayer end)
    return false
end

--// Anti-fugas: si se re-ejecuta, se matan los loops viejos y se limpia todo
if _G.__ZVM_NORESTORE then pcall(_G.__ZVM_NORESTORE) end
if _G.__ZVM_CONNS then
    for _, c in ipairs(_G.__ZVM_CONNS) do pcall(function() c:Disconnect() end) end
end
if _G.__ZVM_STOP then pcall(_G.__ZVM_STOP) end
_G.__ZVM_CONNS = {}
local function CONN(c) table.insert(_G.__ZVM_CONNS, c) return c end
_G.__ZVM_STOP = function() dead = true end
_G.__ZVM_NORESTORE = function()
    for p, was in pairs(savedCollide) do
        pcall(function() if p and p.Parent then p.CanCollide = was end end)
    end
    wipe(savedCollide)
end

--============================================================
--  CONSTRUCCIÓN PRINCIPAL (protegida: si falla, se ve el error)
--============================================================
local ok, err = pcall(function()

--// GUI raíz (nombre neutro + limpieza de ejecuciones anteriores)
for _, v in ipairs(localPlayer.PlayerGui:GetChildren()) do
    pcall(function() if v:GetAttribute("ZVM") then v:Destroy() end end)
end
local gui = Instance.new("ScreenGui")
gui.Name = "m" .. tostring(math.random(100000, 999999))
gui:SetAttribute("ZVM", true)
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
parentGui(gui)

--// Toast chiquito (aviso en pantalla)
local function toast(txt)
    local f = Instance.new("TextLabel")
    f.AnchorPoint = Vector2.new(0.5, 0)
    f.Position = UDim2.new(0.5, 0, 0, 40)
    f.Size = UDim2.new(0, 250, 0, 26)
    f.BackgroundColor3 = COLOR_BG
    f.Font = FONT_B f.TextSize = 12 f.TextColor3 = COLOR_TXT
    f.Text = txt
    f.Parent = gui
    corner(f, 8) stroke(f, ACCENT, 1)
    f.TextTransparency = 1 f.BackgroundTransparency = 1
    tween(f, TweenInfo.new(0.2), {TextTransparency = 0, BackgroundTransparency = 0.12})
    task.delay(1.6, function()
        tween(f, TweenInfo.new(0.25), {TextTransparency = 1, BackgroundTransparency = 1})
        task.wait(0.28) pcall(function() f:Destroy() end)
    end)
end

--// TP base: aparece 3 studs arriba del punto, sin velocidad residual
local function tpTo(pos)
    local r = myRoot()
    if not r then return end
    r.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
    r.Velocity = Vector3.zero
    r.AssemblyLinearVelocity = Vector3.zero
end

--// Arrastrable (mouse + dedo). Si el dedo casi no se mueve, cuenta como click.
local function draggable(btn, target, onClick)
    local dragging, moved = false, 0
    local ds, sp
    CONN(btn.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging = true moved = 0
            ds = i.Position sp = target.Position
        end
    end))
    CONN(UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
            local d = i.Position - ds
            moved = math.max(moved, math.abs(d.X) + math.abs(d.Y))
            target.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
        end
    end))
    CONN(UserInputService.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            if dragging and moved <= 8 and onClick then pcall(onClick) end
            dragging = false
        end
    end))
end

--// ===== BOTÓN FLOTANTE ⚡ =====
local floatBtn = Instance.new("TextButton")
floatBtn.Size = UDim2.new(0, 46, 0, 46)
floatBtn.Position = UDim2.new(0, 14, 0.38, 0)
floatBtn.BackgroundColor3 = COLOR_BG
floatBtn.BackgroundTransparency = 0.2
floatBtn.Font = FONT_B floatBtn.TextSize = 20
floatBtn.TextColor3 = ACCENT floatBtn.Text = "⚡"
floatBtn.AutoButtonColor = false
floatBtn.Parent = gui
corner(floatBtn, 999)
stroke(floatBtn, ACCENT, 1.5).Transparency = 0.35

--// ===== PANEL MINI =====
local panel = Instance.new("Frame")
panel.Size = UDim2.new(0, 216, 0, 0)
panel.AutomaticSize = Enum.AutomaticSize.Y
panel.Position = UDim2.new(0, 68, 0.38, -10)
panel.BackgroundColor3 = COLOR_BG
panel.BackgroundTransparency = 0.08
panel.Visible = false
panel.Parent = gui
corner(panel, 14)
stroke(panel, Color3.fromRGB(45, 45, 65), 1)
local pad = Instance.new("UIPadding")
pad.PaddingTop = UDim.new(0, 8) pad.PaddingBottom = UDim.new(0, 8)
pad.PaddingLeft = UDim.new(0, 8) pad.PaddingRight = UDim.new(0, 8)
pad.Parent = panel
local lay = Instance.new("UIListLayout")
lay.Padding = UDim.new(0, 6) lay.SortOrder = Enum.SortOrder.LayoutOrder lay.Parent = panel

-- Cabecera (arrastrable para mover el panel)
local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 26)
header.BackgroundTransparency = 1
header.Active = true
header.LayoutOrder = 1
header.Parent = panel
local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -34, 1, 0)
title.BackgroundTransparency = 1
title.Font = FONT_B title.TextSize = 13 title.TextColor3 = COLOR_TXT
title.TextXAlignment = Enum.TextXAlignment.Left
title.Text = "⚡ MINI TP"
title.Parent = header
local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 26, 0, 26)
closeBtn.Position = UDim2.new(1, -26, 0, 0)
closeBtn.BackgroundColor3 = COLOR_ROW
closeBtn.Font = FONT_B closeBtn.TextSize = 11
closeBtn.TextColor3 = COLOR_SUB closeBtn.Text = "✕"
closeBtn.Parent = header
corner(closeBtn, 8)
closeBtn.MouseButton1Click:Connect(function() panel.Visible = false end)

--// Toggle reutilizable
local function makeToggle(parent, order, text, onSet)
    local row = Instance.new("TextButton")
    row.Size = UDim2.new(1, 0, 0, 36)
    row.BackgroundColor3 = COLOR_ROW
    row.AutoButtonColor = false
    row.Text = ""
    row.LayoutOrder = order
    row.Parent = parent
    corner(row, 10)
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -60, 1, 0)
    lbl.Position = UDim2.new(0, 10, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Font = FONT lbl.TextSize = 13
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextColor3 = COLOR_SUB
    lbl.Text = text
    lbl.Parent = row
    local track = Instance.new("Frame")
    track.Size = UDim2.new(0, 40, 0, 22)
    track.Position = UDim2.new(1, -48, 0.5, -11)
    track.BackgroundColor3 = OFF
    track.Parent = row
    corner(track, 99)
    local knob = Instance.new("Frame")
    knob.Size = UDim2.new(0, 16, 0, 16)
    knob.Position = UDim2.new(0, 3, 0.5, -8)
    knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    knob.Parent = track
    corner(knob, 99)
    local state = false
    local function set(v, silent)
        state = v
        lbl.TextColor3 = v and COLOR_TXT or COLOR_SUB
        tween(track, TweenInfo.new(0.18), {BackgroundColor3 = v and ACCENT or OFF})
        tween(knob, TweenInfo.new(0.18, Enum.EasingStyle.Back), {
            Position = v and UDim2.new(1, -19, 0.5, -8) or UDim2.new(0, 3, 0.5, -8)
        })
        if not silent then onSet(v) end
    end
    row.MouseButton1Click:Connect(function() set(not state) end)
    return set
end

--// ===== 1) TP AL TOQUE =====
makeToggle(panel, 2, "📍 TP al toque", function(v)
    st.tapTp = v
    toast(v and "TP al toque ON — toca el mapa" or "TP al toque OFF")
end)

-- Celular: toque en el mundo (no se dispara si el toque cayó en un botón)
CONN(UserInputService.TouchTapInWorld:Connect(function(pos, processed)
    if dead or not st.tapTp or processed then return end
    local r = myRoot()
    if not r then return end
    if (pos - r.Position).Magnitude > 2048 then return end -- tap al cielo/lejos: ignorar
    tpTo(pos)
end))
-- PC: click normal mientras esté activado
CONN(UserInputService.InputBegan:Connect(function(inp, gp)
    if dead or gp or not st.tapTp then return end
    if inp.UserInputType == Enum.UserInputType.MouseButton1 then
        local hit = localPlayer:GetMouse().Hit
        local r = myRoot()
        if hit and r and (hit.Position - r.Position).Magnitude <= 2048 then
            tpTo(hit.Position)
        end
    end
end))

--// ===== 2) NOCLIP =====
local function setNoclip(v)
    st.noclip = v
    if not v then
        -- restaura las colisiones que el noclip apagó
        for p, was in pairs(savedCollide) do
            pcall(function() if p and p.Parent then p.CanCollide = was end end)
        end
        wipe(savedCollide)
        toast("Noclip OFF — colisiones restauradas")
    else
        toast("Noclip ON — atraviesa paredes")
    end
end
makeToggle(panel, 3, "👻 Noclip", setNoclip)

local noclipLast = 0
CONN(RunService.Heartbeat:Connect(function()
    if dead or not st.noclip then return end
    local now = tick()
    if now - noclipLast < 0.1 then return end -- 10 Hz, barato como en el hub grande
    noclipLast = now
    local ch = localPlayer.Character
    if not ch then return end
    for _, part in ipairs(ch:GetDescendants()) do
        if part:IsA("BasePart") and part.CanCollide then
            savedCollide[part] = true
            part.CanCollide = false
        end
    end
end))
-- al respawnear el personaje nace con colisiones nuevas: arrancamos limpio
CONN(localPlayer.CharacterAdded:Connect(function() wipe(savedCollide) end))

--// ===== 3) TP A JUGADORES =====
local listBtn = Instance.new("TextButton")
listBtn.Size = UDim2.new(1, 0, 0, 36)
listBtn.BackgroundColor3 = COLOR_ROW
listBtn.Font = FONT_B listBtn.TextSize = 13
listBtn.TextColor3 = COLOR_TXT
listBtn.Text = "👥  TP a jugador  ▸"
listBtn.AutoButtonColor = false
listBtn.LayoutOrder = 4
listBtn.Parent = panel
corner(listBtn, 10)

local list = Instance.new("ScrollingFrame")
list.Size = UDim2.new(1, 0, 0, 150)
list.BackgroundColor3 = Color3.fromRGB(16, 16, 24)
list.BorderSizePixel = 0
list.ScrollBarThickness = 3
list.ScrollBarImageColor3 = ACCENT
list.CanvasSize = UDim2.new(0, 0, 0, 0)
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.Visible = false
list.LayoutOrder = 5
list.Parent = panel
corner(list, 10)
local padL = Instance.new("UIPadding")
padL.PaddingTop = UDim.new(0, 4) padL.PaddingBottom = UDim.new(0, 4)
padL.PaddingLeft = UDim.new(0, 4) padL.PaddingRight = UDim.new(0, 4)
padL.Parent = list
local layL = Instance.new("UIListLayout")
layL.Padding = UDim.new(0, 4) layL.SortOrder = Enum.SortOrder.LayoutOrder layL.Parent = list

local listOpen = false
local rowMap = {} -- [player] = botón (para actualizar distancia sin reconstruir)

local function refreshPlayers()
    for _, c in ipairs(list:GetChildren()) do
        if c:IsA("TextButton") then c:Destroy() end
    end
    local old = list:FindFirstChild("emptyLbl")
    if old then old:Destroy() end
    wipe(rowMap)
    local mr = myRoot()
    local n = 0
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= localPlayer then
            n = n + 1
            local b = Instance.new("TextButton")
            b.Size = UDim2.new(1, 0, 0, 32)
            b.BackgroundColor3 = COLOR_ROW
            b.Font = FONT b.TextSize = 12
            b.TextColor3 = COLOR_TXT
            b.TextXAlignment = Enum.TextXAlignment.Left
            b.AutoButtonColor = false
            local tr = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
            local d = (mr and tr) and ("  ·  " .. math.floor((mr.Position - tr.Position).Magnitude) .. "m") or ""
            b.Text = "  👤 " .. p.DisplayName .. d
            b.Parent = list
            corner(b, 8)
            rowMap[p] = b
            b.MouseButton1Click:Connect(function()
                local tr2 = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
                if tr2 then
                    tpTo(tr2.Position)
                    toast("TP → " .. p.DisplayName)
                else
                    toast("Ese jugador no tiene personaje.")
                end
            end)
        end
    end
    if n == 0 then
        local empty = Instance.new("TextLabel")
        empty.Name = "emptyLbl"
        empty.Size = UDim2.new(1, 0, 0, 30)
        empty.BackgroundTransparency = 1
        empty.Font = FONT empty.TextSize = 12
        empty.TextColor3 = COLOR_SUB
        empty.Text = "Nadie más en el server"
        empty.Parent = list
    end
end

listBtn.MouseButton1Click:Connect(function()
    listOpen = not listOpen
    list.Visible = listOpen
    listBtn.Text = listOpen and "👥  TP a jugador  ▾" or "👥  TP a jugador  ▸"
    if listOpen then refreshPlayers() end
end)

CONN(Players.PlayerAdded:Connect(function()
    task.wait(0.5)
    if listOpen and not dead then refreshPlayers() end
end))
CONN(Players.PlayerRemoving:Connect(function()
    if listOpen and not dead then refreshPlayers() end
end))

-- Distancias vivas cada 2s sin reconstruir la lista (no resetea el scroll)
task.spawn(function()
    while not dead do
        task.wait(2)
        if listOpen and list.Visible then
            local mr = myRoot()
            for p, b in pairs(rowMap) do
                if b.Parent and p.Parent then
                    local tr = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
                    local d = (mr and tr) and ("  ·  " .. math.floor((mr.Position - tr.Position).Magnitude) .. "m") or ""
                    b.Text = "  👤 " .. p.DisplayName .. d
                end
            end
        end
    end
end)

--// Abrir/cerrar panel con el botón flotante (y no molestar al arrastrar)
draggable(floatBtn, floatBtn, function()
    panel.Visible = not panel.Visible
    if panel.Visible then
        local vs = gui.AbsoluteSize
        local ap = floatBtn.AbsolutePosition
        local x = math.clamp(ap.X + 54, 4, math.max(4, vs.X - 224))
        local y = math.clamp(ap.Y, 4, math.max(4, vs.Y - 200))
        panel.Position = UDim2.new(0, x, 0, y)
        if listOpen then refreshPlayers() end
    end
end)
draggable(header, panel, nil)

toast("Mini TP listo — toca ⚡")

end) -- fin pcall

--// Si algo falló, avisar en pantalla en vez de morir en silencio
if not ok then
    warn("[Mini TP] Error:", err)
    local eg = Instance.new("ScreenGui")
    eg.Name = "e" .. tostring(math.random(100000, 999999))
    eg.ResetOnSpawn = false
    eg.IgnoreGuiInset = true
    parentGui(eg)
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -24, 0, 64)
    lbl.Position = UDim2.new(0, 12, 0, 70)
    lbl.BackgroundColor3 = Color3.fromRGB(30, 10, 12)
    lbl.TextColor3 = Color3.fromRGB(255, 130, 130)
    lbl.Font = Enum.Font.Code
    lbl.TextSize = 12
    lbl.TextWrapped = true
    lbl.Text = "[Mini TP] Error: " .. tostring(err):sub(1, 220)
    lbl.Parent = eg
    corner(lbl, 8)
    task.delay(8, function() pcall(function() eg:Destroy() end) end)
end
