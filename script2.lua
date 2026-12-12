-- ═══════════════════════════════════════════════════════════
-- OUTSPAMMER SUPREMO (v171) - SHOTGUN HITBOX
-- ═══════════════════════════════════════════════════════════
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local Players             = game:GetService("Players")
local StarterGui          = game:GetService("StarterGui")
local UserInputService    = game:GetService("UserInputService")
local RunService          = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local Workspace           = workspace

local LocalPlayer = Players.LocalPlayer

-- ═══ CONFIGURAÇÃO (DELTA TIME CONTROL) ═══
local FIRE_RATE_HZ       = 100   -- Tiros por segundo (100 tiros * 4 ossos = 400 pacotes/s)
local MAX_FIRE_PER_FRAME = 3     -- Teto por loop para não lagar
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

-- ═══ 4. LEITURA DE HABILIDADE (SMART CACHE) ═══
local cachedAbility = nil
local lastValidAbility = nil 
task.spawn(function()
    local pg = LocalPlayer:WaitForChild("PlayerGui", 5)
    local iface = pg and pg:WaitForChild("Interface", 5)
    local wheel = iface and iface:WaitForChild("Wheel", 5)
    local label = wheel and wheel:WaitForChild("Ability", 5)
    
    if label and label:IsA("TextLabel") then
        if label.Text ~= "" and label.Text ~= "UNEQUIP" then 
            cachedAbility = label.Text 
            lastValidAbility = cachedAbility
        end
        
        label:GetPropertyChangedSignal("Text"):Connect(function()
            local txt = label.Text
            if txt and txt ~= "" and txt ~= "UNEQUIP" then 
                cachedAbility = txt 
                lastValidAbility = cachedAbility
            end
        end)
    end
end)

-- ═══ 5. ALVOS (SHOTGUN HITBOX) ═══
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
        local player = Players:GetPlayerFromCharacter(model)
        if model:IsA("Model") and model ~= char and player then
            local hum = model:FindFirstChildOfClass("Humanoid")
            local root = model:FindFirstChild("HumanoidRootPart")
            local head = model:FindFirstChild("Head")
            local upperTorso = model:FindFirstChild("UpperTorso")
            local lowerTorso = model:FindFirstChild("LowerTorso")
            local torso = model:FindFirstChild("Torso")
            
            if hum and root and head then
                local isFriend = (FriendCache[player.UserId] or FriendCache[player.Name]) or FriendCache[model.Name]
                local isNPC = (model:GetAttribute("NPC") or model:FindFirstChild("NPC"))
                
                if not isNPC then
                    local isRagdoll = (hum:GetState() == Enum.HumanoidStateType.Physics) or model:FindFirstChild("Ragdolled")
                    
                    -- COLETA TODOS OS OSSOS POSSÍVEIS PARA O SHOTGUN
                    local parts = {}
                    if isRagdoll then
                        -- No chão, mira no tronco e no root
                        if upperTorso then table.insert(parts, upperTorso) end
                        if lowerTorso then table.insert(parts, lowerTorso) end
                        if torso then table.insert(parts, torso) end
                        table.insert(parts, root)
                    else
                        -- Em pé, mira na cabeça, tronco e root
                        table.insert(parts, head)
                        if upperTorso then table.insert(parts, upperTorso) end
                        if torso then table.insert(parts, torso) end
                        table.insert(parts, root)
                    end
                    
                    local entry = Targets[model]
                    if entry then
                        entry.parts = parts
                        entry.isRagdoll = isRagdoll
                        entry.eligible = hum.Health > 0 and not isFriend
                        entry.rootPos = root.Position
                    else
                        Targets[model] = { parts = parts, isRagdoll = isRagdoll, eligible = hum.Health > 0 and not isFriend, rootPos = root.Position }
                    end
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
            local dSq = (myPos - entry.rootPos).Magnitude^2
            if dSq < shortest then
                shortest = dSq
                closest = model
            end
        end
    end
    return closest
end

-- ═══ 6. O DISPARO (SHOTGUN) ═══
local AbilityTrigger = NetworkFolder:WaitForChild("AbilityTrigger")
local DirectFire = AbilityTrigger.FireServer

-- ═══ 7. MOTOR DE DELTA TIME (CONTROLE DO PING) ═══
local accumHeartbeat = 0
local accumStepped = 0
local accumPresim = 0

local function processAccum(dt, accum)
    if not IsSpamActive then return 0 end
    if dt > 0.1 then dt = 0.1 end
    
    local char = LocalPlayer.Character
    local cam = Workspace.CurrentCamera
    if not char or not cam then return 0 end
    
    local currentAbility = cachedAbility or lastValidAbility
    local entry = Targets[lockedTarget]
    
    if not currentAbility or not entry then return 0 end
    local habData = Abilities[currentAbility]
    if not habData then return 0 end

    -- Cálculo de Estado
    local myHum = char:FindFirstChildOfClass("Humanoid")
    local isMeRagdoll = (myHum and myHum:GetState() == Enum.HumanoidStateType.Physics) or char:FindFirstChild("Ragdolled")
    local isTargetRagdoll = entry.isRagdoll
    
    -- Acumulador com Delta Time (Mantém a taxa de 100 tiros/s)
    accum = accum + dt * (FIRE_RATE_HZ / 3)
    if accum > MAX_FIRE_PER_FRAME then accum = MAX_FIRE_PER_FRAME end
    
    local fires = math.floor(accum)
    if fires > 0 then
        for _ = 1, fires do 
            if habData.Type == "Hit" then
                -- A MÁGICA DO SHOTGUN: Manda um pacote para cada osso
                for _, part in ipairs(entry.parts) do
                    local predictedPos = part.Position + (part.AssemblyLinearVelocity * (isTargetRagdoll and 0.02 or 0.15))
                    DirectFire(AbilityTrigger, currentAbility, CFrame.new(predictedPos))
                end
            elseif habData.Type == "Click" or habData.Type == "Target" or habData.Type == "DualHold" then
                DirectFire(AbilityTrigger, currentAbility, lockedTarget)
            end
        end

        -- VIM para o Ragdoll (Roda 60Hz pra não travar a rede)
        if isMeRagdoll or isTargetRagdoll then
            if fires % 2 == 0 then -- Controla o VIM para rodar mais devagar
                local originalCam = cam.CFrame
                local camPos = char.HumanoidRootPart.Position
                if isMeRagdoll then camPos = camPos + Vector3.new(0, 3, 0) end
                
                local part = entry.parts[1]
                local predictedPos = part.Position + (part.AssemblyLinearVelocity * (isTargetRagdoll and 0.02 or 0.15))
                
                cam.CFrame = CFrame.new(camPos, predictedPos)
                
                VirtualInputManager:SendMouseButtonEvent(cam.ViewportSize.X/2, cam.ViewportSize.Y/2, 0, true, game, 1)
                VirtualInputManager:SendMouseButtonEvent(cam.ViewportSize.X/2, cam.ViewportSize.Y/2, 0, false, game, 1)
                
                cam.CFrame = originalCam
            end
        end
        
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
                Title = "OUTSPAMMER v171",
                Text = IsSpamActive and "SHOTGUN HITBOX ON" or "OFF",
                Duration = 1
            })
        end)
    end
end)
