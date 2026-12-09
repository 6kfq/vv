-- ═══════════════════════════════════════════════════════════
-- OUTSPAMMER SUPREMO (v139) - v116 OTIMIZADO
-- ═══════════════════════════════════════════════════════════
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local Players             = game:GetService("Players")
local StarterGui          = game:GetService("StarterGui")
local UserInputService    = game:GetService("UserInputService")
local RunService          = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local Workspace           = workspace

local LocalPlayer = Players.LocalPlayer

-- ═══ CONFIGURAÇÃO ═══
local FIRE_RATE_HZ       = 600   
local MAX_FIRE_PER_FRAME = 15    
local IsSpamActive       = false
local toggleKey          = Enum.KeyCode.One

local Libraries = ReplicatedStorage:WaitForChild("Libraries")
local Abilities = require(Libraries:WaitForChild("Abilities"))
local Utility   = require(Libraries:WaitForChild("Utility"))
local NetworkFolder = ReplicatedStorage:WaitForChild("Network")

-- ═══ 1. BYPASS DO SKILLCHECK ═══
pcall(function()
    local oldSkillCheck = Utility.SkillCheck
    Utility.SkillCheck = function(self, isStarting, callback)
        if callback then callback("Great") end
        return true
    end
end)

-- ═══ 2. RANGE EXPANDER ═══
for _, hab in pairs(Abilities) do
    if type(hab) == "table" then
        if hab.Magnitude then hab.Magnitude = 9999 end
        if hab.Range then hab.Range = 9999 end
    end
end

-- ═══ 3. FRIENDS CACHE ═══
local FriendCache = {}
local function cacheFriend(p)
    if p == LocalPlayer then return end
    local s, f = pcall(function() return LocalPlayer:IsFriendsWith(p.UserId) end)
    if s and f then
        FriendCache[p.UserId] = true
        FriendCache[p.Name] = true
    end
end
for _, p in ipairs(Players:GetPlayers()) do cacheFriend(p) end
Players.PlayerAdded:Connect(cacheFriend)

-- ═══ 4. LEITURA DE HABILIDADE ═══
local cachedAbility = nil
local abilityLabel = nil
task.spawn(function()
    local pg = LocalPlayer:WaitForChild("PlayerGui", 5)
    local iface = pg and pg:WaitForChild("Interface", 5)
    local wheel = iface and iface:WaitForChild("Wheel", 5)
    local label = wheel and wheel:WaitForChild("Ability", 5)
    if label and label:IsA("TextLabel") then
        abilityLabel = label
        if label.Text ~= "" and label.Text ~= "UNEQUIP" then cachedAbility = label.Text end
        label:GetPropertyChangedSignal("Text"):Connect(function()
            local txt = label.Text
            if txt and txt ~= "" and txt ~= "UNEQUIP" then cachedAbility = txt end
        end)
    end
end)

-- ═══ 5. ALVOS (MIRA INTELIGENTE) ═══
local Targets = {}
local function refreshTargets()
    local g = Workspace:FindFirstChild("Game")
    local chars = g and g:FindFirstChild("Characters") or Workspace:FindFirstChild("Characters")
    if not chars then return end
    local char = LocalPlayer.Character

    for model in pairs(Targets) do
        if not model.Parent then Targets[model] = nil end
    end

    for _, model in ipairs(chars:GetChildren()) do
        if model:IsA("Model") and model ~= char then
            local hum = model:FindFirstChildOfClass("Humanoid")
            local root = model:FindFirstChild("HumanoidRootPart")
            local head = model:FindFirstChild("Head")
            
            if hum and root and head then
                local player = Players:GetPlayerFromCharacter(model)
                local isFriend = (player and (FriendCache[player.UserId] or FriendCache[player.Name])) or FriendCache[model.Name]
                
                local isRagdoll = (hum:GetState() == Enum.HumanoidStateType.Physics) or model:FindFirstChild("Ragdolled")
                local targetPart = isRagdoll and root or head
                
                local entry = Targets[model]
                if entry then
                    entry.pos = targetPart.Position
                    entry.velocity = targetPart.AssemblyLinearVelocity
                    entry.eligible = hum.Health > 0 and not isFriend
                else
                    Targets[model] = { pos = targetPart.Position, velocity = targetPart.AssemblyLinearVelocity, eligible = hum.Health > 0 and not isFriend }
                end
            end
        end
    end
