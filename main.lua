-- ============================================================================
-- main.lua - Blue Lock: Rivals Auto Farm Script
-- Executor: Delta, Synapse X, Script-Ware, KRNL
-- Target: Roblox - Blue Lock: Rivals
-- ============================================================================

-- Services
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local CoreGui = game:GetService("CoreGui")
local StarterGui = game:GetService("StarterGui")

-- Variables
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local Backpack = LocalPlayer:WaitForChild("Backpack")
local Character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()

-- ============================================================================
-- Configuration
-- ============================================================================
local Config = {
    AutoFarm = true,
    FarmQuest = "Neo Ego", -- Quest name pattern
    AutoClaimRewards = true,
    AutoRestartQuest = true,
    SkipDialogue = true,
    AutoMatch = true,
    MatchDuration = 180, -- seconds before leaving match
    
    -- Features
    AntiAFK = true,
    AutoRejoin = true,
    CollectDailyRewards = true,
    
    -- Timings
    ActionDelay = 0.5,
    QuestCheckInterval = 5,
    RejoinDelay = 30,
    
    -- Webhook
    WebhookURL = "", -- Discord webhook for status
    WebhookEnabled = false,
    
    -- Teleports
    TeleportMethod = "Tween", -- "Instant" or "Tween"
    TeleportSpeed = 300,
    
    -- Performance
    LowGraphics = true,
    FPSBoost = true,
    FPSLimit = 30
}

-- ============================================================================
-- Anti-Detection
-- ============================================================================
local AntiDetection = {}
AntiDetection.__index = AntiDetection

function AntiDetection.new()
    local self = setmetatable({}, AntiDetection)
    self:HookDetections()
    return self
end

function AntiDetection:HookDetections()
    -- Hook namecall for anti-cheat bypass
    local oldNamecall
    oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
        local method = getnamecallmethod()
        local args = {...}
        
        -- Block detection calls
        if method == "Kick" then
            return nil
        elseif method == "Detected" then
            return false
        end
        
        return oldNamecall(self, ...)
    end))
    
    -- Disable client-side telemetry
    if ReplicatedStorage:FindFirstChild("Telemetry") then
        ReplicatedStorage.Telemetry:Destroy()
    end
end

-- ============================================================================
-- Utility Functions
-- ============================================================================
local Utils = {}

function Utils:WaitForChild(parent, name, timeout)
    timeout = timeout or 10
    local start = tick()
    while not parent:FindFirstChild(name) and tick() - start < timeout do
        RunService.Heartbeat:Wait()
    end
    return parent:FindFirstChild(name)
end

function Utils:FireSignal(signal, ...)
    local args = {...}
    local success, err = pcall(function()
        signal:FireServer(unpack(args))
    end)
    if not success then
        warn("Signal fire failed:", err)
    end
end

function Utils:InvokeFunction(func, ...)
    local args = {...}
    local success, result = pcall(function()
        return func:InvokeServer(unpack(args))
    end)
    if success then
        return result
    else
        warn("Function invoke failed:", result)
    end
end

function Utils:GetCurrentQuest()
    -- Read quest data from UI or Remotes
    local questFrame = PlayerGui:FindFirstChild("QuestFrame")
    if questFrame and questFrame:FindFirstChild("QuestName") then
        return {
            Name = questFrame.QuestName.Text,
            Progress = tonumber(questFrame.Progress.Text:match("%d+")),
            MaxProgress = tonumber(questFrame.MaxProgress.Text:match("%d+"))
        }
    end
    
    -- Fallback: Check through remotes
    local questData = Utils:InvokeFunction(
        ReplicatedStorage:FindFirstChild("GetQuestData")
    )
    return questData
end

function Utils:TPTo(position, instant)
    local char = LocalPlayer.Character
    if not char or not char:FindFirstChild("HumanoidRootPart") then
        return false
    end
    
    local hrp = char.HumanoidRootPart
    
    if instant then
        hrp.CFrame = CFrame.new(position)
    else
        local tweenInfo = TweenInfo.new(
            (hrp.Position - position).Magnitude / Config.TeleportSpeed,
            Enum.EasingStyle.Linear
        )
        local tween = TweenService:Create(hrp, tweenInfo, {CFrame = CFrame.new(position)})
        tween:Play()
        tween.Completed:Wait()
    end
    return true
end

