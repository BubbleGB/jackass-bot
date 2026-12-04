local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local PathfindingService = game:GetService("PathfindingService")
local player = Players.LocalPlayer
local env = getgenv()
if env.MoneyTreeFarm then
    local previous = env.MoneyTreeFarm
    previous.alive = false
    pcall(function() previous:Destroy() end)
end

local Luna = loadstring(game:HttpGet("https://raw.githubusercontent.com/Nebula-Softworks/Luna-Interface-Suite/refs/heads/master/source.lua"))()
local state = {enabled = false, speed = 24, alive = true, tween = nil, status = "Ready", broken = 0, autoFeed = true, mode = "Money"}
env.MoneyTreeFarm = state
local skipped = setmetatable({}, {__mode = "k"})
local activeHumanoid
local savedAutoRotate
local motionRoot
local savedAnchored
local motionConnection
local motionProgress
local statusLabel

local function status(text)
    state.status = text
    if statusLabel then statusLabel:Set(text) end
end

local function restoreMotion()
    if state.tween then state.tween:Cancel() state.tween = nil end
    if motionConnection then motionConnection:Disconnect() motionConnection = nil end
    if motionProgress then motionProgress:Destroy() motionProgress = nil end
    if motionRoot and motionRoot.Parent then
        motionRoot.AssemblyLinearVelocity = Vector3.zero
        motionRoot.AssemblyAngularVelocity = Vector3.zero
        motionRoot.Anchored = savedAnchored
    end
    motionRoot = nil
end

local function restore()
    restoreMotion()
    if activeHumanoid and activeHumanoid.Parent then
        activeHumanoid.AutoRotate = savedAutoRotate
    end
    activeHumanoid = nil
end

function state:SetEnabled(value)
    self.enabled = value
    if self.tween then self.tween:Cancel() self.tween = nil end
    if not value then restore() status("Stopped") end
end

function state:Destroy()
    self:SetEnabled(false)
    self.alive = false
    Luna:Destroy()
    if env.MoneyTreeFarm == self then env.MoneyTreeFarm = nil end
end

local function getAxe(character)
    for _, container in ipairs({character, player.Backpack}) do
        for _, tool in ipairs(container:GetChildren()) do
            if tool:IsA("Tool") and tool.Name:lower():find("axe", 1, true) then return tool end
        end
    end
end

local function healthy(tree)
    return tree and tree:IsDescendantOf(workspace) and (tree:GetAttribute("Health") or 0) > 0
end

local function allowed(tree)
    local owner = tree:FindFirstChild("Owner")
    return not owner or owner.Value == nil or owner.Value == player
end

local function updateMode()
    local stats = player:FindFirstChild("stats")
    local hunger = stats and stats:GetAttribute("Hunger")
    state.hunger = hunger
    if not state.autoFeed then
        state.mode = "Money"
    elseif type(hunger) == "number" then
        if hunger < 10 then state.mode = "Fruit" end
        if hunger >= 100 then state.mode = "Money" end
    end
    return state.mode
end

local function nearest(root)
    local folder = workspace:FindFirstChild("Trees")
    local best, distance
    if not folder then return end
    for _, tree in ipairs(folder:GetChildren()) do
        local money = tree:GetAttribute("TreeType") == state.mode
        if tree:IsA("BasePart") and money and healthy(tree) and allowed(tree) and (skipped[tree] or 0) < os.clock() then
            local d = (tree.Position - root.Position).Magnitude
            if not distance or d < distance then best, distance = tree, d end
        end
    end
    return best
end