end

local lockedTarget = nil
local function pickTarget()
    local char = LocalPlayer.Character
    if not char then return nil end
    local myTorso = char:FindFirstChild("HumanoidRootPart")
    if not myTorso then return nil end
    
    local myPos = myTorso.Position
    local closest, shortest = nil, math.huge
    
    for model, entry in pairs(Targets) do
        if entry.eligible and model.Parent then
            local dSq = (myPos - entry.pos).Magnitude^2
            if dSq < shortest then
                shortest = dSq
                closest = model
            end
        end
    end
    return closest
end

-- ═══ 6. O ARSENAL (DIRECT FIRE + VIM) ═══
local AbilityTrigger = NetworkFolder:WaitForChild("AbilityTrigger")
local DirectFire = AbilityTrigger.FireServer

local function fireOnce()
    if not cachedAbility or not lockedTarget then return end
    local habData = Abilities[cachedAbility]
    if not habData then return end
    
    local entry = Targets[lockedTarget]
    if not entry then return end

    local char = LocalPlayer.Character
    local cam = Workspace.CurrentCamera
    if not char or not cam then return end
    
    local predictedPos = entry.pos + (entry.velocity * 0.15) 
    local originalCam = cam.CFrame

    -- Spoof de câmera APENAS para o VIM não errar
    cam.CFrame = CFrame.new(char.HumanoidRootPart.Position, predictedPos)

    -- DirectFire (Respeitando o Type)
    pcall(function()
        if habData.Type == "Hit" then
            DirectFire(AbilityTrigger, cachedAbility, CFrame.new(predictedPos))
        elseif habData.Type == "Click" or habData.Type == "Target" or habData.Type == "DualHold" then
            DirectFire(AbilityTrigger, cachedAbility, lockedTarget)
        end
    end)

    -- VIM (Garante o clique rápido)
    pcall(function()
        VirtualInputManager:SendMouseButtonEvent(cam.ViewportSize.X/2, cam.ViewportSize.Y/2, 0, true, game, 1)
        VirtualInputManager:SendMouseButtonEvent(cam.ViewportSize.X/2, cam.ViewportSize.Y/2, 0, false, game, 1)
    end)

    cam.CFrame = originalCam
end

-- ═══ 7. MOTOR TRIPLO (DO v116, SEM LAG) ═══
local accumHeartbeat = 0
local accumStepped = 0
local accumPresim = 0

local function processAccum(dt, accum)
    if not IsSpamActive then return 0 end
    if dt > 0.1 then dt = 0.1 end
    
    accum = accum + dt * (FIRE_RATE_HZ / 3)
    if accum > MAX_FIRE_PER_FRAME then accum = MAX_FIRE_PER_FRAME end
    
    local fires = math.floor(accum)
    if fires > 0 then
        for _ = 1, fires do fireOnce() end
        accum = accum - fires
    end
    return accum
end

RunService.PreSimulation:Connect(function(dt) accumPresim = processAccum(dt, accumPresim) end)
RunService.Stepped:Connect(function(dt) accumStepped = processAccum(dt, accumStepped) end)
RunService.Heartbeat:Connect(function(dt) accumHeartbeat = processAccum(dt, accumHeartbeat) end)

RunService.Heartbeat:Connect(function()
    if IsSpamActive then
        refreshTargets()
        lockedTarget = pickTarget()
    end
end)

-- ═══ 8. TOGGLE ═══
UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == toggleKey then
        IsSpamActive = not IsSpamActive
        if not IsSpamActive then
            accumHeartbeat = 0; accumStepped = 0; accumPresim = 0
            lockedTarget = nil
        end
        pcall(function()
            StarterGui:SetCore("SendNotification", {
                Title = "OUTSPAMMER v139",
                Text = IsSpamActive and "DELTA + VIM ON" or "OFF",
                Duration = 1
            })
        end)
    end
end)
