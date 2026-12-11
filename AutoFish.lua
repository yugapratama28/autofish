--[[
    AUTO FISH v2  (dibuat dari kode minigame mancing yang kamu kirim)

    YANG BERUBAH DI v2 (hanya bagian LEMPAR):
      - Lempar Perfect sekarang MEMBACA bar power asli milik game, lalu melepas
        klik di dekat puncaknya. Di v1 script cuma menebak pakai stopwatch, jadi
        gampang meleset kalau FPS turun.
      - Lempar ulang menahan klik sampai game siap, supaya klik tidak terlepas
        terlalu cepat (itu membuat lemparan lemah).
      - Baris Status menampilkan power saat dilepas, jadi kelihatan kalau meleset.

    CARA PAKAI:
      1. Masuk ke game, equip pancing.
      2. Copy SEMUA isi file ini -> paste di Solara -> klik Execute.
      3. Muncul jendela kecil "Auto Fish". Nyalakan toggle yang mau dites.
      4. Lemparan pertama: klik air lalu TAHAN klik-nya. Script yang melepas
         di puncak meter. Sisanya otomatis.

    CARA KERJA (singkat, dari kode game):
      - LEMPAR : saat kamu klik air, server memberi atribut "CastRequest".
                 Meter power naik-turun (0 -> 1 -> 0). Script membaca nilainya
                 dan melepas klik saat mendekati puncak (Perfect = power >= batas).
      - TARIK  : saat ikan menggigit (FishState = "fight"), script menahan/melepas
                 klik supaya bar putih mengikuti penanda ikan sampai 100%.
      - ULANG  : setelah ikan selesai, script mengklik lagi di posisi klik pertamamu.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local LocalPlayer = Players.LocalPlayer

------------------------------------------------------------
-- 0. Bersihkan script lama (supaya tidak dobel kalau Execute 2x)
------------------------------------------------------------
local env = (getgenv and getgenv()) or _G
if env.AutoFishCleanup then
    pcall(env.AutoFishCleanup)
end

local alive = true
local connections = {}
local function track(conn)
    table.insert(connections, conn)
    return conn
end

------------------------------------------------------------
-- 1. Pengaturan & angka-angka dari kode game
------------------------------------------------------------
local S = { autoCast = false, autoReel = false, autoRecast = false }
local stats = { casts = 0, perfect = 0, caught = 0, lost = 0 }

local ACCEL = 3.4         -- percepatan bar putih minigame tarik (di game: 3.4)
local LATENCY = 0.05      -- perkiraan delay input (detik)

-- batas "Perfect" dibaca dari BlockConfig game; kalau gagal pakai 0.85
local PERFECT = 0.85
pcall(function()
    local cfg = require(ReplicatedStorage:WaitForChild("BlockConfig", 3))
    if cfg and cfg.Fishing and cfg.Fishing.PerfectCast then
        PERFECT = cfg.Fishing.PerfectCast
    end
end)

------------------------------------------------------------
-- 2. UI: variabel dibuat dulu supaya bisa dipakai fungsi di bawah
------------------------------------------------------------
local ui, statusLabel, statsLabel
local toggleRefreshers = {}

local function status(text)
    if statusLabel then
        statusLabel.Text = "Status: " .. text
    end
end

local function updateStats()
    if statsLabel then
        statsLabel.Text = string.format("Perfect %d/%d | Dapat %d | Lepas %d",
            stats.perfect, stats.casts, stats.caught, stats.lost)
    end
end

local function refreshToggles()
    for _, f in ipairs(toggleRefreshers) do
        f()
    end
end

------------------------------------------------------------
-- 3. Simulasi klik mouse (VirtualInputManager, cadangan: mouse1press)
------------------------------------------------------------
local VIM
pcall(function()
    VIM = game:GetService("VirtualInputManager")
end)

local inputMode = nil
local vDown = false       -- true = script sedang menahan klik virtual
local heldPos = nil       -- posisi layar tempat klik virtual ditekan
local lastInject = 0

local function screenCenter()
    local cam = Workspace.CurrentCamera
    local vs = cam and cam.ViewportSize or Vector2.new(960, 540)
    return Vector2.new(vs.X / 2, vs.Y / 2)
end

local function sendMouse(down, pos)
    lastInject = os.clock()
    pos = pos or screenCenter()

    if inputMode ~= "EXEC" and VIM then
        local ok = pcall(function()
            VIM:SendMouseButtonEvent(pos.X, pos.Y, 0, down, game, 1)
        end)
        if ok then
            inputMode = "VIM"
            return true
        end
    end

    local fn
    if down then
        fn = mouse1press
    else
        fn = mouse1release
    end
    if fn then
        local ok = pcall(fn)
        if ok then
            inputMode = "EXEC"
            return true
        end
    end
    return false
end

local function mouseDown(pos)
    heldPos = pos or screenCenter()
    if sendMouse(true, heldPos) then
        vDown = true
        return true
    end
    return false
end

local function mouseUp()
    sendMouse(false, heldPos)
    vDown = false
end

------------------------------------------------------------
-- 4. Merekam posisi klik kamu (dipakai untuk lempar ulang)
------------------------------------------------------------
local lastClickPos = nil
local lastClickTime = 0
local recastPos = nil

track(UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
    if os.clock() - lastInject < 0.35 then return end -- abaikan klik buatan script
    lastClickPos = UserInputService:GetMouseLocation()
    lastClickTime = os.clock()
end))

------------------------------------------------------------
-- 5. AUTO LEMPAR (Perfect cast) - membaca bar power asli game
------------------------------------------------------------
local castJob = nil            -- tugas lempar yang sedang berjalan (nil = tidak ada)
local castFill = nil           -- bar putih meter lempar milik game
local avgDt = 1 / 60           -- rata-rata waktu per frame (untuk kompensasi lag)
local lastPerfectTime = 0
local failCount = 0
local awaitingCastSince = nil

-- Mencari bar putih di meter lempar game ("CastMeter" di PlayerGui).
-- Ciri-cirinya: Frame dengan AnchorPoint (0, 1). Tinggi bar (Size.Y.Scale)
-- = power saat ini, 0 sampai 1.
local function findCastFill()
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local bb = pg and pg:FindFirstChild("CastMeter")
    if not bb then return nil end
    for _, d in ipairs(bb:GetDescendants()) do
        if d:IsA("Frame") and d.AnchorPoint.X == 0 and d.AnchorPoint.Y == 1 then
            return d
        end
    end
    return nil
end

local function endCastJob(msg)
    castJob = nil
    if msg then
        status(msg)
    end
end

local function startCastJob()
    if castJob then return end
    local now = os.clock()
    -- Kalau klik sedang ditahan (olehmu atau script), meter di game sudah jalan.
    local holding = vDown or UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
    castJob = {
        start = now,
        pressed = holding,
        pressAt = now + 0.15 + math.random() * 0.2, -- jeda reaksi sebelum menekan
        pressTime = holding and now or nil,
        prev = 0,
        lastP = 0,
        sawPower = false,
        sawCharge = false,
        chargeStart = nil,
        tries = 0,
    }
    if holding then
        status("Lempar: meter jalan, menunggu puncak...")
    else
        status("Lempar: bersiap menekan klik...")
    end
end

-- Dipakai untuk lempar ulang: tekan klik di air, TAHAN sampai game memberi
-- CastRequest (lalu script melepasnya di puncak meter). Kalau 0.45 detik tidak
-- ada respons, klik dilepas dan tugas lempar akan menekan lagi sendiri.
local function doRecast(pos)
    if not mouseDown(pos) then
        status("GAGAL: executor tidak bisa simulasi klik")
        return false
    end
    local t = os.clock()
    while alive and not castJob and os.clock() - t < 0.45 do
        task.wait()
    end
    if not castJob and vDown then
        mouseUp()
    end
    return true
end

track(RunService.RenderStepped:Connect(function(dt)
    if not alive then return end
    avgDt = avgDt + (math.min(dt, 0.1) - avgDt) * 0.1

    local job = castJob
    if not job then return end
    local now = os.clock()

    if not S.autoCast then
        if vDown then mouseUp() end
        endCastJob("Auto Lempar dimatikan")
        return
    end

    if now - job.start > 12 then
        if vDown then mouseUp() end
        endCastJob("Lempar: waktu habis")
        return
    end

    -- A. Tekan klik kalau belum ada yang menahan
    if not job.pressed then
        if now < job.pressAt then return end
        if not mouseDown() then
            endCastJob("GAGAL: executor tidak bisa simulasi klik")
            return
        end
        job.pressed = true
        job.pressTime = now
        status("Lempar: menahan klik, meter naik...")
        return
    end

    -- B. Baca power asli dari meter game
    if not (castFill and castFill.Parent) then
        castFill = findCastFill()
    end

    local charging = LocalPlayer:GetAttribute("CastCharge")
    if charging then
        job.sawCharge = true
        if not job.chargeStart then
            job.chargeStart = now
        end
    end

    local p, ready
    if castFill then
        p = castFill.Size.Y.Scale
        if p > 0.001 then
            job.sawPower = true
        end
        ready = job.sawPower
    elseif job.chargeStart then
        -- cadangan: GUI meter tidak ketemu, hitung sendiri dari waktu mulai
        local x = ((now - job.chargeStart) * 1.1) % 2
        if x <= 1 then
            p = x
        else
            p = 2 - x
        end
        ready = true
    else
        p = 0
        ready = false
    end

    -- Game sudah mengakhiri lemparan sendiri (mis. kamu melepas klik duluan)
    if job.sawCharge and not charging then
        if vDown then mouseUp() end
        endCastJob(string.format("Lemparan diakhiri di luar script (power terakhir %.2f)", job.lastP))
        return
    end

    -- Sudah menekan tapi meter tidak pernah jalan: klik tidak terbaca game
    if (not job.sawPower) and (not job.sawCharge) and now - job.pressTime > 1.5 then
        if vDown then mouseUp() end
        job.tries = job.tries + 1
        if job.tries >= 3 then
            endCastJob("GAGAL: klik dari script tidak terbaca game (3x). Coba klik manual.")
            return
        end
        -- ganti metode input lalu coba lagi
        if inputMode == "EXEC" then
            inputMode = nil
        elseif mouse1press then
            inputMode = "EXEC"
        end
        job.pressed = false
        job.pressAt = now + 0.3
        status("Klik tidak terbaca, ganti metode input lalu coba lagi...")
        return
    end

    local rising = p > job.prev
    job.prev = p
    job.lastP = p
    if not ready then return end

    -- Kompensasi lag: nilai yang kita baca sudah telat sekitar 2 frame, dan
    -- pelepasan klik butuh waktu sampai terbaca game. Meter naik 1.1 per detik.
    local lead = 1.1 * (2 * avgDt + 0.02)
    local shouldRelease
    if rising then
        shouldRelease = p >= math.max(PERFECT + 0.02, math.min(0.97, 1 - lead))
    else
        -- sedang turun tapi masih aman di zona Perfect
        shouldRelease = p >= PERFECT + lead + 0.01
    end
    if not shouldRelease then return end

    -- C. Lepas klik
    mouseUp()
    castJob = nil
    local releasedAt = now
    status(string.format("Lempar: dilepas di power %.2f, menunggu hasil...", p))
    task.delay(1.2, function()
        if not alive then return end
        if LocalPlayer:GetAttribute("FishState") == "fight" then return end
        if lastPerfectTime >= releasedAt then
            status(string.format("Lempar PERFECT (power %.2f). Menunggu ikan...", p))
        else
            status(string.format("Lempar TIDAK perfect (power %.2f). Menunggu ikan...", p))
        end
    end)
end))

track(LocalPlayer:GetAttributeChangedSignal("CastRequest"):Connect(function()
    local req = LocalPlayer:GetAttribute("CastRequest")
    if typeof(req) ~= "string" then return end
    local now = os.clock()
    failCount = 0
    awaitingCastSince = nil
    stats.casts = stats.casts + 1
    updateStats()

    -- ingat posisi klik kamu (hanya kalau klik itu baru saja terjadi)
    if lastClickPos and now - lastClickTime < 2.5 then
        recastPos = lastClickPos
    end

    if S.autoCast then
        startCastJob()
    end
end))

track(LocalPlayer:GetAttributeChangedSignal("CastPerfect"):Connect(function()
    lastPerfectTime = os.clock()
    stats.perfect = stats.perfect + 1
    updateStats()
end))

------------------------------------------------------------
-- 6. AUTO TARIK IKAN (ikuti bar minigame)
------------------------------------------------------------
-- Mencari elemen GUI minigame milik game (nama aslinya hanya "Frame",
-- jadi dicari lewat ukuran dan ZIndex-nya).
local function findMinigame()
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local gui = pg and pg:FindFirstChild("FishingMinigame")
    if not gui then return nil end

    local panel
    for _, c in ipairs(gui:GetChildren()) do
        if c:IsA("Frame") then
            panel = c
            break
        end
    end
    if not panel then return nil end

    local inner
    for _, c in ipairs(panel:GetChildren()) do
        if c:IsA("Frame") then
            inner = c
            break
        end
    end
    if not inner then return nil end

    local track_, label
    for _, c in ipairs(inner:GetChildren()) do
        if c:IsA("Frame") and c.Size.Y.Offset == 34 and not track_ then
            track_ = c
        end
        if c:IsA("TextLabel") and c.Size.Y.Offset == 36 and not label then
            label = c
        end
    end
    if not track_ then return nil end

    local bar, marker
    for _, c in ipairs(track_:GetChildren()) do
        if c:IsA("Frame") then
            if c.ZIndex == 2 then
                bar = c
            elseif c.ZIndex == 4 then
                marker = c
            end
        end
    end
    if not (bar and marker) then return nil end

    return { panel = panel, label = label, bar = bar, marker = marker }
end

local refs = nil
local reelHolding = false
local lastX = nil
local vEst = 0
local warnedGui = false

local function setReelHold(want)
    if want and not reelHolding then
        if mouseDown() then
            reelHolding = true
        end
    elseif (not want) and reelHolding then
        mouseUp()
        reelHolding = false
    end
end

track(RunService.RenderStepped:Connect(function(dt)
    if not alive then return end

    local fighting = S.autoReel and LocalPlayer:GetAttribute("FishState") == "fight"
    if fighting then
        if not (refs and refs.bar.Parent and refs.marker.Parent) then
            refs = findMinigame()
        end

        if not refs then
            if not warnedGui then
                warnedGui = true
                status("GUI minigame tidak ditemukan")
            end
        elseif refs.panel.Visible then
            local txt = refs.label and refs.label.Text or ""
            if txt ~= "GOT IT!" and txt ~= "The fish got away..." then
                local x = refs.bar.Position.X.Scale        -- posisi kiri bar putih (0..1)
                local net = refs.bar.Size.X.Scale          -- lebar bar putih
                local fx = refs.marker.Position.X.Scale    -- posisi penanda ikan

                if lastX then
                    local step = math.max(dt, 1 / 240)
                    local v = (x - lastX) / step
                    v = math.max(-1.5, math.min(1.5, v))
                    vEst = vEst + (v - vEst) * 0.6

                    local center = x + net / 2
                    local target = math.max(net / 2, math.min(1 - net / 2, fx))

                    -- Kalau kita mulai mengerem sekarang, bar akan berhenti di "stop".
                    -- stop di kiri target -> tahan klik (bar ke kanan); di kanan -> lepas.
                    local stop = center + vEst * LATENCY + vEst * math.abs(vEst) / (2 * ACCEL)
                    setReelHold(stop < target)
                end
                lastX = x
                return
            end
        end
    end

    -- bukan fase tarik ikan: pastikan klik buatan dilepas
    setReelHold(false)
    lastX = nil
    vEst = 0
end))

------------------------------------------------------------
-- 7. Status ikan, hasil tangkapan, dan lempar ulang
------------------------------------------------------------
local fightSeen = false
local prevState = LocalPlayer:GetAttribute("FishState")
local lastCycleEnd = 0
local pendingRecastAt = nil
local pendingSince = 0

local function cycleEnded()
    local now = os.clock()
    if now - lastCycleEnd < 1 then return end
    lastCycleEnd = now
    pendingRecastAt = now + 2.2 + math.random() * 1.4
    pendingSince = now

    if fightSeen then
        fightSeen = false
        task.delay(0.15, function()
            local txt = refs and refs.label and refs.label.Text or ""
            if txt == "GOT IT!" then
                stats.caught = stats.caught + 1
                status("Ikan didapat!")
            elseif txt == "The fish got away..." then
                stats.lost = stats.lost + 1
                status("Ikan lepas")
            end
            updateStats()
        end)
    end
end

track(LocalPlayer:GetAttributeChangedSignal("FishState"):Connect(function()
    local st = LocalPlayer:GetAttribute("FishState")
    if st == "fight" then
        fightSeen = true
        warnedGui = false
        status("Ikan menggigit! Tarik...")
    end
    if (prevState == "fight" and st ~= "fight") or (st == nil and prevState ~= nil) then
        cycleEnded()
    end
    prevState = st
end))

task.spawn(function()
    while alive do
        task.wait(0.25)
        local now = os.clock()

        -- klik lempar ulang tidak memicu lemparan? hitung gagal
        if awaitingCastSince and now - awaitingCastSince > 4 then
            awaitingCastSince = nil
            failCount = failCount + 1
            if failCount >= 3 then
                S.autoRecast = false
                refreshToggles()
                status("Lempar ulang dimatikan (3x klik tidak memicu lemparan)")
            else
                pendingRecastAt = now + 2 + math.random() * 1.5
                pendingSince = now
            end
        end

        if pendingRecastAt and S.autoCast and S.autoRecast then
            if not recastPos then
                status("Klik air sekali dulu supaya posisi klik terekam")
                pendingRecastAt = nil
            elseif now - pendingSince > 25 then
                pendingRecastAt = nil
            elseif now >= pendingRecastAt
                and LocalPlayer:GetAttribute("FishState") == nil
                and not LocalPlayer:GetAttribute("CastCharge")
                and not castJob
                and not vDown
                and not awaitingCastSince then
                pendingRecastAt = nil
                awaitingCastSince = now
                status("Lempar ulang: klik di posisi awal...")
                task.spawn(doRecast, recastPos)
            end
        end
    end
end)

------------------------------------------------------------
-- 8. Membersihkan semuanya
------------------------------------------------------------
local function cleanup()
    alive = false
    castJob = nil
    for _, c in ipairs(connections) do
        pcall(function() c:Disconnect() end)
    end
    if reelHolding or vDown then
        pcall(mouseUp)
    end
    if ui then
        pcall(function() ui:Destroy() end)
    end
    env.AutoFishCleanup = nil
end
env.AutoFishCleanup = cleanup

------------------------------------------------------------
-- 9. Membuat UI
------------------------------------------------------------
local ON_COLOR = Color3.fromRGB(46, 160, 90)
local OFF_COLOR = Color3.fromRGB(80, 84, 96)
local FULL_HEIGHT = 270

local function corner(obj, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r)
    c.Parent = obj
end

local function buildUI()
    local parent
    pcall(function()
        if gethui then parent = gethui() end
    end)
    if not parent then
        pcall(function() parent = game:GetService("CoreGui") end)
    end

    ui = Instance.new("ScreenGui")
    ui.Name = "AutoFishUI"
    ui.ResetOnSpawn = false
    ui.DisplayOrder = 999
    ui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local okParent = false
    if parent then
        okParent = pcall(function() ui.Parent = parent end)
    end
    if not okParent then
        ui.Parent = LocalPlayer:WaitForChild("PlayerGui")
    end

    local main = Instance.new("Frame")
    main.Size = UDim2.fromOffset(270, FULL_HEIGHT)
    main.Position = UDim2.new(0, 20, 0.3, 0)
    main.BackgroundColor3 = Color3.fromRGB(28, 30, 38)
    main.BorderSizePixel = 0
    main.Parent = ui
    corner(main, 10)

    -- bar judul (bisa digeser)
    local title = Instance.new("Frame")
    title.Size = UDim2.new(1, 0, 0, 30)
    title.BackgroundColor3 = Color3.fromRGB(40, 44, 56)
    title.BorderSizePixel = 0
    title.Parent = main
    corner(title, 10)

    local titleText = Instance.new("TextLabel")
    titleText.BackgroundTransparency = 1
    titleText.Position = UDim2.fromOffset(12, 0)
    titleText.Size = UDim2.new(1, -80, 1, 0)
    titleText.Font = Enum.Font.GothamBold
    titleText.Text = "Auto Fish v2"
    titleText.TextSize = 14
    titleText.TextColor3 = Color3.new(1, 1, 1)
    titleText.TextXAlignment = Enum.TextXAlignment.Left
    titleText.Parent = title

    local body = Instance.new("Frame")
    body.BackgroundTransparency = 1
    body.Position = UDim2.fromOffset(0, 30)
    body.Size = UDim2.new(1, 0, 1, -30)
    body.Parent = main

    local function titleButton(text, xOffset, onClick)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(24, 22)
        b.Position = UDim2.new(1, xOffset, 0, 4)
        b.BackgroundColor3 = Color3.fromRGB(70, 74, 90)
        b.Font = Enum.Font.GothamBold
        b.Text = text
        b.TextSize = 14
        b.TextColor3 = Color3.new(1, 1, 1)
        b.AutoButtonColor = true
        b.Parent = title
        corner(b, 6)
        b.MouseButton1Click:Connect(onClick)
        return b
    end

    titleButton("-", -56, function()
        body.Visible = not body.Visible
        if body.Visible then
            main.Size = UDim2.fromOffset(270, FULL_HEIGHT)
        else
            main.Size = UDim2.fromOffset(270, 30)
        end
    end)
    titleButton("X", -28, function()
        cleanup()
    end)

    -- tombol toggle
    local function makeToggle(text, y, key)
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, -20, 0, 34)
        b.Position = UDim2.new(0, 10, 0, y)
        b.Font = Enum.Font.GothamBold
        b.TextSize = 14
        b.TextColor3 = Color3.new(1, 1, 1)
        b.AutoButtonColor = false
        b.Parent = body
        corner(b, 8)

        local function refresh()
            if S[key] then
                b.Text = text .. ": ON"
                b.BackgroundColor3 = ON_COLOR
            else
                b.Text = text .. ": OFF"
                b.BackgroundColor3 = OFF_COLOR
            end
        end
        table.insert(toggleRefreshers, refresh)
        refresh()

        b.MouseButton1Click:Connect(function()
            S[key] = not S[key]
            refresh()
            if key == "autoRecast" and S.autoRecast and not S.autoCast then
                status("Nyalakan Auto Lempar juga, lempar ulang butuh itu")
            end
        end)
    end

    makeToggle("Auto Lempar (Perfect)", 8, "autoCast")
    makeToggle("Auto Tarik Ikan", 48, "autoReel")
    makeToggle("Auto Lempar Ulang", 88, "autoRecast")

    statusLabel = Instance.new("TextLabel")
    statusLabel.BackgroundTransparency = 1
    statusLabel.Position = UDim2.fromOffset(12, 132)
    statusLabel.Size = UDim2.new(1, -24, 0, 48)
    statusLabel.Font = Enum.Font.Gotham
    statusLabel.TextSize = 12
    statusLabel.TextColor3 = Color3.fromRGB(210, 214, 225)
    statusLabel.TextWrapped = true
    statusLabel.TextXAlignment = Enum.TextXAlignment.Left
    statusLabel.TextYAlignment = Enum.TextYAlignment.Top
    statusLabel.Parent = body

    statsLabel = Instance.new("TextLabel")
    statsLabel.BackgroundTransparency = 1
    statsLabel.Position = UDim2.fromOffset(12, 184)
    statsLabel.Size = UDim2.new(1, -24, 0, 18)
    statsLabel.Font = Enum.Font.GothamBold
    statsLabel.TextSize = 12
    statsLabel.TextColor3 = Color3.fromRGB(150, 220, 170)
    statsLabel.TextXAlignment = Enum.TextXAlignment.Left
    statsLabel.Parent = body

    local hint = Instance.new("TextLabel")
    hint.BackgroundTransparency = 1
    hint.Position = UDim2.fromOffset(12, 204)
    hint.Size = UDim2.new(1, -24, 0, 30)
    hint.Font = Enum.Font.Gotham
    hint.TextSize = 11
    hint.TextColor3 = Color3.fromRGB(130, 134, 150)
    hint.TextWrapped = true
    hint.TextXAlignment = Enum.TextXAlignment.Left
    hint.TextYAlignment = Enum.TextYAlignment.Top
    hint.Text = "Lemparan pertama: klik air lalu tahan, script yang melepas di puncak."
    hint.Parent = body

    updateStats()
    status("Siap. Nyalakan toggle, lalu klik air dan tahan.")

    -- menggeser jendela lewat bar judul
    local dragging, dragStart, startPos = false, nil, nil
    title.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = main.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)
    track(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch) then
            local d = input.Position - dragStart
            main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
                startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
end

buildUI()
print("[AutoFish v2] siap dipakai. Batas perfect = " .. tostring(PERFECT))
