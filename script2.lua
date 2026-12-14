-- ═══════════════════════════════════════════════════════════
-- OUTSPAMMER SUPREMO (v207) - FORCE ANIMATION ALIVE (TECLA 2)
-- ═══════════════════════════════════════════════════════════
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local Players             = game:GetService("Players")
local StarterGui          = game:GetService("StarterGui")
local UserInputService    = game:GetService("UserInputService")
local RunService          = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local Workspace           = workspace

local LocalPlayer = Players.LocalPlayer

local FIRE_RATE_HZ       = 100   
local MAX_FIRE_PER_FRAME = 3     
local IsSpamActive       = false
local toggleKey          = Enum.KeyCode.Two

local Libraries = ReplicatedStorage:WaitForChild("Libraries")
local Abilities = require(Libraries:WaitForChild("Abilities"))
local Utility   = require(Libraries:WaitForChild("Utility"))
local NetworkFolder = ReplicatedStorage:WaitForChild("Network")

pcall(function()
    local oldSkillCheck = Utility.SkillCheck
    Utility.SkillCheck = function(self, isStarting, callback)
        if callback then callback("Great") end
        return true
    end
end)

for _, hab in pairs(Abilities) do
    if type(hab) == "table" then
        if hab.Magnitude then hab.Magnitude = 9999 end
        if hab.Range then hab.Range = 9999 end
    end
end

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
            
            if hum and root and head then
                local isFriend = (FriendCache[player.UserId] or FriendCache[player.Name]) or FriendCache[model.Name]
                local isNPC = (model:GetAttribute("NPC") or model:FindFirstChild("NPC"))
                
                if not isFriend and not isNPC then
                    local parts = {}
                    local upperTorso = model:FindFirstChild("UpperTorso")
                    local torso = model:FindFirstChild("Torso")
                    table.insert(parts, head)
                    if upperTorso then table.insert(parts, upperTorso) end
                    if torso then table.insert(parts, torso) end
                    table.insert(parts, root)
                    
                    local entry = Targets[model]
                    if entry then
                        entry.parts = parts
                        entry.eligible = hum.Health > 0
                        entry.rootPos = root.Position
                        entry.headPos = head.Position
                        entry.humanoid = hum
                    else
                        Targets[model] = { parts = parts, eligible = hum.Health > 0, rootPos = root.Position, headPos = head.Position, humanoid = hum }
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

local AbilityTrigger = NetworkFolder:WaitForChild("AbilityTrigger")
local DirectFire = AbilityTrigger.FireServer

local accumHeartbeat = 0
local accumStepped = 0
local accumPresim = 0

local function forceAnimationAlive(model, entry)
    if model:FindFirstChild("Ragdolled") then model.Ragdolled:Destroy() end
    local cv = model:FindFirstChild("CharacterValues")
    if cv and cv:FindFirstChild("Ragdolled") then cv.Ragdolled:Destroy() end
    
    local hum = entry.humanoid
    if hum and hum:GetState() == Enum.HumanoidStateType.Physics then
        hum:ChangeState(Enum.HumanoidStateType.GettingUp)
    end
end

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

    local myHum = char:FindFirstChildOfClass("Humanoid")
    local isMeRagdoll = (myHum and myHum:GetState() == Enum.HumanoidStateType.Physics) or char:FindFirstChild("Ragdolled")

    accum = accum + dt * (FIRE_RATE_HZ / 3)
    if accum > MAX_FIRE_PER_FRAME then accum = MAX_FIRE_PER_FRAME end
    
    local fires = math.floor(accum)
    if fires > 0 then
        for _ = 1, fires do 
            local cv = char:FindFirstChild("CharacterValues")
            if cv and cv:FindFirstChild("Acting") then
                cv.Acting:Destroy()
            end

            if habData.Type == "Click" or habData.Type == "Target" or habData.Type == "DualHold" then
                forceAnimationAlive(lockedTarget, entry)
                DirectFire(AbilityTrigger, currentAbility, lockedTarget)
            elseif habData.Type == "Hit" then
                for _, part in ipairs(entry.parts) do
                    DirectFire(AbilityTrigger, currentAbility, CFrame.new(part.Position))
                end
            elseif habData.Type == "Area" or habData.Type == "Hold" then
                DirectFire(AbilityTrigger, currentAbility)
            end
        end

        if isMeRagdoll then
            local originalCam = cam.CFrame
            local camPos = char.HumanoidRootPart.Position + Vector3.new(0, 3, 0)
            cam.CFrame = CFrame.new(camPos, entry.headPos)

            VirtualInputManager:SendMouseButtonEvent(cam.ViewportSize.X/2, cam.ViewportSize.Y/2, 0, true, game, 1)
            VirtualInputManager:SendMouseButtonEvent(cam.ViewportSize.X/2, cam.ViewportSize.Y/2, 0, false, game, 1)

            cam.CFrame = originalCam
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
                Title = "OUTSPAMMER v207",
                Text = IsSpamActive and "FORCE ANIMATION ALIVE ON" or "OFF",
                Duration = 1
            })
        end)
    end
end)