-- One distance tween drives a whole walkable section without restarting at waypoints.
local function followRoute(root, points, params, valid)
    local lengths = {0}
    for i = 2, #points do
        lengths[i] = lengths[i - 1] + (points[i] - points[i - 1]).Magnitude
    end
    local total = lengths[#points]
    if total < 0.1 then return valid() end
    motionRoot = root
    savedAnchored = root.Anchored
    root.Anchored = true
    motionProgress = Instance.new("NumberValue")
    local progress = motionProgress
    local segment = 2
    local obstructed = false
    local function step(dt)
        if not valid() then return end
        while segment < #points and progress.Value > lengths[segment] do segment = segment + 1 end
        local distance = lengths[segment] - lengths[segment - 1]
        local alpha = distance > 0 and math.clamp((progress.Value - lengths[segment - 1]) / distance, 0, 1) or 1
        local position = points[segment - 1]:Lerp(points[segment], alpha)
        local delta = position - root.Position
        if delta.Magnitude > 0.001 and workspace:Blockcast(root.CFrame, Vector3.new(2, 3.5, 2), delta, params) then
            obstructed = true
            return
        end
        local heading = points[segment] - points[segment - 1]
        heading = Vector3.new(heading.X, 0, heading.Z)
        local rotation = root.CFrame.Rotation
        if heading.Magnitude > 0.01 then
            rotation = rotation:Lerp(CFrame.lookAt(Vector3.zero, heading), 1 - math.exp(-12 * dt))
        end
        root.CFrame = CFrame.new(position) * rotation
    end
    motionConnection = RunService.Heartbeat:Connect(step)
    local tween = TweenService:Create(progress, TweenInfo.new(total / state.speed, Enum.EasingStyle.Linear), {Value = total})
    state.tween = tween
    tween:Play()
    while valid() and not obstructed and tween.PlaybackState == Enum.PlaybackState.Playing do task.wait(0.03) end
    if valid() and not obstructed and tween.PlaybackState == Enum.PlaybackState.Completed then step(1 / 60) end
    local arrived = valid() and not obstructed and (root.Position - points[#points]).Magnitude < 0.8
    restoreMotion()
    return arrived
end

local function travel(character, humanoid, root, tree, destination)
    local mode = state.mode
    local height = humanoid.HipHeight + root.Size.Y / 2
    if humanoid.RigType == Enum.HumanoidRigType.R6 then
        local leg = character:FindFirstChild("Left Leg")
        height = height + (leg and leg.Size.Y or 2)
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {character}
    params.RespectCanCollide = true
    local floor = workspace:Raycast(destination + Vector3.new(0, 6, 0), Vector3.new(0, -16, 0), params)
    if not floor then return false end
    destination = floor.Position
    local path = PathfindingService:CreatePath({AgentRadius = 2, AgentHeight = 5, AgentCanJump = true, WaypointSpacing = 4})
    path:ComputeAsync(root.Position, destination)
    if path.Status ~= Enum.PathStatus.Success then return false end
    local blocked = false
    local connection = path.Blocked:Connect(function(index)
        if index >= 2 then blocked = true end
    end)
    local function valid()
        return state.enabled and state.alive and healthy(tree) and allowed(tree)
            and humanoid.Health > 0 and player.Character == character and not blocked and updateMode() == mode
    end
    activeHumanoid = humanoid
    savedAutoRotate = humanoid.AutoRotate
    humanoid.AutoRotate = false
    humanoid:Move(Vector3.zero)
    humanoid:MoveTo(root.Position)
    local waypoints = path:GetWaypoints()
    local points = {root.Position}
    local arrived = true
    for index = 2, #waypoints do
        if not valid() then arrived = false break end
        local waypoint = waypoints[index]
        local position = waypoint.Position + Vector3.new(0, height, 0)
        if waypoint.Action == Enum.PathWaypointAction.Jump then
            if #points > 1 and not followRoute(root, points, params, valid) then arrived = false break end
            humanoid.Jump = true
            humanoid:MoveTo(waypoint.Position)
            local deadline = os.clock() + 5
            while valid() and (root.Position - position).Magnitude > 1.5 and os.clock() < deadline do task.wait(0.05) end
            humanoid:MoveTo(root.Position)
            if not valid() or (root.Position - position).Magnitude > 1.5 then arrived = false break end
            points = {root.Position}
        else
            if (position - points[#points]).Magnitude > 0.1 then table.insert(points, position) end
        end
    end
    if arrived and #points > 1 then arrived = followRoute(root, points, params, valid) end
    connection:Disconnect()
    humanoid:MoveTo(root.Position)
    restore()
    return arrived and valid() and (root.Position - (destination + Vector3.new(0, height, 0))).Magnitude < 2
end

local function farmOne()
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not humanoid or not root or humanoid.Health <= 0 then
        restore()
        status("Waiting for character")
        task.wait(1)
        return
    end
    local axe = getAxe(character)
    if not axe then status("Waiting for an axe") task.wait(1) return end
    local mode = updateMode()
    local tree = nearest(root)
    if not tree then status("Waiting for " .. mode:lower() .. " trees") task.wait(1) return end
    humanoid:EquipTool(axe)
    local horizontal = Vector3.new(root.Position.X - tree.Position.X, 0, root.Position.Z - tree.Position.Z)
    local direction = horizontal.Magnitude > 0.1 and horizontal.Unit or Vector3.new(0, 0, 1)
    local position = tree.Position + direction * 4
    position = Vector3.new(position.X, tree.Position.Y - tree.Size.Y / 2, position.Z)
    status("Moving to " .. mode:lower() .. " tree")
    if not travel(character, humanoid, root, tree, position) then
        if not state.enabled or updateMode() ~= mode then return end
        skipped[tree] = os.clock() + 15
        status("Route unavailable, trying another tree")
        return
    end
    local health = tree:GetAttribute("Health")
    local lastProgress = os.clock()
    state.target = tree
    state.startHealth = health
    activeHumanoid = humanoid
    savedAutoRotate = humanoid.AutoRotate
    humanoid.AutoRotate = false
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    status("Chopping " .. mode:lower() .. " tree")
    while state.enabled and healthy(tree) and allowed(tree) and humanoid.Health > 0 and axe.Parent == character and updateMode() == mode do
        if (root.Position - tree.Position).Magnitude > 12 then break end
        local current = tree:GetAttribute("Health")
        if current < health then health = current lastProgress = os.clock() end
        if os.clock() - lastProgress > 20 then
            skipped[tree] = os.clock() + 30
            status("Tree unresponsive, trying another")
            break
        end
        root.CFrame = CFrame.lookAt(root.Position, Vector3.new(tree.Position.X, root.Position.Y, tree.Position.Z))
        local target = axe:FindFirstChild("Target")
        local origin = axe:FindFirstChild("Origin")
        if target and target:IsA("ObjectValue") then target.Value = tree end
        if origin and origin:IsA("Vector3Value") then origin.Value = tree.Position end
        if axe.Enabled then axe:Activate() end
        task.wait(math.max(0.3, tonumber(axe:GetAttribute("Cooldown")) or 0.6))
    end
    if not healthy(tree) then state.broken = state.broken + 1 end
    state.target = nil
    restore()
end

local window = Luna:CreateWindow({
    Name = "Money Tree Farm",
    LoadingEnabled = false,
    ConfigSettings = {ConfigFolder = "MoneyTreeFarm"},
    KeySystem = false
})
local tab = window:CreateTab({Name = "Farm", Icon = "home_filled", ImageSource = "Material", ShowTitle = true})
statusLabel = tab:CreateLabel({Text = "Ready", Style = 1})
local toggle = tab:CreateToggle({
    Name = "Auto farm trees",
    CurrentValue = false,
    Callback = function(value) state:SetEnabled(value) end
}, "AutoFarm")
tab:CreateToggle({
    Name = "Farm fruit when hunger is below 10",
    Description = "Refill hunger to 100, then resume money trees.",
    CurrentValue = true,
    Callback = function(value) state.autoFeed = value updateMode() end
}, "AutoFeed")
tab:CreateSlider({
    Name = "Tween speed",
    Range = {10, 60},
    Increment = 2,
    CurrentValue = 24,
    Callback = function(value) state.speed = value end
}, "TweenSpeed")
tab:CreateButton({Name = "Stop", Callback = function()
    state:SetEnabled(false)
    toggle:Set({CurrentValue = false})
end})
tab:CreateButton({Name = "Unload", Callback = function() state:Destroy() end})
Luna:LoadAutoloadConfig()
task.spawn(function()
    while state.alive do
        if state.enabled then
            local ok, err = pcall(farmOne)
            if not ok then
                if state.tween then state.tween:Cancel() state.tween = nil end
                restore()
                status("Retrying after error")
                warn("Money Tree Farm", err)
                task.wait(1)
            end
        end
        task.wait(0.15)
    end
end)
toggle:Set({CurrentValue = true})
state:SetEnabled(true)
print("Money Tree Farm loaded")