function Utils:SendWebhook(message, color)
    if not Config.WebhookEnabled or Config.WebhookURL == "" then
        return
    end
    
    local embed = {
        title = "Blue Lock: Rivals Auto Farm",
        description = message,
        color = color or 65280,
        timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        footer = {
            text = "Auto Farm Script v1.0"
        }
    }
    
    local payload = HttpService:JSONEncode({
        embeds = {embed}
    })
    
    request({
        Url = Config.WebhookURL,
        Method = "POST",
        Headers = {
            ["Content-Type"] = "application/json"
        },
        Body = payload
    })
end

-- ============================================================================
-- Quest Handler
-- ============================================================================
local QuestHandler = {}
QuestHandler.__index = QuestHandler

function QuestHandler.new()
    local self = setmetatable({}, QuestHandler)
    self.CurrentQuest = nil
    self.QuestRemotes = {}
    self:CacheRemotes()
    return self
end

function QuestHandler:CacheRemotes()
    -- Find and cache all quest-related remotes
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    if remotes then
        self.QuestRemotes = {
            AcceptQuest = remotes:FindFirstChild("AcceptQuest"),
            CompleteQuest = remotes:FindFirstChild("CompleteQuest"),
            ClaimReward = remotes:FindFirstChild("ClaimReward"),
            AbandonQuest = remotes:FindFirstChild("AbandonQuest"),
            GetQuestList = remotes:FindFirstChild("GetQuestList")
        }
    end
end

function QuestHandler:GetAvailableQuests()
    local questList = {}
    
    -- Try remote first
    if self.QuestRemotes.GetQuestList then
        local result = Utils:InvokeFunction(self.QuestRemotes.GetQuestList)
        if result then
            return result
        end
    end
    
    -- Fallback: Parse UI
    local questFrame = PlayerGui:FindFirstChild("QuestFrame")
    if questFrame then
        local scrollFrame = questFrame:FindFirstChild("ScrollFrame")
        if scrollFrame then
            for _, child in ipairs(scrollFrame:GetChildren()) do
                if child:IsA("Frame") and child:FindFirstChild("QuestName") then
                    table.insert(questList, {
                        Name = child.QuestName.Text,
                        Description = child:FindFirstChild("Description") and child.Description.Text or "",
                        Button = child:FindFirstChild("AcceptButton")
                    })
                end
            end
        end
    end
    
    return questList
end

function QuestHandler:AcceptQuest(questName)
    -- Try remote
    if self.QuestRemotes.AcceptQuest then
        Utils:FireSignal(self.QuestRemotes.AcceptQuest, questName)
        return true
    end
    
    -- Fallback: Click button
    local quests = self:GetAvailableQuests()
    for _, quest in ipairs(quests) do
        if quest.Name:lower():find(questName:lower()) and quest.Button then
            -- Fire click event
            local clickDetector = quest.Button:FindFirstChildWhichIsA("TextButton") or quest.Button
            firesignal(clickDetector.MouseButton1Click)
            return true
        end
    end
    
    return false
end

function QuestHandler:CompleteQuest()
    if self.QuestRemotes.CompleteQuest then
        Utils:FireSignal(self.QuestRemotes.CompleteQuest)
    end
end

function QuestHandler:ClaimRewards()
    if self.QuestRemotes.ClaimReward then
        Utils:FireSignal(self.QuestRemotes.ClaimReward)
        return true
    end
    
    -- Fallback: Find claim button
    local rewardFrame = PlayerGui:FindFirstChild("RewardFrame")
    if rewardFrame then
        local claimButton = rewardFrame:FindFirstChild("ClaimButton")
        if claimButton then
            firesignal(claimButton.MouseButton1Click)
            return true
        end
    end
    
    return false
end

-- ============================================================================
-- Match Handler
-- ============================================================================
local MatchHandler = {}
MatchHandler.__index = MatchHandler

function MatchHandler.new()
    local self = setmetatable({}, MatchHandler)
    self.InMatch = false
    self.MatchStartTime = 0
    self.MatchRemotes = {}
    self:CacheRemotes()
    return self
end

function MatchHandler:CacheRemotes()
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    if remotes then
        self.MatchRemotes = {
            StartMatch = remotes:FindFirstChild("StartMatch"),
            LeaveMatch = remotes:FindFirstChild("LeaveMatch"),
            MatchEvent = remotes:FindFirstChild("MatchEvent"),
            PassBall = remotes:FindFirstChild("PassBall"),
            Shoot = remotes:FindFirstChild("Shoot"),
            Tackle = remotes:FindFirstChild("Tackle")
        }
    end
end

function MatchHandler:StartMatch()
    if self.MatchRemotes.StartMatch then
        Utils:FireSignal(self.MatchRemotes.StartMatch)
        self.InMatch = true
        self.MatchStartTime = tick()
        return true
    end
    
    -- Fallback: Find match button
    local matchButton = PlayerGui:FindFirstChild("MatchButton")
    if matchButton then
        firesignal(matchButton.MouseButton1Click)
        self.InMatch = true
        self.MatchStartTime = tick()
        return true
    end
    
    return false
