Analyzed v3_3_clean.lua:L1550-1790

Dump `BlockConfig.Surgery` tadi langsung membuka **4 perbedaan aturan penting** di game ini yang bikin v3.4 sebelumnya gagal di beberapa penyakit:

1. **Penyakit `fix = false` (`Nose Job`, `Broken Arm`, `Broken Leg`, `Bird Flu`):** Keempat penyakit ini **tidak punya tombol `FIX IT!`**. Di v3.4, script tetap menunggu `canFix` setelah sayatan/tulang beres sehingga macet. Sekarang script membaca tabel `BlockConfig.Surgery.Diagnoses` & `Maladies` langsung: begitu sayatan/tulang/flu selesai untuk kasus `fix = false`, langsung tutup pakai `SurgStitches` (atau selesai di `Bird Flu`).
2. **Pendarahan awal di `inc == 0` (`Serious Head Injury`, `Massive Trauma`, `Broken Arm`):** Pada `HeadInjury` & `MassiveTrauma`, pasien mulai dengan `bleed = 3` (`Quick!`) saat **`inc == 0`** (`"Stitch the bleeding first!"`). Sekarang `bleed >= 3` saat `inc == 0` langsung memakai **`SurgStitches`** dulu sebelum memotong, baru memakai `SurgClamp` kalau `bleed >= 3` terjadi setelah ada sayatan (`inc > 0`).
3. **`Bird Flu` (`flu = true, fix = false, inc = 0`):** Langsung jalankan `SurgLabKit` → `SurgAntibiotics` sampai `rate == 0` dan `temp <= 100.4` tanpa membuang `Ultrasound`/`Scalpel`.
4. **`Nose Job`, `Torn Punching Muscle`, `Gem Cuts`, `Fatty Liver`:** Karena tidak ada patah tulang (`broken`/`shattered` nil) dan diagnosis sudah langsung terlihat (`shown`), tidak membuang `Ultrasound`.

Ini **Growtopia Auto Hub v3.5** lengkap:

