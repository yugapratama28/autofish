--[[
 GROWTOPIA AUTO HUB v4.1
 - Tab 1: BFG (Break & Place Turbo 60Hz, Lock Arah & Posisi, Front & Back)
 - Tab 2: Auto Fish (Perfect Cast + Silent Instant Land + Fix Hold)
 - Tab 3: Auto Surgery (14 Penyakit + 4 Malady + Hemat Sponge)
 - Tab 4: World (Auto Clear World + Auto Dirt Farm Jalan Normal)
 - Tab 5: Auto Geiger (Hunt Radar + Auto Charge Jalan + Auto Geiger Charger)
 - RightControl: sembunyikan / tampilkan UI kapan saja.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
for _, k in ipairs({ "AutoHubCleanup", "AutoBPCleanup", "AutoFishCleanup" }) do
 if env[k] then pcall(env[k]) end
end

local alive = true
local connections, CleanupList = {}, {}
local function track(c) table.insert(connections, c); return c end

local Mods = { PERFECT = 0.85, ACCEL = 3.4, LATENCY = 0.04 }
pcall(function() Mods.BlockConfig = require(ReplicatedStorage:WaitForChild("BlockConfig", 5)) end)
pcall(function() Mods.WorldGrid = require(ReplicatedStorage:WaitForChild("WorldGrid", 5)) end)
for _, name in ipairs({ "BlockAction", "FishingAction", "SurgeryAction", "BackpackGet", "BackpackSync", "ClothesAction" }) do
 pcall(function() Mods[name] = ReplicatedStorage:WaitForChild(name, 5) end)
end
for _, name in ipairs({ "GeigerChargerAction", "GeigerFoundChat" }) do
 pcall(function() Mods[name] = ReplicatedStorage:WaitForChild(name, 2) end)
end
pcall(function()
 if Mods.BlockConfig and Mods.BlockConfig.Fishing and Mods.BlockConfig.Fishing.PerfectCast then
  Mods.PERFECT = Mods.BlockConfig.Fishing.PerfectCast
 end
end)

local BP = { autoBreak = false, autoPlace = false, slot = 2, width = 2, mode = "TURBO" }
local bpStats = { broken = 0, placed = 0 }
local Fish = { autoCast = false, autoReel = true, instantCatch = true, autoRecast = false }
local fishStats = { casts = 0, perfect = 0, caught = 0, lost = 0 }
local Surg = { autoSolve = false, autoClose = true, autoWrench = false, delay = 0.75 }
local surgStats = { success = 0, fail = 0, actions = 0 }
local WorldCfg = { autoClear = false, autoDirtFarm = false, autoDirtSeed = true, leaveMargin = true }
local worldStats = { cleared = 0, dirtPlaced = 0, seedPlanted = 0, harvested = 0 }
local GeigerCfg = { autoHunt = false, autoWalkCharge = false, autoCharger = false }
local geigerStats = { found = 0, charged = 0, lastReward = "-" }
local Misc = { antiAfk = true, afkCount = 0 }

local Input = { lastScriptMouseClock = 0, mode = nil, vimWorked = false }
local Shared = {
 bpFrontText = "-", keyMode = "Turbo", activeLayerIsBack = false,
 anchorLocked = false, lockedCx = nil, lockedCy = nil,
 lockedDir = (LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1,
 manualDir = nil, fishToggleRefreshers = {}, surgToggleRefreshers = {}, worldToggleRefreshers = {}, geigerToggleRefreshers = {},
}

------------------------------------------------------------
-- 1. Input Virtual
------------------------------------------------------------
do
 local VIM
 pcall(function() VIM = game:GetService("VirtualInputManager") end)

 function Input.sendKey(down, kc)
  if not VIM or not kc then return false end
  return pcall(function() VIM:SendKeyEvent(down, kc, false, game) end)
 end
 function Input.tapKey(kc)
  if not Input.sendKey(true, kc) then return false end
  task.wait(0.05)
  Input.sendKey(false, kc)
  return true
 end
 function Input.moveMouse(x, y)
  if VIM and pcall(function() VIM:SendMouseMoveEvent(x, y, game) end) then return true end
  if mousemoveabs and pcall(mousemoveabs, x, y) then return true end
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
   if pcall(function() VIM:SendMouseButtonEvent(x, y, 0, down, game, 1) end) then
    Input.vimWorked = true
    if preferExec ~= nil then Input.mode = "VIM" end
    if not down and Input.mode == "EXEC" and mouse1release then pcall(mouse1release) end
    return true
   end
  end
  local fn = down and mouse1press or mouse1release
  if fn and pcall(fn) then
   if preferExec ~= nil and not Input.vimWorked then Input.mode = "EXEC" end
   return true
  end
  if not down and VIM then pcall(function() VIM:SendMouseButtonEvent(x, y, 0, false, game, 1) end) end
  return false
 end
 function Input.slotKeyCode(n)
  local want = Enum.KeyCode.One.Value + (n - 1)
  for _, kc in ipairs(Enum.KeyCode:GetEnumItems()) do
   if kc.Value == want then return kc end
  end
  return nil
 end
end

------------------------------------------------------------
-- 2. UI Updaters
------------------------------------------------------------
do
 function Shared.bpStatus(t) if Shared.bpStatusLabel then Shared.bpStatusLabel.Text = "Status: " .. t end end
 function Shared.refreshBPInfo()
  if not Shared.bpInfoLabel then return end
  local posTxt = (Shared.lockedCx and Shared.lockedCy) and string.format("(%d,%d)", Shared.lockedCx + Shared.lockedDir, Shared.lockedCy) or "(-)"
  Shared.bpInfoLabel.Text = string.format("Target %s %s/%s: %s | %s",
   posTxt, Shared.activeLayerIsBack and "Back" or "Front",
   (Shared.lockedDir == -1) and "Kiri" or "Kanan", Shared.bpFrontText,
   (BP.mode == "TURBO" and "Turbo") or Shared.keyMode)
 end
 function Shared.refreshDirBtn()
  local b = Shared.dirBtn
  if not b then return end
  local arah = ((Shared.manualDir or Shared.lockedDir) == -1) and "Kiri (<)" or "Kanan (>)"
  if Shared.anchorLocked then
   b.Text = arah .. " [Terkunci]"; b.BackgroundColor3 = Color3.fromRGB(38, 110, 74)
  elseif Shared.manualDir then
   b.Text = arah .. " [Manual]"; b.BackgroundColor3 = Color3.fromRGB(46, 86, 148)
  else
   b.Text = arah .. " [Auto]"; b.BackgroundColor3 = Color3.fromRGB(45, 51, 68)
  end
 end
 function Shared.updateBPStats()
  if Shared.bpStatsLabel then Shared.bpStatsLabel.Text = string.format("Pecah: %d   |   Taruh: %d", bpStats.broken, bpStats.placed) end
 end
 function Shared.fishStatus(t) if Shared.fishStatusLabel then Shared.fishStatusLabel.Text = "Status: " .. t end end
 function Shared.updateFishStats()
  if Shared.fishStatsLabel then Shared.fishStatsLabel.Text = string.format("Perfect: %d/%d  |  Dapat: %d  |  Lepas: %d", fishStats.perfect, fishStats.casts, fishStats.caught, fishStats.lost) end
 end
 function Shared.surgStatus(t) if Shared.surgStatusLabel then Shared.surgStatusLabel.Text = "Status: " .. t end end
 function Shared.surgInfo(t) if Shared.surgInfoLabel then Shared.surgInfoLabel.Text = t end end
 function Shared.updateSurgStats()
  if Shared.surgStatsLabel then Shared.surgStatsLabel.Text = string.format("Sukses: %d  |  Gagal: %d  |  Aksi: %d", surgStats.success, surgStats.fail, surgStats.actions) end
 end
 function Shared.refreshFishToggles() for _, fn in ipairs(Shared.fishToggleRefreshers) do fn() end end
 function Shared.refreshSurgToggles() for _, fn in ipairs(Shared.surgToggleRefreshers) do fn() end end
 function Shared.refreshWorldToggles() for _, fn in ipairs(Shared.worldToggleRefreshers) do fn() end end
 function Shared.refreshGeigerToggles() for _, fn in ipairs(Shared.geigerToggleRefreshers) do fn() end end
 function Shared.worldStatus(t) if Shared.worldStatusLabel then Shared.worldStatusLabel.Text = "Status: " .. t end end
 function Shared.worldInfo(t) if Shared.worldInfoLabel then Shared.worldInfoLabel.Text = t end end
 function Shared.updateWorldStats()
  if Shared.worldStatsLabel then
   Shared.worldStatsLabel.Text = string.format("Hancur:%d | Dirt:%d | Tanam:%d | Panen:%d", worldStats.cleared, worldStats.dirtPlaced, worldStats.seedPlanted, worldStats.harvested)
  end
 end
 function Shared.geigerStatus(t) if Shared.geigerStatusLabel then Shared.geigerStatusLabel.Text = "Status: " .. t end end
 function Shared.geigerInfo(t) if Shared.geigerInfoLabel then Shared.geigerInfoLabel.Text = t end end
 function Shared.updateGeigerStats()
  if Shared.geigerStatsLabel then Shared.geigerStatsLabel.Text = string.format("Ketemu: %d  |  Charge: %d  |  Dapat: %s", geigerStats.found, geigerStats.charged, tostring(geigerStats.lastReward)) end
 end
 function Shared.refreshTabBadges()
  if Shared.bpTabBadge then Shared.bpTabBadge.Visible = (BP.autoBreak or BP.autoPlace) end
  if Shared.fishTabBadge then Shared.fishTabBadge.Visible = (Fish.autoCast or Fish.autoReel or Fish.autoRecast) end
  if Shared.surgTabBadge then Shared.surgTabBadge.Visible = (Surg.autoSolve or Surg.autoWrench) end
  if Shared.worldTabBadge then Shared.worldTabBadge.Visible = (WorldCfg.autoClear or WorldCfg.autoDirtFarm) end
  if Shared.geigerTabBadge then Shared.geigerTabBadge.Visible = (GeigerCfg.autoHunt or GeigerCfg.autoWalkCharge or GeigerCfg.autoCharger) end
 end
end

------------------------------------------------------------
-- 3. ENGINE A: AUTO BREAK & PLACE (v2.5) - FIXED Fish Tank & Special Blocks + SPEED OPTIMIZED
------------------------------------------------------------
do
 local BC, WG, BA = Mods.BlockConfig, Mods.WorldGrid, Mods.BlockAction
 local slotCache, punching, aimOffset = {}, false, Vector2.new(0, 0)
 local placing, placeCell, placeStart, placePhaseStart, placeX, placeY = false, nil, 0, 0, 0, 0
 local slotChosen, clickBreaking, breakCell, breakClickX, breakClickY = false, false, nil, 0, 0
 local lastHit, lastPlace, autoStage, breakStallStart = 0, 0, 1, 0
 local bpPhase, lastOccs, lastAction = nil, nil, nil

 -- ========== SPEED CONFIGURATION (Engine A) ==========
 local BPSpeed = {
  -- Turbo mode (Direct Remote)
  turboHitCdMin = 0.04,
  turboPlaceCd = 0.125,
  -- Legit mode (KeyPunch + Click)
  legitHitCdMin = 0.05,
  legitPlaceCd = 0.15,
  -- Click mode
  clickAimRetryDelay = 0.15,
  -- Auto stage thresholds
  stage1Timeout = 1.5,
  stage2Timeout = 1.5,
  -- Place timeout
  placeTimeout = 1.2,
  -- Slot cache
  slotSwitchDelay = 0.06,
  slotVerifyDelay = 0.15,
 }
 -- ===================================================

 local SpecialBreakBlocks = {
  FishTank = true, FishTank_1 = true, FishTank_2 = true, FishTank_3 = true,
  FishTank_4 = true, FishTank_5 = true, FishTank_6 = true, FishTank_7 = true,
  FishTank_8 = true, FishTank_9 = true, FishTank_10 = true,
  Sign = true, Sign_1 = true, Sign_2 = true, Sign_3 = true,
 }
 local lastKnownSlotId = {}

 local function clearSlotCache() table.clear(slotCache) end
 if Mods.BackpackSync then track(Mods.BackpackSync.OnClientEvent:Connect(clearSlotCache)) end
 track(LocalPlayer:GetAttributeChangedSignal("HotbarSlots"):Connect(clearSlotCache))
 track(LocalPlayer:GetAttributeChangedSignal("HotbarItem"):Connect(function()
  local item = LocalPlayer:GetAttribute("HotbarItem")
  if LocalPlayer:GetAttribute("HotbarTool") == "Item" and item and BP.slot then
   -- Jangan menimpa cache slot lain, cukup sinkronkan jika slot aktif berubah
  end
 end))

 local function isAtAnchor()
  if not (BC and Shared.lockedCx and Shared.lockedCy) then return false end
  local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
  if not hrp then return false end
  local cx, cy = BC.WorldToCell(hrp.Position.X, hrp.Position.Y)
  return cx == Shared.lockedCx and cy == Shared.lockedCy
 end

 track(RunService.RenderStepped:Connect(function()
  if not alive then return end
  if Shared.anchorLocked then
   if BP.mode ~= "TURBO" and isAtAnchor() and LocalPlayer:GetAttribute("Facing2DLocal") ~= Shared.lockedDir then
    LocalPlayer:SetAttribute("Facing2DLocal", Shared.lockedDir)
   end
  elseif not Shared.manualDir then
   local cur = (LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1
   if cur ~= Shared.lockedDir then Shared.lockedDir = cur; Shared.refreshDirBtn() end
  end
 end))

 local function lockAnchor()
  if not BC then return false end
  local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
  if not hrp then return false end
  Shared.lockedCx, Shared.lockedCy = BC.WorldToCell(hrp.Position.X, hrp.Position.Y)
  Shared.lockedDir = Shared.manualDir or ((LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1)
  Shared.anchorLocked = true
  Shared.refreshDirBtn(); Shared.refreshBPInfo()
  return true
 end
 local function unlockAnchor()
  Shared.anchorLocked = false; Shared.lockedCx, Shared.lockedCy = nil, nil
  Shared.refreshDirBtn(); Shared.refreshBPInfo()
 end

 local function ensureTool(want, other)
  if LocalPlayer:GetAttribute("HotbarTool") == want then return true end
  Input.tapKey(Input.slotKeyCode(1)); task.wait(0.11)
  if LocalPlayer:GetAttribute("HotbarTool") == other then
   Input.tapKey(Input.slotKeyCode(1)); task.wait(0.11)
  end
  return LocalPlayer:GetAttribute("HotbarTool") == want
 end
 local function ensureBlockSlot()
  if LocalPlayer:GetAttribute("HotbarTool") == "Item" and LocalPlayer:GetAttribute("HotbarItem") ~= nil then return true end
  Input.tapKey(Input.slotKeyCode(BP.slot)); task.wait(BPSpeed.slotSwitchDelay)
  return LocalPlayer:GetAttribute("HotbarTool") == "Item"
 end
 local function getHotbarSlotId(slot)
  local raw = LocalPlayer:GetAttribute("HotbarSlots")
  if typeof(raw) == "string" and raw ~= "" then
   local idx = 1
   for item in string.gmatch(raw .. ",", "([^,]*),") do
    if idx == slot - 1 then
     return (item ~= "") and item or nil
    end
    idx += 1
   end
  end
  return nil
 end

 local function getPlaceItemId()
  local hs = getHotbarSlotId(BP.slot)
  if hs then
   slotCache[BP.slot] = hs; lastKnownSlotId[BP.slot] = hs
   return hs
  end
  if slotCache[BP.slot] then return slotCache[BP.slot] end
  Input.tapKey(Input.slotKeyCode(BP.slot))
  task.wait(BPSpeed.slotSwitchDelay)
  local t0 = os.clock()
  while alive and os.clock() - t0 < BPSpeed.slotVerifyDelay do
   if LocalPlayer:GetAttribute("HotbarTool") == "Item" and LocalPlayer:GetAttribute("HotbarItem") ~= nil then break end
   task.wait(0.02)
  end
  local held = LocalPlayer:GetAttribute("HotbarItem")
  if LocalPlayer:GetAttribute("HotbarTool") == "Item" and held then
   slotCache[BP.slot] = held; lastKnownSlotId[BP.slot] = held; return held
  end
  return nil
 end

 local function punchKey()
  local name = LocalPlayer:GetAttribute("Set_punchKey")
  local ok, kc = pcall(function() return Enum.KeyCode[typeof(name) == "string" and name or "F"] end)
  return (ok and kc) or Enum.KeyCode.F
 end
 local function useAttrMode(why)
  if Shared.keyMode == "ATTR" then return end
  Input.sendKey(false, punchKey()); Shared.keyMode = "ATTR"; Shared.refreshBPInfo()
  if punching then LocalPlayer:SetAttribute("KeyPunchHeld", true) end
  Shared.bpStatus(why)
 end
 local function punchSet(on)
  if on == punching then return end
  punching = on
  if Shared.keyMode == "ATTR" then LocalPlayer:SetAttribute("KeyPunchHeld", on); return end
  if not Input.sendKey(on, punchKey()) then
   useAttrMode("Tombol virtual gagal, pakai KeyPunchHeld")
   LocalPlayer:SetAttribute("KeyPunchHeld", on); return
  end
  if on then
   task.delay(0.45, function()
    if alive and punching and Shared.keyMode == "VIM" and LocalPlayer:GetAttribute("KeyPunchHeld") ~= true then
     useAttrMode("Tombol virtual tidak terbaca, pindah ke KeyPunchHeld")
    end
   end)
  end
 end

 local function aimAt(gx, gy)
  local cam = Workspace.CurrentCamera
  if not (cam and BC) then return false, "modul belum siap" end
  for _ = 1, 3 do
   local w = BC.CellToWorld(gx, gy)
   local v, on = cam:WorldToViewportPoint(Vector3.new(w.X, w.Y, BC.PlaneZ or w.Z))
   if not on then return false, "tile di luar layar" end
   local target = Vector2.new(v.X, v.Y) + aimOffset
   if not Input.moveMouse(target.X, target.Y) then return false, "mouse virtual gagal" end
   task.wait(0.03)
   local m = UserInputService:GetMouseLocation()
   local ray = cam:ViewportPointToRay(m.X, m.Y)
   if math.abs(ray.Direction.Z) >= 1e-4 then
    local t = ((BC.PlaneZ or 0) - ray.Origin.Z) / ray.Direction.Z
    if t >= 0 then
     local p = ray.Origin + ray.Direction * t
     local cx, cy = BC.WorldToCell(p.X, p.Y)
     if cx == gx and cy == gy then return true, target end
    end
   end
   local diff = target - m
   if diff.Magnitude > 150 then return false, "kursor tidak mengikuti mouse" end
   aimOffset = diff
  end
  return false, "kursor meleset"
 end

 local function stopPlacing() if placing then Input.sendMouseRaw(false, placeX, placeY); placing = false; placeCell = nil end end
 local function stopClickBreak() if clickBreaking then Input.sendMouseRaw(false, breakClickX, breakClickY); clickBreaking = false; breakCell = nil end end
 local function bpReleaseAll()
  punchSet(false); stopPlacing(); stopClickBreak()
  slotChosen = false; autoStage = 1; breakStallStart = 0; placePhaseStart = 0
  bpPhase = nil; lastOccs = nil; lastAction = nil
 end

 local lastLayerIsBack = Shared.activeLayerIsBack

 -- FIX: Fungsi untuk cek apakah blok adalah blok khusus (Fish Tank, Sign, dll)
 local function isSpecialBlock(blockId)
  if not blockId then return false end
  if SpecialBreakBlocks[blockId] then return true end
  local def = BC and BC.ById and BC.ById[blockId]
  if def and (def.FishTank or def.TankPort) then return true end
  return string.find(tostring(blockId), "FishTank", 1, true) ~= nil
 end

 -- FIX: Fungsi untuk break blok khusus via remote (Fish Tank, Sign dll butuh Hit remote langsung)
 local function breakSpecialBlock(target)
  if not BA or not target then return false end
  local fg = WG.get(target.x, target.y, false)
  local bg = WG.get(target.x, target.y, true)
  local blockId = fg or bg
  if blockId and isSpecialBlock(blockId) then
   local now = os.clock()
   local hitCdBase = 0.20 * (tonumber(LocalPlayer:GetAttribute("MaladyPunch")) or 1) * (tonumber(LocalPlayer:GetAttribute("BuffPunch")) or 1) + 0.005
   local hitCd = math.max(BPSpeed.turboHitCdMin, hitCdBase)
   if (now - lastHit) >= hitCd then
    lastHit = now
    BA:FireServer("Hit", target.x, target.y)
    Shared.bpStatus("Break Special: " .. tostring(blockId) .. " @ (" .. target.x .. "," .. target.y .. ")")
    return true
   end
  end
  return false
 end

 local function bpStep()
  if not BC then Shared.bpStatus("BlockConfig belum siap"); bpReleaseAll(); return end
  if (not Shared.anchorLocked or not Shared.lockedCx or not Shared.lockedCy) and not lockAnchor() then
   Shared.bpStatus("Karakter belum siap"); bpReleaseAll(); return
  end

  if BP.autoPlace then
   local idHeld = slotCache[BP.slot]
   if not idHeld then
    idHeld = getPlaceItemId() or lastKnownSlotId[BP.slot]
   end
   if idHeld and BC.ById and BC.ById[idHeld] then
    Shared.activeLayerIsBack = (BC.ById[idHeld].Layer == "Back")
   else
    local curItem = LocalPlayer:GetAttribute("HotbarItem")
    if curItem and BC.ById and BC.ById[curItem] then
     Shared.activeLayerIsBack = (BC.ById[curItem].Layer == "Back")
    end
   end
  end

  local cells = {}
  for d = 1, BP.width do
   local gx = Shared.lockedCx + Shared.lockedDir * d
   if BC.InBounds(gx, Shared.lockedCy) then
    local fg = WG and WG.get(gx, Shared.lockedCy, false)
    local def = fg and BC.ById and BC.ById[fg]
    -- FIX: Jangan break di Bedrock atau Lock, TAPI Fish Tank/Sign dll tetap masuk target
    if fg == "Bedrock" or (def and def.Lock and not isSpecialBlock(fg)) then break end
    table.insert(cells, { x = gx, y = Shared.lockedCy })
   end
  end
  if #cells == 0 then Shared.bpStatus("Terhalang batas / Lock"); bpReleaseAll(); return end

  local occs, texts, anyOcc, allOcc = {}, {}, false, true
  local breakOnly = BP.autoBreak and not BP.autoPlace
  local detectedBackInBreak = false
  for i, c in ipairs(cells) do
   if not WG then Shared.bpStatus("WorldGrid tidak ada"); bpReleaseAll(); return end
   if breakOnly then
    local okF, vF = pcall(WG.get, c.x, c.y, false)
    local okB, vB = pcall(WG.get, c.x, c.y, true)
    if not okF and not okB then Shared.bpStatus("WorldGrid error"); bpReleaseAll(); return end
    local v = vF or vB
    if (not vF) and vB then detectedBackInBreak = true end
    occs[i] = v and true or false
    if occs[i] then anyOcc = true else allOcc = false end
    texts[i] = v and tostring(v) or "kosong"
   else
    local ok, v = pcall(WG.get, c.x, c.y, Shared.activeLayerIsBack)
    if not ok then Shared.bpStatus("WorldGrid error"); bpReleaseAll(); return end
    occs[i] = v and true or false
    if occs[i] then anyOcc = true else allOcc = false end
    texts[i] = v and tostring(v) or "kosong"
   end
  end
  if breakOnly then Shared.activeLayerIsBack = detectedBackInBreak end
  if Shared.activeLayerIsBack ~= lastLayerIsBack then
   lastLayerIsBack = Shared.activeLayerIsBack
   lastOccs = nil
  end
  Shared.bpFrontText = table.concat(texts, ", "); Shared.refreshBPInfo()

  local broke = false
  if lastOccs then
   for i = 1, #occs do
    if lastOccs[i] ~= nil and lastOccs[i] ~= occs[i] then
     if lastOccs[i] == true and lastAction == "break" then bpStats.broken += 1; broke = true; Shared.updateBPStats()
     elseif lastOccs[i] == false and lastAction == "place" then bpStats.placed += 1; Shared.updateBPStats() end
    end
   end
  end
  if broke then breakStallStart = os.clock() end

  local movedAway = not isAtAnchor()
  local mode = (movedAway and "TURBO") or BP.mode
  if BP.autoBreak and not BP.autoPlace then bpPhase = "break"
  elseif BP.autoPlace and not BP.autoBreak then bpPhase = "place"
  elseif bpPhase == nil then bpPhase = anyOcc and "break" or "place"
  elseif bpPhase == "break" and not anyOcc then bpPhase = "place"; placePhaseStart = os.clock()
  elseif bpPhase == "place" and allOcc then bpPhase = "break"; breakStallStart = os.clock()
  elseif bpPhase == "place" and anyOcc and placePhaseStart > 0 and (os.clock() - placePhaseStart) > (mode == "TURBO" and 0.8 or 2.0) then
   bpPhase = "break"; breakStallStart = os.clock()
  elseif bpPhase == "place" and not anyOcc and placePhaseStart > 0 and (os.clock() - placePhaseStart) > 0.9 then
   slotCache[BP.slot] = nil; placePhaseStart = os.clock()
  end

  local now = os.clock()
  -- SPEED: Hit cooldown berdasarkan mode
  local hitCdBase = 0.20 * (tonumber(LocalPlayer:GetAttribute("MaladyPunch")) or 1) * (tonumber(LocalPlayer:GetAttribute("BuffPunch")) or 1) + 0.005
  local hitCd = (mode == "TURBO") and math.max(BPSpeed.turboHitCdMin, hitCdBase) or math.max(BPSpeed.legitHitCdMin, hitCdBase)
  local placeCd = (mode == "TURBO") and BPSpeed.turboPlaceCd or BPSpeed.legitPlaceCd

  if bpPhase == "break" then
   stopPlacing(); slotChosen = false; placePhaseStart = 0
   if anyOcc then
    if breakStallStart == 0 then breakStallStart = now end
    local target
    for i, c in ipairs(cells) do if occs[i] then target = c; break end end
    lastAction = "break"

    -- FIX: Cek apakah target adalah blok khusus (Fish Tank, Sign dll)
    local targetBlockId = nil
    if target then
     local fg = WG.get(target.x, target.y, false)
     local bg = WG.get(target.x, target.y, true)
     targetBlockId = fg or bg
    end
    local isSpecial = targetBlockId and isSpecialBlock(targetBlockId)

    if mode == "TURBO" then
     punchSet(false); stopClickBreak()
     if not BA then Shared.bpStatus("BlockAction tidak ada"); return end
     if target and (now - lastHit) >= hitCd then
      -- FIX: Untuk blok khusus, selalu coba remote Hit langsung
      if isSpecial then
       breakSpecialBlock(target)
      else
       lastHit = now; BA:FireServer("Hit", target.x, target.y)
       Shared.bpStatus((movedAway and "Jarak Jauh Break: " or "Turbo Break: ") .. Shared.bpFrontText)
      end
     end
    elseif mode == "CLICK" then
     punchSet(false); ensureTool("Punch", "Wrench")
     if target then
      if clickBreaking and breakCell and (breakCell.x ~= target.x or breakCell.y ~= target.y) then stopClickBreak(); return end
      if not clickBreaking then
       local ok, info = aimAt(target.x, target.y)
       if not ok then Shared.bpStatus("Pecah: " .. tostring(info)); task.wait(BPSpeed.clickAimRetryDelay); return end
       breakClickX, breakClickY = info.X, info.Y
       Input.sendMouseRaw(true, breakClickX, breakClickY); clickBreaking = true; breakCell = target
      end
     end
    else
     local stalled = now - breakStallStart
     if autoStage == 1 and stalled > BPSpeed.stage1Timeout then autoStage = 2; breakStallStart = now
     elseif autoStage == 2 and stalled > BPSpeed.stage2Timeout then autoStage = 3; breakStallStart = now end
     if autoStage == 3 then
      punchSet(false); stopClickBreak()
      if target and BA and (now - lastHit) >= hitCd then
       lastHit = now; BA:FireServer("Hit", target.x, target.y); Shared.bpStatus("Direct Hit: " .. Shared.bpFrontText)
      end
     elseif autoStage == 2 then
      punchSet(false); ensureTool("Punch", "Wrench")
      if target and not clickBreaking then
       local ok, info = aimAt(target.x, target.y)
       if ok then breakClickX, breakClickY = info.X, info.Y; Input.sendMouseRaw(true, breakClickX, breakClickY); clickBreaking = true; breakCell = target end
      end
     else
      stopClickBreak(); punchSet(true); Shared.bpStatus("KeyPunch: " .. Shared.bpFrontText)
     end
    end
   else
    punchSet(false); stopClickBreak(); breakStallStart = 0; lastAction = nil
    Shared.bpStatus("Semua tile target kosong, menunggu...")
   end
  else
   punchSet(false); stopClickBreak(); breakStallStart = 0
   if placePhaseStart == 0 then placePhaseStart = now end
   local target
   for i = #cells, 1, -1 do if not occs[i] then target = cells[i]; break end end
   if target then
    lastAction = "place"
    if mode == "TURBO" then
     if not BA then Shared.bpStatus("BlockAction tidak ada"); return end
     local itemId = getPlaceItemId()
     if not itemId then
      if BP.autoBreak and anyOcc then
       bpPhase = "break"; breakStallStart = now; lastOccs = occs; return
      end
      Shared.bpStatus("Slot " .. BP.slot .. " kosong / habis"); task.wait(0.2); return
     end
     local def = BC.ById and BC.ById[itemId]
     if def and def.Usable and not def.SprayHours and not def.Bait then Shared.bpStatus("Item slot " .. BP.slot .. " bukan blok"); task.wait(0.25); return end
     if (now - lastPlace) >= placeCd then
      lastPlace = now; BA:FireServer("Place", target.x, target.y, itemId)
      Shared.bpStatus((movedAway and "Jarak Jauh Place: " or "Turbo Place: ") .. tostring(itemId))
     end
    else
     if not slotChosen then ensureBlockSlot(); slotChosen = true; return end
     if placing and placeCell and (placeCell.x ~= target.x or placeCell.y ~= target.y) then stopPlacing(); return end
     if not placing then
      local ok, info = aimAt(target.x, target.y)
      if not ok then Shared.bpStatus("Taruh: " .. tostring(info)); task.wait(0.25); return end
      placeX, placeY = info.X, info.Y; Input.sendMouseRaw(true, placeX, placeY)
      placing = true; placeCell = target; placeStart = now; Shared.bpStatus("Menaruh blok...")
     elseif now - placeStart > BPSpeed.placeTimeout then
      stopPlacing(); slotChosen = false; Shared.bpStatus("Taruh timeout"); task.wait(0.15)
     end
    end
   else
    stopPlacing(); lastAction = nil; Shared.bpStatus("Semua tile target terisi")
   end
  end
  lastOccs = occs
 end

 task.spawn(function()
  while alive do
   if BP.autoBreak or BP.autoPlace then
    RunService.Heartbeat:Wait()
    local ok, err = pcall(bpStep)
    if not ok then bpReleaseAll(); Shared.bpStatus("Error: " .. tostring(err)); task.wait(0.5) end
   else
    if Shared.anchorLocked then unlockAnchor() end
    if punching or placing or clickBreaking or lastOccs ~= nil then bpReleaseAll(); Shared.bpStatus("Dimatikan") end
    task.wait(0.1)
   end
  end
 end)

 Shared.ensurePunchTool = function() return ensureTool("Punch", "Wrench") end
 Shared.ensureWrenchTool = function() return ensureTool("Wrench", "Punch") end
 Shared.aimAt = aimAt
 function Shared.setSlot(n)
  BP.slot = math.clamp(n, 2, 9); table.clear(slotCache); slotChosen = false
  if Shared.slotLabel then Shared.slotLabel.Text = tostring(BP.slot) end
 end
 function Shared.setWidth(n)
  local maxW = (BC and type(BC.ActionRange) == "number") and math.clamp(BC.ActionRange, 1, 2) or 2
  BP.width = math.clamp(n, 1, maxW); lastOccs = nil; if Shared.widthLabel then Shared.widthLabel.Text = BP.width .. " tile" end
 end
 function Shared.bpOnBreakToggle(on)
  if on then table.clear(slotCache); autoStage = 1; breakStallStart = 0; lastOccs = nil; if not Shared.anchorLocked then lockAnchor() end
  elseif not BP.autoPlace then unlockAnchor() end
 end
 function Shared.bpOnPlaceToggle(on)
  if on then table.clear(slotCache); slotChosen = false; placePhaseStart = 0; lastOccs = nil; if not Shared.anchorLocked then lockAnchor() end
  elseif not BP.autoBreak then unlockAnchor() end
 end
 function Shared.bpToggleDir()
  if Shared.anchorLocked then
   Shared.lockedDir = (Shared.lockedDir == 1) and -1 or 1; Shared.manualDir = Shared.lockedDir; bpReleaseAll()
  else
   Shared.manualDir = (Shared.manualDir == nil and 1) or (Shared.manualDir == 1 and -1) or nil
   Shared.lockedDir = Shared.manualDir or ((LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1)
  end
  Shared.refreshDirBtn(); Shared.refreshBPInfo()
 end
 function Shared.bpReLock() lockAnchor(); bpReleaseAll(); Shared.bpStatus("Posisi baru dikunci") end
 function Shared.bpCycleMode()
  BP.mode = (BP.mode == "TURBO" and "LEGIT") or (BP.mode == "LEGIT" and "CLICK") or "TURBO"
  autoStage = 1; breakStallStart = 0; punchSet(false); stopPlacing(); stopClickBreak()
 end
 table.insert(CleanupList, function() unlockAnchor(); pcall(bpReleaseAll) end)
end

------------------------------------------------------------
-- 4. ENGINE B: AUTO FISH (v2.9 + SILENT INSTANT LAND) - SPEED OPTIMIZED
------------------------------------------------------------
do
 local FA, PERFECT, ACCEL, LATENCY = Mods.FishingAction, Mods.PERFECT, Mods.ACCEL, Mods.LATENCY

 -- ========== SPEED CONFIGURATION (Engine B - Auto Fish) ==========
 local FishSpeed = {
  castPressDelay = 0.01,         -- Delay sebelum press (instantCatch mode, default 0.02)
  castChargeTimeout = 0.45,      -- Timeout waiting for charge (default 0.55)
  perfectLeadFactor = 1.05,      -- Faktor lead time perfect cast (default 1.1)
  instantLandDelay = 0.3,        -- Delay sebelum instant land (default 0.4)
  instantLandInterval = 0.1,     -- Interval coba instant land (default 0.15)
  recastDelayMin = 0.03,         -- Min delay auto recast (default 0.05)
  recastDelayMax = 1.0,          -- Max delay auto recast (default 1.4)
  minigameSuppressTime = 0.8,    -- Waktu suppress minigame (default 1.2)
  failRecastDelay = 0.3,         -- Delay recast setelah fail (default 0.5)
 }
 -- ===============================================================

 local fishDown, fishHeldPos = false, nil
 local lastClickPos, lastClickTime, recastPos = nil, 0, nil
 local castJob, castFill, avgDt, lastPerfectTime, failCount, awaitingCastSince = nil, nil, 1 / 60, 0, 0, nil
 local refs, reelHolding, lastX, vEst, fightStartClock = nil, false, nil, 0, 0
 local instantLandedThisFight, lastInstantLandAttempt, lastProgScale, suppressMinigameUntil = false, 0, 0.3, 0
 local fightSeen, prevState, lastCycleEnd, pendingRecastAt, pendingSince = false, LocalPlayer:GetAttribute("FishState"), 0, nil, 0

 local function fishDownFn(pos)
  fishHeldPos = pos or Input.screenCenter()
  if Input.sendMouseRaw(true, fishHeldPos.X, fishHeldPos.Y, false) then fishDown = true; return true end
  return false
 end
 local function fishUpFn()
  local p = fishHeldPos or Input.screenCenter()
  Input.sendMouseRaw(false, p.X, p.Y, false)
  if mouse1release and (Input.mode == "EXEC" or not Input.vimWorked) then pcall(mouse1release) end
  fishDown = false
 end

 track(UserInputService.InputBegan:Connect(function(inp, gp)
  if not gp and inp.UserInputType == Enum.UserInputType.MouseButton1 and (os.clock() - Input.lastScriptMouseClock >= 0.35) then
   lastClickPos = UserInputService:GetMouseLocation(); lastClickTime = os.clock()
  end
 end))
 track(UserInputService.InputEnded:Connect(function(inp)
  if inp.UserInputType == Enum.UserInputType.MouseButton1 and (os.clock() - Input.lastScriptMouseClock >= 0.15) then
   if castJob and not castJob.sawCharge and not castJob.sawPower then
    castJob = nil
    if fishDown then fishUpFn() end
   end
  end
 end))

 local function findCastFill()
  local pg = LocalPlayer:FindFirstChild("PlayerGui")
  local bb = pg and pg:FindFirstChild("CastMeter")
  if not bb then return nil end
  for _, d in ipairs(bb:GetDescendants()) do
   if d:IsA("Frame") and d.AnchorPoint.X == 0 and d.AnchorPoint.Y == 1 then return d end
  end
  return nil
 end

 local function startCastJob()
  if castJob then return end
  local now = os.clock()
  local holding = fishDown or UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
  castJob = {
   start = now, pressed = holding, pressAt = now + (Fish.instantCatch and 0.02 or (0.15 + math.random() * 0.2)),
   pressTime = holding and now or nil, prev = 0, lastP = 0, sawPower = false, sawCharge = false, chargeStart = nil, tries = 0,
  }
  Shared.fishStatus(holding and "Lempar: menunggu puncak..." or "Lempar: bersiap klik...")
 end

 track(RunService.RenderStepped:Connect(function(dt)
  if not alive then return end
  avgDt = avgDt + (math.min(dt, 0.1) - avgDt) * 0.1
  local job = castJob
  if not job then return end
  local now = os.clock()
  if not Fish.autoCast then if fishDown then fishUpFn() end; castJob = nil; Shared.fishStatus("Auto Lempar dimatikan"); return end
  if now - job.start > 12 then if fishDown then fishUpFn() end; castJob = nil; Shared.fishStatus("Lempar timeout"); return end
  if not job.pressed then
   if now < job.pressAt then return end
   if not fishDownFn() then castJob = nil; Shared.fishStatus("GAGAL klik virtual"); return end
   job.pressed = true; job.pressTime = now; return
  end
  if not (castFill and castFill.Parent) then castFill = findCastFill() end
  local charging = LocalPlayer:GetAttribute("CastCharge")
  if charging then job.sawCharge = true; if not job.chargeStart then job.chargeStart = now end end

  local p, ready = 0, false
  if castFill then p = castFill.Size.Y.Scale; if p > 0.001 then job.sawPower = true end; ready = job.sawPower
  elseif job.chargeStart then local x = ((now - job.chargeStart) * 1.1) % 2; p = (x <= 1) and x or (2 - x); ready = true end

  if job.sawCharge and not charging then if fishDown then fishUpFn() end; castJob = nil; return end
  if not job.sawPower and not job.sawCharge and now - job.pressTime > 0.55 then
   if fishDown then fishUpFn() end
   castJob = nil; pendingRecastAt = nil; awaitingCastSince = nil
   if Fish.autoRecast then
    Fish.autoRecast = false; Shared.refreshFishToggles(); Shared.refreshTabBadges()
   end
   Shared.fishStatus("Bait habis / gagal lempar (klik dilepas)")
   return
  end

  local rising = p > job.prev; job.prev = p; job.lastP = p
  if not ready then return end
  local lead = 1.1 * (2 * avgDt + 0.02)
  local rel = rising and (p >= math.max(PERFECT + 0.02, math.min(0.97, 1 - lead))) or (p >= PERFECT + lead + 0.01)
  if not rel then return end
  fishUpFn(); castJob = nil
  local releasedAt = now
  Shared.fishStatus(string.format("Lempar di %.2f, menunggu...", p))
  task.delay(1.2, function()
   if alive and LocalPlayer:GetAttribute("FishState") ~= "fight" then
    Shared.fishStatus(string.format(lastPerfectTime >= releasedAt and "Lempar PERFECT (%.2f)" or "Lempar biasa (%.2f)", p))
   end
  end)
 end))

 track(LocalPlayer:GetAttributeChangedSignal("CastRequest"):Connect(function()
  if typeof(LocalPlayer:GetAttribute("CastRequest")) ~= "string" then return end
  failCount = 0; awaitingCastSince = nil; fishStats.casts += 1; Shared.updateFishStats()
  if lastClickPos and os.clock() - lastClickTime < 2.5 then recastPos = lastClickPos end
  if Fish.autoCast then startCastJob() end
 end))
 track(LocalPlayer:GetAttributeChangedSignal("CastPerfect"):Connect(function()
  lastPerfectTime = os.clock(); fishStats.perfect += 1; Shared.updateFishStats()
 end))

 local function findMinigame()
  local pg = LocalPlayer:FindFirstChild("PlayerGui")
  local gui = pg and pg:FindFirstChild("FishingMinigame")
  local panel = gui and gui:FindFirstChildWhichIsA("Frame")
  local inner = panel and panel:FindFirstChildWhichIsA("Frame")
  if not inner then return nil end
  local tr, lbl, pf
  for _, c in ipairs(inner:GetChildren()) do
   if c:IsA("Frame") and c.Size.Y.Offset == 34 and not tr then tr = c
   elseif c:IsA("Frame") and c.Size.Y.Offset == 6 and not pf then
    for _, s in ipairs(c:GetChildren()) do if s:IsA("Frame") and s.Size.Y.Scale == 1 then pf = s; break end end
   elseif c:IsA("TextLabel") and c.Size.Y.Offset == 36 and not lbl then lbl = c end
  end
  if not tr then return nil end
  local bar, marker
  for _, c in ipairs(tr:GetChildren()) do
   if c:IsA("Frame") then if c.ZIndex == 2 then bar = c elseif c.ZIndex == 4 then marker = c end end
  end
  return (bar and marker) and { gui = gui, panel = panel, label = lbl, bar = bar, marker = marker, progFill = pf } or nil
 end

 local function setReelHold(want)
  if want and not reelHolding then if fishDownFn() then reelHolding = true end
  elseif not want and reelHolding then fishUpFn(); reelHolding = false end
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
     local ls = mg:FindFirstChild("Lose")
     if ls and ls:IsA("Sound") and ls.IsPlaying then ls:Stop() end
     if refs and refs.label and refs.label.Text == "The fish got away..." then refs.label.Text = "" end
    end
    local hb = pg:FindFirstChild("BlockHotbar")
    if hb and not hb.Enabled then hb.Enabled = true end
   end
  end

  if isFight and Fish.instantCatch and FA and fightStartClock > 0 and (now - fightStartClock) >= 0.40 and (now - lastInstantLandAttempt) >= 0.15 then
   lastInstantLandAttempt = now; instantLandedThisFight = true; FA:FireServer("Land")
  end

  if (Fish.autoReel or Fish.instantCatch) and isFight then
   if not (refs and refs.bar.Parent and refs.marker.Parent) then refs = findMinigame() end
   if refs and refs.panel.Visible then
    if refs.progFill then lastProgScale = refs.progFill.Size.X.Scale end
    local txt = refs.label and refs.label.Text or ""
    if txt ~= "GOT IT!" and txt ~= "The fish got away..." then
     local x, net, fx = refs.bar.Position.X.Scale, refs.bar.Size.X.Scale, refs.marker.Position.X.Scale
     if lastX then
      local v = math.clamp((x - lastX) / math.max(dt, 1 / 240), -1.5, 1.5)
      vEst = vEst + (v - vEst) * 0.6
      local target = math.clamp(fx, net / 2, 1 - net / 2)
      setReelHold((x + net / 2 + vEst * LATENCY + vEst * math.abs(vEst) / (2 * ACCEL)) < target)
     end
     lastX = x; return
    end
   end
  end
  setReelHold(false); lastX = nil; vEst = 0
 end))

 track(LocalPlayer:GetAttributeChangedSignal("FishState"):Connect(function()
  local st = LocalPlayer:GetAttribute("FishState")
  if st == "fight" then
   fightSeen = true; instantLandedThisFight = false; lastProgScale = 0.3
   fightStartClock = os.clock(); lastInstantLandAttempt = 0
   Shared.fishStatus(Fish.instantCatch and "Ikan nyangkut! Silent Instant Catch..." or "Ikan menggigit! Menarik...")
  end
  if (prevState == "fight" and st ~= "fight") or (st == nil and prevState ~= nil) then
   local now = os.clock()
   if now - lastCycleEnd >= 0.35 then
    lastCycleEnd = now
    if Fish.instantCatch then suppressMinigameUntil = now + 1.2 end
    pendingRecastAt = now + (Fish.instantCatch and 0.05 or (2.2 + math.random() * 1.4))
    pendingSince = now
    if fightSeen then
     local didInst, finalProg = instantLandedThisFight, lastProgScale
     fightSeen = false; instantLandedThisFight = false; fightStartClock = 0
     task.delay(0.12, function()
      local txt = refs and refs.label and refs.label.Text or ""
      if txt == "GOT IT!" or (didInst and finalProg > 0.05) then
       fishStats.caught += 1; Shared.fishStatus(didInst and "Instant Catch! Ikan didapat!" or "Ikan didapat!")
      elseif txt == "The fish got away..." or finalProg <= 0.05 then
       fishStats.lost += 1; Shared.fishStatus("Ikan lepas")
      end
      Shared.updateFishStats()
     end)
    end
   end
  end
  prevState = st
 end))

 task.spawn(function()
  while alive do
   task.wait(0.03)
   local now = os.clock()
   if awaitingCastSince and now - awaitingCastSince > 4 then
    awaitingCastSince = nil; failCount += 1
    if failCount >= 3 then
     Fish.autoRecast = false; Shared.refreshFishToggles(); Shared.refreshTabBadges()
     Shared.fishStatus("Lempar ulang dimatikan (3x gagal)")
    else
     pendingRecastAt = now + (Fish.instantCatch and 0.5 or (2 + math.random() * 1.5)); pendingSince = now
    end
   end
   if pendingRecastAt and Fish.autoCast and Fish.autoRecast then
    if not recastPos then Shared.fishStatus("Klik air sekali dulu agar posisi terekam"); pendingRecastAt = nil
    elseif now - pendingSince > 25 then pendingRecastAt = nil
    elseif now >= pendingRecastAt and LocalPlayer:GetAttribute("FishState") == nil and not LocalPlayer:GetAttribute("CastCharge") and not castJob and not fishDown and not awaitingCastSince then
     pendingRecastAt = nil; awaitingCastSince = now; Shared.fishStatus("Lempar ulang...")
     task.spawn(function()
      if not fishDownFn(recastPos) then awaitingCastSince = nil; Shared.fishStatus("GAGAL klik virtual"); return end
      local t = os.clock()
      while alive and not castJob and not LocalPlayer:GetAttribute("CastCharge") and os.clock() - t < 0.45 do task.wait() end
      if not castJob then
       if fishDown then fishUpFn() end
       if not LocalPlayer:GetAttribute("CastCharge") then
        awaitingCastSince = nil; pendingRecastAt = nil
        Fish.autoRecast = false; Shared.refreshFishToggles(); Shared.refreshTabBadges()
        Shared.fishStatus("Bait habis / lempar gagal (Auto Lempar Ulang OFF)")
       end
      end
     end)
    end
   end
  end
 end)

 function Shared.fishForceRelease()
  castJob = nil; pendingRecastAt = nil; awaitingCastSince = nil
  if reelHolding or fishDown then pcall(fishUpFn) end
  reelHolding = false
 end
 table.insert(CleanupList, Shared.fishForceRelease)
end

------------------------------------------------------------
-- 5. ENGINE C: AUTO SURGERY v3.5 (Full 14 Diagnoses + 4 Maladies)
------------------------------------------------------------
do
 local BC, WG, SA, BGet, BSync = Mods.BlockConfig, Mods.WorldGrid, Mods.SurgeryAction, Mods.BackpackGet, Mods.BackpackSync
 local DiagByName = {}
 if BC and BC.Surgery then
  for _, tbl in ipairs({ "Diagnoses", "Maladies" }) do
   local list = BC.Surgery[tbl]
   if typeof(list) == "table" then
    for _, def in pairs(list) do if typeof(def) == "table" and def.Name then DiagByName[def.Name] = def end end
   end
  end
 end

 local surgBackpack, surgSessionOpen, surgGx, surgGy = {}, false, nil, nil
 local surgState, labKitDone, forceToolNext, countedResult = nil, false, nil, false
 local lastActionAt, lastOpenedAt, failStreak, lastWrenchAt = 0, 0, 0, 0
 local guards = { antiBioCap = false, antiBioNoDrop = 0, closeAntiBioStop = false, closeAntiNoDrop = 0, antiSeptCap = false, transCap = false, sameTool = nil, sameCount = 0, preFixOps = 0, everCut = false, incDone = false }

 local function resetSessionVars()
  surgState = nil; labKitDone = false; forceToolNext = nil; countedResult = false; failStreak = 0
  guards = { antiBioCap = false, antiBioNoDrop = 0, closeAntiBioStop = false, closeAntiNoDrop = 0, antiSeptCap = false, transCap = false, sameTool = nil, sameCount = 0, preFixOps = 0, everCut = false, incDone = false }
 end

 local function refreshBag()
  if not BGet then return end
  local ok, data = pcall(function() return BGet:InvokeServer() end)
  if ok and typeof(data) == "table" then surgBackpack = data end
 end
 task.spawn(refreshBag)
 if BSync then track(BSync.OnClientEvent:Connect(function(d) if typeof(d) == "table" then surgBackpack = d end end)) end

 local function hideSurgUI()
  local pg = LocalPlayer:FindFirstChild("PlayerGui")
  local sg = pg and pg:FindFirstChild("SurgeryUI")
  if sg and sg.Enabled then sg.Enabled = false end
 end

 local function readUISnap(ignoreEn)
  local pg = LocalPlayer:FindFirstChild("PlayerGui")
  local sg = pg and pg:FindFirstChild("SurgeryUI")
  if not sg or (not ignoreEn and not sg.Enabled) then return nil end
  local mp
  for _, ch in ipairs(sg:GetChildren()) do if ch:IsA("Frame") and ch.Size == UDim2.fromOffset(880, 540) then mp = ch; break end end
  if not mp then return nil end
  local lc, tc, logL, skT
  for _, ch in ipairs(mp:GetChildren()) do
   if ch:IsA("Frame") then
    if ch.Size == UDim2.fromOffset(372, 392) then lc = ch
    elseif ch.Size == UDim2.fromOffset(476, 392) then tc = ch
    elseif ch.Size == UDim2.new(1, 0, 0, 60) then
     for _, d in ipairs(ch:GetDescendants()) do if d:IsA("TextLabel") and d.TextXAlignment == Enum.TextXAlignment.Right and d.Text:find("/", 1, true) then skT = d.Text end end
    elseif ch.Size == UDim2.new(1, -168, 0, 50) then
     local s = ch:FindFirstChildWhichIsA("TextLabel"); if s then logL = s end
    end
   end
  end
  if not (lc and tc) then return nil end
  local diagT, pulseT, badges = "", "", {}
  for _, ch in ipairs(lc:GetChildren()) do
   if ch:IsA("TextLabel") and ch.Position == UDim2.fromOffset(102, 30) then diagT = ch.Text
   elseif ch:IsA("Frame") and ch.Size == UDim2.fromOffset(348, 60) then
    for _, s in ipairs(ch:GetChildren()) do if s:IsA("TextLabel") and s.Position == UDim2.new(1, -104, 0, 30) then pulseT = s.Text; break end end
   elseif ch:IsA("Frame") and ch.Size == UDim2.fromOffset(348, 156) then
    for _, cell in ipairs(ch:GetChildren()) do
     if cell:IsA("Frame") then
      local k, v
      for _, l in ipairs(cell:GetChildren()) do
       if l:IsA("TextLabel") then
        if l.Position == UDim2.fromOffset(8, 2) then k = l.Text
        elseif l.Position == UDim2.fromOffset(6, 14) then v = l.Text end
       end
      end
      if k and v then badges[k] = v end
     end
    end
   end
  end
  local fixB
  for _, ch in ipairs(tc:GetChildren()) do if ch:IsA("TextButton") and ch.Size == UDim2.fromOffset(448, 40) then fixB = ch; break end end
  return {
   sg = sg, diag = diagT, skill = tonumber(string.match(skT or "", "^(%d+)")) or 0,
   pulse = pulseT, badges = badges, log = logL and logL.Text or "",
   canFix = fixB and fixB.Visible and fixB.Active or false,
  }
 end

 local function snapToState(snap)
  local b = snap.badges
  local stT = b.STATUS or ""
  if stT == "..." or stT == "" then return nil end
  local coma = (BC and BC.Surgery and BC.Surgery.ComaTurns) or 18
  local heart, slp, com = nil, 0, 0
  if stT:find("HEART STOPPED", 1, true) or snap.pulse == "FLATLINE!" then heart = tonumber(string.match(stT, "%((%d+)%)")) or 1
  elseif stT == "Near coma" then slp = coma - 3
  elseif stT:sub(1, 6) == "Asleep" then slp = tonumber(string.match(stT, "%((%d+)%)")) or 1
  elseif stT == "Coming to" then com = 1 end
  local blood = (snap.pulse == "FLATLINE!" and 0) or (snap.pulse == "Very weak" and 15) or (snap.pulse == "Weak" and 35) or (snap.pulse == "Steady" and 60) or 85
  local rM = { None = 0, ["Slowly rising"] = 1, Climbing = 2, ["Climbing fast"] = 3 }
  local dM = { Clean = 0, ["Not sanitized"] = 1, Unclean = 2, Unsanitary = 3 }
  local vM = { Clear = 0, ["Hard to see"] = 1 }
  local blM = { None = 0, Slow = 1, Bleeding = 2, ["Quick!"] = 3 }
  local incT, bonesT = b.INCISIONS or "0", b.BONES or ""
  local isU = (bonesT ~= "Use Ultrasound")
  return {
   active = true, fixed = string.find(string.lower(snap.log or ""), "now close up", 1, true) ~= nil,
   lab = false, ultra = isU, canFix = snap.canFix, diag = snap.diag, log = snap.log, skill = snap.skill,
   heart = heart, blood = blood, sleep = slp, coming = com,
   temp = tonumber(string.match(b.TEMPERATURE or "", "([%d%.]+)")) or 98.6,
   rate = rM[b.FEVER or "None"] or 0, dirt = dM[b["OPERATION SITE"] or "Clean"] or 0,
   vis = vM[b.VISIBILITY or "Clear"] or 2, bleed = blM[b.BLEEDING or "None"] or 0,
   inc = tonumber(string.match(incT, "^(%d+)")) or 0, needInc = tonumber(string.match(incT, "/%s*(%d+)")),
   broken = isU and (tonumber(string.match(bonesT, "(%d+)%s*broken")) or 0) or nil,
   shattered = isU and (tonumber(string.match(bonesT, "(%d+)%s*shattered")) or 0) or nil,
  }
 end

 track(LocalPlayer:GetAttributeChangedSignal("SurgeryRequest"):Connect(function()
  local req = LocalPlayer:GetAttribute("SurgeryRequest")
  if typeof(req) ~= "string" then return end
  local gxS, gyS = string.match(req, "^(%-?%d+),(%-?%d+),")
  local gx, gy = tonumber(gxS), tonumber(gyS)
  if not gx or not gy then return end
  surgGx, surgGy = gx, gy
  surgSessionOpen = true; resetSessionVars(); lastOpenedAt = os.clock(); lastActionAt = os.clock()
  task.spawn(refreshBag)
  if Surg.autoSolve then task.defer(hideSurgUI) end
 end))

 local function fmtInfo(st)
  if not st then return "Pasien: -" end
  local slp = st.heart and "FLAT!" or ((st.sleep or 0) > 0 and ("Slp:" .. st.sleep) or ((st.coming or 0) > 0 and "Com" or "Awk"))
  local ph = st.fixed and "FIXD" or ((st.ultra == false or st.broken == nil) and "B:?" or string.format("B:%d/%d", st.broken or 0, st.shattered or 0))
  return string.format("%s | %s | T:%.0f | V:%d | Inc:%d%s | %s | Sk:%d",
   st.diag ~= "" and st.diag or "Pasien", slp, st.temp or 98.6, st.vis or 0,
   st.inc or 0, st.needInc and ("/" .. st.needInc) or "", ph, math.floor(tonumber(st.skill) or 0))
 end

 local function stopMissing(toolId)
  refreshBag()
  if (surgBackpack[toolId] or 0) > 0 then return false end
  local name = (BC and BC.ById and BC.ById[toolId] and BC.ById[toolId].Name) or toolId
  Surg.autoSolve = false; Surg.autoWrench = false; surgSessionOpen = false
  Shared.refreshSurgToggles(); Shared.refreshTabBadges()
  Shared.surgStatus("STOK HABIS: " .. name .. " (x0)! Isi tas lalu nyalakan lagi.")
  return true
 end

 local function chooseTool(st)
  if not st or st.result ~= nil or st.active == false then return nil, nil, nil end
  local function has(id) return (surgBackpack[id] or 0) > 0 end
  if forceToolNext then
   local f = forceToolNext; forceToolNext = nil
   if has(f) then return "TOOL", f, "Dipaksa server -> " .. f end
   return nil, f, "Butuh " .. f .. " (habis)!"
  end
  if st.lab ~= nil then labKitDone = (st.lab == true)
  elseif st.log and string.find(string.lower(st.log), "lab", 1, true) then labKitDone = false end

  local coma = (BC and BC.Surgery and BC.Surgery.ComaTurns) or 18
  local sleep = st.sleep or 0
  local nearComa = sleep > (coma - 4)
  local safeAnesth = sleep <= (coma - 10)
  local isAsleep = sleep > 0
  local resleepCut = (sleep <= 1) and safeAnesth
  local blood, temp, rate, dirt, vis, bleed = st.blood or 100, st.temp or 98.6, st.rate or 0, st.dirt or 0, st.vis or 0, st.bleed or 0
  local inc, needInc, broken, shattered = st.inc or 0, st.needInc, st.broken or 0, st.shattered or 0
  local diagDef = st.diag and DiagByName[st.diag] or nil
  if inc > 0 then guards.everCut = true end
  if (needInc ~= nil and needInc > 0 and inc >= needInc) or (st.ultra == true and diagDef and diagDef.fix == false and (diagDef.shattered or 0) > 0 and shattered == 0 and guards.everCut) then
   guards.incDone = true
  end
  local needsUltra = not ((st.ultra == true) or (st.broken ~= nil))
  local boneRequired = (st.diag == "Unknown" or st.diag == "") or (diagDef and (diagDef.broken or diagDef.shattered))
  local needsFix = true
  if diagDef and diagDef.fix == false then needsFix = false end
  local isFlu = (diagDef and diagDef.flu == true) or (st.diag == "Bird Flu")
  local isFixed, canFix = (st.fixed == true), (st.canFix == true)

  -- 1. Darurat nyawa & pandangan tertutup
  if st.heart ~= nil then
   if has("SurgDefib") then return "TOOL", "SurgDefib", "Jantung berhenti -> Defibrillator" end
   return nil, "SurgDefib", "Butuh Surgical Defibrillator (habis)!"
  end
  if vis >= 2 then
   if has("SurgSponge") then return "TOOL", "SurgSponge", "Pandangan tertutup -> Sponge" end
   return nil, "SurgSponge", "Butuh Surgical Sponge (habis)!"
  end
  if blood <= 35 and not guards.transCap and has("SurgTransfusion") then
   return "TOOL", "SurgTransfusion", "Pulse kritis -> Transfusion"
  end
  if bleed >= 3 then
   if isFixed or inc == 0 then
    if has("SurgStitches") then return "TOOL", "SurgStitches", "Jahit pendarahan -> Stitches" end
    return nil, "SurgStitches", "Butuh Surgical Stitches (habis)!"
   elseif has("SurgClamp") then return "TOOL", "SurgClamp", "Pendarahan Quick! -> Clamp"
   elseif blood <= 55 and not guards.transCap and has("SurgTransfusion") then return "TOOL", "SurgTransfusion", "Darah kritis -> Transfusion" end
  end
  if blood <= 55 and (bleed >= 2 or (diagDef and diagDef.Id == "HeadInjury")) and not guards.transCap and has("SurgTransfusion") then
   return "TOOL", "SurgTransfusion", "Pulse Weak -> Transfusion"
  end

  -- 2. Bird Flu
  if isFlu then
   if not labKitDone then
    if has("SurgLabKit") then return "TOOL", "SurgLabKit", "Bird Flu -> Lab Kit" end
    return nil, "SurgLabKit", "Butuh Surgical Lab Kit (habis)!"
   end
   if rate > 0 or (temp > 100.4 and not guards.antiBioCap) then
    if has("SurgAntibiotics") then return "TOOL", "SurgAntibiotics", "Bird Flu -> Antibiotics" end
    return nil, "SurgAntibiotics", "Butuh Surgical Antibiotics (habis)!"
   end
   return nil, nil, "Menunggu Bird Flu selesai..."
  end

  -- 3. Hentikan bleed awal, bersihkan dirt, tahan bleed >= 2, & obati demam tinggi/climbing
  if bleed >= 1 and inc == 0 and (bleed >= 2 or blood <= 75 or not (boneRequired and needsUltra)) and has("SurgStitches") then
   return "TOOL", "SurgStitches", "Hentikan pendarahan awal -> Stitches"
  end
  if dirt >= 2 and not guards.antiSeptCap and has("SurgAntiseptic") then
   return "TOOL", "SurgAntiseptic", "Area kotor -> Antiseptic"
  end
  if bleed >= 2 and inc > 0 and has("SurgClamp") then
   return "TOOL", "SurgClamp", "Perlambat pendarahan -> Clamp"
  end
  if (rate >= 2 or temp >= 103.0) and (temp >= 103.0 or not guards.antiBioCap) then
   if not labKitDone and has("SurgLabKit") then return "TOOL", "SurgLabKit", "Demam tinggi -> Lab Kit"
   elseif has("SurgAntibiotics") then return "TOOL", "SurgAntibiotics", "Turunkan demam -> Antibiotics" end
  end

  -- 4. Pasien sudah Fixed (atau prosedur fix=false selesai): tutup sayatan & rapikan
  local incMet = guards.incDone or (needInc == nil) or (needInc <= 0) or (inc >= needInc)
  local readyClose = isFixed or (needsFix == false and (not canFix) and (not boneRequired or not needsUltra) and broken == 0 and shattered == 0 and incMet)
  if readyClose then
   if inc > 0 or bleed > 0 then
    if has("SurgStitches") then return "TOOL", "SurgStitches", "Menutup pasien (" .. inc .. " inc) -> Stitches" end
    return nil, "SurgStitches", "Butuh Surgical Stitches (habis)!"
   end
   if dirt >= 1 and not guards.antiSeptCap and has("SurgAntiseptic") then return "TOOL", "SurgAntiseptic", "Bersihkan akhir -> Antiseptic" end
   if (rate >= 1 or temp > 99.5) and not guards.closeAntiBioStop then
    if not labKitDone and has("SurgLabKit") then return "TOOL", "SurgLabKit", "Lab akhir (T>" .. string.format("%.0f", temp) .. ") -> Lab Kit"
    elseif has("SurgAntibiotics") then return "TOOL", "SurgAntibiotics", "Turunkan suhu akhir -> Antibiotics" end
   end
   if blood <= 50 and not guards.transCap and has("SurgTransfusion") then return "TOOL", "SurgTransfusion", "Kuatkan pulse akhir -> Transfusion" end
   return nil, nil, "Menunggu operasi selesai..."
  end

  -- 5. Ultrasound untuk diagnosa & status tulang hijau (OK)
  if needsUltra then
   if has("SurgUltrasound") then return "TOOL", "SurgUltrasound", "Cek dalam -> Ultrasound" end
   if boneRequired then return nil, "SurgUltrasound", "Butuh Surgical Ultrasound (habis)!" end
  end

  -- 6. Tulang hancur & patah (jaga tetap tidur saat ada sayatan/tindakan tulang)
  if shattered > 0 then
   if inc == 0 then
    if dirt >= 1 and not guards.antiSeptCap and has("SurgAntiseptic") then return "TOOL", "SurgAntiseptic", "Sterilisasi sebelum sayat -> Antiseptic" end
    if (not isAsleep or resleepCut) and not nearComa and has("SurgAnesthetic") then return "TOOL", "SurgAnesthetic", "Bius sebelum sayatan -> Anesthetic" end
    if not isAsleep then
     if nearComa then return nil, nil, "Near coma, menunggu..." end
     return nil, "SurgAnesthetic", "Butuh Surgical Anesthetic (habis)!"
    end
    if has("SurgScalpel") then return "TOOL", "SurgScalpel", "Sayatan untuk Pins -> Scalpel" end
    return nil, "SurgScalpel", "Butuh Surgical Scalpel (habis)!"
   else
    if (not isAsleep or resleepCut) and not nearComa and has("SurgAnesthetic") then
     return "TOOL", "SurgAnesthetic", "Jaga pasien tidur (Pins) -> Anesthetic"
    end
    if has("SurgPins") then return "TOOL", "SurgPins", "Tulang hancur (" .. shattered .. ") -> Pins" end
    return nil, "SurgPins", "Butuh Surgical Pins (habis)!"
   end
  end
  if broken > 0 then
   if needsFix == false and inc > 0 and shattered == 0 and has("SurgStitches") then
    return "TOOL", "SurgStitches", "Jahit setelah Pins -> Stitches"
   end
   if inc > 0 and (not isAsleep or resleepCut) and not nearComa and has("SurgAnesthetic") then
    return "TOOL", "SurgAnesthetic", "Jaga pasien tidur (Splint) -> Anesthetic"
   end
   if has("SurgSplint") then return "TOOL", "SurgSplint", "Tulang patah (" .. broken .. ") -> Splint" end
   return nil, "SurgSplint", "Butuh Surgical Splint (habis)!"
  end

  -- 7. Sayatan sesuai kebutuhan
  if needInc ~= nil and inc < needInc and not guards.incDone then
   if dirt >= 1 and not guards.antiSeptCap and has("SurgAntiseptic") then return "TOOL", "SurgAntiseptic", "Sterilisasi sebelum sayat -> Antiseptic" end
   if (not isAsleep or resleepCut) and not nearComa and has("SurgAnesthetic") then return "TOOL", "SurgAnesthetic", "Bius sebelum sayatan -> Anesthetic" end
   if not isAsleep then
    if nearComa then return nil, nil, "Near coma, menunggu..." end
    return nil, "SurgAnesthetic", "Butuh Surgical Anesthetic (habis)!"
   end
   if has("SurgScalpel") then return "TOOL", "SurgScalpel", string.format("Sayatan (%d/%d) -> Scalpel", inc, needInc) end
   return nil, "SurgScalpel", "Butuh Surgical Scalpel (habis)!"
  end

  -- 8. Pastikan indikator penting HIJAU sebelum FIX IT (hemat Sponge & hentikan Antibiotics bila temp mentok ~99)
  if not canFix or guards.preFixOps < 6 then
   if dirt >= 1 and not guards.antiSeptCap and has("SurgAntiseptic") then
    return "TOOL", "SurgAntiseptic", "Hijaukan Site -> Antiseptic"
   end
   if (rate >= 1 or temp > 100.4) and not guards.antiBioCap then
    if not labKitDone and has("SurgLabKit") then return "TOOL", "SurgLabKit", "Hijaukan Fever -> Lab Kit"
    elseif has("SurgAntibiotics") then return "TOOL", "SurgAntibiotics", "Hijaukan Temp/Fever -> Antibiotics" end
   end
   if bleed >= 1 and inc == 0 and has("SurgStitches") then
    return "TOOL", "SurgStitches", "Hijaukan Bleeding -> Stitches"
   end
   if blood <= 65 and not guards.transCap and has("SurgTransfusion") then
    return "TOOL", "SurgTransfusion", "Hijaukan Pulse -> Transfusion"
   end
   if inc > (needInc or 0) and has("SurgStitches") then
    return "TOOL", "SurgStitches", "Tutup sayatan berlebih -> Stitches"
   end
  end
  if (not isAsleep or (sleep <= 1 and safeAnesth)) and not nearComa and has("SurgAnesthetic") then
   return "TOOL", "SurgAnesthetic", "Hijaukan Status (tidur) -> Anesthetic"
  end

  if canFix then
   return "FIX", nil, "Semua siap/hijau -> FIX IT!"
  end
  return nil, nil, "Menunggu kondisi siap..."
 end

 local function handleResult(st)
  if not st or (st.result == nil and st.active ~= false) then return false end
  if not countedResult then
   countedResult = true
   if st.result == "success" then
    surgStats.success += 1; Shared.surgStatus("Operasi SUKSES! (Skill " .. tostring(math.floor(tonumber(st.skill) or 0)) .. "/100)")
   else
    surgStats.fail += 1; Shared.surgStatus("Operasi GAGAL: " .. tostring(st.log or "Selesai"))
   end
   Shared.updateSurgStats()
  end
  surgSessionOpen = false; surgState = nil
  if Surg.autoClose then hideSurgUI() end
  return true
 end

 local function findSurgE()
  if not (BC and WG) then return nil end
  local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
  if not hrp then return nil end
  local cx, cy = BC.WorldToCell(hrp.Position.X, hrp.Position.Y)
  local d = (LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1
  for _, off in ipairs({ { d, 0 }, { -d, 0 }, { 0, 0 }, { 0, 1 }, { 0, -1 }, { d, 1 }, { d, -1 } }) do
   local tx, ty = cx + off[1], cy + off[2]
   if BC.InBounds(tx, ty) and WG.get(tx, ty, false) == "SurgE" then return tx, ty end
  end
  return nil
 end

 task.spawn(function()
  while alive do
   if Surg.autoSolve or Surg.autoWrench then
    task.wait(0.06)
    local now = os.clock()
    if not surgSessionOpen then
     local snap = readUISnap(false)
     local req = snap and LocalPlayer:GetAttribute("SurgeryRequest")
     if typeof(req) == "string" then
      local gxS, gyS = string.match(req, "^(%-?%d+),(%-?%d+),")
      if gxS and gyS then
       surgGx, surgGy = tonumber(gxS), tonumber(gyS)
       surgState = snapToState(snap)
       if surgState then surgSessionOpen = true; countedResult = false; refreshBag() end
      end
     end
    end

    if surgSessionOpen and Surg.autoSolve then
     hideSurgUI()
     if not surgState then
      local snap = readUISnap(true)
      if snap then
       local parsed = snapToState(snap)
       if parsed then surgState = parsed; Shared.surgInfo(fmtInfo(surgState))
       elseif snap.log ~= "" and snap.log ~= "Preparing the operating table..." then Shared.surgStatus(snap.log); surgSessionOpen = false
       elseif (now - lastOpenedAt) > 2.5 then Shared.surgStatus("Timeout meja operasi"); surgSessionOpen = false
       else Shared.surgStatus("Menyiapkan meja operasi...") end
      elseif (now - lastOpenedAt) > 2.0 then surgSessionOpen = false end
     elseif surgState.result ~= nil or surgState.active == false then
      handleResult(surgState)
     elseif (now - lastActionAt) >= Surg.delay then
      local kind, tid, reason = chooseTool(surgState)
      if kind == "FIX" or (kind == "TOOL" and tid) then
       if not SA then Shared.surgStatus("SurgeryAction tidak ada"); surgSessionOpen = false
       else
        local prevSt = surgState
        Shared.surgStatus(reason)
        local ok, res = pcall(function()
         if kind == "FIX" then return SA:InvokeServer("Fix", surgGx, surgGy) end
         return SA:InvokeServer("Tool", surgGx, surgGy, tid)
        end)
        lastActionAt = os.clock()
        if ok and typeof(res) == "table" then
         if res.state then surgState = res.state; Shared.surgInfo(fmtInfo(surgState)) end
         local low = string.lower(tostring((res.state and res.state.log) or res.message or ""))
         if string.find(low, "slow", 1, true) then
          Shared.surgStatus("Slow down doctor, jeda sebentar..."); lastActionAt = os.clock() + 0.7; task.wait(0.7)
         elseif res.ok then
          failStreak = 0; surgStats.actions += 1; Shared.updateSurgStats()
          if prevSt and prevSt.canFix and kind == "TOOL" then guards.preFixOps += 1 end
          if not string.find(low, "fail", 1, true) then
           local key = kind == "FIX" and "FIX" or tid
           guards.sameCount = (guards.sameTool == key) and (guards.sameCount + 1) or 1
           guards.sameTool = key
           if prevSt and res.state then
            if tid == "SurgAntibiotics" then
             local newT, oldT = res.state.temp or 0, prevSt.temp or 0
             local newR, oldR = res.state.rate or 0, prevSt.rate or 0
             local isFluDiag = (prevSt.diag == "Bird Flu")
             if prevSt.fixed or (prevSt.inc == 0 and (prevSt.broken or 0) == 0 and (prevSt.shattered or 0) == 0) then
              if newT <= 99.5 and newR == 0 then
               guards.closeAntiBioStop = true
              elseif newR >= oldR and newT >= oldT then
               guards.closeAntiNoDrop += 1
               if guards.closeAntiNoDrop >= 2 then guards.closeAntiBioStop = true end
              else
               guards.closeAntiNoDrop = 0
              end
             elseif (newR >= oldR and newT >= oldT) or (not isFluDiag and newT <= 99.5 and newR >= oldR) then
              guards.antiBioNoDrop += 1
              if (not isFluDiag and newT <= 99.5) or guards.antiBioNoDrop >= 2 then guards.antiBioCap = true end
             else
              guards.antiBioNoDrop = 0
             end
            end
            if tid == "SurgAntiseptic" and (res.state.dirt or 0) >= (prevSt.dirt or 0) and guards.sameCount >= 2 then guards.antiSeptCap = true end
            if tid == "SurgTransfusion" and (res.state.blood or 0) <= (prevSt.blood or 0) and guards.sameCount >= 2 then guards.transCap = true end
           end
           if kind == "FIX" and res.state and not res.state.fixed and res.state.log then Shared.surgStatus("FIX: " .. tostring(res.state.log)) end
           if tid == "SurgLabKit" and (res.state == nil or res.state.lab ~= false) then labKitDone = true end
          end
          if kind == "TOOL" and tid and surgBackpack[tid] then surgBackpack[tid] = math.max(0, surgBackpack[tid] - 1) end
          if surgState and (surgState.result ~= nil or surgState.active == false) then handleResult(surgState) end
         else
          failStreak += 1; local msg = tostring(res.message or "Aksi ditolak"); local mLow = string.lower(msg); refreshBag()
          local reqMap = {
           { "sponge", "SurgSponge" }, { "lab", "SurgLabKit" }, { "ultrasound", "SurgUltrasound" },
           { "antiseptic", "SurgAntiseptic" }, { "antibiotic", "SurgAntibiotics" }, { "anesthetic", "SurgAnesthetic" },
           { "stitch", "SurgStitches" }, { "splint", "SurgSplint" }, { "pin", "SurgPins" },
           { "scalpel", "SurgScalpel" }, { "defib", "SurgDefib" }, { "transfusion", "SurgTransfusion" }, { "clamp", "SurgClamp" },
          }
          local matchedTool
          for _, p in ipairs(reqMap) do
           if string.find(mLow, p[1], 1, true) then matchedTool = p[2]; break end
          end
          if matchedTool then
           if matchedTool == "SurgLabKit" then labKitDone = false end
           if (surgBackpack[matchedTool] or 0) > 0 then forceToolNext = matchedTool; failStreak = 0; Shared.surgStatus("Server minta: " .. matchedTool)
           else stopMissing(matchedTool) end
          else
           if tid == "SurgLabKit" and prevSt and (prevSt.rate or 0) == 0 and (prevSt.temp or 98.6) <= 100.4 then
            guards.closeAntiBioStop = true; guards.antiBioCap = true
           else
            Shared.surgStatus(msg)
            if failStreak >= 5 then surgSessionOpen = false; surgState = nil else task.wait(0.45) end
           end
          end
         end
        else
         failStreak += 1; Shared.surgStatus("Gagal hubungi SurgeryAction")
         if failStreak >= 4 then surgSessionOpen = false; surgState = nil else task.wait(0.45) end
        end
       end
      elseif tid and reason and string.find(reason, "habis", 1, true) then
       if not stopMissing(tid) then Shared.surgStatus("Refresh tas...") end
       task.wait(0.25)
      elseif reason then Shared.surgStatus(reason); task.wait(0.25) end
     end
    elseif not surgSessionOpen and Surg.autoWrench and not (BP.autoBreak or BP.autoPlace) and (now - lastWrenchAt) >= 1.1 then
     local tx, ty = findSurgE()
     if tx and ty then
      lastWrenchAt = now; refreshBag(); Shared.surgStatus("Membuka Surg-E...")
      if SA then
       local ok, res = pcall(function() return SA:InvokeServer("Start", tx, ty) end)
       if ok and typeof(res) == "table" then
        if res.ok and res.state then
         surgGx, surgGy = tx, ty; resetSessionVars(); surgState = res.state; surgSessionOpen = true
         labKitDone = (res.state.lab == true); lastOpenedAt = os.clock(); lastActionAt = os.clock()
         Shared.surgInfo(fmtInfo(surgState)); Shared.surgStatus("Surg-E siap...")
        else Shared.surgStatus(tostring(res.message or "Surg-E cooldown/malpractice")); task.wait(0.6) end
       end
      elseif Shared.ensureWrenchTool and Shared.ensureWrenchTool() then
       local okAim, pos = Shared.aimAt(tx, ty)
       if okAim then Input.sendMouseRaw(true, pos.X, pos.Y); task.wait(0.05); Input.sendMouseRaw(false, pos.X, pos.Y) end
      end
     else Shared.surgStatus("Berdiri di dekat Surg-E (jarak 1 tile)") end
    elseif not surgSessionOpen then Shared.surgStatus("Menunggu Wrench pasien / Surg-E...") end
   else task.wait(0.15) end
  end
 end)

 function Shared.onSurgSolveToggle(on) if not on then surgSessionOpen = false; resetSessionVars() end end
 function Shared.setSurgDelay(v)
  Surg.delay = math.clamp(math.floor(v * 20 + 0.5) / 20, 0.25, 1.50)
  if Shared.surgDelayLabel then Shared.surgDelayLabel.Text = string.format("%.2fs", Surg.delay) end
 end
 table.insert(CleanupList, function() surgSessionOpen = false end)
end

------------------------------------------------------------
-- 5b. ENGINE D: ANTI-AFK (Idled Hook + Backup Timer)
------------------------------------------------------------
do
 local VU
 pcall(function() VU = game:GetService("VirtualUser") end)

 local function pokeAfk()
  if not Misc.antiAfk then return end
  local ok = pcall(function()
   if VU then
    VU:CaptureController()
    VU:ClickButton2(Vector2.new())
   else
    local c = Input.screenCenter()
    Input.moveMouse(c.X + 1, c.Y)
    Input.moveMouse(c.X, c.Y)
   end
  end)
  if ok then
   Misc.afkCount += 1
   if Shared.afkSubLabel then
    Shared.afkSubLabel.Text = "Anti-AFK (" .. Misc.afkCount .. "x)"
   end
  end
 end

 track(LocalPlayer.Idled:Connect(function()
  if alive and Misc.antiAfk then pokeAfk() end
 end))

 task.spawn(function()
  local lastPoke = os.clock()
  while alive do
   task.wait(15)
   if Misc.antiAfk and (os.clock() - lastPoke) >= 480 then
    lastPoke = os.clock()
    pokeAfk()
   end
  end
 end)
end

------------------------------------------------------------
-- 5c. ENGINE E: AUTO CLEAR WORLD & AUTO DIRT FARM (Legit + Cepat)
------------------------------------------------------------
do
 local BC, WG, BA, BGet, BSync = Mods.BlockConfig, Mods.WorldGrid, Mods.BlockAction, Mods.BackpackGet, Mods.BackpackSync
 local W_W = (BC and BC.Width) or 100
 local W_H = (BC and BC.Height) or 60
 local MAX_X, MAX_Y = W_W - 1, W_H - 1
 local BEDROCK_TOP = (BC and BC.BedrockTop) or 5
 local DOOR_ROW = (BC and BC.DoorRow) or 26
 local MAX_PLAT = math.min(55, MAX_Y - 2)
 local PLAT_PARITY = BEDROCK_TOP % 2
 local SURFACE_PLAT = DOOR_ROW - ((DOOR_ROW % 2 == PLAT_PARITY) and 0 or 1)

 local SpeedConfig = {
  clearScanInterval = 0.14,
  clearStuckTimeout = 2.4,
  clearSkipDuration = 12,
  dirtPlaceCd = 0.09,
  dirtJumpCd = 0.26,
  dirtStuckCheckInterval = 0.22,
  dirtStuckThreshold = 0.15,
  dirtWalkTolerance = 2.0,
 }

 local ClearSet = { Dirt = true, Rock = true, Lava = true, CaveBackground = true, DirtBackground = true }
 if BC and BC.ById then
  for id, def in pairs(BC.ById) do
   if typeof(def) == "table" and not def.Lock and not def.IsSeed and not def.Door and not def.Vending then
    local lid = string.lower(tostring(id))
    local lname = string.lower(tostring(def.Name or ""))
    if lid == "dirt" or lid == "rock" or lid == "lava" then
     ClearSet[id] = true
    elseif def.Layer == "Back" and (string.find(lid, "cave", 1, true) or string.find(lname, "cave", 1, true) or lid == "dirtbg" or lid == "dirtwall" or lname == "dirt background" or lid == "cavebackground" or string.find(lid, "bg", 1, true)) then
     ClearSet[id] = true
    end
   end
  end
 end

 local PlatOrder = { "WoodPlatform", "CloudPlatform", "CandyCanePlatform", "SlimePlatform", "CarnivalPlatform", "Ladder", "CarnivalLadders", "ClimbingVine" }
 local PlatSet = {}
 for _, id in ipairs(PlatOrder) do PlatSet[id] = true end
 if BC and BC.ById then
  for id, def in pairs(BC.ById) do
   if typeof(def) == "table" and def.Placeable and def.Solid == false and not PlatSet[id] then
    local lid = string.lower(tostring(id))
    if string.find(lid, "platform", 1, true) or string.find(lid, "ladder", 1, true) then
     PlatSet[id] = true
     table.insert(PlatOrder, id)
    end
   end
  end
 end

 local dirtCount, seedCount, platBag, lastBagSync = 0, 0, {}, 0
 local function applyBagData(d)
  if typeof(d) ~= "table" then return end
  dirtCount = tonumber(d.Dirt) or 0
  seedCount = tonumber(d.DirtSeed) or 0
  for _, id in ipairs(PlatOrder) do
   platBag[id] = tonumber(d[id]) or 0
  end
 end
 local function syncDirtBag(force)
  if not BGet then return end
  if not force and (os.clock() - lastBagSync) < 2.2 then return end
  lastBagSync = os.clock()
  local ok, data = pcall(function() return BGet:InvokeServer() end)
  if ok then applyBagData(data) end
 end
 if BSync then track(BSync.OnClientEvent:Connect(applyBagData)) end

 local function getPlatItem()
  local total = 0
  local bestId = nil
  for _, id in ipairs(PlatOrder) do
   local c = platBag[id] or 0
   if c > 0 then
    total += c
    if not bestId then bestId = id end
   end
  end
  return bestId, total
 end

 local function getRange()
  local base = (BC and BC.ActionRange) or 2
  return math.clamp(base + math.clamp(tonumber(LocalPlayer:GetAttribute("HitRangeBonus")) or 0, 0, 3), 1, 5)
 end
 local function isPlatformAt(gx, gy)
  if not (BC and WG and BC.InBounds(gx, gy)) then return false end
  local fg = WG.get(gx, gy, false)
  return fg ~= nil and PlatSet[fg] == true
 end
 local function isWaterBlock(fg)
  if not fg then return false end
  local lid = string.lower(tostring(fg))
  if string.find(lid, "water", 1, true) then return true end
  local def = BC and BC.ById and BC.ById[fg]
  return def and (def.Liquid == true or def.Water == true) or false
 end
 local function isWaterAt(gx, gy)
  if not (BC and WG and BC.InBounds(gx, gy)) then return false end
  return isWaterBlock(WG.get(gx, gy, false))
 end
 local function isSolidAt(gx, gy)
  if not (BC and WG and BC.InBounds(gx, gy)) then return true end
  local fg = WG.get(gx, gy, false)
  if not fg or isWaterBlock(fg) then return false end
  local def = BC.ById and BC.ById[fg]
  if def and (def.Walkthrough or def.Solid == false) then return false end
  return true
 end
 local function hasStandFloor(gx, gy)
  return isSolidAt(gx, gy) or isPlatformAt(gx, gy)
 end
 local function cellClearKind(gx, gy)
  if not (BC and WG and BC.InBounds(gx, gy)) then return nil end
  local fg = WG.get(gx, gy, false)
  if fg ~= nil then return ClearSet[fg] and fg or nil end
  local bg = WG.get(gx, gy, true)
  if bg ~= nil and ClearSet[bg] then return bg end
  return nil
 end
 local function isFarmBreakable(gx, gy)
  if not (BC and WG and BC.InBounds(gx, gy)) then return nil end
  local fg = WG.get(gx, gy, false)
  if fg == "Dirt" or fg == "Rock" or fg == "Lava" then return fg end
  return nil
 end

 local lastJump, lastWalkX, stuckCheckAt, sweepDir, farmDir = 0, nil, 0, 1, 1
 local skipUntil, lastGoalKey, goalStuckAt = {}, nil, 0
 local tempStep, lastPlaceW, lastHitW, lastClearScan, clearCache = nil, 0, 0, 0, { rem = 0, maxY = -1, gx = nil, gy = nil }
 local farmDoors, activeHarvest, pickupTarget, pickupUntil, lastBreakActivity = {}, nil, nil, 0, 0
 local navEdge, dropPlatFailUntil, dropTryAt, dropTryY, climbStepKey, climbStepAt, climbForceSpace = nil, 0, 0, nil, nil, 0, false
 local heldMoveKey, dropKeyHeld, wPunchHeld, wPunchAttr = nil, false, false, false
 local watchList = {}

 local function wPunchKey()
  local name = LocalPlayer:GetAttribute("Set_punchKey")
  local ok, kc = pcall(function() return Enum.KeyCode[typeof(name) == "string" and name or "F"] end)
  return (ok and kc) or Enum.KeyCode.F
 end
 local function wPunchSet(on)
  if on == wPunchHeld then return end
  wPunchHeld = on
  if wPunchAttr then LocalPlayer:SetAttribute("KeyPunchHeld", on); return end
  if not Input.sendKey(on, wPunchKey()) then
   wPunchAttr = true; LocalPlayer:SetAttribute("KeyPunchHeld", on); return
  end
  if not on and LocalPlayer:GetAttribute("KeyPunchHeld") == true then
   LocalPlayer:SetAttribute("KeyPunchHeld", false)
  end
  if on then
   task.delay(0.42, function()
    if alive and wPunchHeld and not wPunchAttr and LocalPlayer:GetAttribute("KeyPunchHeld") ~= true then
     wPunchAttr = true; LocalPlayer:SetAttribute("KeyPunchHeld", true)
    end
   end)
  end
 end
 local function setWalkDir(dir)
  if UserInputService:GetFocusedTextBox() then dir = 0 end
  local want = (dir == 1 and Enum.KeyCode.D) or (dir == -1 and Enum.KeyCode.A) or nil
  if heldMoveKey ~= want then
   if heldMoveKey then Input.sendKey(false, heldMoveKey) end
   heldMoveKey = want
   if heldMoveKey then Input.sendKey(true, heldMoveKey) end
  end
 end
 local function setDropKey(on)
  if on == dropKeyHeld then return end
  dropKeyHeld = on
  Input.sendKey(on, Enum.KeyCode.S)
 end
 local function pauseMove()
  setWalkDir(0)
  setDropKey(false)
  Input.sendKey(false, Enum.KeyCode.W)
  if LocalPlayer:GetAttribute("Set_punchKey") ~= "Space" then Input.sendKey(false, Enum.KeyCode.Space) end
  local ch = LocalPlayer.Character
  local hum = ch and ch:FindFirstChildOfClass("Humanoid")
  if hum then hum:Move(Vector3.zero, false) end
 end
 local function stopWalk()
  pauseMove()
  wPunchSet(false)
  lastWalkX = nil
 end
 local function triggerJump(hum, force)
  if UserInputService:GetFocusedTextBox() then return false end
  local now = os.clock()
  if not force and (now - lastJump) < SpeedConfig.dirtJumpCd then return false end
  lastJump = now
  if hum then hum.Jump = true end
  local punchIsSpace = (LocalPlayer:GetAttribute("Set_punchKey") == "Space")
  local kc = (punchIsSpace and not climbForceSpace) and Enum.KeyCode.W or Enum.KeyCode.Space
  task.spawn(function()
   Input.sendKey(true, kc)
   task.wait(0.08)
   Input.sendKey(false, kc)
  end)
  return true
 end

 local function legitBreak(tx, ty, px, py)
  if Shared.ensurePunchTool then Shared.ensurePunchTool() end
  local lookDir = (tx < px) and -1 or (tx > px and 1 or ((LocalPlayer:GetAttribute("Facing2DLocal") == -1) and -1 or 1))
  LocalPlayer:SetAttribute("Facing2DLocal", lookDir)
  LocalPlayer:SetAttribute("FaceDir", lookDir)
  local canPunch = (ty == py) and (
   (tx == px + lookDir) or
   (tx == px + 2 * lookDir and WG.get(px + lookDir, py, false) == nil and WG.get(px + lookDir, py, true) == nil)
  )
  if canPunch then
   wPunchSet(true)
   return "punch"
  end
  wPunchSet(false)
  local range = getRange()
  if math.abs(tx - px) > range or math.abs(ty - py) > range then return "out" end
  local now = os.clock()
  local hitCd = math.max(0.14, 0.20 * (tonumber(LocalPlayer:GetAttribute("MaladyPunch")) or 1) * (tonumber(LocalPlayer:GetAttribute("BuffPunch")) or 1) + 0.008)
  if (now - lastHitW) >= hitCd then
   lastHitW = now
   LocalPlayer:SetAttribute("PunchCellX", tx)
   LocalPlayer:SetAttribute("PunchCellY", ty)
   LocalPlayer:SetAttribute("PunchAt", now)
   LocalPlayer:SetAttribute("FaceUntil", now + 0.5)
   BA:FireServer("Hit", tx, ty)
  end
  return "hit"
 end

 local function addBreakWatch(tx, ty, kind, frontOnly)
  local now = os.clock()
  for _, w in ipairs(watchList) do
   if w.x == tx and w.y == ty and w.kind == kind then w.t = now; return end
  end
  table.insert(watchList, { x = tx, y = ty, kind = kind, frontOnly = frontOnly == true, t = now })
  if #watchList > 6 then table.remove(watchList, 1) end
 end

 local function checkBreakWatch()
  if #watchList == 0 then return end
  local now = os.clock()
  for i = #watchList, 1, -1 do
   local w = watchList[i]
   local cur = w.frontOnly and isFarmBreakable(w.x, w.y) or cellClearKind(w.x, w.y)
   if cur ~= w.kind then
    worldStats.cleared += 1
    Shared.updateWorldStats()
    table.remove(watchList, i)
   elseif (now - w.t) > 1.5 then
    table.remove(watchList, i)
   end
  end
 end

 local function walkToward(tx, ty, avoidLava, breakClearFront, holdFrontPunch)
  local ch = LocalPlayer.Character
  local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
  local hum = ch and ch:FindFirstChildOfClass("Humanoid")
  if not (BC and hrp and hum) then return false end
  if UserInputService:GetFocusedTextBox() then pauseMove(); return false end
  local now = os.clock()
  local px, py = BC.WorldToCell(hrp.Position.X, hrp.Position.Y)
  local tw = BC.CellToWorld(tx, ty)
  local dxW = tw.X - hrp.Position.X

  if math.abs(dxW) <= SpeedConfig.dirtWalkTolerance then
   pauseMove()
   if ty > py then triggerJump(hum) end
   return true
  end
  local dir = (dxW > 0) and 1 or -1
  if avoidLava and WG then
   if WG.get(px + dir, py, false) == "Lava" or WG.get(px + dir, py - 1, false) == "Lava" then
    pauseMove()
    return false
   end
  end
  setWalkDir(dir)
  hum:Move(Vector3.new(dir, 0, 0), false)
  LocalPlayer:SetAttribute("Facing2DLocal", dir)

  if holdFrontPunch then
   lastWalkX = hrp.Position.X; stuckCheckAt = now
   return false
  end

  local aheadBlk = WG and WG.get(px + dir, py, false)
  local aheadSolid = isSolidAt(px + dir, py)
  local shouldJump = false
  if aheadSolid then
   if not (breakClearFront and aheadBlk and ClearSet[aheadBlk]) then shouldJump = true end
  elseif ty > py and math.abs(px - tx) <= 3 then
   shouldJump = true
  end

  if lastWalkX == nil then lastWalkX = hrp.Position.X; stuckCheckAt = now
  elseif (now - stuckCheckAt) >= SpeedConfig.dirtStuckCheckInterval then
   if math.abs(hrp.Position.X - lastWalkX) < SpeedConfig.dirtStuckThreshold then shouldJump = true end
   lastWalkX = hrp.Position.X; stuckCheckAt = now
  end
  if shouldJump then
   if triggerJump(hum) and isSolidAt(px + dir, py + 1) and LocalPlayer:GetAttribute("WingDoubleJump") == true then
    task.delay(0.17, function() if alive and heldMoveKey then triggerJump(hum, true) end end)
   end
  end
  return false
 end

 local function scanClearWorld(px)
  local now = os.clock()
  local rem, maxY = 0, -1
  local rowCells = {}
  for y = MAX_Y, 0, -1 do
   for x = 0, MAX_X do
    if BC.InBounds(x, y) then
     local sk = skipUntil[x .. "," .. y]
     if not (sk and now < sk) and cellClearKind(x, y) then
      rem += 1
      if maxY < 0 then maxY = y end
      if y >= maxY - 1 then table.insert(rowCells, { x = x, y = y }) end
     end
    end
   end
  end
  local gx, gy, bestScore = nil, nil, -1e9
  if #rowCells > 0 then
   for _, c in ipairs(rowCells) do
    local d = math.abs(c.x - px)
    local sameDir = ((c.x - px) * sweepDir >= 0) and 120 or 0
    local sc = (c.y == maxY and 500 or 0) + sameDir - d
    if sc > bestScore then bestScore = sc; gx = c.x; gy = c.y end
   end
   if gx and ((gx - px) * sweepDir < 0) then sweepDir = -sweepDir end
  end
  clearCache = { rem = rem, maxY = maxY, gx = gx, gy = gy }
  lastClearScan = now
 end

 local function clearWorldStep()
  if not (BC and WG and BA) then Shared.worldStatus("Modul belum siap"); return end
  local ch = LocalPlayer.Character
  local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
  if not hrp then return end
  checkBreakWatch()
  local now = os.clock()
  local px, py = BC.WorldToCell(hrp.Position.X, hrp.Position.Y)
  local range = getRange()

  if (now - lastClearScan) >= SpeedConfig.clearScanInterval or not (clearCache.gx and cellClearKind(clearCache.gx, clearCache.gy)) then
   scanClearWorld(px)
  end
  if clearCache.rem == 0 then
   stopWalk(); WorldCfg.autoClear = false; Shared.refreshWorldToggles(); Shared.refreshTabBadges()
   Shared.worldInfo("Sisa: 0 tile")
   Shared.worldStatus("Clear World SELESAI! Cave/Dirt/Rock/Lava bersih.")
   return
  end

  Shared.worldInfo(string.format("Sisa: %d tile | Top Y=%d | Pos (%d,%d)", clearCache.rem, clearCache.maxY, px, py))

  local hasAtOrAbove = false
  for dy = 0, range do
   for dx = -range, range do
    local tx, ty = px + dx, py + dy
    if BC.InBounds(tx, ty) and cellClearKind(tx, ty) then
     local sk = skipUntil[tx .. "," .. ty]
     if not (sk and now < sk) then hasAtOrAbove = true; break end
    end
   end
   if hasAtOrAbove then break end
  end

  local allowBelow = (clearCache.maxY < py) or not hasAtOrAbove
  local best, bestScore = nil, -1e9
  for dy = range, -range, -1 do
   for dx = -range, range do
    local tx, ty = px + dx, py + dy
    if BC.InBounds(tx, ty) then
     local kind = cellClearKind(tx, ty)
     if kind then
      local sk = skipUntil[tx .. "," .. ty]
      if not (sk and now < sk) then
       local isLava = (kind == "Lava")
       local isFeet = (tx == px and ty < py)
       if isLava or ((ty >= py or allowBelow) and not (hasAtOrAbove and isFeet)) then
        local sc = (isLava and 3000 or 0) + (ty >= py and 800 or 0) + ty * 4 - math.abs(dx) * 3 - math.abs(dy) * 2
        if dx == 0 and dy >= 0 then sc += 250 end
        if ty == py and dx == sweepDir then sc += 320 end
        if ty == py and isSolidAt(tx, ty) and math.abs(dx) <= 1 then sc += 200 end
        if (tx - px) * sweepDir >= 0 then sc += 25 end
        if sc > bestScore then bestScore = sc; best = { x = tx, y = ty, kind = kind } end
       end
      end
     end
    end
   end
  end

  local bMode = nil
  if best then
   addBreakWatch(best.x, best.y, best.kind, false)
   bMode = legitBreak(best.x, best.y, px, py)
   Shared.worldStatus(string.format("Clear [%s] (%d,%d): %s", bMode == "punch" and "Punch" or "Hit", best.x, best.y, tostring(best.kind)))
  else
   wPunchSet(false)
  end

  if clearCache.gx and clearCache.gy then
   local gKey = clearCache.gx .. "," .. clearCache.gy
   if gKey ~= lastGoalKey then lastGoalKey = gKey; goalStuckAt = now
   elseif (now - goalStuckAt) > SpeedConfig.clearStuckTimeout and clearCache.gy > py + 1 then
    skipUntil[gKey] = now + SpeedConfig.clearSkipDuration
    clearCache.gx = nil
    Shared.worldStatus("Lewati tile tinggi (" .. gKey .. "), cari jalur lain...")
    return
   end
   local holdingSolidFront = (bMode == "punch" and best and best.y == py and math.abs(best.x - px) <= 1 and isSolidAt(best.x, py))
   if holdingSolidFront then
    pauseMove()
   elseif (not best) or math.abs(clearCache.gx - px) > 1 or clearCache.gy ~= py then
    walkToward(clearCache.gx, clearCache.gy, true, true, bMode == "punch")
   else
    pauseMove()
   end
  end
 end

 local function tryPlaceItem(gx, gy, itemId, now)
  if not BC.InBounds(gx, gy) then return false end
  local fg = WG.get(gx, gy, false)
  local canReplace = (fg == nil) or (itemId == "Dirt" and isWaterBlock(fg))
  if not canReplace then return false end
  if (now - lastPlaceW) >= SpeedConfig.dirtPlaceCd then
   lastPlaceW = now
   BA:FireServer("Place", gx, gy, itemId)
   if itemId == "Dirt" then
    dirtCount = math.max(0, dirtCount - 1)
    worldStats.dirtPlaced += 1
   elseif itemId == "DirtSeed" then
    seedCount = math.max(0, seedCount - 1)
    worldStats.seedPlanted += 1
   elseif PlatSet[itemId] then
    platBag[itemId] = math.max(0, (platBag[itemId] or 1) - 1)
   end
   Shared.updateWorldStats()
   return true
  end
  return false
 end

 local function tryPlaceDirt(gx, gy, now)
  if dirtCount <= 0 then return false end
  return tryPlaceItem(gx, gy, "Dirt", now)
 end

 local function refreshDoorCols()
  table.clear(farmDoors)
  local blks = Workspace:FindFirstChild("Blocks")
  if blks then
   for _, b in ipairs(blks:GetChildren()) do
    local tid = b:GetAttribute("TypeId")
    local def = tid and BC and BC.ById and BC.ById[tid]
    if tid == "MainDoor" or (def and def.Door) then
     local gx = b:GetAttribute("GX")
     local gy = b:GetAttribute("GY")
     if typeof(gx) == "number" and gy == DOOR_ROW then
      for dx = -2, 2 do farmDoors[gx + dx] = true end
     end
    end
   end
  end
 end

 local function getDirtBounds(hasPlat)
  if WorldCfg.leaveMargin or hasPlat then return 1, MAX_X - 1 end
  return 0, MAX_X
 end

 local function findNextWaterTile(px, py)
  if dirtCount <= 0 then return nil end
  local best, bestSc = nil, 1e9
  for y = DOOR_ROW, BEDROCK_TOP, -1 do
   for x = 0, MAX_X do
    if isWaterAt(x, y) then
     local sc = math.abs(y - DOOR_ROW) * 60 + math.abs(y - py) * 15 + math.abs(x - px)
     if sc < bestSc then bestSc = sc; best = { x = x, y = y } end
    end
   end
  end
  if best then return best end
  for y = DOOR_ROW + 1, MAX_PLAT + 1 do
   for x = 0, MAX_X do
    if isWaterAt(x, y) then
     local sc = math.abs(y - py) * 20 + math.abs(x - px)
     if sc < bestSc then bestSc = sc; best = { x = x, y = y } end
    end
   end
  end
  return best
 end

 local function findNextLowerAisle(minX, maxX, hasPlat)
  local margin = WorldCfg.leaveMargin
  for aisleY = SURFACE_PLAT - 1, BEDROCK_TOP + 1, -2 do
   local platY = aisleY - 1
   local upY = aisleY + 1
   if hasPlat and upY >= BEDROCK_TOP + 2 then
    for _, ex in ipairs({ 0, MAX_X }) do
     local fgP = WG.get(ex, upY, false)
     if (fgP == nil or isFarmBreakable(ex, upY)) and not isPlatformAt(ex, upY) then
      return aisleY
     end
    end
   end
   for x = 0, MAX_X do
    if isFarmBreakable(x, aisleY) or isWaterAt(x, aisleY) then return aisleY end
    if margin and (x == 0 or x == MAX_X) and isFarmBreakable(x, upY) then return aisleY end
   end
   for x = minX, maxX do
    local fg = WG.get(x, platY, false)
    if fg == "Rock" or fg == "Lava" or isWaterBlock(fg) then return aisleY end
    if aisleY == SURFACE_PLAT - 1 then
     local fgTop = WG.get(x, SURFACE_PLAT, false)
     if fgTop == "Rock" or fgTop == "Lava" or isWaterBlock(fgTop) then return aisleY end
    end
   end
  end
  return nil
 end

 local function findNextUpperPlat(minX, maxX, hasPlat)
  for y = BEDROCK_TOP, SURFACE_PLAT, 2 do
   if hasPlat and y >= BEDROCK_TOP + 2 then
    for _, ex in ipairs({ 0, MAX_X }) do
     local fgP = WG.get(ex, y, false)
     if (fgP == nil or isFarmBreakable(ex, y)) and not isPlatformAt(ex, y) then return y end
    end
   end
   for x = minX, maxX do
    local fg = WG.get(x, y, false)
    if fg == "Rock" or fg == "Lava" or isWaterBlock(fg) or (dirtCount > 0 and fg == nil) then return y end
   end
  end
  for y = SURFACE_PLAT + 2, MAX_PLAT, 2 do
   if hasPlat and y >= BEDROCK_TOP + 2 then
    for _, ex in ipairs({ 0, MAX_X }) do
     local fgP = WG.get(ex, y, false)
     if (fgP == nil or isFarmBreakable(ex, y)) and not isPlatformAt(ex, y) then return y end
    end
   end
   for x = minX, maxX do
    local fg = WG.get(x, y, false)
    if fg == nil or fg == "Rock" or fg == "Lava" or isWaterBlock(fg) then return y end
   end
  end
  return nil
 end

 local function scanTrees(px, py)
  local treeMap, readyTree, anyReady, sameRowReady, bestD = {}, nil, false, nil, 1e9
  local trees = Workspace:FindFirstChild("Trees")
  if not trees then return treeMap, nil, nil end
  local nowS = Workspace:GetServerTimeNow()
  if nowS < 1e9 then nowS = os.time() end
  for _, t in ipairs(trees:GetChildren()) do
   local gx, gy = t:GetAttribute("GX"), t:GetAttribute("GY")
   if typeof(gx) == "number" and typeof(gy) == "number" and BC.InBounds(gx, gy) then
    treeMap[gx .. "," .. gy] = t
    if t:GetAttribute("BlockId") == "Dirt" then
     local readyAt = tonumber(t:GetAttribute("ReadyAt")) or 0
     local stage = tonumber(t:GetAttribute("Stage")) or 0
     if (readyAt > 0 and nowS >= readyAt) or stage >= 3 then
      anyReady = true
      local d = math.abs(gx - px) + math.abs(gy - py) * 18
      if d < bestD then bestD = d; readyTree = { x = gx, y = gy, node = t } end
      if gy == py and (not sameRowReady or math.abs(gx - px) < math.abs(sameRowReady.x - px)) then
       sameRowReady = { x = gx, y = gy, node = t }
      end
     end
    end
   end
  end
  return treeMap, readyTree, sameRowReady
 end

 local function findPlantSpot(px, py, minX, maxX, treeMap, lowerAisle)
  local best, bestScore = nil, 1e9
  local minSafeY = lowerAisle and (lowerAisle + 2) or (BEDROCK_TOP + 1)
  for y = DOOR_ROW, BEDROCK_TOP + 1, -2 do
   if y >= minSafeY then
    for x = minX, maxX do
     if not (y == DOOR_ROW and farmDoors[x]) then
      if WG.get(x, y, false) == nil and not treeMap[x .. "," .. y] and WG.get(x, y - 1, false) == "Dirt" then
       local sc = math.abs(y - DOOR_ROW) * 100 + ((y ~= py) and 220 or 0) + math.abs(x - px)
       if sc < bestScore then bestScore = sc; best = { x = x, y = y } end
      end
     end
    end
   end
  end
  if best then return best end
  for y = DOOR_ROW + 2, MAX_PLAT + 1, 2 do
   for x = minX, maxX do
    if WG.get(x, y, false) == nil and not treeMap[x .. "," .. y] and WG.get(x, y - 1, false) == "Dirt" then
     local sc = math.abs(y - DOOR_ROW) * 100 + ((y ~= py) and 220 or 0) + math.abs(x - px)
     if sc < bestScore then bestScore = sc; best = { x = x, y = y } end
    end
   end
  end
  return best
 end

 local function pickDropCol(px, py, targetY, allowPlatDrop)
  local edges = (math.abs(px - 0) <= math.abs(px - MAX_X)) and { 0, MAX_X } or { MAX_X, 0 }
  for _, sx in ipairs(edges) do
   local blocked = false
   for y = py - 1, targetY, -1 do
    local fg = WG.get(sx, y, false)
    local isPl = isPlatformAt(sx, y)
    if (fg ~= nil and not isFarmBreakable(sx, y) and not isWaterBlock(fg) and not isPl) or (isPl and not allowPlatDrop) then
     blocked = true; break
    end
   end
   if not blocked then return sx, isPlatformAt(sx, py - 1) end
  end
  local bestX, bestD = nil, 1e9
  for x = 0, MAX_X do
   local blocked = false
   for y = py - 1, targetY, -1 do
    local fg = WG.get(x, y, false)
    if fg ~= nil and not isFarmBreakable(x, y) and not isWaterBlock(fg) then blocked = true; break end
   end
   if not blocked then
    local d = math.abs(x - px)
    if d < bestD then bestD = d; bestX = x end
   end
  end
  return bestX or edges[1], isPlatformAt(bestX or edges[1], py - 1)
 end

 local function pickClimbEdge(px, py, stepRow)
  local edges = (math.abs(px - 0) <= math.abs(px - MAX_X)) and { 0, MAX_X } or { MAX_X, 0 }
  for _, ex in ipairs(edges) do
   if isPlatformAt(ex, stepRow) or isPlatformAt(ex, stepRow - 2) then
    navEdge = ex; return ex
   end
  end
  if navEdge and math.abs(px - navEdge) <= 20 then return navEdge end
  navEdge = edges[1]
  return navEdge
 end

 local function jumpOnto(tx, ty, py)
  local ch2 = LocalPlayer.Character
  local hrp2 = ch2 and ch2:FindFirstChild("HumanoidRootPart")
  local hum2 = ch2 and ch2:FindFirstChildOfClass("Humanoid")
  if not (BC and hrp2 and hum2) then return end
  setDropKey(false)
  local px2, _ = BC.WorldToCell(hrp2.Position.X, hrp2.Position.Y)
  local tw = BC.CellToWorld(tx, ty)
  local dxW = tw.X - hrp2.Position.X
  if math.abs(dxW) > 0.7 then
   local d = (dxW > 0) and 1 or -1
   setWalkDir(d)
   hum2:Move(Vector3.new(d, 0, 0), false)
   LocalPlayer:SetAttribute("Facing2DLocal", d)
  else
   setWalkDir(0)
   hum2:Move(Vector3.zero, false)
  end
  local aligned = (px2 == tx and math.abs(dxW) <= 1.8) or (not isSolidAt(px2, py + 1) and math.abs(dxW) <= 3.5)
  if py < ty and aligned then
   local now = os.clock()
   if (now - lastJump) >= 0.45 and triggerJump(hum2) then
    if LocalPlayer:GetAttribute("WingDoubleJump") == true and (ty - py) >= 2 then
     task.delay(0.17, function()
      if alive and WorldCfg.autoDirtFarm then triggerJump(hum2, true) end
     end)
    end
   end
  end
 end

 local function navigateVert(targetStandY, px, py, minX, maxX, range, now, label)
  local platId = getPlatItem()
  if py > targetStandY then
   local allowPlat = now >= dropPlatFailUntil
   local dropX, hasPl = pickDropCol(px, py, targetStandY, allowPlat)
   local chD = LocalPlayer.Character
   local hrpD = chD and chD:FindFirstChild("HumanoidRootPart")
   local dropWorldX = BC.CellToWorld(dropX, py).X
   local offX = hrpD and math.abs(dropWorldX - hrpD.Position.X) or 99
   if math.abs(px - dropX) > 0 or (hasPl and offX > 1.8) then
    setDropKey(false); dropTryY = nil
    local d = (dropX > px) and 1 or ((dropX < px) and -1 or ((hrpD and dropWorldX > hrpD.Position.X) and 1 or -1))
    if px ~= dropX and isFarmBreakable(px + d, py) and math.abs((px + d) - px) <= range then
     local bMode = legitBreak(px + d, py, px, py)
     lastBreakActivity = now
     Shared.worldStatus("Buka jalur ke (" .. dropX .. "," .. py .. ")")
     if isSolidAt(px + d, py) and math.abs((px + d) - px) <= 1 then pauseMove(); return end
     walkToward(dropX, py, true, true, bMode == "punch")
     return
    end
    wPunchSet(false)
    local humD = chD and chD:FindFirstChildOfClass("Humanoid")
    if px == dropX and humD and hrpD then
     setWalkDir(d)
     humD:Move(Vector3.new(d, 0, 0), false)
    else
     walkToward(dropX, py, true, true, false)
    end
    Shared.worldStatus(string.format("%s: turun via X=%d", label, dropX))
    return
   end
   local digY = nil
   for y = py - 1, math.max(targetStandY, py - range), -1 do
    if isFarmBreakable(dropX, y) then digY = y; break end
   end
   if digY then
    setDropKey(false); dropTryY = nil
    pauseMove()
    local fg = WG.get(dropX, digY, false)
    addBreakWatch(dropX, digY, fg, true)
    legitBreak(dropX, digY, px, py)
    lastBreakActivity = now
    Shared.worldStatus(string.format("%s: gali turun (%d,%d)", label, dropX, digY))
   elseif hasPl and isPlatformAt(px, py - 1) then
    wPunchSet(false)
    setWalkDir(0)
    if dropTryY ~= py then dropTryY = py; dropTryAt = now end
    local heldT = now - dropTryAt
    if heldT > 1.35 then
     setDropKey(false); dropTryY = nil
     dropPlatFailUntil = now + 6
    else
     setDropKey(true)
     if heldT > 0.55 then
      local humD = chD and chD:FindFirstChildOfClass("Humanoid")
      triggerJump(humD)
     end
    end
    Shared.worldStatus(string.format("%s: turun lewat plat X=%d", label, dropX))
   else
    setDropKey(false); dropTryY = nil
    wPunchSet(false)
    walkToward(dropX, targetStandY, true, false, false)
   end
   return
  end

  setDropKey(false)
  local curFloor = py - 1
  local stepRow = curFloor + ((curFloor % 2 == PLAT_PARITY) and 2 or 1)
  stepRow = math.clamp(stepRow, BEDROCK_TOP + 2, MAX_PLAT)
  local edgeX = pickClimbEdge(px, py, stepRow)
  local adjEdge = (edgeX == 0) and 1 or (MAX_X - 1)

  -- WAJIB dekat ujung dulu (dalam range) baru boleh berhenti dan break/pasang!
  if math.abs(px - edgeX) > range then
   wPunchSet(false)
   walkToward(adjEdge, py, true, true, false)
   Shared.worldStatus(string.format("%s: jalan ke ujung X=%d (plat Y=%d)", label, edgeX, stepRow))
   return
  end

  if isFarmBreakable(edgeX, stepRow) then
   pauseMove()
   legitBreak(edgeX, stepRow, px, py)
   lastBreakActivity = now
   Shared.worldStatus("Bersihkan ujung plat (" .. edgeX .. "," .. stepRow .. ")")
   return
  elseif isFarmBreakable(edgeX, stepRow + 1) then
   pauseMove()
   legitBreak(edgeX, stepRow + 1, px, py)
   lastBreakActivity = now
   Shared.worldStatus("Bersihkan ruang atas plat (" .. edgeX .. "," .. (stepRow + 1) .. ")")
   return
  end

  local hasPlatHere = hasStandFloor(edgeX, stepRow)
  if not hasPlatHere and platId then
   wPunchSet(false); pauseMove()
   tryPlaceItem(edgeX, stepRow, platId, now)
   Shared.worldStatus(string.format("Pasang %s di (%d,%d)", platId, edgeX, stepRow))
   return
  end

  if hasPlatHere then
   wPunchSet(false)
   local ck = edgeX .. ":" .. py .. ":" .. stepRow
   if climbStepKey ~= ck then
    climbStepKey = ck; climbStepAt = now; climbForceSpace = false
   elseif (now - climbStepAt) > 1.4 and not climbForceSpace then
    climbForceSpace = true
   elseif (now - climbStepAt) > 4.2 then
    navEdge = (edgeX == 0) and MAX_X or 0
    climbStepKey = nil; climbForceSpace = false
    return
   end
   jumpOnto(edgeX, stepRow + 1, py)
   Shared.worldStatus(string.format("%s: lompat plat (%d,%d)...", label, edgeX, stepRow))
   return
  end

  -- Fallback tanpa Platform: pakai tangga sementara di kolom dalam
  local stairX = (edgeX == 0) and math.max(1, minX) or math.min(MAX_X - 1, maxX)
  local adjStair = (edgeX == 0) and (stairX + 1) or (stairX - 1)
  if WG.get(stairX, stepRow - 1, false) == nil and WG.get(stairX, stepRow, false) == nil then
   if px == stairX or math.abs(px - stairX) > range then
    wPunchSet(false)
    walkToward(adjStair, py, true, true, false)
    Shared.worldStatus("Menuju tangga sementara...")
   else
    wPunchSet(false); pauseMove()
    if tryPlaceDirt(stairX, stepRow - 1, now) then
     tempStep = { x = stairX, y = stepRow - 1, at = now }
     Shared.worldStatus("Pasang tangga Dirt sementara...")
    end
   end
  elseif py < stepRow then
   wPunchSet(false)
   jumpOnto(stairX, stepRow, py)
   Shared.worldStatus("Naik tangga sementara...")
  else
   local landX = (stairX == minX) and (stairX + 1) or (stairX - 1)
   wPunchSet(false)
   if WG.get(landX, stepRow, false) == nil then
    pauseMove(); tryPlaceDirt(landX, stepRow, now)
   else
    jumpOnto(landX, stepRow + 1, py)
   end
  end
 end

 local function carveLowerStep(aisleY, px, py, minX, maxX, range, now)
  local platY = aisleY - 1
  local upY = aisleY + 1
  local margin = WorldCfg.leaveMargin
  local platId, platTot = getPlatItem()
  Shared.worldInfo(string.format("Kelang Y=%d | Dirt:%d | Seed:%d | Plat:%d | Pos(%d,%d)", aisleY, dirtCount, seedCount, platTot, px, py))

  if py ~= aisleY then
   navigateVert(aisleY, px, py, minX, maxX, range, now, "Kelang Y=" .. aisleY)
   return
  end

  -- Pasang Platform di KIRI (0) & KANAN (99) baris upY segera saat dalam jangkauan
  if platId and upY >= BEDROCK_TOP + 2 then
   for _, ex in ipairs({ 0, MAX_X }) do
    if math.abs(px - ex) <= range and WG.get(ex, upY, false) == nil then
     tryPlaceItem(ex, upY, platId, now)
     Shared.worldStatus(string.format("Pasang %s di (%d,%d)", platId, ex, upY))
    end
   end
  end

  if dirtCount > 0 then
   local placeOrder = { px + farmDir, px - farmDir, px, px + 2 * farmDir, px - 2 * farmDir }
   for _, gx in ipairs(placeOrder) do
    if gx >= minX and gx <= maxX and math.abs(gx - px) <= range and (WG.get(gx, platY, false) == nil or isWaterAt(gx, platY)) then
     if tryPlaceDirt(gx, platY, now) then
      Shared.worldStatus(string.format("Tambal Dirt (%d,%d)", gx, platY))
     end
    end
    if math.abs(gx - px) <= range and isWaterAt(gx, aisleY) then
     if tryPlaceDirt(gx, aisleY, now) then
      Shared.worldStatus(string.format("Keringkan air (%d,%d)", gx, aisleY))
     end
    end
   end
   if aisleY == SURFACE_PLAT - 1 then
    for _, gx in ipairs(placeOrder) do
     if gx >= minX and gx <= maxX and math.abs(gx - px) <= range and (WG.get(gx, SURFACE_PLAT, false) == nil or isWaterAt(gx, SURFACE_PLAT)) then
      if tryPlaceDirt(gx, SURFACE_PLAT, now) then
       Shared.worldStatus(string.format("Tambal Dirt (%d,%d)", gx, SURFACE_PLAT))
      end
     end
    end
   end
  end

  local bTarget, bScore = nil, -1e9
  for dy = 1, -1, -1 do
   local ty = aisleY + dy
   if BC.InBounds(0, ty) then
    for dx = -range, range do
     local tx = px + dx
     if BC.InBounds(tx, ty) then
      local fg = isFarmBreakable(tx, ty)
      if fg then
       local okTile = (ty == aisleY)
        or (ty == platY and tx >= minX and tx <= maxX and (fg == "Rock" or fg == "Lava"))
        or (ty == upY and (((tx == 0 or tx == MAX_X) and (platId ~= nil or margin)) or (ty == SURFACE_PLAT and tx >= minX and tx <= maxX and (fg == "Rock" or fg == "Lava"))))
       if okTile then
        local sc = (fg == "Lava" and 2500 or 0) + (ty == aisleY and 900 or 250) - math.abs(dx) * 3
        if ty == aisleY and dx == farmDir then sc += 400 end
        if (tx - px) * farmDir >= 0 then sc += 30 end
        if sc > bScore then bScore = sc; bTarget = { x = tx, y = ty, fg = fg } end
       end
      end
     end
    end
   end
  end

  local bMode = nil
  if bTarget then
   addBreakWatch(bTarget.x, bTarget.y, bTarget.fg, true)
   lastBreakActivity = now
   bMode = legitBreak(bTarget.x, bTarget.y, px, py)
   Shared.worldStatus(string.format("Gali [%s] (%d,%d): %s", bMode == "punch" and "Punch" or "Hit", bTarget.x, bTarget.y, tostring(bTarget.fg)))
  else
   wPunchSet(false)
  end

  local goalX, bestD = nil, 1e9
  for x = 0, MAX_X do
   local needPlat = ((x == 0 or x == MAX_X) and platId ~= nil and upY >= BEDROCK_TOP + 2 and not isPlatformAt(x, upY) and (WG.get(x, upY, false) == nil or isFarmBreakable(x, upY) ~= nil))
   local need = needPlat
    or isFarmBreakable(x, aisleY) ~= nil
    or isWaterAt(x, aisleY)
    or (margin and (x == 0 or x == MAX_X) and isFarmBreakable(x, upY) ~= nil)
    or (x >= minX and x <= maxX and (WG.get(x, platY, false) == "Rock" or WG.get(x, platY, false) == "Lava" or isWaterAt(x, platY) or (dirtCount > 0 and WG.get(x, platY, false) == nil)))
    or (aisleY == SURFACE_PLAT - 1 and x >= minX and x <= maxX and (WG.get(x, SURFACE_PLAT, false) == "Rock" or WG.get(x, SURFACE_PLAT, false) == "Lava" or isWaterAt(x, SURFACE_PLAT) or (dirtCount > 0 and WG.get(x, SURFACE_PLAT, false) == nil)))
   if need then
    local sc = math.abs(x - px) - (((x - px) * farmDir >= 0) and 140 or 0)
    if sc < bestD then bestD = sc; goalX = x end
   end
  end
  if not goalX then pauseMove(); return end
  if (goalX - px) * farmDir < 0 then farmDir = -farmDir end
  local dir = (goalX >= px) and 1 or -1
  if (dir ~= 0) and (px + dir >= minX and px + dir <= maxX) and WG.get(px + dir, platY, false) == nil and dirtCount > 0 then
   tryPlaceDirt(px + dir, platY, now)
   pauseMove(); return
  end
  local holdFront = (bMode == "punch" and bTarget and bTarget.y == aisleY and math.abs(bTarget.x - px) <= 1 and isSolidAt(bTarget.x, aisleY))
  if holdFront then
   pauseMove()
  else
   walkToward(goalX, aisleY, true, true, bMode == "punch")
  end
 end

 local function dirtFarmStep()
  if not (BC and WG and BA) then Shared.worldStatus("Modul belum siap"); return end
  local ch = LocalPlayer.Character
  local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
  if not hrp then return end
  checkBreakWatch()
  syncDirtBag(false)
  local now = os.clock()
  local px, py = BC.WorldToCell(hrp.Position.X, hrp.Position.Y)
  local range = getRange()
  local platId, platTot = getPlatItem()
  local minX, maxX = getDirtBounds(platId ~= nil)

  -- 0. Cleanup pijakan sementara (fallback jika tidak punya Platform)
  if tempStep then
   if (now - (tempStep.at or now)) > 2.2 or py > tempStep.y + 2 then
    tempStep = nil
   elseif py >= tempStep.y + 2 and px ~= tempStep.x and hasStandFloor(px, py - 1) and math.abs(tempStep.x - px) <= range and math.abs(tempStep.y - py) <= range then
    local fgT = WG.get(tempStep.x, tempStep.y, false)
    if fgT == "Dirt" then
     pauseMove()
     addBreakWatch(tempStep.x, tempStep.y, "Dirt", true)
     legitBreak(tempStep.x, tempStep.y, px, py)
     Shared.worldStatus("Hapus tangga sementara...")
     return
    else
     wPunchSet(false); tempStep = nil
    end
   end
  end

  -- 1. Pungut drop setelah panen pohon Dirt
  if pickupTarget and now < pickupUntil then
   wPunchSet(false)
   walkToward(pickupTarget.x, pickupTarget.y, true, false, false)
   Shared.worldStatus("Pungut Dirt & Seed hasil panen...")
   return
  elseif pickupTarget then
   pickupTarget = nil
   syncDirtBag(true)
  end

  -- 1b. Tambal air terlebih dahulu agar navigasi & tanam seed tidak terganggu genangan air
  local waterTile = findNextWaterTile(px, py)
  if waterTile then
   Shared.worldInfo(string.format("Tambal Air (%d,%d) | Dirt:%d | Seed:%d | Plat:%d", waterTile.x, waterTile.y, dirtCount, seedCount, platTot))
   if math.abs(px - waterTile.x) <= range and math.abs(py - waterTile.y) <= range then
    wPunchSet(false); pauseMove()
    tryPlaceDirt(waterTile.x, waterTile.y, now)
    Shared.worldStatus(string.format("Tambal air (%d,%d) pakai Dirt", waterTile.x, waterTile.y))
    return
   end
   local standY = (waterTile.y % 2 == PLAT_PARITY) and (waterTile.y + 1) or waterTile.y
   if py ~= standY and math.abs(py - waterTile.y) > range then
    navigateVert(standY, px, py, minX, maxX, range, now, "Menuju Air")
    return
   end
   local d = (waterTile.x > px) and 1 or -1
   if py == standY and isFarmBreakable(px + d, py) then
    local bMode = legitBreak(px + d, py, px, py)
    lastBreakActivity = now
    Shared.worldStatus("Gali menuju genangan air...")
    if isSolidAt(px + d, py) and math.abs((px + d) - px) <= 1 then pauseMove(); return end
    walkToward(waterTile.x, standY, true, true, bMode == "punch")
    return
   end
   wPunchSet(false)
   walkToward(waterTile.x, standY, true, true, false)
   Shared.worldStatus(string.format("Menuju air (%d,%d)...", waterTile.x, waterTile.y))
   return
  end

  local lowerAisle = findNextLowerAisle(minX, maxX, platId ~= nil)
  local treeMap, readyTree, sameRowReady
  if WorldCfg.autoDirtSeed then
   treeMap, readyTree, sameRowReady = scanTrees(px, py)
   if activeHarvest and not treeMap[activeHarvest.x .. "," .. activeHarvest.y] then
    worldStats.harvested += 1
    Shared.updateWorldStats()
    pickupTarget = activeHarvest
    pickupUntil = now + 0.45
    activeHarvest = nil
    return
   end

   -- Tentukan kapan harus Harvest:
   -- 1) Ada pohon matang di baris yang sama saat ini
   -- 2) Dirt di backpack habis (<= 0) saat butuh membangun/menambal
   -- 3) Sedang tidak ada lorong break atau saat baru selesai panen berantai
   local needHarvest = sameRowReady or (readyTree and (dirtCount <= 0 or activeHarvest ~= nil))
   if needHarvest and readyTree then
    local targetTree = sameRowReady or readyTree
    activeHarvest = targetTree
    Shared.worldInfo(string.format("Panen (%d,%d) | Dirt:%d | Seed:%d | Plat:%d", targetTree.x, targetTree.y, dirtCount, seedCount, platTot))
    if py ~= targetTree.y then
     navigateVert(targetTree.y, px, py, minX, maxX, range, now, "Balik Panen")
     return
    end
    if math.abs(px - targetTree.x) <= range then
     pauseMove()
     legitBreak(targetTree.x, targetTree.y, px, py)
     Shared.worldStatus(string.format("Harvest pohon Dirt (%d,%d)!", targetTree.x, targetTree.y))
    else
     wPunchSet(false)
     walkToward(targetTree.x, targetTree.y, true, true, false)
     Shared.worldStatus(string.format("Menuju panen (%d,%d)...", targetTree.x, targetTree.y))
    end
    return
   else
    activeHarvest = nil
   end

   -- Prioritas PLANT: saat fase break (atau setelah panen), jika punya DirtSeed langsung tanam dulu lewat plat
   if seedCount > 0 and (lowerAisle ~= nil or dirtCount <= 0 or py == DOOR_ROW) and (seedCount >= 2 or (now - lastBreakActivity) > 0.35) then
    local spot = findPlantSpot(px, py, minX, maxX, treeMap, lowerAisle)
    if spot then
     Shared.worldInfo(string.format("Tanam Seed (%d,%d) | Dirt:%d | Seed:%d | Plat:%d", spot.x, spot.y, dirtCount, seedCount, platTot))
     if py ~= spot.y then
      navigateVert(spot.y, px, py, minX, maxX, range, now, "Naik Tanam")
      return
     end
     wPunchSet(false)
     if math.abs(px - spot.x) <= range then
      if tryPlaceItem(spot.x, spot.y, "DirtSeed", now) then
       Shared.worldStatus(string.format("Tanam Dirt Seed (%d,%d)", spot.x, spot.y))
      end
     end
     walkToward(spot.x, spot.y, true, true, false)
     return
    end
   end
  end

  -- Fase 1: Gali lorong kelang dari Door ke bawah + pasang Platform Kiri (0) & Kanan (99)
  if lowerAisle then
   carveLowerStep(lowerAisle, px, py, minX, maxX, range, now)
   return
  end

  -- Fase 2: Naik lewat Platform + pasang Platform dulu baru Dirt (baris ganjil ke atas)
  local curRow = findNextUpperPlat(minX, maxX, platId ~= nil)
  if not curRow then
   stopWalk(); WorldCfg.autoDirtFarm = false; Shared.refreshWorldToggles(); Shared.refreshTabBadges()
   Shared.worldInfo("Platform Dirt Y=" .. BEDROCK_TOP .. ".." .. MAX_PLAT .. " selesai!")
   Shared.worldStatus("Auto Dirt Farm SELESAI!")
   return
  end

  local needLeftPlat = (platId ~= nil and curRow >= BEDROCK_TOP + 2 and not isPlatformAt(0, curRow))
  local needRightPlat = (platId ~= nil and curRow >= BEDROCK_TOP + 2 and not isPlatformAt(MAX_X, curRow))
  local rowNeedsPlat = needLeftPlat or needRightPlat

  if dirtCount <= 0 and not rowNeedsPlat then
   local hasBreak = false
   for dy = -1, 1 do
    for dx = -range, range do
     if isFarmBreakable(px + dx, py + dy) then hasBreak = true; break end
    end
    if hasBreak then break end
   end
   if not hasBreak then
    syncDirtBag(true)
    if dirtCount <= 0 then
     if WorldCfg.autoDirtSeed and readyTree then
      activeHarvest = readyTree
      navigateVert(readyTree.y, px, py, minX, maxX, range, now, "Balik Panen")
      return
     end
     if seedCount > 0 and WorldCfg.autoDirtSeed then
      local spot = findPlantSpot(px, py, minX, maxX, treeMap or {}, lowerAisle)
      if spot then
       if py ~= spot.y then navigateVert(spot.y, px, py, minX, maxX, range, now, "Tanam Seed")
       else
        if math.abs(px - spot.x) <= range then tryPlaceItem(spot.x, spot.y, "DirtSeed", now) end
        walkToward(spot.x, spot.y, true, true, false)
       end
       return
      end
     end
     if WorldCfg.autoDirtSeed and Workspace:FindFirstChild("Trees") and #Workspace.Trees:GetChildren() > 0 then
      pauseMove()
      Shared.worldInfo(string.format("Tunggu Panen | Dirt:0 | Seed:%d | Plat:%d", seedCount, platTot))
      Shared.worldStatus("Dirt habis, menunggu pohon Dirt siap panen...")
      return
     end
     stopWalk(); WorldCfg.autoDirtFarm = false; Shared.refreshWorldToggles(); Shared.refreshTabBadges()
     Shared.worldStatus("Dirt & Seed habis (x0)!")
     return
    end
   end
  end

  Shared.worldInfo(string.format("Plat Y=%d | Dirt:%d | Seed:%d | Plat:%d | Pos(%d,%d)", curRow, dirtCount, seedCount, platTot, px, py))

  local standRow = curRow + 1
  if py ~= standRow then
   navigateVert(standRow, px, py, minX, maxX, range, now, "Naik Y=" .. standRow)
   return
  end

  -- Pasang Platform di ujung terdekat bila sudah dalam jangkauan (kiri=0 & kanan=99)
  if rowNeedsPlat then
   for _, ex in ipairs({ 0, MAX_X }) do
    if not isPlatformAt(ex, curRow) and math.abs(px - ex) <= range then
     local fgP = WG.get(ex, curRow, false)
     if isFarmBreakable(ex, curRow) then
      pauseMove(); legitBreak(ex, curRow, px, py)
      Shared.worldStatus("Bersihkan ujung plat (" .. ex .. "," .. curRow .. ")")
      return
     elseif fgP == nil then
      if tryPlaceItem(ex, curRow, platId, now) then
       Shared.worldStatus(string.format("Pasang %s di (%d,%d)", platId, ex, curRow))
      end
      return
     end
    end
   end
  end

  local targetX, bestD = nil, 1e9
  for x = minX, maxX do
   local fg = BC.InBounds(x, curRow) and WG.get(x, curRow, false)
   if fg == nil or fg == "Rock" or fg == "Lava" or isWaterBlock(fg) or isFarmBreakable(x, standRow) then
    local sc = math.abs(x - px) - (((x - px) * farmDir >= 0) and 150 or 0)
    if sc < bestD then bestD = sc; targetX = x end
   end
  end
  if not targetX and rowNeedsPlat then
   targetX = needLeftPlat and 0 or MAX_X
  end
  if not targetX then pauseMove(); return end
  if (targetX - px) * farmDir < 0 then farmDir = -farmDir end
  local dir = (targetX >= px) and 1 or -1

  for dx = -range, range do
   local gx = px + dx
   if BC.InBounds(gx, curRow) then
    local fgP = WG.get(gx, curRow, false)
    local fgA = WG.get(gx, standRow, false)
    if fgA == "Dirt" or fgA == "Rock" or fgA == "Lava" then
     addBreakWatch(gx, standRow, fgA, true)
     lastBreakActivity = now
     local bMode = legitBreak(gx, standRow, px, standRow)
     Shared.worldStatus("Bersihkan halangan Y=" .. standRow)
     if bMode == "punch" and isSolidAt(gx, standRow) then pauseMove(); return end
     return
    elseif gx >= minX and gx <= maxX and (fgP == "Rock" or fgP == "Lava") then
     addBreakWatch(gx, curRow, fgP, true)
     lastBreakActivity = now
     pauseMove()
     legitBreak(gx, curRow, px, standRow)
     Shared.worldStatus(string.format("Pecah %s di Y=%d", tostring(fgP), curRow))
     return
    end
   end
  end
  wPunchSet(false)

  local placeCandidates = { px + dir, px + 2 * dir, px, px - dir, px - 2 * dir }
  for _, gx in ipairs(placeCandidates) do
   if gx >= minX and gx <= maxX and math.abs(gx - px) <= range and BC.InBounds(gx, curRow) and (WG.get(gx, curRow, false) == nil or isWaterAt(gx, curRow)) then
    if tryPlaceDirt(gx, curRow, now) then
     Shared.worldStatus(string.format("Pasang Dirt (%d,%d)", gx, curRow))
    end
    break
   end
  end

  local nextFloorSolid = (curRow <= BEDROCK_TOP) or (px + dir < minX) or (px + dir > maxX) or hasStandFloor(px + dir, curRow)
  if not nextFloorSolid then
   pauseMove()
  else
   walkToward(targetX, standRow, true, true, false)
  end
 end

 task.spawn(function()
  while alive do
   if WorldCfg.autoClear then
    if WorldCfg.autoDirtFarm then WorldCfg.autoDirtFarm = false; Shared.refreshWorldToggles(); Shared.refreshTabBadges() end
    RunService.Heartbeat:Wait()
    local ok, err = pcall(clearWorldStep)
    if not ok then stopWalk(); Shared.worldStatus("Error Clear: " .. tostring(err)); task.wait(0.5) end
   elseif WorldCfg.autoDirtFarm then
    RunService.Heartbeat:Wait()
    local ok, err = pcall(dirtFarmStep)
    if not ok then stopWalk(); Shared.worldStatus("Error Dirt Farm: " .. tostring(err)); task.wait(0.5) end
   elseif not (GeigerCfg.autoHunt or GeigerCfg.autoWalkCharge or GeigerCfg.autoCharger) then
    if wPunchHeld or heldMoveKey or lastWalkX ~= nil then stopWalk() end
    task.wait(0.15)
   else
    task.wait(0.15)
   end
  end
 end)

 Shared.worldWalk = walkToward
 Shared.worldStopWalk = stopWalk
 Shared.worldPauseMove = pauseMove
 Shared.worldJump = triggerJump
 Shared.worldSolid = isSolidAt

 function Shared.onClearToggle(on)
  if on then
   WorldCfg.autoDirtFarm = false; Shared.refreshWorldToggles()
   if GeigerCfg.autoHunt or GeigerCfg.autoWalkCharge or GeigerCfg.autoCharger then
    GeigerCfg.autoHunt = false; GeigerCfg.autoWalkCharge = false; GeigerCfg.autoCharger = false
    Shared.refreshGeigerToggles()
   end
   Shared.refreshTabBadges()
   table.clear(skipUntil); lastClearScan = 0; lastGoalKey = nil; sweepDir = 1; table.clear(watchList)
  else
   stopWalk(); Shared.worldStatus("Auto Clear dimatikan")
  end
 end
 function Shared.onDirtFarmToggle(on)
  if on then
   WorldCfg.autoClear = false; Shared.refreshWorldToggles()
   if GeigerCfg.autoHunt or GeigerCfg.autoWalkCharge or GeigerCfg.autoCharger then
    GeigerCfg.autoHunt = false; GeigerCfg.autoWalkCharge = false; GeigerCfg.autoCharger = false
    Shared.refreshGeigerToggles()
   end
   Shared.refreshTabBadges()
   tempStep = nil; farmDir = 1; navEdge = nil; dropPlatFailUntil = 0; dropTryY = nil; climbStepKey = nil; climbForceSpace = false; activeHarvest = nil; pickupTarget = nil; pickupUntil = 0
   table.clear(watchList); refreshDoorCols(); syncDirtBag(true)
  else
   stopWalk(); Shared.worldStatus("Auto Dirt Farm dimatikan")
  end
 end
 table.insert(CleanupList, stopWalk)
end

------------------------------------------------------------
-- 5d. ENGINE F: AUTO GEIGER (Hunt Radar + Walk Charge + Charger)
------------------------------------------------------------
do
 local BC, WG, CA, GCA = Mods.BlockConfig, Mods.WorldGrid, Mods.ClothesAction, Mods.GeigerChargerAction
 local BGet, BSync, GChat = Mods.BackpackGet, Mods.BackpackSync, Mods.GeigerFoundChat
 local GCFG = (BC and BC.Geiger) or {}
 local STILL_SECS = tonumber(GCFG.StillSecs) or 1.5
 local RECHARGE_SECS = tonumber(GCFG.RechargeSecs) or 1200
 local W_W = (BC and BC.Width) or 100
 local W_H = (BC and BC.Height) or 60
 local MAX_X, MAX_Y = W_W - 1, W_H - 1
 local BEDROCK_TOP = (BC and BC.BedrockTop) or 5

 local bagGeiger, bagDead, lastGSync = 0, 0, 0
 local function syncGBag(force)
  if not BGet then return end
  if not force and (os.clock() - lastGSync) < 3.5 then return end
  lastGSync = os.clock()
  local ok, data = pcall(function() return BGet:InvokeServer() end)
  if ok and typeof(data) == "table" then
   bagGeiger = tonumber(data.GeigerCounter) or 0
   bagDead = tonumber(data.DeadGeigerCounter) or 0
  end
 end
 if BSync then
  track(BSync.OnClientEvent:Connect(function(d)
   if typeof(d) == "table" then
    bagGeiger = tonumber(d.GeigerCounter) or 0
    bagDead = tonumber(d.DeadGeigerCounter) or 0
   end
  end))
 end

 local function getEquippedInfo()
  local hand, hasG, hasD = LocalPlayer:GetAttribute("PixelHeld"), false, false
  if hand == "GeigerCounter" then hasG = true elseif hand == "DeadGeigerCounter" then hasD = true end
  local raw = LocalPlayer:GetAttribute("EquippedJson")
  if typeof(raw) == "string" and raw ~= "" then
   local ok, t = pcall(HttpService.JSONDecode, HttpService, raw)
   if ok and typeof(t) == "table" then
    if t.Hand then hand = t.Hand end
    for _, v in pairs(t) do
     if v == "GeigerCounter" then hasG = true
     elseif v == "DeadGeigerCounter" then hasD = true end
    end
   end
  end
  return hand, hasG, hasD
 end

 local function getIrradRem()
  local u = tonumber(LocalPlayer:GetAttribute("IrradiatedUntil")) or 0
  if u <= 0 then return 0 end
  local nowT = workspace:GetServerTimeNow()
  if nowT < 1e9 then nowT = os.time() end
  return math.max(0, math.floor(u - nowT))
 end

 local function fmtTime(sec)
  return string.format("%02d:%02d", math.floor(sec / 60), sec % 60)
 end

 local lastEquipAt, lastChargerUse, patrolDir, patrolOriginX, patrolStX, patrolStAt = 0, 0, 1, nil, nil, 0
 local patrolEscapeUntil, patrolEscapeDir = 0, 1
 local stillUntil, stillCooldown, sweepIdx = 0, 0, 1
 local huntDirX, huntDirY, stTime, stPosX = 1, 1, 0, nil
 local bestNear, bestX, bestY = 1e9, nil, nil
 local s1, estTx, estDy, nearDirY, probeState = nil, nil, nil, nil, nil
 local maxRing, ringEnterX, ringCenterX, vertGoalY, vertStartRing, vertAt = 0, nil, nil, nil, 0, 0

 local function resetHunt()
  stillUntil = 0; stillCooldown = 0; sweepIdx = 1
  huntDirX = 1; huntDirY = 1; stTime = 0; stPosX = nil
  bestNear = 1e9; bestX = nil; bestY = nil
  s1 = nil; estTx = nil; estDy = nil; nearDirY = nil; probeState = nil
  maxRing = 0; ringEnterX = nil; ringCenterX = nil; vertGoalY = nil; vertStartRing = 0; vertAt = 0
 end

 track(LocalPlayer:GetAttributeChangedSignal("GeigerFound"):Connect(function()
  if GeigerCfg.autoHunt then
   geigerStats.found += 1
   Shared.updateGeigerStats()
   resetHunt()
   Shared.geigerStatus("KETEMU! Menunggu charge/irradiated...")
  end
 end))
 if GChat then
  track(GChat.OnClientEvent:Connect(function(a, b)
   local raw = (typeof(a) == "table" and (a.item or a.Item or a.msg or a.Text)) or b or a
   local msg = tostring(raw or "")
   if msg ~= "" and #msg <= 60 then
    geigerStats.lastReward = msg
    Shared.updateGeigerStats()
   end
  end))
 end

 local function getRange()
  local base = (BC and BC.ActionRange) or 2
  return math.clamp(base + math.clamp(tonumber(LocalPlayer:GetAttribute("HitRangeBonus")) or 0, 0, 3), 1, 5)
 end

 local function findCharger(wantReady)
  local blks = Workspace:FindFirstChild("Blocks")
  if not blks then return nil end
  local nowS = Workspace:GetServerTimeNow()
  if nowS < 1e9 then nowS = os.time() end
  local ch = LocalPlayer.Character
  local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
  local px, py = 50, 26
  if hrp and BC then px, py = BC.WorldToCell(hrp.Position.X, hrp.Position.Y) end
  local best, bestD = nil, 1e9
  for _, b in ipairs(blks:GetChildren()) do
   local tid = b:GetAttribute("TypeId")
   local def = tid and BC and BC.ById and BC.ById[tid]
   if def and def.GeigerCharger then
    local chg = b:GetAttribute("Charging") == true
    local done = tonumber(b:GetAttribute("ChargeDone")) or 0
    local isReady = chg and (done - nowS <= 0)
    if (wantReady and isReady) or ((not wantReady) and (not chg)) then
     local gx, gy = b:GetAttribute("GX"), b:GetAttribute("GY")
     if typeof(gx) == "number" and typeof(gy) == "number" then
      local d = math.abs(gx - px) + math.abs(gy - py) * 2
      if d < bestD then bestD = d; best = { x = gx, y = gy } end
     end
    end
   end
  end
  return best
 end

 local function moveVertical(px, py, targetY, dirY)
  local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
  if dirY < 0 or targetY < py then
   local bestX, bestD = nil, 1e9
   for x = 0, MAX_X do
    if BC.InBounds(x, py - 1) and not Shared.worldSolid(x, py - 1) and WG.get(x, py - 1, false) ~= "Lava" then
     local d = math.abs(x - px)
     if d < bestD then bestD = d; bestX = x end
    end
   end
   if bestX then
    Shared.worldWalk(bestX, targetY, true, false, false)
    return true
   end
   return false
  else
   local bestX, bestD = nil, 1e9
   for x = 0, MAX_X do
    if not Shared.worldSolid(x, py + 1) and not Shared.worldSolid(x, py + 2) then
     local hasLedge = (x + 1 <= MAX_X and Shared.worldSolid(x + 1, py + 1) and not Shared.worldSolid(x + 1, py + 2))
      or (x - 1 >= 0 and Shared.worldSolid(x - 1, py + 1) and not Shared.worldSolid(x - 1, py + 2))
     if hasLedge then
      local d = math.abs(x - px)
      if d < bestD then bestD = d; bestX = x end
     end
    end
   end
   if bestX then
    if math.abs(px - bestX) > 0 then
     Shared.worldWalk(bestX, py + 2, true, false, false)
    else
     Shared.worldJump(hum)
     local lx = (bestX + 1 <= MAX_X and Shared.worldSolid(bestX + 1, py + 1) and bestX + 1)
      or (bestX - 1 >= 0 and Shared.worldSolid(bestX - 1, py + 1) and bestX - 1)
     if lx then
      Shared.worldWalk(lx, py + 2, true, false, false)
     end
    end
    return true
   end
   Shared.worldJump(hum)
   return false
  end
 end

 local function walkToCell(tx, ty, px, py)
  if math.abs(py - ty) > 2 then
   local dirY = (ty > py) and 1 or -1
   if moveVertical(px, py, ty, dirY) then return false end
  end
  return Shared.worldWalk(tx, ty, true, false, false)
 end

 local sweepWaypoints = {
  { 18, 26 }, { 50, 26 }, { 82, 26 },
  { 82, 42 }, { 50, 42 }, { 18, 42 },
  { 18, 12 }, { 50, 12 }, { 82, 12 },
 }

 local function geigerStep()
  if not (BC and WG) then Shared.geigerStatus("Modul belum siap"); return end
  local ch = LocalPlayer.Character
  local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
  local hum = ch and ch:FindFirstChildOfClass("Humanoid")
  if not (hrp and hum) then return end

  local function isGeigerActive()
   return GeigerCfg.autoHunt or GeigerCfg.autoWalkCharge or GeigerCfg.autoCharger
  end
  local now = os.clock()
  syncGBag(false)
  if not isGeigerActive() then Shared.worldStopWalk(); return end
  local px, py = BC.WorldToCell(hrp.Position.X, hrp.Position.Y)
  local cw = BC.CellToWorld(px, py)
  local ts = BC.TileSize or 8
  local fx = px + (hrp.Position.X - cw.X) / ts
  local fy = py + (hrp.Position.Y - cw.Y) / ts
  local hand, eqCharged, eqDead = getEquippedInfo()
  local irrad = getIrradRem()
  local gCharge = tonumber(LocalPlayer:GetAttribute("GeigerCharge")) or 0
  local pct = math.clamp(math.floor(gCharge / RECHARGE_SECS * 100), 0, 100)
  local ring = tonumber(LocalPlayer:GetAttribute("GeigerRing")) or 0
  local near = tonumber(LocalPlayer:GetAttribute("GeigerNear"))
  local ringNames = { [0] = "-", [1] = "Merah", [2] = "Kuning", [3] = "Hijau", [4] = "Cepat!" }

  Shared.geigerInfo(string.format("Sinyal: %s%s | Bat: %d%% | Irrad: %s",
   ringNames[ring] or "-", near and string.format(" (%.1f)", near) or "",
   pct, irrad > 0 and fmtTime(irrad) or "Siap"))

  -- 1. Ambil Geiger Charger yang sudah READY
  if GeigerCfg.autoCharger and GCA then
   local readyC = findCharger(true)
   if readyC then
    local range = getRange()
    if math.abs(px - readyC.x) <= range and math.abs(py - readyC.y) <= range then
     Shared.worldPauseMove()
     if (now - lastChargerUse) >= 1.2 then
      lastChargerUse = now
      local ok = pcall(function() return GCA:InvokeServer("Use", readyC.x, readyC.y) end)
      if ok then geigerStats.charged += 1; Shared.updateGeigerStats(); syncGBag(true) end
      Shared.geigerStatus(string.format("Ambil Geiger READY di (%d,%d)", readyC.x, readyC.y))
     end
    else
     Shared.geigerStatus(string.format("Menuju Geiger Charger READY (%d,%d)", readyC.x, readyC.y))
     walkToCell(readyC.x, readyC.y, px, py)
    end
    return
   end
  end

  -- 2. Charge Jalan / Charger jika DeadGeiger atau sedang Irradiated
  local hasCharged = eqCharged or (bagGeiger > 0)
  local hasDead = eqDead or (bagDead > 0) or (gCharge > 0 and not hasCharged)

  if (not GeigerCfg.autoHunt) or irrad > 0 or not hasCharged then
   if hasDead and GeigerCfg.autoWalkCharge then
    if not eqDead and CA then
     if (now - lastEquipAt) >= 0.9 then
      lastEquipAt = now
      CA:FireServer("Equip", "DeadGeigerCounter")
      Shared.geigerStatus("Equip DeadGeiger untuk charge jalan...")
     end
     return
    end
    if not patrolOriginX then patrolOriginX = px; patrolStX = hrp.Position.X; patrolStAt = now end
    local leftBlk = Shared.worldSolid(px - 1, py)
    local rightBlk = Shared.worldSolid(px + 1, py)
    if now < patrolEscapeUntil then
     local escX = math.clamp(px + patrolEscapeDir * 5, 1, MAX_X - 1)
     Shared.worldWalk(escX, py + 2, true, false, false)
     Shared.geigerStatus(string.format("Cari jalan lain (%d%%)...", pct))
     return
    end
    if leftBlk and rightBlk then
     local canHopR = not Shared.worldSolid(px, py + 1) and not Shared.worldSolid(px + 1, py + 1)
     local canHopL = not Shared.worldSolid(px, py + 1) and not Shared.worldSolid(px - 1, py + 1)
     if canHopR or canHopL then
      patrolEscapeDir = (patrolDir == 1 and canHopR) and 1 or (patrolDir == -1 and canHopL and -1) or (canHopR and 1 or -1)
      patrolDir = patrolEscapeDir
      patrolEscapeUntil = now + 0.65
      patrolOriginX = nil
      Shared.worldJump(hum)
      Shared.worldWalk(math.clamp(px + patrolEscapeDir * 5, 1, MAX_X - 1), py + 2, true, false, false)
      Shared.geigerStatus(string.format("Lompat keluar halangan (%d%%)...", pct))
      return
     elseif moveVertical(px, py, py + 4, 1) then
      patrolOriginX = nil
      Shared.geigerStatus(string.format("Naik cari jalur lain (%d%%)...", pct))
      return
     end
    end
    local leftX = math.clamp(patrolOriginX - 10, 2, MAX_X - 2)
    local rightX = math.clamp(patrolOriginX + 10, 2, MAX_X - 2)
    local goalX = (patrolDir == 1) and rightX or leftX
    local aheadBlocked = Shared.worldSolid(px + patrolDir, py)
    local oppBlocked = Shared.worldSolid(px - patrolDir, py)
    if aheadBlocked and not Shared.worldSolid(px, py + 1) and not Shared.worldSolid(px + patrolDir, py + 1) and oppBlocked then
     patrolEscapeDir = patrolDir
     patrolEscapeUntil = now + 0.65
     patrolOriginX = nil
     Shared.worldJump(hum)
    elseif math.abs(px - goalX) <= 1 or aheadBlocked then
     patrolDir = -patrolDir; patrolStX = hrp.Position.X; patrolStAt = now
    elseif patrolStX and (now - patrolStAt) >= 1.2 then
     if math.abs(hrp.Position.X - patrolStX) < 0.8 then
      if aheadBlocked and not Shared.worldSolid(px, py + 1) and not Shared.worldSolid(px + patrolDir, py + 1) then
       patrolEscapeDir = patrolDir; patrolEscapeUntil = now + 0.65; patrolOriginX = nil; Shared.worldJump(hum)
      else
       patrolDir = -patrolDir
      end
     end
     patrolStX = hrp.Position.X; patrolStAt = now
    end
    goalX = (patrolDir == 1) and rightX or leftX
    Shared.worldWalk(goalX, py, true, false, false)
    Shared.geigerStatus(string.format("Charge Jalan (%d%%)%s", pct, irrad > 0 and (" | Irrad " .. fmtTime(irrad)) or ""))
    return
   elseif hasDead and GeigerCfg.autoCharger and GCA then
    local emptyC = findCharger(false)
    if emptyC then
     local range = getRange()
     if math.abs(px - emptyC.x) <= range and math.abs(py - emptyC.y) <= range then
      Shared.worldPauseMove()
      if (now - lastChargerUse) >= 1.2 then
       lastChargerUse = now
       pcall(function() return GCA:InvokeServer("Use", emptyC.x, emptyC.y) end)
       syncGBag(true)
       Shared.geigerStatus(string.format("Masuk DeadGeiger ke Charger (%d,%d)", emptyC.x, emptyC.y))
      end
     else
      Shared.geigerStatus(string.format("Menuju Charger kosong (%d,%d)", emptyC.x, emptyC.y))
      walkToCell(emptyC.x, emptyC.y, px, py)
     end
     return
    end
   end

   Shared.worldPauseMove()
   if (not GeigerCfg.autoHunt) and hasCharged and not hasDead then
    Shared.geigerStatus("Geiger Counter 100% penuh! Nyalakan Auto Hunt.")
   elseif irrad > 0 then
    Shared.geigerStatus("Tunggu Irradiated selesai: " .. fmtTime(irrad))
   elseif not hasCharged then
    Shared.geigerStatus("Tidak ada Geiger Counter di tangan/tas/charger")
   else
    Shared.geigerStatus("Menunggu charger / cooldown...")
   end
   return
  end

  -- 3. Ready untuk Hunt: pastikan GeigerCounter terpasang di Hand
  patrolOriginX = nil
  if hand ~= "GeigerCounter" then
   Shared.worldPauseMove()
   if CA and (now - lastEquipAt) >= 0.9 then
    lastEquipAt = now
    CA:FireServer("Equip", "GeigerCounter")
    Shared.geigerStatus("Equip Geiger Counter...")
   end
   return
  end

  -- 4. Diam untuk memicu StillSecs (1.5s)
  if now < stillUntil then
   Shared.worldPauseMove()
   Shared.geigerStatus(string.format("Diam di titik target (%.1fs)...", math.max(0, stillUntil - now)))
   return
  end

  -- 5. Mode Hijau / Cepat (GeigerNear aktif)
  if ring >= 3 and near then
   if near < bestNear then
    bestNear = near; bestX = fx; bestY = fy
   end
   if near <= 1.25 and now >= stillCooldown then
    stillUntil = now + STILL_SECS + 0.7
    stillCooldown = now + 4.5
    Shared.worldPauseMove()
    return
   end

   if not s1 then
    s1 = { x = fx, y = fy, d = near }
   elseif math.abs(fy - s1.y) <= 0.6 and math.abs(fx - s1.x) >= 1.6 then
    local rawTx = ((fx * fx - s1.x * s1.x) + (s1.d * s1.d - near * near)) / (2 * (fx - s1.x))
    estTx = math.clamp(rawTx, 1, MAX_X - 1)
    estDy = math.sqrt(math.max(0, near * near - (estTx - fx) ^ 2))
    s1 = { x = fx, y = fy, d = near }
   end

   local targetX = estTx or bestX or (fx + huntDirX * 3)
   if near > bestNear + 0.35 then
    targetX = bestX or targetX
   end

   -- Jika sudah sejajar di sumbu X, cek atau gerakkan sumbu Y
   if math.abs(fx - targetX) <= 0.75 and (estTx or near <= bestNear + 0.2) then
    if near <= 1.8 and now >= stillCooldown and probeState == "done" then
     stillUntil = now + STILL_SECS + 0.7
     stillCooldown = now + 4.5
     Shared.worldPauseMove()
     return
    end
    if not nearDirY then
     local dyGuess = estDy or near
     if fy - dyGuess < BEDROCK_TOP then nearDirY = 1
     elseif fy + dyGuess > MAX_Y - 2 then nearDirY = -1
     elseif not probeState then
      probeState = { y0 = fy, d0 = near, t0 = now }
      Shared.worldJump(hum)
      Shared.geigerStatus("Cek arah vertikal (atas/bawah)...")
      return
     elseif (now - probeState.t0) < 0.48 then
      if fy > probeState.y0 + 0.65 and near < probeState.d0 - 0.25 then
       nearDirY = 1; probeState = "done"
      elseif fy > probeState.y0 + 0.65 and near > probeState.d0 + 0.25 then
       nearDirY = -1; probeState = "done"
      end
      return
     else
      nearDirY = (fy >= 28) and -1 or 1
      probeState = "done"
     end
    end
    local wantY = math.clamp(math.floor(fy + nearDirY * (estDy or near) + 0.5), BEDROCK_TOP, MAX_Y - 1)
    if (now - vertAt) > 1.4 and vertStartRing > 0 and near > vertStartRing + 0.9 then
     nearDirY = -nearDirY; vertStartRing = near; vertAt = now
    elseif vertStartRing == 0 then
     vertStartRing = near; vertAt = now
    end
    if not moveVertical(px, py, wantY, nearDirY) and near <= 2.3 and now >= stillCooldown then
     stillUntil = now + STILL_SECS + 0.7
     stillCooldown = now + 4.5
     Shared.worldPauseMove()
    else
     Shared.geigerStatus(string.format("Kunci Y=%d (Near=%.1f)", wantY, near))
    end
    return
   end

   -- Gerak horizontal ke targetX
   local gx = math.clamp(math.floor(targetX + 0.5), 1, MAX_X - 1)
   if stPosX == nil then stPosX = fx; stTime = now
   elseif (now - stTime) > 1.6 then
    if math.abs(fx - stPosX) < 0.4 then huntDirX = -huntDirX; estTx = nil end
    stPosX = fx; stTime = now
   end
   Shared.worldWalk(gx, py, true, false, false)
   Shared.geigerStatus(string.format("Lacak Hijau -> X=%d (Near=%.1f)", gx, near))
   return
  end

  -- 6. Mode Merah (1) / Kuning (2): Cari pusat lingkaran
  if ring >= 1 then
   if ring > maxRing then
    maxRing = ring; ringEnterX = fx; ringCenterX = nil; vertGoalY = nil
   end
   if ring < maxRing and ringEnterX and not ringCenterX then
    ringCenterX = math.clamp((ringEnterX + fx) * 0.5, 2, MAX_X - 2)
    huntDirX = (ringCenterX >= fx) and 1 or -1
   end

   if ringCenterX then
    local cx = math.floor(ringCenterX + 0.5)
    if math.abs(fx - ringCenterX) > 1.4 then
     Shared.worldWalk(cx, py, true, false, false)
     Shared.geigerStatus(string.format("Tengah sinyal X=%d (Ring %d)", cx, ring))
     return
    end
    if not vertGoalY then
     huntDirY = (py < 28) and 1 or -1
     vertGoalY = math.clamp(py + huntDirY * 12, BEDROCK_TOP, MAX_Y - 2)
     vertAt = now; vertStartRing = ring
    end
    if math.abs(py - vertGoalY) <= 1 or (now - vertAt) > 5.5 then
     if ring < vertStartRing or (now - vertAt) > 5.5 then huntDirY = -huntDirY end
     vertGoalY = math.clamp(py + huntDirY * 12, BEDROCK_TOP, MAX_Y - 2)
     vertAt = now; vertStartRing = ring
    end
    if not moveVertical(px, py, vertGoalY, huntDirY) then
     huntDirY = -huntDirY
     vertGoalY = math.clamp(py + huntDirY * 12, BEDROCK_TOP, MAX_Y - 2)
    end
    Shared.geigerStatus(string.format("Cari vertikal -> Y=%d (Ring %d)", vertGoalY, ring))
    return
   end

   local edgeX = (huntDirX == 1) and (MAX_X - 2) or 2
   if px <= 2 and huntDirX == -1 then huntDirX = 1; ringEnterX = fx
   elseif px >= MAX_X - 2 and huntDirX == 1 then huntDirX = -1; ringEnterX = fx
   end
   if stPosX == nil then stPosX = fx; stTime = now
   elseif (now - stTime) > 1.8 then
    if math.abs(fx - stPosX) < 0.5 then huntDirX = -huntDirX end
    stPosX = fx; stTime = now
   end
   Shared.worldWalk(edgeX, py, true, false, false)
   Shared.geigerStatus(string.format("Scan Ring %d arah %s", ring, huntDirX == 1 and "Kanan" or "Kiri"))
   return
  end

  -- 7. Ring == 0: Sweep seluruh world (radius Merah = 30 tile)
  maxRing = 0; ringEnterX = nil; ringCenterX = nil; s1 = nil; estTx = nil; bestNear = 1e9; nearDirY = nil; probeState = nil
  local wp = sweepWaypoints[sweepIdx] or sweepWaypoints[1]
  local reached = walkToCell(wp[1], wp[2], px, py)
  if stPosX == nil then stPosX = fx; stTime = now
  elseif (now - stTime) > 3.5 then
   if math.abs(fx - stPosX) < 0.6 and math.abs(py - wp[2]) > 2 then
    sweepIdx = (sweepIdx % #sweepWaypoints) + 1
   end
   stPosX = fx; stTime = now
  end
  if reached and math.abs(py - wp[2]) <= 4 then
   sweepIdx = (sweepIdx % #sweepWaypoints) + 1
  end
  Shared.geigerStatus(string.format("Sweep radar (%d,%d) [%d/%d]", wp[1], wp[2], sweepIdx, #sweepWaypoints))
 end

 task.spawn(function()
  while alive do
   if GeigerCfg.autoHunt or GeigerCfg.autoWalkCharge or GeigerCfg.autoCharger then
    if WorldCfg.autoClear or WorldCfg.autoDirtFarm then
     WorldCfg.autoClear = false; WorldCfg.autoDirtFarm = false
     Shared.refreshWorldToggles(); Shared.refreshTabBadges()
    end
    RunService.Heartbeat:Wait()
    local ok, err = pcall(geigerStep)
    if not ok then Shared.worldStopWalk(); Shared.geigerStatus("Error Geiger: " .. tostring(err)); task.wait(0.5) end
   else
    task.wait(0.15)
   end
  end
 end)

 local function onAnyGeigerToggle(on, label)
  if on then
   WorldCfg.autoClear = false; WorldCfg.autoDirtFarm = false
   Shared.refreshWorldToggles(); Shared.refreshTabBadges()
   patrolOriginX = nil; patrolStX = nil; patrolEscapeUntil = 0; syncGBag(true)
  elseif not (GeigerCfg.autoHunt or GeigerCfg.autoWalkCharge or GeigerCfg.autoCharger) then
   Shared.worldStopWalk(); Shared.geigerStatus(label .. " dimatikan")
  end
 end
 function Shared.onGeigerHuntToggle(on)
  if on then resetHunt() end
  onAnyGeigerToggle(on, "Auto Hunt Geiger")
 end
 function Shared.onGeigerWalkToggle(on)
  onAnyGeigerToggle(on, "Auto Charge Jalan")
 end
 function Shared.onGeigerChargerToggle(on)
  onAnyGeigerToggle(on, "Auto Geiger Charger")
 end
end

------------------------------------------------------------
-- 6. Cleanup & Modern UI (3 Tabs)
------------------------------------------------------------
local function cleanup()
 alive = false
 for _, fn in ipairs(CleanupList) do pcall(fn) end
 for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
 if Shared.ui then pcall(function() Shared.ui:Destroy() end) end
 env.AutoHubCleanup = nil
end
env.AutoHubCleanup = cleanup

do
 local T = {
  bg = Color3.fromRGB(18, 20, 27), hTop = Color3.fromRGB(28, 32, 44), hBot = Color3.fromRGB(20, 23, 32),
  card = Color3.fromRGB(27, 30, 40), hover = Color3.fromRGB(34, 38, 50), inset = Color3.fromRGB(14, 16, 22),
  border = Color3.fromRGB(52, 58, 76), accent = Color3.fromRGB(92, 130, 255), green = Color3.fromRGB(34, 197, 94),
  greenSoft = Color3.fromRGB(134, 239, 172), off = Color3.fromRGB(62, 68, 86), text = Color3.fromRGB(240, 243, 250),
  muted = Color3.fromRGB(148, 156, 178), btn = Color3.fromRGB(45, 51, 68), red = Color3.fromRGB(220, 74, 74),
 }
 local function mk(cls, props, par, corner, strokeAlpha)
  local o = Instance.new(cls)
  for k, v in pairs(props) do o[k] = v end
  o.Parent = par
  if corner then local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, corner); c.Parent = o end
  if strokeAlpha ~= nil then
   local s = Instance.new("UIStroke"); s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
   s.Color = T.border; s.Thickness = (strokeAlpha == 0.1) and 1.2 or 1; s.Transparency = strokeAlpha; s.Parent = o
  end
  return o
 end

 local parent
 pcall(function() if gethui then parent = gethui() end end)
 if not parent then pcall(function() parent = game:GetService("CoreGui") end) end
 local ui = Instance.new("ScreenGui")
 ui.Name = "GrowtopiaAutoHub"; ui.ResetOnSpawn = false; ui.DisplayOrder = 999; ui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
 if not pcall(function() ui.Parent = parent end) then ui.Parent = LocalPlayer:WaitForChild("PlayerGui") end
 Shared.ui = ui

 local W, H = 396, 514
 local main = mk("Frame", { Size = UDim2.fromOffset(W, H), Position = UDim2.new(1, -392, 0.5, -H / 2), BackgroundColor3 = T.bg, BorderSizePixel = 0, ClipsDescendants = true }, ui, 12, 0.1)
 local header = mk("Frame", { Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = T.hTop, BorderSizePixel = 0 }, main, 12)
 mk("UIGradient", { Rotation = 90, Color = ColorSequence.new(T.hTop, T.hBot) }, header)
 mk("Frame", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1), BackgroundColor3 = T.border, BorderSizePixel = 0 }, header)
 mk("Frame", { Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(14, 18), BackgroundColor3 = T.accent, BorderSizePixel = 0 }, header, 4)
 mk("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(28, 0), Size = UDim2.new(1, -100, 1, 0), Font = Enum.Font.GothamBold, Text = "Growtopia Auto Hub", TextSize = 14, TextColor3 = T.text, TextXAlignment = Enum.TextXAlignment.Left }, header)
 local body = mk("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 44), Size = UDim2.new(1, 0, 1, -44) }, main)

 local collapsed = false
 mk("TextButton", { Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -64, 0, 9), BackgroundColor3 = T.btn, Font = Enum.Font.GothamBold, Text = "-", TextSize = 13, TextColor3 = T.text, AutoButtonColor = false }, header, 7).MouseButton1Click:Connect(function()
  collapsed = not collapsed; body.Visible = not collapsed
  TweenService:Create(main, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(W, collapsed and 44 or H) }):Play()
 end)
 mk("TextButton", { Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -34, 0, 9), BackgroundColor3 = T.red, Font = Enum.Font.GothamBold, Text = "X", TextSize = 13, TextColor3 = T.text, AutoButtonColor = false }, header, 7).MouseButton1Click:Connect(cleanup)

 local tabBar = mk("Frame", { Position = UDim2.fromOffset(12, 10), Size = UDim2.new(1, -24, 0, 34), BackgroundColor3 = T.inset, BorderSizePixel = 0 }, body, 9, 0.35)
 local pages = mk("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 52), Size = UDim2.new(1, 0, 1, -94) }, body)
 local pageBP = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, pages)
 local pageFish = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, pages)
 local pageSurg = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, pages)
 local pageWorld = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, pages)
 local pageGeiger = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, pages)

 local tabBtns = {}
 local function mkTab(id, txt, xS, wS)
  local b = mk("TextButton", { Position = UDim2.new(xS, 3, 0, 3), Size = UDim2.new(wS, -6, 1, -6), Font = Enum.Font.GothamBold, Text = txt, TextSize = 11, AutoButtonColor = false }, tabBar, 7)
  local bg = mk("Frame", { Size = UDim2.fromOffset(6, 6), Position = UDim2.new(1, -10, 0.5, -3), BackgroundColor3 = T.green, Visible = false }, b, 3)
  tabBtns[id] = b; return b, bg
 end
 local bBP, bFish, bSurg, bWorld, bGeiger
 bBP, Shared.bpTabBadge = mkTab("BP", "BFG", 0, 0.20)
 bFish, Shared.fishTabBadge = mkTab("FISH", "Fish", 0.20, 0.20)
 bSurg, Shared.surgTabBadge = mkTab("SURG", "Surgery", 0.40, 0.20)
 bWorld, Shared.worldTabBadge = mkTab("WORLD", "World", 0.60, 0.20)
 bGeiger, Shared.geigerTabBadge = mkTab("GEIGER", "Geiger", 0.80, 0.20)

 local function switchTab(id)
  pageBP.Visible = (id == "BP"); pageFish.Visible = (id == "FISH"); pageSurg.Visible = (id == "SURG")
  pageWorld.Visible = (id == "WORLD"); pageGeiger.Visible = (id == "GEIGER")
  for k, b in pairs(tabBtns) do
   local sel = (k == id)
   TweenService:Create(b, TweenInfo.new(0.15, Enum.EasingStyle.Quad), { BackgroundColor3 = sel and T.accent or T.inset, TextColor3 = sel and Color3.new(1, 1, 1) or T.muted }):Play()
   b.BackgroundTransparency = sel and 0 or 1
  end
 end
 bBP.MouseButton1Click:Connect(function() switchTab("BP") end)
 bFish.MouseButton1Click:Connect(function() switchTab("FISH") end)
 bSurg.MouseButton1Click:Connect(function() switchTab("SURG") end)
 bWorld.MouseButton1Click:Connect(function() switchTab("WORLD") end)
 bGeiger.MouseButton1Click:Connect(function() switchTab("GEIGER") end)
 switchTab("BP")

 local function mkSwitch(par, y, txt, tbl, key, trackList, onChg)
  local c = mk("TextButton", { Position = UDim2.fromOffset(12, y), Size = UDim2.new(1, -24, 0, 38), BackgroundColor3 = T.card, Text = "", AutoButtonColor = false }, par, 9)
  local st = mk("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Color = T.border, Thickness = 1, Transparency = 0.35 }, c)
  mk("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -70, 1, 0), Font = Enum.Font.GothamSemibold, Text = txt, TextSize = 13, TextColor3 = T.text, TextXAlignment = Enum.TextXAlignment.Left }, c)
  local tb = mk("Frame", { Size = UDim2.fromOffset(40, 20), Position = UDim2.new(1, -50, 0.5, -10), BorderSizePixel = 0 }, c, 10)
  local kn = mk("Frame", { Size = UDim2.fromOffset(14, 14), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, tb, 7)
  local function ref(inst)
   local on = tbl[key]
   local col, kp = on and T.green or T.off, on and UDim2.fromOffset(23, 3) or UDim2.fromOffset(3, 3)
   st.Color = on and T.green or T.border; st.Transparency = on and 0.45 or 0.35
   if inst then tb.BackgroundColor3 = col; kn.Position = kp
   else local ti = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out); TweenService:Create(tb, ti, { BackgroundColor3 = col }):Play(); TweenService:Create(kn, ti, { Position = kp }):Play() end
  end
  if trackList then table.insert(trackList, function() ref(false) end) end
  ref(true)
  c.MouseEnter:Connect(function() c.BackgroundColor3 = T.hover end)
  c.MouseLeave:Connect(function() c.BackgroundColor3 = T.card end)
  c.MouseButton1Click:Connect(function() tbl[key] = not tbl[key]; ref(false); Shared.refreshTabBadges(); if onChg then onChg(tbl[key]) end end)
 end

 local function mkStepper(par, y, txt, onD)
  local c = mk("Frame", { Position = UDim2.fromOffset(12, y), Size = UDim2.new(1, -24, 0, 34), BackgroundColor3 = T.card }, par, 9, 0.35)
  mk("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0.5, 0, 1, 0), Font = Enum.Font.GothamSemibold, Text = txt, TextSize = 12, TextColor3 = T.muted, TextXAlignment = Enum.TextXAlignment.Left }, c)
  local v = mk("TextLabel", { BackgroundTransparency = 1, Position = UDim2.new(1, -126, 0, 0), Size = UDim2.fromOffset(54, 34), Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = T.text, TextXAlignment = Enum.TextXAlignment.Center }, c)
  mk("TextButton", { Size = UDim2.fromOffset(26, 24), Position = UDim2.new(1, -66, 0.5, -12), BackgroundColor3 = T.btn, Font = Enum.Font.GothamBold, Text = "-", TextSize = 15, TextColor3 = T.text }, c, 6).MouseButton1Click:Connect(function() onD(-1) end)
  mk("TextButton", { Size = UDim2.fromOffset(26, 24), Position = UDim2.new(1, -34, 0.5, -12), BackgroundColor3 = T.btn, Font = Enum.Font.GothamBold, Text = "+", TextSize = 15, TextColor3 = T.text }, c, 6).MouseButton1Click:Connect(function() onD(1) end)
  return v
 end

 local function mkLbl(par, x, y, wOff, h, sz, col, bold, wrap)
  return mk("TextLabel", {
   BackgroundTransparency = 1, Position = UDim2.fromOffset(x, y), Size = UDim2.new(1, wOff, 0, h),
   Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham, TextSize = sz, TextColor3 = col,
   TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = wrap and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
   TextWrapped = wrap == true, TextTruncate = wrap and Enum.TextTruncate.None or Enum.TextTruncate.AtEnd,
  }, par)
 end

 -- TAB 1: BREAK & PLACE
 mkSwitch(pageBP, 2, "Auto Break", BP, "autoBreak", nil, Shared.bpOnBreakToggle)
 mkSwitch(pageBP, 46, "Auto Place", BP, "autoPlace", nil, Shared.bpOnPlaceToggle)
 Shared.slotLabel = mkStepper(pageBP, 90, "Slot Hotbar Blok", function(d) Shared.setSlot(BP.slot + d) end)
 Shared.widthLabel = mkStepper(pageBP, 130, "Lebar Jangkauan", function(d) Shared.setWidth(BP.width + d) end)
 Shared.setSlot(BP.slot); Shared.setWidth(BP.width)

 local dirCard = mk("Frame", { Position = UDim2.fromOffset(12, 170), Size = UDim2.new(1, -24, 0, 34), BackgroundColor3 = T.card }, pageBP, 9, 0.35)
 mk("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.fromOffset(72, 34), Font = Enum.Font.GothamSemibold, Text = "Arah Target", TextSize = 12, TextColor3 = T.muted, TextXAlignment = Enum.TextXAlignment.Left }, dirCard)
 Shared.dirBtn = mk("TextButton", { Position = UDim2.new(0, 88, 0.5, -12), Size = UDim2.new(1, -154, 0, 24), Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = T.text }, dirCard, 6)
 Shared.refreshDirBtn(); Shared.dirBtn.MouseButton1Click:Connect(Shared.bpToggleDir)
 mk("TextButton", { Position = UDim2.new(1, -62, 0.5, -12), Size = UDim2.fromOffset(54, 24), BackgroundColor3 = T.btn, Font = Enum.Font.GothamBold, Text = "Re-Lock", TextSize = 11, TextColor3 = T.text }, dirCard, 6).MouseButton1Click:Connect(Shared.bpReLock)

 local modeCard = mk("Frame", { Position = UDim2.fromOffset(12, 210), Size = UDim2.new(1, -24, 0, 34), BackgroundColor3 = T.card }, pageBP, 9, 0.35)
 mk("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.fromOffset(76, 34), Font = Enum.Font.GothamSemibold, Text = "Mode BFG", TextSize = 12, TextColor3 = T.muted, TextXAlignment = Enum.TextXAlignment.Left }, modeCard)
 Shared.breakModeBtn = mk("TextButton", { Position = UDim2.new(0, 92, 0.5, -12), Size = UDim2.new(1, -100, 0, 24), Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = T.text }, modeCard, 6)
 local function refModeBtn()
  local b = Shared.breakModeBtn
  b.Text = (BP.mode == "TURBO" and "Turbo (Direct Remote)") or (BP.mode == "LEGIT" and "Legit (Auto F -> Klik)") or "Klik Kiri (Slot 1)"
  b.BackgroundColor3 = (BP.mode == "TURBO") and Color3.fromRGB(46, 86, 148) or T.btn
 end
 refModeBtn()
 Shared.breakModeBtn.MouseButton1Click:Connect(function() Shared.bpCycleMode(); refModeBtn(); Shared.refreshBPInfo() end)

 local bpBox = mk("Frame", { Position = UDim2.fromOffset(12, 252), Size = UDim2.new(1, -24, 0, 92), BackgroundColor3 = T.inset }, pageBP, 9, 0.35)
 Shared.bpStatusLabel = mkLbl(bpBox, 10, 8, -20, 36, 12, T.text, false, true)
 Shared.bpInfoLabel = mkLbl(bpBox, 10, 48, -20, 16, 11, T.accent, false, false)
 Shared.bpStatsLabel = mkLbl(bpBox, 10, 68, -20, 16, 12, T.greenSoft, true, false)
 mkLbl(pageBP, 14, 348, -28, 26, 11, T.muted, false, true).Text = "Target terkunci di titik awal walau bergerak menjauh. RightCtrl: hide/show UI."

 -- TAB 2: AUTO FISH
 mkSwitch(pageFish, 2, "Auto Lempar (Perfect)", Fish, "autoCast", Shared.fishToggleRefreshers, function(on)
  if not on and Shared.fishForceRelease then Shared.fishForceRelease() end
 end)
 mkSwitch(pageFish, 44, "Auto Tarik Ikan", Fish, "autoReel", Shared.fishToggleRefreshers, function(on)
  if not on and Shared.fishForceRelease then Shared.fishForceRelease() end
 end)
 mkSwitch(pageFish, 86, "Silent Instant Land", Fish, "instantCatch", Shared.fishToggleRefreshers, function(on)
  if on and not Fish.autoReel then Fish.autoReel = true; Shared.refreshFishToggles() end
 end)
 mkSwitch(pageFish, 128, "Auto Lempar Ulang", Fish, "autoRecast", Shared.fishToggleRefreshers, function(on)
  if on and not Fish.autoCast then Shared.fishStatus("Nyalakan Auto Lempar juga")
  elseif not on and Shared.fishForceRelease then Shared.fishForceRelease() end
 end)
 local fishBox = mk("Frame", { Position = UDim2.fromOffset(12, 174), Size = UDim2.new(1, -24, 0, 108), BackgroundColor3 = T.inset }, pageFish, 9, 0.35)
 Shared.fishStatusLabel = mkLbl(fishBox, 10, 10, -20, 48, 12, T.text, false, true)
 Shared.fishStatsLabel = mkLbl(fishBox, 10, 62, -20, 18, 12, T.greenSoft, true, false)
 mkLbl(fishBox, 10, 84, -20, 16, 11, T.accent, false, false).Text = string.format("Batas Perfect: %.2f  |  Toggle UI: RightCtrl", Mods.PERFECT)
 mkLbl(pageFish, 14, 290, -28, 50, 11, T.muted, false, true).Text = "Equip pancing, nyalakan toggle, lalu klik air & tahan sekali. Silent Instant Land menyembunyikan bar minigame."

 -- TAB 3: AUTO SURGERY
 mkSwitch(pageSurg, 2, "Auto Surgery (Direct Remote)", Surg, "autoSolve", Shared.surgToggleRefreshers, Shared.onSurgSolveToggle)
 mkSwitch(pageSurg, 46, "Auto Close Hasil", Surg, "autoClose", Shared.surgToggleRefreshers)
 mkSwitch(pageSurg, 90, "Auto Wrench Surg-E", Surg, "autoWrench", Shared.surgToggleRefreshers)
 Shared.surgDelayLabel = mkStepper(pageSurg, 134, "Jeda Antar Tool", function(d) Shared.setSurgDelay(Surg.delay + d * 0.05) end)
 Shared.setSurgDelay(Surg.delay)
 local surgBox = mk("Frame", { Position = UDim2.fromOffset(12, 176), Size = UDim2.new(1, -24, 0, 114), BackgroundColor3 = T.inset }, pageSurg, 9, 0.35)
 Shared.surgStatusLabel = mkLbl(surgBox, 10, 10, -20, 44, 12, T.text, false, true)
 Shared.surgInfoLabel = mkLbl(surgBox, 10, 58, -20, 16, 11, T.accent, false, false)
 Shared.surgStatsLabel = mkLbl(surgBox, 10, 82, -20, 18, 12, T.greenSoft, true, false)
 mkLbl(pageSurg, 14, 298, -28, 58, 11, T.muted, false, true).Text = "Pastikan semua indikator hijau (Clean, Fever None, Asleep, Pulse, Bones) sebelum FIX IT + anti-loop & auto stop stok x0."

 -- TAB 4: WORLD (AUTO CLEAR & AUTO DIRT FARM + PLAT + SEED)
 mkSwitch(pageWorld, 2, "Auto Clear (Cave/Dirt/Rock/Lava)", WorldCfg, "autoClear", Shared.worldToggleRefreshers, Shared.onClearToggle)
 mkSwitch(pageWorld, 44, "Auto Dirt Farm + Platform", WorldCfg, "autoDirtFarm", Shared.worldToggleRefreshers, Shared.onDirtFarmToggle)
 mkSwitch(pageWorld, 86, "Auto Tanam & Panen Seed Dirt", WorldCfg, "autoDirtSeed", Shared.worldToggleRefreshers)
 mkSwitch(pageWorld, 128, "Sisakan Pinggir X=0 & 99", WorldCfg, "leaveMargin", Shared.worldToggleRefreshers)
 local worldBox = mk("Frame", { Position = UDim2.fromOffset(12, 172), Size = UDim2.new(1, -24, 0, 102), BackgroundColor3 = T.inset }, pageWorld, 9, 0.35)
 Shared.worldStatusLabel = mkLbl(worldBox, 10, 8, -20, 40, 12, T.text, false, true)
 Shared.worldInfoLabel = mkLbl(worldBox, 10, 52, -20, 18, 11, T.accent, false, false)
 Shared.worldStatsLabel = mkLbl(worldBox, 10, 76, -20, 18, 11, T.greenSoft, true, false)
 mkLbl(pageWorld, 14, 282, -28, 72, 11, T.muted, false, true).Text = "Mulai dari Door gali ke bawah sambil pasang Platform di ujung, lalu naik pakai Platform & pasang lantai Dirt. Saat dapat DirtSeed langsung ditanam, & otomatis balik Harvest jika pohon matang."

 -- TAB 5: AUTO GEIGER
 mkSwitch(pageGeiger, 2, "Auto Hunt Geiger (Radar)", GeigerCfg, "autoHunt", Shared.geigerToggleRefreshers, Shared.onGeigerHuntToggle)
 mkSwitch(pageGeiger, 46, "Auto Charge Jalan (20m)", GeigerCfg, "autoWalkCharge", Shared.geigerToggleRefreshers, Shared.onGeigerWalkToggle)
 mkSwitch(pageGeiger, 90, "Auto Pakai Geiger Charger", GeigerCfg, "autoCharger", Shared.geigerToggleRefreshers, Shared.onGeigerChargerToggle)
 local geigerBox = mk("Frame", { Position = UDim2.fromOffset(12, 138), Size = UDim2.new(1, -24, 0, 116), BackgroundColor3 = T.inset }, pageGeiger, 9, 0.35)
 Shared.geigerStatusLabel = mkLbl(geigerBox, 10, 10, -20, 44, 12, T.text, false, true)
 Shared.geigerInfoLabel = mkLbl(geigerBox, 10, 58, -20, 18, 11, T.accent, false, false)
 Shared.geigerStatsLabel = mkLbl(geigerBox, 10, 84, -20, 18, 12, T.greenSoft, true, false)
 mkLbl(pageGeiger, 14, 264, -28, 86, 11, T.muted, false, true).Text = "Otomatis equip Geiger Counter, melacak sinyal Merah/Kuning/Hijau hingga diam 1.5s. Saat DeadGeiger & Irradiated (20m), Auto Charge Jalan mengisi baterai otomatis sambil menunggu cooldown."

 -- FOOTER: ANTI-AFK GLOBAL
 do
  local afkBtn = mk("TextButton", { Position = UDim2.new(0, 12, 1, -38), Size = UDim2.new(1, -24, 0, 30), BackgroundColor3 = T.card, Text = "", AutoButtonColor = false }, body, 8)
  local afkSt = mk("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Color = T.border, Thickness = 1, Transparency = 0.35 }, afkBtn)
  Shared.afkSubLabel = mk("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -64, 1, 0), Font = Enum.Font.GothamSemibold, Text = "Anti-AFK (Anti Kick Idle)", TextSize = 12, TextColor3 = T.text, TextXAlignment = Enum.TextXAlignment.Left }, afkBtn)
  local atb = mk("Frame", { Size = UDim2.fromOffset(36, 18), Position = UDim2.new(1, -44, 0.5, -9), BorderSizePixel = 0 }, afkBtn, 9)
  local akn = mk("Frame", { Size = UDim2.fromOffset(12, 12), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, atb, 6)
  local function refAfk()
   local on = Misc.antiAfk
   afkSt.Color = on and T.green or T.border; afkSt.Transparency = on and 0.45 or 0.35
   atb.BackgroundColor3 = on and T.green or T.off
   akn.Position = on and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3)
  end
  refAfk()
  afkBtn.MouseButton1Click:Connect(function() Misc.antiAfk = not Misc.antiAfk; refAfk() end)
 end

 Shared.updateBPStats(); Shared.refreshBPInfo()
 Shared.bpStatus((Mods.BlockConfig and Mods.WorldGrid) and "Siap (Mode Turbo). Posisi & arah dikunci saat ON." or "Modul BlockConfig/WorldGrid tidak terbaca.")
 Shared.updateFishStats(); Shared.fishStatus("Siap. Nyalakan toggle, lalu klik air dan tahan.")
 Shared.updateSurgStats(); Shared.surgInfo("Pasien: -"); Shared.surgStatus("Siap. Nyalakan Auto Surgery lalu Wrench pasien / Surg-E.")
 Shared.updateWorldStats(); Shared.worldInfo("Pos: -"); Shared.worldStatus("Siap. Nyalakan Auto Clear atau Auto Dirt Farm.")
 Shared.updateGeigerStats(); Shared.geigerInfo("Sinyal: -"); Shared.geigerStatus("Siap. Nyalakan Auto Hunt Geiger.")
 Shared.refreshTabBadges()

 local dragging, dragStart, startPos = false, nil, nil
 header.InputBegan:Connect(function(inp)
  if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
   dragging = true; dragStart = inp.Position; startPos = main.Position
   inp.Changed:Connect(function() if inp.UserInputState == Enum.UserInputState.End then dragging = false end end)
  end
 end)
 track(UserInputService.InputChanged:Connect(function(inp)
  if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
   local d = inp.Position - dragStart
   main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
  end
 end))
 track(UserInputService.InputBegan:Connect(function(inp, gp)
  if not gp and inp.KeyCode == Enum.KeyCode.RightControl then main.Visible = not main.Visible end
 end))
end

print("[GrowtopiaAutoHub v4.1] siap dipakai.")