end

function MatchHandler:AutoPlay()
    if not self.InMatch then return end
    
    -- Simulate gameplay actions
    local ball = workspace:FindFirstChild("Ball")
    if not ball then return end
    
    local char = LocalPlayer.Character
    if not char then return end
    
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    
    -- Chase ball
    Utils:TPTo(ball.Position + Vector3.new(0, 5, 0), true)
    
    -- Random actions
    local action = math.random(1, 4)
    if action == 1 and self.MatchRemotes.Shoot then
        Utils:FireSignal(self.MatchRemotes.Shoot, ball.Position)
    elseif action == 2 and self.MatchRemotes.PassBall then
        Utils:FireSignal(self.MatchRemotes.PassBall)
    elseif action == 3 and self.MatchRemotes.Tackle then
        Utils:FireSignal(self.MatchRemotes.Tackle)
    end
end

function MatchHandler:LeaveMatch()
    if self.MatchRemotes.LeaveMatch then
        Utils:FireSignal(self.MatchRemotes.LeaveMatch)
    end
    
    self.InMatch = false
end

-- ============================================================================
-- Neo Ego Quest Specific Handler
-- ============================================================================
local NeoEgoHandler = {}
NeoEgoHandler.__index = NeoEgoHandler

function NeoEgoHandler.new()
    local self = setmetatable({}, NeoEgoHandler)
    self.Stage = 1
    self.Stages = {
        [1] = {
            Name = "Awakening",
            Objective = "Score 3 goals in training match",
            RequiredMatches = 3,
            TargetScore = 3,
            Rewards = {EgoPoints = 500, Coins = 2000}
        },
        [2] = {
            Name = "Flow State",
            Objective = "Achieve S-Rank performance",
            RequiredMatches = 5,
            TargetRank = "S",
            Rewards = {EgoPoints = 1000, Coins = 5000}
        },
        [3] = {
            Name = "Weapon Development",
            Objective = "Use special skill 10 times",
            RequiredSkillUses = 10,
            Rewards = {EgoPoints = 2000, Coins = 10000}
        },
        [4] = {
            Name = "Ego Evolution",
            Objective = "Win 7 competitive matches",
            RequiredWins = 7,
            Rewards = {EgoPoints = 5000, Coins = 25000}
        },
        [5] = {
            Name = "Ultimate Weapon",
            Objective = "Score hat-trick in S-Rank match",
            RequiredHattricks = 1,
            Rewards = {EgoPoints = 10000, Coins = 50000}
        }
    }
    return self
end

function NeoEgoHandler:GetCurrentStage()
    return self.Stages[self.Stage]
end

function NeoEgoHandler:ProgressStage()
    if self.Stage < #self.Stages then
        self.Stage = self.Stage + 1
        Utils:SendWebhook(
            string.format("Progressed to Neo Ego Stage %d: %s", self.Stage, self.Stages[self.Stage].Name),
            16776960
        )
        return true
    end
    return false
end

function NeoEgoHandler:ExecuteStage()
    local stage = self:GetCurrentStage()
    if not stage then return end
    
    -- Stage-specific logic
    if stage.TargetScore then
        -- Score goals
        MatchHandler:StartMatch()
        wait(2)
        for i = 1, stage.TargetScore do
            local goal = workspace:FindFirstChild("Goal")
            if goal then
                Utils:TPTo(goal.Position, true)
                if MatchHandler.MatchRemotes.Shoot then
                    Utils:FireSignal(MatchHandler.MatchRemotes.Shoot, goal.Position)
                end
                wait(3)
            end
        end
    end
end

-- ============================================================================
-- Main Auto Farm Loop
-- ============================================================================
local AutoFarm = {}
AutoFarm.__index = AutoFarm

function AutoFarm.new()
    local self = setmetatable({}, AutoFarm)
    self.Running = false
    self.StartTime = 0
    self.FarmStats = {
        QuestsCompleted = 0,
        RewardsClaimed = 0,
        MatchesPlayed = 0,
        EgoPointsEarned = 0,
        Runtime = 0
    }
    
    -- Initialize handlers
    self.QuestHandler = QuestHandler.new()
    self.MatchHandler = MatchHandler.new()
    self.NeoEgoHandler = NeoEgoHandler.new()
    self.AntiDetection = AntiDetection.new()
    
    return self
end