```lua
--[[
    GROWTOPIA AUTO HUB v3.5
    - Tab 1: Break & Place (Turbo 60Hz, Lock Arah & Posisi, Auto-skip Lock/Bedrock)
    - Tab 2: Auto Fish (Perfect Cast + Silent Instant Land)
    - Tab 3: Auto Surgery (Full 14 Penyakit + 4 Malady Support + Direct Remote)
    - Tekan RightControl untuk sembunyikan / tampilkan UI kapan saja.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local LocalPlayer = Players.LocalPlayer

------------------------------------------------------------
-- 0. Bersihkan script lama (jika Execute ulang)
------------------------------------------------------------
local env = (getgenv and getgenv()) or _G
for _, key in ipairs({ "AutoHubCleanup", "AutoBPCleanup", "AutoFishCleanup" }) do
    if env[key] then
        pcall(env[key])
    end
end

local alive = true
local connections = {}
local function track(conn)
    table.insert(connections, conn)
    return conn
end

------------------------------------------------------------
-- 1. Modul game & state bersama
------------------------------------------------------------
local GameMods = {
    PERFECT = 0.85,
    ACCEL = 3.4,
    LATENCY = 0.04,
}
pcall(function() GameMods.BlockConfig = require(ReplicatedStorage:WaitForChild("BlockConfig", 5)) end)
pcall(function() GameMods.WorldGrid = require(ReplicatedStorage:WaitForChild("WorldGrid", 5)) end)
pcall(function() GameMods.BlockAction = ReplicatedStorage:WaitForChild("BlockAction", 5) end)
pcall(function() GameMods.FishingAction = ReplicatedStorage:WaitForChild("FishingAction", 5) end)
pcall(function() GameMods.SurgeryAction = ReplicatedStorage:WaitForChild("SurgeryAction", 5) end)
pcall(function() GameMods.BackpackGet = ReplicatedStorage:WaitForChild("BackpackGet", 5) end)
pcall(function() GameMods.BackpackSync = ReplicatedStorage:WaitForChild("BackpackSync", 5) end)
pcall(function()
    if GameMods.BlockConfig and GameMods.BlockConfig.Fishing and GameMods.BlockConfig.Fishing.PerfectCast then
        GameMods.PERFECT = GameMods.BlockConfig.Fishing.PerfectCast
    end
end)

local BP = { autoBreak = false, autoPlace = false, slot = 2, width = 2, mode = "TURBO" }
local bpStats = { broken = 0, placed = 0 }

local Fish = { autoCast = false, autoReel = true, instantCatch = true, autoRecast = false }
local fishStats = { casts = 0, perfect = 0, caught = 0, lost = 0 }

local Surg = { autoSolve = false, autoClose = true, autoWrench = false, delay = 0.65 }
local surgStats = { success = 0, fail = 0, actions = 0 }

local Input = {}
local Shared = {
    bpFrontText = "-",
    keyMode = "Turbo",
    activeLayerIsBack = false,
    anchorLocked = false,
    lockedCx = nil,
    lockedCy = nil,
    lockedDir = (LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1,
    manualDir = nil,
    fishToggleRefreshers = {},
    surgToggleRefreshers = {},
}
local CleanupList = {}

------------------------------------------------------------
-- 2. Input virtual bersama (keyboard & mouse)
------------------------------------------------------------
do
    local VIM
    pcall(function()
        VIM = game:GetService("VirtualInputManager")
    end)

    Input.lastScriptMouseClock = 0
    Input.mode = nil

    function Input.sendKey(down, kc)
        if not VIM or not kc then return false end
        local ok = pcall(function()
            VIM:SendKeyEvent(down, kc, false, game)
        end)
        return ok
    end

    function Input.tapKey(kc)
        if not Input.sendKey(true, kc) then return false end
        task.wait(0.05)
        Input.sendKey(false, kc)
        return true
    end

    function Input.moveMouse(x, y)
        if VIM then
            local ok = pcall(function()
                VIM:SendMouseMoveEvent(x, y, game)
            end)
            if ok then return true end
        end
        if mousemoveabs then
            local ok = pcall(mousemoveabs, x, y)
            if ok then return true end
        end
        return false
    end

    function Input.screenCenter()
        local cam = Workspace.CurrentCamera
        local vs = cam and cam.ViewportSize or Vector2.new(960, 540)
        return Vector2.new(vs.X / 2, vs.Y / 2)
    end

    function Input.sendMouseRaw(down, x, y, preferExec)
        Input.lastScriptMouseClock = os.clock()
        if (not preferExec) and Input.mode ~= "EXEC" and VIM then
            local ok = pcall(function()
                VIM:SendMouseButtonEvent(x, y, 0, down, game, 1)
            end)
            if ok then
                if preferExec ~= nil then Input.mode = "VIM" end
                return true
            end
        end
        local fn = down and mouse1press or mouse1release
        if fn then
            local ok = pcall(fn)
            if ok then
                if preferExec ~= nil then Input.mode = "EXEC" end
                return true
            end
        end
        return false
    end

    function Input.slotKeyCode(n)
        local want = Enum.KeyCode.One.Value + (n - 1)
        for _, kc in ipairs(Enum.KeyCode:GetEnumItems()) do
            if kc.Value == want then
                return kc
            end
        end
        return nil
    end
end

------------------------------------------------------------
-- 3. Helper pembaruan UI
------------------------------------------------------------
do
    function Shared.bpStatus(text)
        if Shared.bpStatusLabel then Shared.bpStatusLabel.Text = "Status: " .. text end
    end

    function Shared.refreshBPInfo()
        if Shared.bpInfoLabel then
            local layerTxt = Shared.activeLayerIsBack and "Back" or "Front"
            local dirTxt = (Shared.lockedDir == -1) and "Kiri" or "Kanan"
            local posTxt = (Shared.lockedCx and Shared.lockedCy)
                and string.format("(%d,%d)", Shared.lockedCx + Shared.lockedDir, Shared.lockedCy)
                or "(-)"
            local modeTxt = (BP.mode == "TURBO" and "Turbo") or Shared.keyMode
            Shared.bpInfoLabel.Text = string.format("Target %s %s/%s: %s | %s",
                posTxt, layerTxt, dirTxt, Shared.bpFrontText, modeTxt)
        end
    end

    function Shared.refreshDirBtn()
        local btn = Shared.dirBtn
        if not btn then return end
        local d = Shared.manualDir or Shared.lockedDir
        local arah = (d == -1) and "Kiri (<)" or "Kanan (>)"
        if Shared.anchorLocked then
            btn.Text = arah .. " [Terkunci]"
            btn.BackgroundColor3 = Color3.fromRGB(38, 110, 74)
        elseif Shared.manualDir then
            btn.Text = arah .. " [Manual]"
            btn.BackgroundColor3 = Color3.fromRGB(46, 86, 148)
        else
            btn.Text = arah .. " [Auto]"
            btn.BackgroundColor3 = Color3.fromRGB(45, 51, 68)
        end
    end

    function Shared.updateBPStats()
        if Shared.bpStatsLabel then
            Shared.bpStatsLabel.Text = string.format("Pecah: %d   |   Taruh: %d", bpStats.broken, bpStats.placed)
        end
    end

    function Shared.fishStatus(text)
        if Shared.fishStatusLabel then Shared.fishStatusLabel.Text = "Status: " .. text end
    end

    function Shared.updateFishStats()
        if Shared.fishStatsLabel then
            Shared.fishStatsLabel.Text = string.format("Perfect: %d/%d  |  Dapat: %d  |  Lepas: %d",
                fishStats.perfect, fishStats.casts, fishStats.caught, fishStats.lost)
        end
    end

    function Shared.surgStatus(text)
        if Shared.surgStatusLabel then Shared.surgStatusLabel.Text = "Status: " .. text end
    end

    function Shared.surgInfo(text)
        if Shared.surgInfoLabel then Shared.surgInfoLabel.Text = text end
    end

    function Shared.updateSurgStats()
        if Shared.surgStatsLabel then
            Shared.surgStatsLabel.Text = string.format("Sukses: %d  |  Gagal: %d  |  Aksi: %d",
                surgStats.success, surgStats.fail, surgStats.actions)
        end
    end

    function Shared.refreshFishToggles()
        for _, fn in ipairs(Shared.fishToggleRefreshers) do fn() end
    end

    function Shared.refreshSurgToggles()
        for _, fn in ipairs(Shared.surgToggleRefreshers) do fn() end
    end

    function Shared.refreshTabBadges()
        if Shared.bpTabBadge then Shared.bpTabBadge.Visible = (BP.autoBreak or BP.autoPlace) end
        if Shared.fishTabBadge then Shared.fishTabBadge.Visible = (Fish.autoCast or Fish.autoReel or Fish.autoRecast) end
        if Shared.surgTabBadge then Shared.surgTabBadge.Visible = (Surg.autoSolve or Surg.autoWrench) end
    end
end

------------------------------------------------------------
-- 4. ENGINE A: AUTO BREAK & PLACE (v2.5)
------------------------------------------------------------
do
    local BlockConfig = GameMods.BlockConfig
    local WorldGrid = GameMods.WorldGrid
    local BlockAction = GameMods.BlockAction

    local slotItemCache = {}
    local punching = false
    local aimOffset = Vector2.new(0, 0)
    local placing, placeCell, placeStart, placePhaseStart, placeX, placeY = false, nil, 0, 0, 0, 0
    local slotChosen = false
    local clickBreaking, breakCell, breakClickX, breakClickY = false, nil, 0, 0
    local lastDirectHit, lastDirectPlace = 0, 0
    local autoStage, breakStallStart = 1, 0
    local bpPhase, lastOccs, lastAction = nil, nil, nil

    track(LocalPlayer:GetAttributeChangedSignal("HotbarSlots"):Connect(function()
        table.clear(slotItemCache)
    end))

    local function isPlayerAtAnchor()
        if not (BlockConfig and Shared.lockedCx and Shared.lockedCy) then return false end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then return false end
        local cx, cy = BlockConfig.WorldToCell(hrp.Position.X, hrp.Position.Y)
        return cx == Shared.lockedCx and cy == Shared.lockedCy
    end

    track(RunService.RenderStepped:Connect(function()
        if not alive then return end
        if Shared.anchorLocked then
            if BP.mode ~= "TURBO" and isPlayerAtAnchor() then
                if LocalPlayer:GetAttribute("Facing2DLocal") ~= Shared.lockedDir then
                    LocalPlayer:SetAttribute("Facing2DLocal", Shared.lockedDir)
                end
            end
        elseif not Shared.manualDir then
            local cur = (LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1
            if cur ~= Shared.lockedDir then
                Shared.lockedDir = cur
                Shared.refreshDirBtn()
            end
        end
    end))

    local function lockAnchorNow()
        if not BlockConfig then return false end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then return false end
        Shared.lockedCx, Shared.lockedCy = BlockConfig.WorldToCell(hrp.Position.X, hrp.Position.Y)
        Shared.lockedDir = Shared.manualDir or ((LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1)
        Shared.anchorLocked = true
        Shared.refreshDirBtn()
        Shared.refreshBPInfo()
        return true
    end

    local function unlockAnchor()
        Shared.anchorLocked = false
        Shared.lockedCx, Shared.lockedCy = nil, nil
        Shared.refreshDirBtn()
        Shared.refreshBPInfo()
    end

    local function ensurePunchTool()
        local tool = LocalPlayer:GetAttribute("HotbarTool")
        if tool == "Punch" then return true end
        Input.tapKey(Input.slotKeyCode(1))
        task.wait(0.1)
        if LocalPlayer:GetAttribute("HotbarTool") == "Wrench" then
            Input.tapKey(Input.slotKeyCode(1))
            task.wait(0.1)
        end
        return LocalPlayer:GetAttribute("HotbarTool") == "Punch"
    end

    local function ensureWrenchTool()
        local tool = LocalPlayer:GetAttribute("HotbarTool")
        if tool == "Wrench" then return true end
        Input.tapKey(Input.slotKeyCode(1))
        task.wait(0.12)
        if LocalPlayer:GetAttribute("HotbarTool") == "Punch" then
            Input.tapKey(Input.slotKeyCode(1))
            task.wait(0.12)
        end
        return LocalPlayer:GetAttribute("HotbarTool") == "Wrench"
    end

    local function ensureBlockSlot()
        if LocalPlayer:GetAttribute("HotbarTool") == "Item" and LocalPlayer:GetAttribute("HotbarItem") ~= nil then
            return true
        end
        Input.tapKey(Input.slotKeyCode(BP.slot))
        task.wait(0.12)
        return LocalPlayer:GetAttribute("HotbarTool") == "Item"
    end

    local function getPlaceItemId()
        if slotItemCache[BP.slot] then return slotItemCache[BP.slot] end
        Input.tapKey(Input.slotKeyCode(BP.slot))
        local t0 = os.clock()
        while alive and os.clock() - t0 < 0.25 do
            if LocalPlayer:GetAttribute("HotbarTool") == "Item" and LocalPlayer:GetAttribute("HotbarItem") ~= nil then
                break
            end
            task.wait(0.02)
        end
        local held = LocalPlayer:GetAttribute("HotbarItem")
        if LocalPlayer:GetAttribute("HotbarTool") == "Item" and held then
            slotItemCache[BP.slot] = held
            return held
        end
        return nil
    end

    local function punchKey()
        local name = LocalPlayer:GetAttribute("Set_punchKey")
        if typeof(name) ~= "string" then name = "F" end
        local ok, kc = pcall(function() return Enum.KeyCode[name] end)
        return (ok and kc) or Enum.KeyCode.F
    end

    local function useAttrMode(why)
        if Shared.keyMode == "ATTR" then return end
        Input.sendKey(false, punchKey())
        Shared.keyMode = "ATTR"
        Shared.refreshBPInfo()
        if punching then LocalPlayer:SetAttribute("KeyPunchHeld", true) end
        Shared.bpStatus(why)
    end

    local function punchSet(on)
        if on == punching then return end
        punching = on
        if Shared.keyMode == "ATTR" then
            LocalPlayer:SetAttribute("KeyPunchHeld", on)
            return
        end
        if not Input.sendKey(on, punchKey()) then
            useAttrMode("Tombol virtual gagal, pakai atribut KeyPunchHeld")
            LocalPlayer:SetAttribute("KeyPunchHeld", on)
            return
        end
        if on then
            task.delay(0.45, function()
                if alive and punching and Shared.keyMode == "VIM"
                    and LocalPlayer:GetAttribute("KeyPunchHeld") ~= true then
                    useAttrMode("Tombol virtual tidak terbaca, pindah ke KeyPunchHeld")
                end
            end)
        end
    end

    local function syncLayerFromHotbar()
        local id = slotItemCache[BP.slot] or LocalPlayer:GetAttribute("HotbarItem")
        if id and BlockConfig and BlockConfig.ById and BlockConfig.ById[id] then
            Shared.activeLayerIsBack = (BlockConfig.ById[id].Layer == "Back")
        end
    end

    local function hitInterval()
        local malady = tonumber(LocalPlayer:GetAttribute("MaladyPunch")) or 1
        local buff = tonumber(LocalPlayer:GetAttribute("BuffPunch")) or 1
        return math.max(0.06, 0.20 * malady * buff + 0.005)
    end

    local function isProtectedBlock(blk)
        if not blk or blk == false then return false end
        if blk == "Bedrock" then return true end
        local def = BlockConfig and BlockConfig.ById and BlockConfig.ById[blk]
        if def and def.Lock then return true end
        return false
    end

    local function frontBlock(gx, gy)
        if not WorldGrid then return nil end
        local ok, v = pcall(WorldGrid.get, gx, gy, Shared.activeLayerIsBack)
        if not ok then return nil end
        return v or false
    end

    local function frontCells()
        if not BlockConfig then return nil end
        if not Shared.anchorLocked or not Shared.lockedCx or not Shared.lockedCy then
            if not lockAnchorNow() then return nil end
        end
        local cells = {}
        for d = 1, BP.width do
            local gx = Shared.lockedCx + Shared.lockedDir * d
            if BlockConfig.InBounds(gx, Shared.lockedCy) then
                local fg = WorldGrid and WorldGrid.get(gx, Shared.lockedCy, false)
                if isProtectedBlock(fg) then break end
                table.insert(cells, { x = gx, y = Shared.lockedCy })
            end
        end
        return cells
    end

    local function cellScreenPos(gx, gy)
        local cam = Workspace.CurrentCamera
        if not (cam and BlockConfig) then return nil end
        local w = BlockConfig.CellToWorld(gx, gy)
        local v, onScreen = cam:WorldToViewportPoint(Vector3.new(w.X, w.Y, BlockConfig.PlaneZ or w.Z))
        if not onScreen then return nil end
        return Vector2.new(v.X, v.Y)
    end

    local function cellUnderMouse()
        local cam = Workspace.CurrentCamera
        if not (cam and BlockConfig) then return nil end
        local m = UserInputService:GetMouseLocation()
        local ray = cam:ViewportPointToRay(m.X, m.Y)
        if math.abs(ray.Direction.Z) < 1e-4 then return nil end
        local t = ((BlockConfig.PlaneZ or 0) - ray.Origin.Z) / ray.Direction.Z
        if t < 0 then return nil end
        local p = ray.Origin + ray.Direction * t
        return BlockConfig.WorldToCell(p.X, p.Y)
    end

    local function aimAt(gx, gy)
        for _ = 1, 3 do
            local sp = cellScreenPos(gx, gy)
            if not sp then return false, "tile depan di luar layar" end
            local target = sp + aimOffset
            if not Input.moveMouse(target.X, target.Y) then return false, "mouse virtual tidak bisa digerakkan" end
            task.wait(0.03)
            local cx, cy = cellUnderMouse()
            if cx == gx and cy == gy then return true, target end
            local actual = UserInputService:GetMouseLocation()
            local diff = target - actual
            if diff.Magnitude > 150 then return false, "kursor tidak mengikuti mouse virtual" end
            aimOffset = diff
        end
        return false, "kursor tidak mengarah ke tile depan"
    end

    local function stopPlacing()
        if placing then
            Input.sendMouseRaw(false, placeX, placeY)
            placing = false
            placeCell = nil
        end
    end

    local function stopClickBreak()
        if clickBreaking then
            Input.sendMouseRaw(false, breakClickX, breakClickY)
            clickBreaking = false
            breakCell = nil
        end
    end

    local function bpReleaseAll()
        punchSet(false)
        stopPlacing()
        stopClickBreak()
        slotChosen = false
        autoStage = 1
        breakStallStart = 0
        placePhaseStart = 0
        bpPhase = nil
        lastOccs = nil
        lastAction = nil
    end

    local function placeStepMouse(c)
        if not slotChosen then
            if ensureBlockSlot() then
                Shared.bpStatus("Slot " .. BP.slot .. " dipilih")
            else
                Shared.bpStatus("Gagal pilih slot " .. BP.slot .. ". Cek isi hotbar.")
            end
            slotChosen = true
            return
        end
        if placing and placeCell and (placeCell.x ~= c.x or placeCell.y ~= c.y) then
            stopPlacing()
            return
        end
        if not placing then
            local ok, info = aimAt(c.x, c.y)
            if not ok then
                Shared.bpStatus("Taruh: " .. tostring(info))
                task.wait(0.35)
                return
            end
            placeX, placeY = info.X, info.Y
            Input.sendMouseRaw(true, placeX, placeY)
            placing = true
            placeCell = c
            placeStart = os.clock()
            Shared.bpStatus("Menaruh blok...")
            return
        end
        if os.clock() - placeStart > 1.8 then
            stopPlacing()
            slotChosen = false
            Shared.bpStatus("Taruh timeout (cek stok blok / jarak karakter)")
            task.wait(0.25)
        end
    end

    local function clickBreakStep(c)
        if clickBreaking and breakCell and (breakCell.x ~= c.x or breakCell.y ~= c.y) then
            stopClickBreak()
            return
        end
        if not clickBreaking then
            local ok, info = aimAt(c.x, c.y)
            if not ok then
                Shared.bpStatus("Pecah (Klik): " .. tostring(info))
                task.wait(0.3)
                return
            end
            breakClickX, breakClickY = info.X, info.Y
            Input.sendMouseRaw(true, breakClickX, breakClickY)
            clickBreaking = true
            breakCell = c
            Shared.bpStatus("Memecah (Klik Slot 1): " .. Shared.bpFrontText)
        end
    end

    local function bpStep()
        syncLayerFromHotbar()
        local cells = frontCells()
        if not cells then
            Shared.bpStatus("Karakter atau modul game belum siap")
            bpReleaseAll()
            return
        end
        if #cells == 0 then
            Shared.bpStatus("Tidak ada tile bebas di depan (terhalang batas / Lock)")
            bpReleaseAll()
            return
        end

        local occs, texts, anyOcc, allOcc = {}, {}, false, true
        for i, c in ipairs(cells) do
            local blk = frontBlock(c.x, c.y)
            if blk == nil then
                Shared.bpStatus("Tile target tidak terbaca (WorldGrid)")
                bpReleaseAll()
                return
            end
            if blk ~= false then
                occs[i] = true
                anyOcc = true
                texts[i] = tostring(blk)
            else
                occs[i] = false
                allOcc = false
                texts[i] = "kosong"
            end
        end
        Shared.bpFrontText = table.concat(texts, ", ")
        Shared.refreshBPInfo()

        local brokeSomething = false
        if lastOccs then
            for i = 1, #occs do
                local before = lastOccs[i]
                if before ~= nil and before ~= occs[i] then
                    if before == true and lastAction == "break" then
                        bpStats.broken += 1
                        brokeSomething = true
                        Shared.updateBPStats()
                    elseif before == false and lastAction == "place" then
                        bpStats.placed += 1
                        Shared.updateBPStats()
                    end
                end
            end
        end
        if brokeSomething then breakStallStart = os.clock() end

        local movedAway = not isPlayerAtAnchor()
        local effectiveMode = (movedAway and "TURBO") or BP.mode

        if BP.autoBreak and not BP.autoPlace then
            bpPhase = "break"
        elseif BP.autoPlace and not BP.autoBreak then
            bpPhase = "place"
        else
            if bpPhase == nil then
                bpPhase = anyOcc and "break" or "place"
            elseif bpPhase == "break" and not anyOcc then
                bpPhase = "place"
                placePhaseStart = os.clock()
            elseif bpPhase == "place" and allOcc then
                bpPhase = "break"
                breakStallStart = os.clock()
            elseif bpPhase == "place" and anyOcc and placePhaseStart > 0
                and (os.clock() - placePhaseStart) > (effectiveMode == "TURBO" and 0.8 or 2.0) then
                bpPhase = "break"
                breakStallStart = os.clock()
            end
        end

        local now = os.clock()
        if bpPhase == "break" then
            stopPlacing()
            slotChosen = false
            placePhaseStart = 0
            if anyOcc then
                if breakStallStart == 0 then breakStallStart = now end
                local target = nil
                for i, c in ipairs(cells) do
                    if occs[i] then target = c break end
                end

                lastAction = "break"
                if effectiveMode == "TURBO" then
                    punchSet(false)
                    stopClickBreak()
                    if not BlockAction then Shared.bpStatus("BlockAction remote tidak ditemukan") return end
                    if target and (now - lastDirectHit) >= hitInterval() then
                        lastDirectHit = now
                        BlockAction:FireServer("Hit", target.x, target.y)
                        Shared.bpStatus((movedAway and "Jarak Jauh Break: " or "Turbo Break: ") .. Shared.bpFrontText)
                    end
                elseif effectiveMode == "CLICK" then
                    punchSet(false)
                    ensurePunchTool()
                    if target then clickBreakStep(target) end
                else
                    local stalled = now - breakStallStart
                    if autoStage == 1 and stalled > 2.2 then
                        autoStage = 2
                        breakStallStart = now
                        Shared.bpStatus("KeyPunch macet, coba Klik Kiri Slot 1...")
                    elseif autoStage == 2 and stalled > 2.2 then
                        autoStage = 3
                        breakStallStart = now
                        Shared.bpStatus("Klik Kiri macet, pindah ke Direct Hit...")
                    end
                    if autoStage == 3 then
                        punchSet(false)
                        stopClickBreak()
                        if target and BlockAction and (now - lastDirectHit) >= hitInterval() then
                            lastDirectHit = now
                            BlockAction:FireServer("Hit", target.x, target.y)
                            Shared.bpStatus("Memecah (Direct Hit): " .. Shared.bpFrontText)
                        end
                    elseif autoStage == 2 then
                        punchSet(false)
                        ensurePunchTool()
                        if target then clickBreakStep(target) end
                    else
                        stopClickBreak()
                        punchSet(true)
                        Shared.bpStatus("Memecah (KeyPunch): " .. Shared.bpFrontText)
                    end
                end
            else
                punchSet(false)
                stopClickBreak()
                breakStallStart = 0
                lastAction = nil
                Shared.bpStatus("Semua tile target kosong, menunggu...")
            end
        else
            punchSet(false)
            stopClickBreak()
            breakStallStart = 0
            if placePhaseStart == 0 then placePhaseStart = now end

            local target = nil
            for i = #cells, 1, -1 do
                if not occs[i] then target = cells[i] break end
            end

            if target then
                lastAction = "place"
                if effectiveMode == "TURBO" then
                    if not BlockAction then Shared.bpStatus("BlockAction remote tidak ditemukan") return end
                    local itemId = getPlaceItemId()
                    if not itemId then
                        Shared.bpStatus("Slot " .. BP.slot .. " kosong / stok blok habis")
                        task.wait(0.25)
                        return
                    end
                    local def = BlockConfig and BlockConfig.ById and BlockConfig.ById[itemId]
                    if def and def.Usable and not def.SprayHours and not def.Bait then
                        Shared.bpStatus("Item di slot " .. BP.slot .. " bukan blok")
                        task.wait(0.25)
                        return
                    end
                    if (now - lastDirectPlace) >= 0.125 then
                        lastDirectPlace = now
                        BlockAction:FireServer("Place", target.x, target.y, itemId)
                        Shared.bpStatus((movedAway and "Jarak Jauh Place: " or "Turbo Place: ") .. tostring(itemId))
                    end
                else
                    placeStepMouse(target)
                end
            else
                stopPlacing()
                lastAction = nil
                Shared.bpStatus("Semua tile target sudah terisi")
            end
        end

        lastOccs = occs
    end

    task.spawn(function()
        while alive do
            if BP.autoBreak or BP.autoPlace then
                RunService.Heartbeat:Wait()
                local ok, err = pcall(bpStep)
                if not ok then
                    bpReleaseAll()
                    Shared.bpStatus("Error: " .. tostring(err))
                    task.wait(0.5)
                end
            else
                if Shared.anchorLocked then unlockAnchor() end
                if punching or placing or clickBreaking or lastOccs ~= nil then
                    bpReleaseAll()
                    Shared.bpStatus("Dimatikan")
                end
                task.wait(0.1)
            end
        end
    end)

    Shared.ensureWrenchTool = ensureWrenchTool
    Shared.aimAt = aimAt
    function Shared.setSlot(n)
        BP.slot = math.clamp(n, 2, 9)
        slotChosen = false
        if Shared.slotLabel then Shared.slotLabel.Text = tostring(BP.slot) end
    end
    function Shared.setWidth(n)
        local maxW = 2
        if BlockConfig and type(BlockConfig.ActionRange) == "number" then
            maxW = math.clamp(BlockConfig.ActionRange, 1, 2)
        end
        BP.width = math.clamp(n, 1, maxW)
        lastOccs = nil
        if Shared.widthLabel then Shared.widthLabel.Text = BP.width .. " tile" end
    end
    function Shared.bpOnBreakToggle(on)
        if on then
            autoStage = 1
            breakStallStart = 0
            if not Shared.anchorLocked then lockAnchorNow() end
        elseif not BP.autoPlace then
            unlockAnchor()
        end
    end
    function Shared.bpOnPlaceToggle(on)
        if on then
            slotChosen = false
            placePhaseStart = 0
            if not Shared.anchorLocked then lockAnchorNow() end
        elseif not BP.autoBreak then
            unlockAnchor()
        end
    end
    function Shared.bpToggleDir()
        if Shared.anchorLocked then
            Shared.lockedDir = (Shared.lockedDir == 1) and -1 or 1
            Shared.manualDir = Shared.lockedDir
            bpReleaseAll()
        else
            if Shared.manualDir == nil then Shared.manualDir = 1
            elseif Shared.manualDir == 1 then Shared.manualDir = -1
            else Shared.manualDir = nil end
            Shared.lockedDir = Shared.manualDir or ((LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1)
        end
        Shared.refreshDirBtn()
        Shared.refreshBPInfo()
    end
    function Shared.bpReLock()
        lockAnchorNow()
        bpReleaseAll()
        Shared.bpStatus("Posisi baru dikunci di sekitar karakter")
    end
    function Shared.bpCycleMode()
        if BP.mode == "TURBO" then BP.mode = "LEGIT"
        elseif BP.mode == "LEGIT" then BP.mode = "CLICK"
        else BP.mode = "TURBO" end
        autoStage = 1
        breakStallStart = 0
        punchSet(false)
        stopPlacing()
        stopClickBreak()
    end

    table.insert(CleanupList, function()
        unlockAnchor()
        pcall(bpReleaseAll)
    end)
end

------------------------------------------------------------
-- 5. ENGINE B: AUTO FISH (v2.9 + SILENT INSTANT LAND)
------------------------------------------------------------
do
    local FishingAction = GameMods.FishingAction
    local PERFECT = GameMods.PERFECT
    local ACCEL = GameMods.ACCEL
    local LATENCY = GameMods.LATENCY

    local fishDown = false
    local fishHeldPos = nil

    local function fishMouseDown(pos)
        fishHeldPos = pos or Input.screenCenter()
        if Input.sendMouseRaw(true, fishHeldPos.X, fishHeldPos.Y, false) then
            fishDown = true
            return true
        end
        return false
    end

    local function fishMouseUp()
        local p = fishHeldPos or Input.screenCenter()
        Input.sendMouseRaw(false, p.X, p.Y, false)
        fishDown = false
    end

    local lastClickPos, lastClickTime, recastPos = nil, 0, nil
    track(UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then return end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        if os.clock() - Input.lastScriptMouseClock < 0.35 then return end
        lastClickPos = UserInputService:GetMouseLocation()
        lastClickTime = os.clock()
    end))

    local castJob, castFill = nil, nil
    local avgDt = 1 / 60
    local lastPerfectTime, failCount = 0, 0
    local awaitingCastSince = nil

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
        if msg then Shared.fishStatus(msg) end
    end

    local function startCastJob()
        if castJob then return end
        local now = os.clock()
        local holding = fishDown or UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
        local delayPress = Fish.instantCatch and 0.02 or (0.15 + math.random() * 0.2)
        castJob = {
            start = now,
            pressed = holding,
            pressAt = now + delayPress,
            pressTime = holding and now or nil,
            prev = 0,
            lastP = 0,
            sawPower = false,
            sawCharge = false,
            chargeStart = nil,
            tries = 0,
        }
        Shared.fishStatus(holding and "Lempar: meter jalan, menunggu puncak..." or "Lempar: bersiap menekan klik...")
    end

    local function doRecast(pos)
        if not fishMouseDown(pos) then
            Shared.fishStatus("GAGAL: executor tidak bisa simulasi klik")
            return false
        end
        local t = os.clock()
        while alive and not castJob and os.clock() - t < 0.45 do
            task.wait()
        end
        if not castJob and fishDown then
            fishMouseUp()
        end
        return true
    end

    track(RunService.RenderStepped:Connect(function(dt)
        if not alive then return end
        avgDt = avgDt + (math.min(dt, 0.1) - avgDt) * 0.1

        local job = castJob
        if not job then return end
        local now = os.clock()

        if not Fish.autoCast then
            if fishDown then fishMouseUp() end
            endCastJob("Auto Lempar dimatikan")
            return
        end

        if now - job.start > 12 then
            if fishDown then fishMouseUp() end
            endCastJob("Lempar: waktu habis")
            return
        end

        if not job.pressed then
            if now < job.pressAt then return end
            if not fishMouseDown() then
                endCastJob("GAGAL: executor tidak bisa simulasi klik")
                return
            end
            job.pressed = true
            job.pressTime = now
            Shared.fishStatus("Lempar: menahan klik, meter naik...")
            return
        end

        if not (castFill and castFill.Parent) then
            castFill = findCastFill()
        end

        local charging = LocalPlayer:GetAttribute("CastCharge")
        if charging then
            job.sawCharge = true
            if not job.chargeStart then job.chargeStart = now end
        end

        local p, ready
        if castFill then
            p = castFill.Size.Y.Scale
            if p > 0.001 then job.sawPower = true end
            ready = job.sawPower
        elseif job.chargeStart then
            local x = ((now - job.chargeStart) * 1.1) % 2
            p = (x <= 1) and x or (2 - x)
            ready = true
        else
            p, ready = 0, false
        end

        if job.sawCharge and not charging then
            if fishDown then fishMouseUp() end
            endCastJob(string.format("Lemparan selesai di luar script (power %.2f)", job.lastP))
            return
        end

        if (not job.sawPower) and (not job.sawCharge) and now - job.pressTime > 1.5 then
            if fishDown then fishMouseUp() end
            job.tries += 1
            if job.tries >= 3 then
                endCastJob("GAGAL: klik dari script tidak terbaca game (3x)")
                return
            end
            if Input.mode == "EXEC" then
                Input.mode = nil
            elseif mouse1press then
                Input.mode = "EXEC"
            end
            job.pressed = false
            job.pressAt = now + 0.3
            Shared.fishStatus("Klik tidak terbaca, ganti metode input...")
            return
        end

        local rising = p > job.prev
        job.prev = p
        job.lastP = p
        if not ready then return end

        local lead = 1.1 * (2 * avgDt + 0.02)
        local shouldRelease
        if rising then
            shouldRelease = p >= math.max(PERFECT + 0.02, math.min(0.97, 1 - lead))
        else
            shouldRelease = p >= PERFECT + lead + 0.01
        end
        if not shouldRelease then return end

        fishMouseUp()
        castJob = nil
        local releasedAt = now
        Shared.fishStatus(string.format("Lempar: dilepas di power %.2f, menunggu...", p))
        task.delay(1.2, function()
            if not alive then return end
            if LocalPlayer:GetAttribute("FishState") == "fight" then return end
            if lastPerfectTime >= releasedAt then
                Shared.fishStatus(string.format("Lempar PERFECT (%.2f). Menunggu ikan...", p))
            else
                Shared.fishStatus(string.format("Lempar biasa (%.2f). Menunggu ikan...", p))
            end
        end)
    end))

    track(LocalPlayer:GetAttributeChangedSignal("CastRequest"):Connect(function()
        local req = LocalPlayer:GetAttribute("CastRequest")
        if typeof(req) ~= "string" then return end
        local now = os.clock()
        failCount = 0
        awaitingCastSince = nil
        fishStats.casts += 1
        Shared.updateFishStats()

        if lastClickPos and now - lastClickTime < 2.5 then
            recastPos = lastClickPos
        end
        if Fish.autoCast then
            startCastJob()
        end
    end))

    track(LocalPlayer:GetAttributeChangedSignal("CastPerfect"):Connect(function()
        lastPerfectTime = os.clock()
        fishStats.perfect += 1
        Shared.updateFishStats()
    end))

    local function findMinigame()
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local gui = pg and pg:FindFirstChild("FishingMinigame")
        if not gui then return nil end

        local panel
        for _, c in ipairs(gui:GetChildren()) do
            if c:IsA("Frame") then panel = c break end
        end
        if not panel then return nil end

        local inner
        for _, c in ipairs(panel:GetChildren()) do
            if c:IsA("Frame") then inner = c break end
        end
        if not inner then return nil end

        local track_, label, progFill
        for _, c in ipairs(inner:GetChildren()) do
            if c:IsA("Frame") and c.Size.Y.Offset == 34 and not track_ then
                track_ = c
            elseif c:IsA("Frame") and c.Size.Y.Offset == 6 and not progFill then
                for _, sub in ipairs(c:GetChildren()) do
                    if sub:IsA("Frame") and sub.Size.Y.Scale == 1 then
                        progFill = sub
                        break
                    end
                end
            elseif c:IsA("TextLabel") and c.Size.Y.Offset == 36 and not label then
                label = c
            end
        end
        if not track_ then return nil end

        local bar, marker
        for _, c in ipairs(track_:GetChildren()) do
            if c:IsA("Frame") then
                if c.ZIndex == 2 then bar = c
                elseif c.ZIndex == 4 then marker = c end
            end
        end
        if not (bar and marker) then return nil end
        return { gui = gui, panel = panel, label = label, bar = bar, marker = marker, progFill = progFill }
    end

    local refs, reelHolding, lastX, vEst, warnedGui = nil, false, nil, 0, false
    local fightStartClock = 0
    local instantLandedThisFight = false
    local lastInstantLandAttempt = 0
    local lastProgScale = 0.3
    local suppressMinigameUntil = 0

    local function setReelHold(want)
        if want and not reelHolding then
            if fishMouseDown() then reelHolding = true end
        elseif (not want) and reelHolding then
            fishMouseUp()
            reelHolding = false
        end
    end

    track(RunService.RenderStepped:Connect(function(dt)
        if not alive then return end
        local now = os.clock()
        local isFight = LocalPlayer:GetAttribute("FishState") == "fight"

        if Fish.instantCatch and (isFight or now < suppressMinigameUntil) then
            local pg = LocalPlayer:FindFirstChild("PlayerGui")
            if pg then
                local mg = pg:FindFirstChild("FishingMinigame")
                if mg then
                    if mg.Enabled then mg.Enabled = false end
                    local loseSfx = mg:FindFirstChild("Lose")
                    if loseSfx and loseSfx:IsA("Sound") and loseSfx.IsPlaying then
                        loseSfx:Stop()
                    end
                    if refs and refs.label and refs.label.Text == "The fish got away..." then
                        refs.label.Text = ""
                    end
                end
                local hb = pg:FindFirstChild("BlockHotbar")
                if hb and not hb.Enabled then hb.Enabled = true end
            end
        end

        if isFight and Fish.instantCatch and FishingAction then
            if fightStartClock > 0 and (now - fightStartClock) >= 0.40 and (now - lastInstantLandAttempt) >= 0.15 then
                lastInstantLandAttempt = now
                instantLandedThisFight = true
                FishingAction:FireServer("Land")
            end
        end

        local fighting = (Fish.autoReel or Fish.instantCatch) and isFight
        if fighting then
            if not (refs and refs.bar.Parent and refs.marker.Parent) then
                refs = findMinigame()
            end
            if refs and refs.panel.Visible then
                if refs.progFill then
                    lastProgScale = refs.progFill.Size.X.Scale
                end
                local txt = refs.label and refs.label.Text or ""
                if txt ~= "GOT IT!" and txt ~= "The fish got away..." then
                    local x = refs.bar.Position.X.Scale
                    local net = refs.bar.Size.X.Scale
                    local fx = refs.marker.Position.X.Scale
                    if lastX then
                        local step = math.max(dt, 1 / 240)
                        local v = math.clamp((x - lastX) / step, -1.5, 1.5)
                        vEst = vEst + (v - vEst) * 0.6
                        local center = x + net / 2
                        local target = math.clamp(fx, net / 2, 1 - net / 2)
                        local stop = center + vEst * LATENCY + vEst * math.abs(vEst) / (2 * ACCEL)
                        setReelHold(stop < target)
                    end
                    lastX = x
                    return
                end
            elseif not refs and not warnedGui then
                warnedGui = true
            end
        end
        setReelHold(false)
        lastX = nil
        vEst = 0
    end))

    local fightSeen = false
    local prevState = LocalPlayer:GetAttribute("FishState")
    local lastCycleEnd, pendingRecastAt, pendingSince = 0, nil, 0

    local function cycleEnded()
        local now = os.clock()
        if now - lastCycleEnd < 0.35 then return end
        lastCycleEnd = now
        if Fish.instantCatch then suppressMinigameUntil = now + 1.2 end

        local recastDelay = Fish.instantCatch and 0.05 or (2.2 + math.random() * 1.4)
        pendingRecastAt = now + recastDelay
        pendingSince = now

        if fightSeen then
            local didInstant = instantLandedThisFight
            local finalProg = lastProgScale
            fightSeen = false
            instantLandedThisFight = false
            fightStartClock = 0
            task.delay(0.12, function()
                local txt = refs and refs.label and refs.label.Text or ""
                if txt == "GOT IT!" then
                    fishStats.caught += 1
                    Shared.fishStatus("Ikan didapat!")
                elseif didInstant and finalProg > 0.05 then
                    fishStats.caught += 1
                    Shared.fishStatus("Instant Catch! Ikan didapat!")
                elseif txt == "The fish got away..." or finalProg <= 0.05 then
                    fishStats.lost += 1
                    Shared.fishStatus("Ikan lepas")
                end
                Shared.updateFishStats()
            end)
        end
    end

    track(LocalPlayer:GetAttributeChangedSignal("FishState"):Connect(function()
        local st = LocalPlayer:GetAttribute("FishState")
        if st == "fight" then
            fightSeen = true
            warnedGui = false
            instantLandedThisFight = false
            lastProgScale = 0.3
            fightStartClock = os.clock()
            lastInstantLandAttempt = 0
            Shared.fishStatus(Fish.instantCatch and "Ikan nyangkut! Silent Instant Catch..." or "Ikan menggigit! Menarik...")
        end
        if (prevState == "fight" and st ~= "fight") or (st == nil and prevState ~= nil) then
            cycleEnded()
        end
        prevState = st
    end))

    task.spawn(function()
        while alive do
            task.wait(0.03)
            local now = os.clock()

            if awaitingCastSince and now - awaitingCastSince > 4 then
                awaitingCastSince = nil
                failCount += 1
                if failCount >= 3 then
                    Fish.autoRecast = false
                    Shared.refreshFishToggles()
                    Shared.refreshTabBadges()
                    Shared.fishStatus("Lempar ulang dimatikan (3x gagal)")
                else
                    pendingRecastAt = now + (Fish.instantCatch and 0.5 or (2 + math.random() * 1.5))
                    pendingSince = now
                end
            end

            if pendingRecastAt and Fish.autoCast and Fish.autoRecast then
                if not recastPos then
                    Shared.fishStatus("Klik air sekali dulu agar posisi terekam")
                    pendingRecastAt = nil
                elseif now - pendingSince > 25 then
                    pendingRecastAt = nil
                elseif now >= pendingRecastAt
                    and LocalPlayer:GetAttribute("FishState") == nil
                    and not LocalPlayer:GetAttribute("CastCharge")
                    and not castJob
                    and not fishDown
                    and not awaitingCastSince then
                    pendingRecastAt = nil
                    awaitingCastSince = now
                    Shared.fishStatus("Lempar ulang: klik posisi awal...")
                    task.spawn(doRecast, recastPos)
                end
            end
        end
    end)

    table.insert(CleanupList, function()
        castJob = nil
        if reelHolding or fishDown then
            pcall(fishMouseUp)
        end
    end)
end

------------------------------------------------------------
-- 6. ENGINE C: AUTO SURGERY v3.5 (Full 14 Diagnoses + 4 Maladies)
------------------------------------------------------------
do
    local BlockConfig = GameMods.BlockConfig
    local WorldGrid = GameMods.WorldGrid
    local SurgeryAction = GameMods.SurgeryAction
    local BackpackGet = GameMods.BackpackGet
    local BackpackSync = GameMods.BackpackSync

    local DiagByName = {}
    if BlockConfig and BlockConfig.Surgery then
        for _, tblName in ipairs({ "Diagnoses", "Maladies" }) do
            local list = BlockConfig.Surgery[tblName]
            if typeof(list) == "table" then
                for _, def in pairs(list) do
                    if typeof(def) == "table" and def.Name then
                        DiagByName[def.Name] = def
                    end
                end
            end
        end
    end

    local surgBackpack = {}
    local surgSessionOpen = false
    local surgGx, surgGy, surgUid = nil, nil, nil
    local surgState = nil
    local labKitDone = false
    local forceToolNext = nil
    local countedResultForOpen = false
    local lastSurgActionAt = 0
    local lastSurgOpenedAt = 0
    local surgFailStreak = 0
    local lastWrenchAttempt = 0

    local function refreshSurgBackpack()
        if not BackpackGet then return end
        local ok, data = pcall(function() return BackpackGet:InvokeServer() end)
        if ok and typeof(data) == "table" then
            surgBackpack = data
        end
    end

    task.spawn(refreshSurgBackpack)
    if BackpackSync then
        track(BackpackSync.OnClientEvent:Connect(function(data)
            if typeof(data) == "table" then
                surgBackpack = data
            end
        end))
    end

    local function hideGameSurgeryUI()
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local sg = pg and pg:FindFirstChild("SurgeryUI")
        if sg and sg.Enabled then
            sg.Enabled = false
        end
    end

    local function readSurgeryUISnapshot(ignoreEnabled)
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local sg = pg and pg:FindFirstChild("SurgeryUI")
        if not sg then return nil end
        if not ignoreEnabled and not sg.Enabled then return nil end

        local mainPanel
        for _, ch in ipairs(sg:GetChildren()) do
            if ch:IsA("Frame") and ch.Size == UDim2.fromOffset(880, 540) then
                mainPanel = ch
                break
            end
        end
        if not mainPanel then return nil end

        local leftCard, toolsCard, logLabel, skillText
        for _, ch in ipairs(mainPanel:GetChildren()) do
            if ch:IsA("Frame") then
                if ch.Size == UDim2.fromOffset(372, 392) then
                    leftCard = ch
                elseif ch.Size == UDim2.fromOffset(476, 392) then
                    toolsCard = ch
                elseif ch.Size == UDim2.new(1, 0, 0, 60) then
                    for _, d in ipairs(ch:GetDescendants()) do
                        if d:IsA("TextLabel") and d.TextXAlignment == Enum.TextXAlignment.Right and d.Text:find("/", 1, true) then
                            skillText = d.Text
                        end
                    end
                elseif ch.Size == UDim2.new(1, -168, 0, 50) then
                    for _, sub in ipairs(ch:GetChildren()) do
                        if sub:IsA("TextLabel") then logLabel = sub break end
                    end
                end
            end
        end
        if not (leftCard and toolsCard) then return nil end

        local diagText, pulseText = "", ""
        local badges = {}
        for _, ch in ipairs(leftCard:GetChildren()) do
            if ch:IsA("TextLabel") and ch.Position == UDim2.fromOffset(102, 30) then
                diagText = ch.Text
            elseif ch:IsA("Frame") and ch.Size == UDim2.fromOffset(348, 60) then
                for _, sub in ipairs(ch:GetChildren()) do
                    if sub:IsA("TextLabel") and sub.Position == UDim2.new(1, -104, 0, 30) then
                        pulseText = sub.Text
                        break
                    end
                end
            elseif ch:IsA("Frame") and ch.Size == UDim2.fromOffset(348, 156) then
                for _, cell in ipairs(ch:GetChildren()) do
                    if cell:IsA("Frame") then
                        local keyName, valName
                        for _, lbl in ipairs(cell:GetChildren()) do
                            if lbl:IsA("TextLabel") then
                                if lbl.Position == UDim2.fromOffset(8, 2) then
                                    keyName = lbl.Text
                                elseif lbl.Position == UDim2.fromOffset(6, 14) then
                                    valName = lbl.Text
                                end
                            end
                        end
                        if keyName and valName then
                            badges[keyName] = valName
                        end
                    end
                end
            end
        end

        local fixBtn
        for _, ch in ipairs(toolsCard:GetChildren()) do
            if ch:IsA("TextButton") and ch.Size == UDim2.fromOffset(448, 40) then
                fixBtn = ch
                break
            end
        end

        return {
            sg = sg,
            diag = diagText,
            skill = tonumber(string.match(skillText or "", "^(%d+)")) or 0,
            pulse = pulseText,
            badges = badges,
            log = logLabel and logLabel.Text or "",
            canFix = fixBtn and fixBtn.Visible and fixBtn.Active or false,
        }
    end

    local function uiSnapshotToState(snap)
        local b = snap.badges
        local statusTxt = b.STATUS or ""
        if statusTxt == "..." or statusTxt == "" then return nil end

        local comaLimit = (BlockConfig and BlockConfig.Surgery and BlockConfig.Surgery.ComaTurns) or 18
        local heartVal = nil
        local sleepVal, comingVal = 0, 0
        if statusTxt:find("HEART STOPPED", 1, true) or snap.pulse == "FLATLINE!" then
            heartVal = tonumber(string.match(statusTxt, "%((%d+)%)")) or 1
        elseif statusTxt == "Near coma" then
            sleepVal = comaLimit - 3
        elseif statusTxt:sub(1, 6) == "Asleep" then
            sleepVal = tonumber(string.match(statusTxt, "%((%d+)%)")) or 1
        elseif statusTxt == "Coming to" then
            comingVal = 1
        end

        local bloodVal = 85
        if snap.pulse == "FLATLINE!" then bloodVal = 0
        elseif snap.pulse == "Very weak" then bloodVal = 15
        elseif snap.pulse == "Weak" then bloodVal = 35
        elseif snap.pulse == "Steady" then bloodVal = 60 end

        local rateMap = { ["None"] = 0, ["Slowly rising"] = 1, ["Climbing"] = 2, ["Climbing fast"] = 3 }
        local dirtMap = { ["Clean"] = 0, ["Not sanitized"] = 1, ["Unclean"] = 2, ["Unsanitary"] = 3 }
        local visMap = { ["Clear"] = 0, ["Hard to see"] = 1 }
        local bleedMap = { ["None"] = 0, ["Slow"] = 1, ["Bleeding"] = 2, ["Quick!"] = 3 }

        local incTxt = b.INCISIONS or "0"
        local incVal = tonumber(string.match(incTxt, "^(%d+)")) or 0
        local needIncVal = tonumber(string.match(incTxt, "/%s*(%d+)"))

        local bonesTxt = b.BONES or ""
        local isUltra = (bonesTxt ~= "Use Ultrasound")
        local brokenVal, shatteredVal = nil, nil
        if isUltra then
            brokenVal = tonumber(string.match(bonesTxt, "(%d+)%s*broken")) or 0
            shatteredVal = tonumber(string.match(bonesTxt, "(%d+)%s*shattered")) or 0
        end

        local fixedVal = string.find(string.lower(snap.log or ""), "now close up", 1, true) ~= nil

        return {
            active = true,
            fixed = fixedVal,
            lab = false,
            ultra = isUltra,
            canFix = snap.canFix,
            diag = snap.diag,
            log = snap.log,
            skill = snap.skill,
            heart = heartVal,
            blood = bloodVal,
            sleep = sleepVal,
            coming = comingVal,
            temp = tonumber(string.match(b.TEMPERATURE or "", "([%d%.]+)")) or 98.6,
            rate = rateMap[b.FEVER or "None"] or 0,
            dirt = dirtMap[b["OPERATION SITE"] or "Clean"] or 0,
            vis = visMap[b.VISIBILITY or "Clear"] or 2,
            bleed = bleedMap[b.BLEEDING or "None"] or 0,
            inc = incVal,
            needInc = needIncVal,
            broken = brokenVal,
            shattered = shatteredVal,
        }
    end

    track(LocalPlayer:GetAttributeChangedSignal("SurgeryRequest"):Connect(function()
        local req = LocalPlayer:GetAttribute("SurgeryRequest")
        if typeof(req) ~= "string" then return end
        local gxS, gyS = string.match(req, "^(%-?%d+),(%-?%d+),")
        local gx, gy = tonumber(gxS), tonumber(gyS)
        if not gx or not gy then return end
        local uid = tonumber(string.match(req, ",u(%d+)$"))

        surgGx, surgGy, surgUid = gx, gy, uid
        surgSessionOpen = true
        surgState = nil
        labKitDone = false
        forceToolNext = nil
        countedResultForOpen = false
        surgFailStreak = 0
        lastSurgOpenedAt = os.clock()
        lastSurgActionAt = os.clock()
        task.spawn(refreshSurgBackpack)

        if Surg.autoSolve then
            task.defer(hideGameSurgeryUI)
        end
    end))

    local function formatSurgInfo(st)
        if not st then return "Pasien: -" end
        local sleepTxt = st.heart and "FLAT!" or ((st.sleep or 0) > 0 and ("Slp:" .. st.sleep) or ((st.coming or 0) > 0 and "Com" or "Awk"))
        local phaseTxt = st.fixed and "FIXD" or ((st.ultra == false or st.broken == nil) and "B:?" or string.format("B:%d/%d", st.broken or 0, st.shattered or 0))
        return string.format("%s | %s | T:%.0f | V:%d | Inc:%d%s | %s | Sk:%d",
            st.diag ~= "" and st.diag or "Pasien",
            sleepTxt,
            st.temp or 98.6,
            st.vis or 0,
            st.inc or 0,
            st.needInc and ("/" .. st.needInc) or "",
            phaseTxt,
            math.floor(tonumber(st.skill) or 0)
        )
    end

    local function stopForMissingTool(toolId, fallbackMsg)
        refreshSurgBackpack()
        if (surgBackpack[toolId] or 0) > 0 then
            return false
        end
        local name = (BlockConfig and BlockConfig.ById and BlockConfig.ById[toolId] and BlockConfig.ById[toolId].Name) or toolId
        Surg.autoSolve = false
        Surg.autoWrench = false
        surgSessionOpen = false
        Shared.refreshSurgToggles()
        Shared.refreshTabBadges()
        Shared.surgStatus("STOK HABIS: " .. name .. " (x0)! Isi tas lalu nyalakan lagi.")
        return true
    end

    local function chooseSurgeryToolFromState(st)
        if not st or st.result ~= nil or st.active == false then return nil, nil, nil end

        local function has(id)
            return (surgBackpack[id] or 0) > 0
        end

        if forceToolNext then
            local forced = forceToolNext
            forceToolNext = nil
            if has(forced) then
                return "TOOL", forced, "Dipaksa server -> " .. forced
            end
            return nil, forced, "Butuh " .. forced .. " (habis)!"
        end

        if st.lab ~= nil then
            labKitDone = (st.lab == true)
        elseif st.log and string.find(string.lower(st.log), "lab", 1, true) then
            labKitDone = false
        end

        local comaLimit = (BlockConfig and BlockConfig.Surgery and BlockConfig.Surgery.ComaTurns) or 18
        local sleep = st.sleep or 0
        local nearComa = sleep > (comaLimit - 4)
        local safeToAnesth = sleep <= (comaLimit - 10)
        local isAsleep = sleep > 0
        local needResleepForCut = (sleep <= 1) and safeToAnesth

        local blood = st.blood or 100
        local temp = st.temp or 98.6
        local rate = st.rate or 0
        local dirt = st.dirt or 0
        local vis = st.vis or 0
        local bleed = st.bleed or 0
        local inc = st.inc or 0
        local needInc = st.needInc
        local broken = st.broken or 0
        local shattered = st.shattered or 0
        local diagDef = st.diag and DiagByName[st.diag] or nil
        local hasUltrasound = (st.ultra == true) or (st.broken ~= nil)
        local needsUltrasound = not hasUltrasound
        if diagDef and not diagDef.broken and not diagDef.shattered then
            needsUltrasound = false
        end
        local needsFix = true
        if diagDef and diagDef.fix == false then
            needsFix = false
        end
        local isFlu = (diagDef and diagDef.flu == true) or (st.diag == "Bird Flu")
        local isFixed = (st.fixed == true)
        local canFix = (st.canFix == true)

        -- 1. DARURAT: Jantung berhenti!
        if st.heart ~= nil then
            if has("SurgDefib") then return "TOOL", "SurgDefib", "Jantung berhenti -> Defibrillator" end
            return nil, "SurgDefib", "Butuh Surgical Defibrillator (habis)!"
        end

        -- 2. DARURAT: Pulse sangat lemah (Very weak)
        if blood <= 25 and has("SurgTransfusion") then
            return "TOOL", "SurgTransfusion", "Pulse Very weak -> Transfusion"
        end

        -- 3. Pandangan tertutup total (Can't see!) -> Sponge
        if vis >= 2 then
            if has("SurgSponge") then
                return "TOOL", "SurgSponge", "Darah menutupi pandangan -> Sponge"
            end
            return nil, "SurgSponge", "Butuh Surgical Sponge (habis)!"
        end

        -- 4. Pendarahan parah (Quick!)
        --    Untuk HeadInjury & MassiveTrauma di awal (inc == 0), wajib jahit pendarahannya dulu!
        if bleed >= 3 then
            if isFixed or inc == 0 then
                if has("SurgStitches") then
                    return "TOOL", "SurgStitches", "Jahit pendarahan -> Stitches"
                end
                return nil, "SurgStitches", "Butuh Surgical Stitches (habis)!"
            else
                if has("SurgClamp") then
                    return "TOOL", "SurgClamp", "Pendarahan Quick! -> Clamp"
                elseif blood <= 50 and has("SurgTransfusion") then
                    return "TOOL", "SurgTransfusion", "Darah kritis -> Transfusion"
                end
            end
        end

        -- 5. Pulse lemah (Weak) saat berdarah atau HeadInjury
        if blood <= 50 and (bleed >= 2 or (diagDef and diagDef.Id == "HeadInjury")) and has("SurgTransfusion") then
            return "TOOL", "SurgTransfusion", "Pulse Weak -> Transfusion"
        end

        -- 6. Khusus Bird Flu (flu = true, fix = false, inc = 0): Lab Kit -> Antibiotics sampai sembuh
        if isFlu then
            if not labKitDone then
                if has("SurgLabKit") then return "TOOL", "SurgLabKit", "Bird Flu -> Lab Kit" end
                return nil, "SurgLabKit", "Butuh Surgical Lab Kit (habis)!"
            end
            if rate > 0 or temp > 100.4 then
                if has("SurgAntibiotics") then return "TOOL", "SurgAntibiotics", "Bird Flu -> Antibiotics" end
                return nil, "SurgAntibiotics", "Butuh Surgical Antibiotics (habis)!"
            end
            return nil, nil, "Menunggu Bird Flu selesai..."
        end

        -- 7. Demam berbahaya saja: Climbing/Climbing fast (rate >= 2) ATAU suhu >= 104.5 F
        if rate >= 2 or temp >= 104.5 then
            if not labKitDone and has("SurgLabKit") then
                return "TOOL", "SurgLabKit", "Demam tinggi -> Lab Kit"
            elseif has("SurgAntibiotics") then
                return "TOOL", "SurgAntibiotics", "Turunkan demam -> Antibiotics"
            end
        end

        -- 8. SUDAH FIXED (atau kasus fix = false seperti NoseJob / BrokenArm / BrokenLeg yang prosedur intinya selesai):
        --    Tutup semua sayatan / sisa pendarahan pakai Stitches!
        local readyToClose = isFixed or (
            needsFix == false
            and not needsUltrasound
            and broken == 0
            and shattered == 0
            and (needInc == nil or inc >= needInc)
        )
        if readyToClose then
            if inc > 0 or bleed > 0 then
                if has("SurgStitches") then
                    return "TOOL", "SurgStitches", "Menutup pasien (" .. inc .. " inc) -> Stitches"
                end
                return nil, "SurgStitches", "Butuh Surgical Stitches (habis)!"
            end
            if dirt >= 3 and has("SurgAntiseptic") then
                return "TOOL", "SurgAntiseptic", "Bersihkan akhir -> Antiseptic"
            end
            if vis >= 2 and has("SurgSponge") then
                return "TOOL", "SurgSponge", "Sponge akhir"
            end
            return nil, nil, "Menunggu operasi selesai..."
        end

        -- 9. Cek Ultrasound jika penyakit belum diketahui atau punya tulang patah/hancur
        if needsUltrasound then
            if has("SurgUltrasound") then return "TOOL", "SurgUltrasound", "Cek dalam -> Ultrasound" end
            return nil, "SurgUltrasound", "Butuh Surgical Ultrasound (habis)!"
        end

        -- 10. Antiseptic seperlunya saja: hanya saat Unsanitary (dirt >= 3)
        if dirt >= 3 and has("SurgAntiseptic") then
            return "TOOL", "SurgAntiseptic", "Unsanitary -> Antiseptic"
        end

        -- 11. Tulang hancur (Shattered): wajib tidur sebelum menyayat, lalu Pins
        if shattered > 0 then
            if inc == 0 then
                if (not isAsleep or needResleepForCut) and has("SurgAnesthetic") then
                    return "TOOL", "SurgAnesthetic", "Bius sebelum sayatan -> Anesthetic"
                end
                if not isAsleep then
                    if nearComa then
                        return nil, nil, "Near coma, menunggu..."
                    end
                    return nil, "SurgAnesthetic", "Butuh Surgical Anesthetic (habis)!"
                end
                if has("SurgScalpel") then return "TOOL", "SurgScalpel", "Sayatan untuk Pins -> Scalpel" end
                return nil, "SurgScalpel", "Butuh Surgical Scalpel (habis)!"
            elseif has("SurgPins") then
                return "TOOL", "SurgPins", "Tulang hancur (" .. shattered .. ") -> Pins"
            else
                return nil, "SurgPins", "Butuh Surgical Pins (habis)!"
            end
        end

        -- 12. Tulang patah (Broken) -> Splint
        if broken > 0 then
            if has("SurgSplint") then return "TOOL", "SurgSplint", "Tulang patah (" .. broken .. ") -> Splint" end
            return nil, "SurgSplint", "Butuh Surgical Splint (habis)!"
        end

        -- 13. Masih butuh sayatan (inc < needInc): wajib tidur dulu sebelum Scalpel!
        if needInc ~= nil and inc < needInc then
            if (not isAsleep or needResleepForCut) and has("SurgAnesthetic") then
                return "TOOL", "SurgAnesthetic", "Bius sebelum sayatan -> Anesthetic"
            end
            if not isAsleep then
                if nearComa then
                    return nil, nil, "Near coma, menunggu..."
                end
                return nil, "SurgAnesthetic", "Butuh Surgical Anesthetic (habis)!"
            end
            if has("SurgScalpel") then
                return "TOOL", "SurgScalpel", string.format("Sayatan (%d/%d) -> Scalpel", inc, needInc)
            end
            return nil, "SurgScalpel", "Butuh Surgical Scalpel (habis)!"
        end

        -- 14. Siap FIX IT!
        if canFix then
            if not isAsleep and safeToAnesth and has("SurgAnesthetic") then
                return "TOOL", "SurgAnesthetic", "Bius sebelum FIX IT -> Anesthetic"
            end
            return "FIX", nil, "Kondisi siap -> FIX IT!"
        end

        -- 15. Penahan / pelengkap jika FIX IT belum terbuka
        if inc > (needInc or 0) and has("SurgStitches") then
            return "TOOL", "SurgStitches", "Sayatan berlebih -> Stitches"
        end
        if bleed >= 2 and inc > 0 and has("SurgClamp") then
            return "TOOL", "SurgClamp", "Perlambat darah -> Clamp"
        end
        if bleed >= 1 and inc == 0 and has("SurgStitches") then
            return "TOOL", "SurgStitches", "Tutup pendarahan awal -> Stitches"
        end
        if vis >= 1 and has("SurgSponge") then
            return "TOOL", "SurgSponge", "Bersihkan darah -> Sponge"
        end
        if dirt >= 1 and has("SurgAntiseptic") then
            return "TOOL", "SurgAntiseptic", "Sterilisasi -> Antiseptic"
        end
        if (rate >= 1 or temp > 100.4) then
            if not labKitDone and has("SurgLabKit") then
                return "TOOL", "SurgLabKit", "Tes lab demam -> Lab Kit"
            elseif has("SurgAntibiotics") then
                return "TOOL", "SurgAntibiotics", "Turunkan suhu -> Antibiotics"
            end
        end
        if blood <= 50 and has("SurgTransfusion") then
            return "TOOL", "SurgTransfusion", "Kuatkan nadi -> Transfusion"
        end

        return nil, nil, "Menunggu / tidak ada aksi cocok"
    end

    local function handleSurgeryResultState(st)
        if not st then return false end
        if st.result == nil and st.active ~= false then return false end
        if not countedResultForOpen then
            countedResultForOpen = true
            if st.result == "success" then
                surgStats.success += 1
                Shared.surgStatus("Operasi SUKSES! (Skill " .. tostring(math.floor(tonumber(st.skill) or 0)) .. "/100)")
            else
                surgStats.fail += 1
                Shared.surgStatus("Operasi GAGAL: " .. tostring(st.log or "Selesai"))
            end
            Shared.updateSurgStats()
        end
        surgSessionOpen = false
        surgState = nil
        if Surg.autoClose then
            hideGameSurgeryUI()
        end
        return true
    end

    local function findNearbySurgE()
        if not (BlockConfig and WorldGrid) then return nil end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then return nil end
        local cx, cy = BlockConfig.WorldToCell(hrp.Position.X, hrp.Position.Y)
        local dir = (LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1
        local offsets = {
            { dir, 0 }, { -dir, 0 }, { 0, 0 }, { 0, 1 }, { 0, -1 }, { dir, 1 }, { dir, -1 }
        }
        for _, off in ipairs(offsets) do
            local tx, ty = cx + off[1], cy + off[2]
            if BlockConfig.InBounds(tx, ty) and WorldGrid.get(tx, ty, false) == "SurgE" then
                return tx, ty
            end
        end
        return nil
    end

    task.spawn(function()
        while alive do
            if Surg.autoSolve or Surg.autoWrench then
                task.wait(0.06)
                local now = os.clock()

                if not surgSessionOpen and not Surg.autoWrench then
                    local snap = readSurgeryUISnapshot(false)
                    if snap then
                        local req = LocalPlayer:GetAttribute("SurgeryRequest")
                        if typeof(req) == "string" then
                            local gxS, gyS = string.match(req, "^(%-?%d+),(%-?%d+),")
                            if gxS and gyS then
                                surgGx, surgGy = tonumber(gxS), tonumber(gyS)
                                surgUid = tonumber(string.match(req, ",u(%d+)$"))
                                surgState = uiSnapshotToState(snap)
                                if surgState then
                                    surgSessionOpen = true
                                    countedResultForOpen = false
                                    refreshSurgBackpack()
                                end
                            end
                        end
                    end
                end

                if surgSessionOpen and Surg.autoSolve then
                    hideGameSurgeryUI()

                    if not surgState then
                        local snap = readSurgeryUISnapshot(true)
                        if snap then
                            local parsed = uiSnapshotToState(snap)
                            if parsed then
                                surgState = parsed
                                Shared.surgInfo(formatSurgInfo(surgState))
                            elseif snap.log ~= "" and snap.log ~= "Preparing the operating table..." then
                                Shared.surgStatus(snap.log)
                                surgSessionOpen = false
                            elseif (now - lastSurgOpenedAt) > 2.5 then
                                Shared.surgStatus("Timeout persiapan meja operasi")
                                surgSessionOpen = false
                            else
                                Shared.surgStatus("Menyiapkan meja operasi...")
                            end
                        elseif (now - lastSurgOpenedAt) > 2.0 then
                            surgSessionOpen = false
                        end
                    elseif surgState.result ~= nil or surgState.active == false then
                        handleSurgeryResultState(surgState)
                    elseif (now - lastSurgActionAt) >= Surg.delay then
                        local kind, tid, reason = chooseSurgeryToolFromState(surgState)
                        if kind == "FIX" or (kind == "TOOL" and tid) then
                            if not SurgeryAction then
                                Shared.surgStatus("Remote SurgeryAction tidak ditemukan")
                                surgSessionOpen = false
                            else
                                lastSurgActionAt = now
                                Shared.surgStatus(reason)
                                local ok, res
                                if kind == "FIX" then
                                    ok, res = pcall(function()
                                        return SurgeryAction:InvokeServer("Fix", surgGx, surgGy)
                                    end)
                                else
                                    ok, res = pcall(function()
                                        return SurgeryAction:InvokeServer("Tool", surgGx, surgGy, tid)
                                    end)
                                end

                                if ok and typeof(res) == "table" then
                                    if res.state then
                                        surgState = res.state
                                        Shared.surgInfo(formatSurgInfo(surgState))
                                    end
                                    local logLower = string.lower(tostring((res.state and res.state.log) or res.message or ""))
                                    if string.find(logLower, "slow", 1, true) then
                                        Shared.surgStatus("Slow down doctor, jeda sebentar...")
                                        lastSurgActionAt = os.clock() + 0.8
                                        task.wait(0.8)
                                    elseif res.ok then
                                        surgFailStreak = 0
                                        surgStats.actions += 1
                                        Shared.updateSurgStats()
                                        if kind == "TOOL" and tid == "SurgLabKit" then
                                            labKitDone = true
                                        elseif kind == "TOOL" and tid and surgBackpack[tid] then
                                            surgBackpack[tid] = math.max(0, surgBackpack[tid] - 1)
                                        end
                                        if surgState and (surgState.result ~= nil or surgState.active == false) then
                                            handleSurgeryResultState(surgState)
                                        end
                                    else
                                        surgFailStreak += 1
                                        local msg = tostring(res.message or "Aksi ditolak server")
                                        local low = string.lower(msg)
                                        refreshSurgBackpack()
                                        if string.find(low, "sponge", 1, true) then
                                            if (surgBackpack["SurgSponge"] or 0) > 0 then
                                                forceToolNext = "SurgSponge"
                                                surgFailStreak = 0
                                                Shared.surgStatus("Butuh Sponge, membersihkan darah...")
                                            else
                                                stopForMissingTool("SurgSponge", msg)
                                            end
                                        elseif string.find(low, "lab", 1, true) then
                                            labKitDone = false
                                            if (surgBackpack["SurgLabKit"] or 0) > 0 then
                                                forceToolNext = "SurgLabKit"
                                                surgFailStreak = 0
                                            else
                                                stopForMissingTool("SurgLabKit", msg)
                                            end
                                        elseif string.find(low, "ultrasound", 1, true) then
                                            if (surgBackpack["SurgUltrasound"] or 0) > 0 then
                                                forceToolNext = "SurgUltrasound"
                                                surgFailStreak = 0
                                            else
                                                stopForMissingTool("SurgUltrasound", msg)
                                            end
                                        else
                                            Shared.surgStatus(msg)
                                            if surgFailStreak >= 5 then
                                                surgSessionOpen = false
                                                surgState = nil
                                            else
                                                task.wait(0.45)
                                            end
                                        end
                                    end
                                else
                                    surgFailStreak += 1
                                    Shared.surgStatus("Gagal menghubungi SurgeryAction")
                                    if surgFailStreak >= 4 then
                                        surgSessionOpen = false
                                        surgState = nil
                                    else
                                        task.wait(0.45)
                                    end
                                end
                            end
                        elseif tid and reason and string.find(reason, "habis", 1, true) then
                            if not stopForMissingTool(tid, reason) then
                                Shared.surgStatus("Refresh tas, melanjutkan...")
                            end
                            task.wait(0.25)
                        elseif reason then
                            Shared.surgStatus(reason)
                            task.wait(0.25)
                        end
                    end
                elseif not surgSessionOpen and Surg.autoWrench and not (BP.autoBreak or BP.autoPlace) and (now - lastWrenchAttempt) >= 1.1 then
                    local tx, ty = findNearbySurgE()
                    if tx and ty then
                        lastWrenchAttempt = now
                        refreshSurgBackpack()
                        Shared.surgStatus("Membuka Surg-E...")
                        if SurgeryAction then
                            local ok, res = pcall(function()
                                return SurgeryAction:InvokeServer("Start", tx, ty)
                            end)
                            if ok and typeof(res) == "table" then
                                if res.ok and res.state then
                                    surgGx, surgGy, surgUid = tx, ty, nil
                                    surgState = res.state
                                    surgSessionOpen = true
                                    labKitDone = (res.state.lab == true)
                                    forceToolNext = nil
                                    countedResultForOpen = false
                                    surgFailStreak = 0
                                    lastSurgOpenedAt = os.clock()
                                    lastSurgActionAt = os.clock()
                                    Shared.surgInfo(formatSurgInfo(surgState))
                                    Shared.surgStatus("Surg-E siap, mulai operasi...")
                                else
                                    Shared.surgStatus(tostring(res.message or "Surg-E belum bisa dipakai (cooldown/malpractice)"))
                                    task.wait(0.6)
                                end
                            end
                        elseif Shared.ensureWrenchTool and Shared.ensureWrenchTool() then
                            local okAim, pos = Shared.aimAt(tx, ty)
                            if okAim then
                                Input.sendMouseRaw(true, pos.X, pos.Y)
                                task.wait(0.05)
                                Input.sendMouseRaw(false, pos.X, pos.Y)
                            end
                        end
                    else
                        Shared.surgStatus("Berdiri di dekat Surg-E (jarak 1 tile)")
                    end
                elseif not surgSessionOpen then
                    Shared.surgStatus("Menunggu kamu Wrench pasien / Surg-E...")
                end
            else
                task.wait(0.15)
            end
        end
    end)

    function Shared.setSurgDelay(val)
        Surg.delay = math.clamp(math.floor(val * 20 + 0.5) / 20, 0.25, 1.50)
        if Shared.surgDelayLabel then
            Shared.surgDelayLabel.Text = string.format("%.2fs", Surg.delay)
        end
    end

    table.insert(CleanupList, function()
        surgSessionOpen = false
    end)
end

------------------------------------------------------------
-- 7. Cleanup total
------------------------------------------------------------
local function cleanup()
    alive = false
    for _, fn in ipairs(CleanupList) do
        pcall(fn)
    end
    for _, c in ipairs(connections) do
        pcall(function() c:Disconnect() end)
    end
    if Shared.ui then
        pcall(function() Shared.ui:Destroy() end)
    end
    env.AutoHubCleanup = nil
end
env.AutoHubCleanup = cleanup

------------------------------------------------------------
-- 8. Modern UI Builder (3 Tabs)
------------------------------------------------------------
do
    local THEME = {
        bg = Color3.fromRGB(18, 20, 27),
        headerTop = Color3.fromRGB(28, 32, 44),
        headerBot = Color3.fromRGB(20, 23, 32),
        card = Color3.fromRGB(27, 30, 40),
        cardHover = Color3.fromRGB(34, 38, 50),
        inset = Color3.fromRGB(14, 16, 22),
        border = Color3.fromRGB(52, 58, 76),
        accent = Color3.fromRGB(92, 130, 255),
        green = Color3.fromRGB(34, 197, 94),
        greenSoft = Color3.fromRGB(134, 239, 172),
        offTrack = Color3.fromRGB(62, 68, 86),
        text = Color3.fromRGB(240, 243, 250),
        muted = Color3.fromRGB(148, 156, 178),
        btn = Color3.fromRGB(45, 51, 68),
        red = Color3.fromRGB(220, 74, 74),
    }

    local function addCorner(obj, px)
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, px)
        c.Parent = obj
        return c
    end

    local function addStroke(obj, color, thickness, transparency)
        local s = Instance.new("UIStroke")
        s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        s.Color = color or THEME.border
        s.Thickness = thickness or 1
        s.Transparency = transparency or 0
        s.Parent = obj
        return s
    end

    local function refreshBreakModeBtn()
        local b = Shared.breakModeBtn
        if not b then return end
        if BP.mode == "TURBO" then
            b.Text = "Turbo (Direct Remote)"
            b.BackgroundColor3 = Color3.fromRGB(46, 86, 148)
        elseif BP.mode == "LEGIT" then
            b.Text = "Legit (Auto F -> Klik)"
            b.BackgroundColor3 = THEME.btn
        else
            b.Text = "Klik Kiri (Slot 1)"
            b.BackgroundColor3 = THEME.btn
        end
    end

    local parent
    pcall(function() if gethui then parent = gethui() end end)
    if not parent then pcall(function() parent = game:GetService("CoreGui") end) end

    local ui = Instance.new("ScreenGui")
    ui.Name = "GrowtopiaAutoHub"
    ui.ResetOnSpawn = false
    ui.DisplayOrder = 999
    ui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    if not pcall(function() ui.Parent = parent end) then
        ui.Parent = LocalPlayer:WaitForChild("PlayerGui")
    end
    Shared.ui = ui

    local FULL_W, FULL_H = 348, 476
    local main = Instance.new("Frame")
    main.Size = UDim2.fromOffset(FULL_W, FULL_H)
    main.Position = UDim2.new(1, -364, 0.5, -FULL_H / 2)
    main.BackgroundColor3 = THEME.bg
    main.BorderSizePixel = 0
    main.ClipsDescendants = true
    main.Parent = ui
    addCorner(main, 12)
    addStroke(main, THEME.border, 1.2, 0.1)

    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 44)
    header.BackgroundColor3 = THEME.headerTop
    header.BorderSizePixel = 0
    header.Parent = main
    addCorner(header, 12)

    local headerGrad = Instance.new("UIGradient")
    headerGrad.Rotation = 90
    headerGrad.Color = ColorSequence.new(THEME.headerTop, THEME.headerBot)
    headerGrad.Parent = header

    local headerLine = Instance.new("Frame")
    headerLine.Size = UDim2.new(1, 0, 0, 1)
    headerLine.Position = UDim2.new(0, 0, 1, -1)
    headerLine.BackgroundColor3 = THEME.border
    headerLine.BorderSizePixel = 0
    headerLine.Parent = header

    local dot = Instance.new("Frame")
    dot.Size = UDim2.fromOffset(8, 8)
    dot.Position = UDim2.fromOffset(14, 18)
    dot.BackgroundColor3 = THEME.accent
    dot.BorderSizePixel = 0
    dot.Parent = header
    addCorner(dot, 4)

    local titleLbl = Instance.new("TextLabel")
    titleLbl.BackgroundTransparency = 1
    titleLbl.Position = UDim2.fromOffset(28, 0)
    titleLbl.Size = UDim2.new(1, -100, 1, 0)
    titleLbl.Font = Enum.Font.GothamBold
    titleLbl.Text = "Growtopia Auto Hub"
    titleLbl.TextSize = 14
    titleLbl.TextColor3 = THEME.text
    titleLbl.TextXAlignment = Enum.TextXAlignment.Left
    titleLbl.Parent = header

    local body = Instance.new("Frame")
    body.BackgroundTransparency = 1
    body.Position = UDim2.fromOffset(0, 44)
    body.Size = UDim2.new(1, 0, 1, -44)
    body.Parent = main

    local function headerBtn(txt, xOff, bgCol, onClick)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(26, 26)
        b.Position = UDim2.new(1, xOff, 0, 9)
        b.BackgroundColor3 = bgCol
        b.Font = Enum.Font.GothamBold
        b.Text = txt
        b.TextSize = 13
        b.TextColor3 = THEME.text
        b.AutoButtonColor = false
        b.Parent = header
        addCorner(b, 7)
        b.MouseButton1Click:Connect(onClick)
        return b
    end

    local collapsed = false
    headerBtn("-", -64, THEME.btn, function()
        collapsed = not collapsed
        body.Visible = not collapsed
        TweenService:Create(main, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            Size = UDim2.fromOffset(FULL_W, collapsed and 44 or FULL_H)
        }):Play()
    end)
    headerBtn("X", -34, THEME.red, cleanup)

    local tabBar = Instance.new("Frame")
    tabBar.Position = UDim2.fromOffset(12, 10)
    tabBar.Size = UDim2.new(1, -24, 0, 34)
    tabBar.BackgroundColor3 = THEME.inset
    tabBar.BorderSizePixel = 0
    tabBar.Parent = body
    addCorner(tabBar, 9)
    addStroke(tabBar, THEME.border, 1, 0.35)

    local pages = Instance.new("Frame")
    pages.BackgroundTransparency = 1
    pages.Position = UDim2.fromOffset(0, 52)
    pages.Size = UDim2.new(1, 0, 1, -52)
    pages.Parent = body

    local pageBP = Instance.new("Frame")
    pageBP.BackgroundTransparency = 1
    pageBP.Size = UDim2.fromScale(1, 1)
    pageBP.Parent = pages

    local pageFish = Instance.new("Frame")
    pageFish.BackgroundTransparency = 1
    pageFish.Size = UDim2.fromScale(1, 1)
    pageFish.Visible = false
    pageFish.Parent = pages

    local pageSurg = Instance.new("Frame")
    pageSurg.BackgroundTransparency = 1
    pageSurg.Size = UDim2.fromScale(1, 1)
    pageSurg.Visible = false
    pageSurg.Parent = pages

    local tabBtns = {}
    local function makeTabBtn(id, label, xScale, wScale)
        local b = Instance.new("TextButton")
        b.Position = UDim2.new(xScale, 3, 0, 3)
        b.Size = UDim2.new(wScale, -6, 1, -6)
        b.Font = Enum.Font.GothamBold
        b.Text = label
        b.TextSize = 11
        b.AutoButtonColor = false
        b.Parent = tabBar
        addCorner(b, 7)

        local badge = Instance.new("Frame")
        badge.Size = UDim2.fromOffset(6, 6)
        badge.Position = UDim2.new(1, -10, 0.5, -3)
        badge.BackgroundColor3 = THEME.green
        badge.Visible = false
        badge.Parent = b
        addCorner(badge, 3)

        tabBtns[id] = b
        return b, badge
    end

    local btnTabBP, btnTabFish, btnTabSurg
    btnTabBP, Shared.bpTabBadge = makeTabBtn("BP", "Break & Place", 0, 0.333)
    btnTabFish, Shared.fishTabBadge = makeTabBtn("FISH", "Auto Fish", 0.333, 0.333)
    btnTabSurg, Shared.surgTabBadge = makeTabBtn("SURG", "Auto Surgery", 0.666, 0.334)

    local function switchTab(id)
        pageBP.Visible = (id == "BP")
        pageFish.Visible = (id == "FISH")
        pageSurg.Visible = (id == "SURG")
        for k, b in pairs(tabBtns) do
            local sel = (k == id)
            TweenService:Create(b, TweenInfo.new(0.15, Enum.EasingStyle.Quad), {
                BackgroundColor3 = sel and THEME.accent or THEME.inset,
                TextColor3 = sel and Color3.new(1, 1, 1) or THEME.muted,
            }):Play()
            b.BackgroundTransparency = sel and 0 or 1
        end
    end

    btnTabBP.MouseButton1Click:Connect(function() switchTab("BP") end)
    btnTabFish.MouseButton1Click:Connect(function() switchTab("FISH") end)
    btnTabSurg.MouseButton1Click:Connect(function() switchTab("SURG") end)
    switchTab("BP")

    local function makeSwitchCard(parentFrame, y, text, tbl, key, listToTrack, onChange)
        local card = Instance.new("TextButton")
        card.Position = UDim2.fromOffset(12, y)
        card.Size = UDim2.new(1, -24, 0, 38)
        card.BackgroundColor3 = THEME.card
        card.Text = ""
        card.AutoButtonColor = false
        card.Parent = parentFrame
        addCorner(card, 9)
        local st = addStroke(card, THEME.border, 1, 0.35)

        local lbl = Instance.new("TextLabel")
        lbl.BackgroundTransparency = 1
        lbl.Position = UDim2.fromOffset(12, 0)
        lbl.Size = UDim2.new(1, -70, 1, 0)
        lbl.Font = Enum.Font.GothamSemibold
        lbl.Text = text
        lbl.TextSize = 13
        lbl.TextColor3 = THEME.text
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = card

        local trackBg = Instance.new("Frame")
        trackBg.Size = UDim2.fromOffset(40, 20)
        trackBg.Position = UDim2.new(1, -50, 0.5, -10)
        trackBg.BorderSizePixel = 0
        trackBg.Parent = card
        addCorner(trackBg, 10)

        local knob = Instance.new("Frame")
        knob.Size = UDim2.fromOffset(14, 14)
        knob.BackgroundColor3 = Color3.new(1, 1, 1)
        knob.BorderSizePixel = 0
        knob.Parent = trackBg
        addCorner(knob, 7)

        local function refresh(instant)
            local on = tbl[key]
            local col = on and THEME.green or THEME.offTrack
            local kPos = on and UDim2.fromOffset(23, 3) or UDim2.fromOffset(3, 3)
            st.Color = on and THEME.green or THEME.border
            st.Transparency = on and 0.45 or 0.35
            if instant then
                trackBg.BackgroundColor3 = col
                knob.Position = kPos
            else
                local ti = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                TweenService:Create(trackBg, ti, { BackgroundColor3 = col }):Play()
                TweenService:Create(knob, ti, { Position = kPos }):Play()
            end
        end

        if listToTrack then table.insert(listToTrack, function() refresh(false) end) end
        refresh(true)

        card.MouseEnter:Connect(function() card.BackgroundColor3 = THEME.cardHover end)
        card.MouseLeave:Connect(function() card.BackgroundColor3 = THEME.card end)
        card.MouseButton1Click:Connect(function()
            tbl[key] = not tbl[key]
            refresh(false)
            Shared.refreshTabBadges()
            if onChange then onChange(tbl[key]) end
        end)
    end

    local function makeStepperCard(parentFrame, y, titleTxt, onDelta)
        local card = Instance.new("Frame")
        card.Position = UDim2.fromOffset(12, y)
        card.Size = UDim2.new(1, -24, 0, 34)
        card.BackgroundColor3 = THEME.card
        card.Parent = parentFrame
        addCorner(card, 9)
        addStroke(card, THEME.border, 1, 0.35)

        local lbl = Instance.new("TextLabel")
        lbl.BackgroundTransparency = 1
        lbl.Position = UDim2.fromOffset(12, 0)
        lbl.Size = UDim2.new(0.5, 0, 1, 0)
        lbl.Font = Enum.Font.GothamSemibold
        lbl.Text = titleTxt
        lbl.TextSize = 12
        lbl.TextColor3 = THEME.muted
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = card

        local valLbl = Instance.new("TextLabel")
        valLbl.BackgroundTransparency = 1
        valLbl.Position = UDim2.new(1, -126, 0, 0)
        valLbl.Size = UDim2.fromOffset(54, 34)
        valLbl.Font = Enum.Font.GothamBold
        valLbl.TextSize = 13
        valLbl.TextColor3 = THEME.text
        valLbl.TextXAlignment = Enum.TextXAlignment.Center
        valLbl.Parent = card

        local function stepBtn(txt, xOff, d)
            local b = Instance.new("TextButton")
            b.Size = UDim2.fromOffset(26, 24)
            b.Position = UDim2.new(1, xOff, 0.5, -12)
            b.BackgroundColor3 = THEME.btn
            b.Font = Enum.Font.GothamBold
            b.Text = txt
            b.TextSize = 15
            b.TextColor3 = THEME.text
            b.Parent = card
            addCorner(b, 6)
            b.MouseButton1Click:Connect(function() onDelta(d) end)
        end
        stepBtn("-", -66, -1)
        stepBtn("+", -34, 1)
        return valLbl
    end

    local function makeStatusBox(parentFrame, y, h)
        local box = Instance.new("Frame")
        box.Position = UDim2.fromOffset(12, y)
        box.Size = UDim2.new(1, -24, 0, h)
        box.BackgroundColor3 = THEME.inset
        box.Parent = parentFrame
        addCorner(box, 9)
        addStroke(box, THEME.border, 1, 0.35)
        return box
    end

    local function makeBoxLabel(box, y, h, size, col, bold, wrapped)
        local l = Instance.new("TextLabel")
        l.BackgroundTransparency = 1
        l.Position = UDim2.fromOffset(10, y)
        l.Size = UDim2.new(1, -20, 0, h)
        l.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
        l.TextSize = size
        l.TextColor3 = col
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.TextYAlignment = wrapped and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center
        l.TextWrapped = wrapped == true
        l.TextTruncate = wrapped and Enum.TextTruncate.None or Enum.TextTruncate.AtEnd
        l.Parent = box
        return l
    end

    --------------------------------------------------------
    -- TAB 1: BREAK & PLACE
    --------------------------------------------------------
    makeSwitchCard(pageBP, 2, "Auto Break", BP, "autoBreak", nil, Shared.bpOnBreakToggle)
    makeSwitchCard(pageBP, 46, "Auto Place", BP, "autoPlace", nil, Shared.bpOnPlaceToggle)

    Shared.slotLabel = makeStepperCard(pageBP, 90, "Slot Hotbar Blok", function(d) Shared.setSlot(BP.slot + d) end)
    Shared.widthLabel = makeStepperCard(pageBP, 130, "Lebar Jangkauan", function(d) Shared.setWidth(BP.width + d) end)
    Shared.setSlot(BP.slot)
    Shared.setWidth(BP.width)

    local dirCard = Instance.new("Frame")
    dirCard.Position = UDim2.fromOffset(12, 170)
    dirCard.Size = UDim2.new(1, -24, 0, 34)
    dirCard.BackgroundColor3 = THEME.card
    dirCard.Parent = pageBP
    addCorner(dirCard, 9)
    addStroke(dirCard, THEME.border, 1, 0.35)

    local dirLbl = Instance.new("TextLabel")
    dirLbl.BackgroundTransparency = 1
    dirLbl.Position = UDim2.fromOffset(12, 0)
    dirLbl.Size = UDim2.fromOffset(72, 34)
    dirLbl.Font = Enum.Font.GothamSemibold
    dirLbl.Text = "Arah Target"
    dirLbl.TextSize = 12
    dirLbl.TextColor3 = THEME.muted
    dirLbl.TextXAlignment = Enum.TextXAlignment.Left
    dirLbl.Parent = dirCard

    Shared.dirBtn = Instance.new("TextButton")
    Shared.dirBtn.Position = UDim2.new(0, 88, 0.5, -12)
    Shared.dirBtn.Size = UDim2.new(1, -154, 0, 24)
    Shared.dirBtn.Font = Enum.Font.GothamBold
    Shared.dirBtn.TextSize = 11
    Shared.dirBtn.TextColor3 = THEME.text
    Shared.dirBtn.Parent = dirCard
    addCorner(Shared.dirBtn, 6)
    Shared.refreshDirBtn()
    Shared.dirBtn.MouseButton1Click:Connect(Shared.bpToggleDir)

    local reLockBtn = Instance.new("TextButton")
    reLockBtn.Position = UDim2.new(1, -62, 0.5, -12)
    reLockBtn.Size = UDim2.fromOffset(54, 24)
    reLockBtn.BackgroundColor3 = THEME.btn
    reLockBtn.Font = Enum.Font.GothamBold
    reLockBtn.Text = "Re-Lock"
    reLockBtn.TextSize = 11
    reLockBtn.TextColor3 = THEME.text
    reLockBtn.Parent = dirCard
    addCorner(reLockBtn, 6)
    reLockBtn.MouseButton1Click:Connect(Shared.bpReLock)

    local modeCard = Instance.new("Frame")
    modeCard.Position = UDim2.fromOffset(12, 210)
    modeCard.Size = UDim2.new(1, -24, 0, 34)
    modeCard.BackgroundColor3 = THEME.card
    modeCard.Parent = pageBP
    addCorner(modeCard, 9)
    addStroke(modeCard, THEME.border, 1, 0.35)

    local modeLbl = Instance.new("TextLabel")
    modeLbl.BackgroundTransparency = 1
    modeLbl.Position = UDim2.fromOffset(12, 0)
    modeLbl.Size = UDim2.fromOffset(76, 34)
    modeLbl.Font = Enum.Font.GothamSemibold
    modeLbl.Text = "Mode BFG"
    modeLbl.TextSize = 12
    modeLbl.TextColor3 = THEME.muted
    modeLbl.TextXAlignment = Enum.TextXAlignment.Left
    modeLbl.Parent = modeCard

    Shared.breakModeBtn = Instance.new("TextButton")
    Shared.breakModeBtn.Position = UDim2.new(0, 92, 0.5, -12)
    Shared.breakModeBtn.Size = UDim2.new(1, -100, 0, 24)
    Shared.breakModeBtn.Font = Enum.Font.GothamBold
    Shared.breakModeBtn.TextSize = 11
    Shared.breakModeBtn.TextColor3 = THEME.text
    Shared.breakModeBtn.Parent = modeCard
    addCorner(Shared.breakModeBtn, 6)
    refreshBreakModeBtn()
    Shared.breakModeBtn.MouseButton1Click:Connect(function()
        Shared.bpCycleMode()
        refreshBreakModeBtn()
        Shared.refreshBPInfo()
    end)

    local bpBox = makeStatusBox(pageBP, 252, 92)
    Shared.bpStatusLabel = makeBoxLabel(bpBox, 8, 36, 12, THEME.text, false, true)
    Shared.bpInfoLabel = makeBoxLabel(bpBox, 48, 16, 11, THEME.accent, false, false)
    Shared.bpStatsLabel = makeBoxLabel(bpBox, 68, 16, 12, THEME.greenSoft, true, false)

    local bpHint = makeBoxLabel(pageBP, 348, 26, 11, THEME.muted, false, true)
    bpHint.Position = UDim2.fromOffset(14, 348)
    bpHint.Size = UDim2.new(1, -28, 0, 26)
    bpHint.Text = "Target terkunci di titik awal walau bergerak menjauh. RightCtrl: hide/show UI."

    --------------------------------------------------------
    -- TAB 2: AUTO FISH
    --------------------------------------------------------
    makeSwitchCard(pageFish, 2, "Auto Lempar (Perfect)", Fish, "autoCast", Shared.fishToggleRefreshers)
    makeSwitchCard(pageFish, 44, "Auto Tarik Ikan", Fish, "autoReel", Shared.fishToggleRefreshers)
    makeSwitchCard(pageFish, 86, "Silent Instant Land", Fish, "instantCatch", Shared.fishToggleRefreshers, function(on)
        if on and not Fish.autoReel then
            Fish.autoReel = true
            Shared.refreshFishToggles()
        end
    end)
    makeSwitchCard(pageFish, 128, "Auto Lempar Ulang", Fish, "autoRecast", Shared.fishToggleRefreshers, function(on)
        if on and not Fish.autoCast then
            Shared.fishStatus("Nyalakan Auto Lempar juga agar lempar ulang jalan")
        end
    end)

    local fishBox = makeStatusBox(pageFish, 174, 108)
    Shared.fishStatusLabel = makeBoxLabel(fishBox, 10, 48, 12, THEME.text, false, true)
    Shared.fishStatsLabel = makeBoxLabel(fishBox, 62, 18, 12, THEME.greenSoft, true, false)
    local fishCfgLbl = makeBoxLabel(fishBox, 84, 16, 11, THEME.accent, false, false)
    fishCfgLbl.Text = string.format("Batas Perfect: %.2f  |  Toggle UI: RightCtrl", GameMods.PERFECT)

    local fishHint = makeBoxLabel(pageFish, 290, 50, 11, THEME.muted, false, true)
    fishHint.Position = UDim2.fromOffset(14, 290)
    fishHint.Size = UDim2.new(1, -28, 0, 50)
    fishHint.Text = "Equip pancing, nyalakan toggle, lalu klik air & tahan sekali. Silent Instant Land menyembunyikan bar minigame & notif palsu."

    --------------------------------------------------------
    -- TAB 3: AUTO SURGERY
    --------------------------------------------------------
    makeSwitchCard(pageSurg, 2, "Auto Surgery (Direct Remote)", Surg, "autoSolve", Shared.surgToggleRefreshers)
    makeSwitchCard(pageSurg, 46, "Auto Close Hasil", Surg, "autoClose", Shared.surgToggleRefreshers)
    makeSwitchCard(pageSurg, 90, "Auto Wrench Surg-E", Surg, "autoWrench", Shared.surgToggleRefreshers)

    Shared.surgDelayLabel = makeStepperCard(pageSurg, 134, "Jeda Antar Tool", function(d)
        Shared.setSurgDelay(Surg.delay + d * 0.05)
    end)
    Shared.setSurgDelay(Surg.delay)

    local surgBox = makeStatusBox(pageSurg, 176, 114)
    Shared.surgStatusLabel = makeBoxLabel(surgBox, 10, 44, 12, THEME.text, false, true)
    Shared.surgInfoLabel = makeBoxLabel(surgBox, 58, 16, 11, THEME.accent, false, false)
    Shared.surgStatsLabel = makeBoxLabel(surgBox, 82, 18, 12, THEME.greenSoft, true, false)

    local surgHint = makeBoxLabel(pageSurg, 298, 58, 11, THEME.muted, false, true)
    surgHint.Position = UDim2.fromOffset(14, 298)
    surgHint.Size = UDim2.new(1, -28, 0, 58)
    surgHint.Text = "Fokus menyembuhkan semua 14 penyakit & 4 malady. Otomatis stop jika ada tool wajib yang habis (x0)."

    Shared.updateBPStats()
    Shared.refreshBPInfo()
    Shared.bpStatus((GameMods.BlockConfig and GameMods.WorldGrid)
        and "Siap (Mode Turbo). Posisi & arah dikunci saat ON."
        or "Modul BlockConfig/WorldGrid tidak terbaca.")

    Shared.updateFishStats()
    Shared.fishStatus("Siap. Nyalakan toggle, lalu klik air dan tahan.")

    Shared.updateSurgStats()
    Shared.surgInfo("Pasien: -")
    Shared.surgStatus("Siap. Nyalakan Auto Surgery lalu Wrench pasien / Surg-E.")
    Shared.refreshTabBadges()

    local dragging, dragStart, startPos = false, nil, nil
    header.InputBegan:Connect(function(input)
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
    track(UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if not gameProcessed and input.KeyCode == Enum.KeyCode.RightControl then
            main.Visible = not main.Visible
        end
    end))
end

print("[GrowtopiaAutoHub v3.5] siap dipakai.")
```