function AutoFarm:Start()
    self.Running = true
    self.StartTime = tick()
    
    Utils:SendWebhook("Auto Farm Started - Blue Lock: Rivals", 65280)
    
    -- Apply performance settings
    if Config.LowGraphics then
        self:SetLowGraphics()
    end
    
    if Config.FPSBoost then
        setfpscap(Config.FPSLimit)
    end
    
    -- Main loop
    spawn(function()
        while self.Running do
            local success, err = pcall(function()
                self:Tick()
            end)
            
            if not success then
                warn("AutoFarm tick error:", err)
            end
            
            wait(1)
        end
    end)
    
    -- Anti-AFK loop
    if Config.AntiAFK then
        spawn(function()
            while self.Running do
                pcall(function()
                    VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.LeftControl, false, nil)
                    VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.LeftControl, false, nil)
                end)
                wait(60)
            end
        end)
    end
    
    -- Stats update loop
    spawn(function()
        while self.Running do
            self.FarmStats.Runtime = tick() - self.StartTime
            wait(60)
            
            if Config.WebhookEnabled then
                Utils:SendWebhook(string.format([[
                    **Farm Stats Update**
                    Quests Completed: %d
                    Rewards Claimed: %d
                    Matches Played: %d
                    Ego Points Earned: %d
                    Runtime: %.1f minutes
                ]], 
                    self.FarmStats.QuestsCompleted,
                    self.FarmStats.RewardsClaimed,
                    self.FarmStats.MatchesPlayed,
                    self.FarmStats.EgoPointsEarned,
                    self.FarmStats.Runtime / 60
                ), 255)
            end
        end
    end)
end

function AutoFarm:Stop()
    self.Running = false
    Utils:SendWebhook("Auto Farm Stopped", 16711680)
end

function AutoFarm:Tick()
    -- Check if character exists
    if not LocalPlayer.Character then
        return
    end
    
    -- Handle dialogue
    if Config.SkipDialogue then
        self:SkipDialogues()
    end
    
    -- Check current quest
    local currentQuest = Utils:GetCurrentQuest()
    
    if not currentQuest or currentQuest.Name == "" then
        -- Accept new quest
        if Config.AutoFarm then
            self:AcceptBestQuest()
        end
        return
    end
    
    -- Check if quest is complete
    if currentQuest.Progress and currentQuest.MaxProgress then
        if currentQuest.Progress >= currentQuest.MaxProgress then
            if Config.AutoClaimRewards then
                self.QuestHandler:ClaimRewards()
                self.FarmStats.RewardsClaimed = self.FarmStats.RewardsClaimed + 1
                wait(2)
            end
            
            if Config.AutoRestartQuest then
                self.QuestHandler:CompleteQuest()
                self.FarmStats.QuestsCompleted = self.FarmStats.QuestsCompleted + 1
                wait(1)
                
                -- Check for Neo Ego progression
                if currentQuest.Name:find("Neo Ego") then
                    self.NeoEgoHandler:ProgressStage()
                end
            end
        end
    end
    
    -- Handle match if active
    if self.MatchHandler.InMatch then
        -- Check if match should end
        local matchTime = tick() - self.MatchHandler.MatchStartTime
        if matchTime >= Config.MatchDuration then
            self.MatchHandler:LeaveMatch()
            self.FarmStats.MatchesPlayed = self.FarmStats.MatchesPlayed + 1
        else
            self.MatchHandler:AutoPlay()
        end
    elseif Config.AutoMatch and currentQuest.Name:find("Match") then
        -- Start match for match-based quests
        self.MatchHandler:StartMatch()
    end
    
    -- Collect daily rewards
    if Config.CollectDailyRewards then
        self:CollectDailyRewards()
    end
end

function AutoFarm:AcceptBestQuest()
    -- Priority: Neo Ego > Daily > Event > Regular
    local quests = self.QuestHandler:GetAvailableQuests()
    
    for _, quest in ipairs(quests) do
        if quest.Name:find("Neo Ego") then
            self.QuestHandler:AcceptQuest(quest.Name)
            return
        end
    end
    
    for _, quest in ipairs(quests) do
        if quest.Name:find("Daily") then
            self.QuestHandler:AcceptQuest(quest.Name)
            return
        end
    end
    
    -- Accept first available quest
    if quests[1] then
        self.QuestHandler:AcceptQuest(quests[1].Name)
    end
end

function AutoFarm:SkipDialogues()
    local dialogueFrame = PlayerGui:FindFirstChild("DialogueFrame")
    if dialogueFrame and dialogueFrame.Visible then
        local skipButton = dialogueFrame:FindFirstChild("SkipButton")
        if skipButton then
            fire