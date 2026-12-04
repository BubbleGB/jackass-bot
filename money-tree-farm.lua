local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer
local env = getgenv()
local previous = env.MoneyTreeFarm
local initialMode = previous and previous.mode or "Money"
if previous then
    previous.alive = false
    pcall(function() previous:Destroy() end)
end
local Luna = loadstring(game:HttpGet("https://raw.githubusercontent.com/Nebula-Softworks/Luna-Interface-Suite/refs/heads/master/source.lua"))()
local state = {enabled = false, alive = true, status = "Ready", broken = 0, mode = initialMode, autoFeed = true, autoBuy = true, speedEnabled = false, walkSpeed = 24}
env.MoneyTreeFarm = state
local skipped = setmetatable({}, {__mode = "k"})
local baseSpeeds = setmetatable({}, {__mode = "k"})
local walkingHumanoid
local facingHumanoid
local savedAutoRotate
local facingAttachment
local facingOrientation
local statusLabel
local runId = 0
local controls = require(player.PlayerScripts.PlayerModule):GetControls()
local savedControlsEnabled
local function releaseControls()
    if savedControlsEnabled ~= nil then
        if savedControlsEnabled then controls:Enable() end
        savedControlsEnabled = nil
    end
end

local function status(text)
    state.status = text
    if statusLabel then statusLabel:Set(text) end
end

local function stopWalking()
    if walkingHumanoid and walkingHumanoid.Parent then
        local root = walkingHumanoid.RootPart
        if root then walkingHumanoid:MoveTo(root.Position) end
        walkingHumanoid:Move(Vector3.zero)
    end
    walkingHumanoid = nil
end

local function stopFacing()
    if facingOrientation then facingOrientation:Destroy() facingOrientation = nil end
    if facingAttachment then facingAttachment:Destroy() facingAttachment = nil end
    if facingHumanoid and facingHumanoid.Parent then facingHumanoid.AutoRotate = savedAutoRotate end
    facingHumanoid = nil
end

function state:SetEnabled(value)
    runId = runId + 1
    self.enabled = value
    if value then
        if savedControlsEnabled == nil then savedControlsEnabled = controls.controlsEnabled ~= false end
        controls:Disable()
    else
        releaseControls()
    end
    stopWalking()
    stopFacing()
    if not value then status("Stopped") end
end

function state:SetSpeedEnabled(value)
    self.speedEnabled = value
    if not value then
        for humanoid, speed in pairs(baseSpeeds) do
            if humanoid.Parent then humanoid.WalkSpeed = speed end
        end
        table.clear(baseSpeeds)
    end
end

local speedConnection = RunService.Heartbeat:Connect(function()
    if not state.speedEnabled then return end
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if humanoid then
        if baseSpeeds[humanoid] == nil then baseSpeeds[humanoid] = humanoid.WalkSpeed end
        if humanoid.WalkSpeed ~= state.walkSpeed then humanoid.WalkSpeed = state.walkSpeed end
    end
end)

function state:Destroy()
    self:SetEnabled(false)
    self:SetSpeedEnabled(false)
    self.alive = false
    speedConnection:Disconnect()
    Luna:Destroy()
    if env.MoneyTreeFarm == self then env.MoneyTreeFarm = nil end
end

local axeRanks = {["Bad Axe"] = 1, ["Basic Axe"] = 2, ["Good Axe"] = 3, ["Best Axe"] = 4, ["Diamond Axe"] = 5}
local function usable(tool)
    if not tool:IsA("Tool") or not tool.Name:lower():find("axe", 1, true) then return false end
    local used, maximum = tool:GetAttribute("CurrentUses"), tool:GetAttribute("MaxUses")
    return type(used) ~= "number" or type(maximum) ~= "number" or used < maximum
end

local function getAxe(character)
    local best
    for _, container in ipairs({character, player.Backpack}) do
        for _, tool in ipairs(container:GetChildren()) do
            if usable(tool) and (not best or (axeRanks[tool.Name] or 1) > (axeRanks[best.Name] or 1)) then best = tool end
        end
    end
    return best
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
        if tree:IsA("BasePart") and tree:GetAttribute("TreeType") == state.mode and healthy(tree) and allowed(tree) and (skipped[tree] or 0) < os.clock() then
            local d = (tree.Position - root.Position).Magnitude
            if not distance or d < distance then best, distance = tree, d end
        end
    end
    return best
end

local function walkTo(character, humanoid, root, destination, valid)
    stopFacing()
    if humanoid.Sit then
        humanoid.Sit = false
        humanoid.Jump = true
        task.wait(0.2)
    end
    walkingHumanoid = humanoid
    local arrived = false
    for attempt = 1, 3 do
        if not valid() then break end
        local path = PathfindingService:CreatePath({AgentRadius = 2, AgentHeight = 5, AgentCanJump = true, WaypointSpacing = 4})
        local ok = pcall(function() path:ComputeAsync(root.Position, destination) end)
        if not ok or path.Status ~= Enum.PathStatus.Success then task.wait(0.3) continue end
        local blocked = false
        local nextIndex = 2
        local connection = path.Blocked:Connect(function(index)
            if index >= nextIndex then blocked = true end
        end)
        arrived = true
        local previousPosition = root.Position
        for index, waypoint in ipairs(path:GetWaypoints()) do
            if index == 1 then continue end
            nextIndex = index
            if not valid() or blocked then arrived = false break end
            if waypoint.Action == Enum.PathWaypointAction.Jump then humanoid.Jump = true end
            humanoid:MoveTo(waypoint.Position)
            local timeout = math.max(4, (root.Position - waypoint.Position).Magnitude / math.max(humanoid.WalkSpeed, 1) * 3 + 2)
            local deadline = os.clock() + timeout
            local bestDistance = math.huge
            local lastProgress = os.clock()
            while valid() and not blocked do
                local delta = root.Position - waypoint.Position
                local horizontal = Vector3.new(delta.X, 0, delta.Z).Magnitude
                if horizontal < 1.5 and math.abs(delta.Y) < 6 then break end
                if (root.Position - previousPosition).Magnitude > math.max(12, humanoid.WalkSpeed * 0.3) then
                    state.lastMovementIssue = "Game moved character; recalculating walking route"
                    blocked = true
                    break
                end
                previousPosition = root.Position
                if horizontal < bestDistance - 0.2 then bestDistance = horizontal lastProgress = os.clock() end
                if os.clock() > deadline or os.clock() - lastProgress > 3 then blocked = true break end
                task.wait(0.05)
            end
            if not valid() or blocked then arrived = false break end
        end
        connection:Disconnect()
        if arrived then break end
        humanoid:MoveTo(root.Position)
    end
    stopWalking()
    return arrived and valid()
end

local function startFacing(humanoid, root, tree)
    stopFacing()
    facingHumanoid = humanoid
    savedAutoRotate = humanoid.AutoRotate
    humanoid.AutoRotate = false
    facingAttachment = Instance.new("Attachment")
    facingAttachment.Parent = root
    facingOrientation = Instance.new("AlignOrientation")
    facingOrientation.Mode = Enum.OrientationAlignmentMode.OneAttachment
    facingOrientation.Attachment0 = facingAttachment
    facingOrientation.MaxTorque = 100000
    facingOrientation.MaxAngularVelocity = 5
    facingOrientation.Responsiveness = 20
    facingOrientation.CFrame = CFrame.lookAt(Vector3.zero, Vector3.new(tree.Position.X - root.Position.X, 0, tree.Position.Z - root.Position.Z))
    facingOrientation.Parent = root
end

local nextShopCheck = 0

local function moneyBalance()
    local stats = player:FindFirstChild("leaderstats")
    local money = stats and stats:FindFirstChild("Money")
    return money and tonumber(money.Value) or 0
end

local function signPrice(text)
    if text:upper():find("FREE", 1, true) then return 0 end
    local amount, suffix = text:match("%$%s*([%d,%.]+)%s*([KkMmBb]?)")
    if not amount then return nil end
    local value = tonumber((amount:gsub(",", "")))
    local multipliers = {K = 1000, M = 1000000, B = 1000000000}
    return value and value * (multipliers[suffix:upper()] or 1)
end

local function paidOptions()
    local stores = workspace:FindFirstChild("Stores")
    local store = stores and stores:FindFirstChild("Axe")
    local options = {}
    if not store then return options end
    local signs = store:FindFirstChild("Signs")
    local seats = store:FindFirstChild("CustomerSeats")
    for _, tier in ipairs({{name = "Best Axe", seat = "3"}, {name = "Good Axe", seat = "2"}, {name = "Basic Axe", seat = "1"}}) do
        local sign = signs and signs:FindFirstChild(tier.seat)
        local gui = sign and sign:FindFirstChildOfClass("SurfaceGui")
        local label = gui and gui:FindFirstChild("WorkStatus")
        local seat = seats and seats:FindFirstChild(tier.seat)
        local price = label and signPrice(label.Text)
        if seat and price then table.insert(options, {name = tier.name, seat = seat, price = price, rank = axeRanks[tier.name]}) end
    end
    return options
end

local function freeOption()
    local stores = workspace:FindFirstChild("BarbStores")
    local vendor = stores and stores:FindFirstChild("PeasantAxe")
    local seat = vendor and vendor:FindFirstChild("CustomerSeat")
    return seat and {name = "free basic axe", seat = seat, price = 0, rank = 1}
end

local function leaveSeat(humanoid)
    if humanoid.Sit then humanoid.Jump = true humanoid.Sit = false end
end

local function obtainAxe(option, character, humanoid, root, valid)
    local seat = option.seat
    if not seat.Parent or seat.Disabled or (seat.Occupant and seat.Occupant ~= humanoid) then return nil end
    if moneyBalance() < option.price then return nil end
    status("Walking to get " .. option.name)
    leaveSeat(humanoid)
    if not walkTo(character, humanoid, root, seat.Position, valid) then return nil end
    if not valid() or moneyBalance() < option.price then return nil end
    local existing = getAxe(character)
    local prompt = seat:FindFirstChildOfClass("ProximityPrompt")
    if humanoid.SeatPart ~= seat and prompt and prompt.Enabled and (root.Position - seat.Position).Magnitude <= prompt.MaxActivationDistance then
        prompt:InputHoldBegin()
        task.wait(prompt.HoldDuration + 0.1)
        prompt:InputHoldEnd()
    end
    status("Waiting for " .. option.name)
    local deadline = os.clock() + 20
    local received
    while valid() and os.clock() < deadline do
        local axe = getAxe(character)
        if axe and axe ~= existing and (axeRanks[axe.Name] or 1) >= option.rank then received = axe break end
        if seat.Occupant and seat.Occupant ~= humanoid then break end
        task.wait(0.2)
    end
    leaveSeat(humanoid)
    task.wait(0.2)
    return received
end

local function ensureAxe(character, humanoid, root, valid)
    local current = getAxe(character)
    if not state.autoBuy then
        if not current then status("Waiting for an axe") end
        return current
    end
    if os.clock() < nextShopCheck then
        if not current then status("Waiting to retry axe shop") end
        return current
    end
    local rank = current and (axeRanks[current.Name] or 1) or 0
    for _, option in ipairs(paidOptions()) do
        if option.rank > rank and option.price <= moneyBalance() and not option.seat.Occupant then
            nextShopCheck = os.clock() + 30
            local axe = obtainAxe(option, character, humanoid, root, valid)
            if axe then state.lastPurchase = axe.Name return axe end
            if not valid() then return nil end
            current = getAxe(character)
            if current then return current end
        end
    end
    if not current and valid() then
        local option = freeOption()
        if option then
            nextShopCheck = os.clock() + 10
            local axe = obtainAxe(option, character, humanoid, root, valid)
            if axe then state.lastPurchase = axe.Name return axe end
        end
        status("Waiting for an available axe vendor")
    end
    nextShopCheck = os.clock() + 10
    return getAxe(character)
end

local function farmOne()
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not humanoid or not root or humanoid.Health <= 0 then status("Waiting for character") task.wait(1) return end
    if player:GetAttribute("IsInCutscene") then status("Waiting for cutscene") task.wait(1) return end
    local generation = runId
    local function valid()
        return state.alive and state.enabled and runId == generation and player.Character == character and humanoid.Health > 0 and not player:GetAttribute("IsInCutscene")
    end
    local axe = ensureAxe(character, humanoid, root, valid)
    if not axe then task.wait(1) return end
    if not valid() then return end
    local mode = updateMode()
    local tree = nearest(root)
    if not tree then status("Waiting for accessible " .. mode:lower() .. " trees") task.wait(1) return end
    local function treeValid()
        return valid() and healthy(tree) and allowed(tree) and updateMode() == mode
    end
    humanoid:EquipTool(axe)
    local horizontal = Vector3.new(root.Position.X - tree.Position.X, 0, root.Position.Z - tree.Position.Z)
    local direction = horizontal.Magnitude > 0.1 and horizontal.Unit or Vector3.zAxis
    local position = tree.Position + direction * 4
    position = Vector3.new(position.X, tree.Position.Y - tree.Size.Y / 2, position.Z)
    status("Walking to " .. mode:lower() .. " tree")
    if not walkTo(character, humanoid, root, position, treeValid) then
        if treeValid() then skipped[tree] = os.clock() + 15 status("Walking route blocked; trying another tree") end
        return
    end
    if not treeValid() then return end
    state.target = tree
    state.startHealth = tree:GetAttribute("Health")
    local health = state.startHealth
    local lastProgress = os.clock()
    startFacing(humanoid, root, tree)
    status("Chopping " .. mode:lower() .. " tree")
    while treeValid() and usable(axe) and axe.Parent == character do
        if (root.Position - tree.Position).Magnitude > 10 then break end
        local current = tree:GetAttribute("Health")
        if current < health then health = current lastProgress = os.clock() end
        if os.clock() - lastProgress > 20 then skipped[tree] = os.clock() + 30 break end
        local heading = Vector3.new(tree.Position.X - root.Position.X, 0, tree.Position.Z - root.Position.Z)
        if heading.Magnitude > 0.01 and facingOrientation then
            facingOrientation.CFrame = CFrame.lookAt(Vector3.zero, heading)
            local target = axe:FindFirstChild("Target")
            local origin = axe:FindFirstChild("Origin")
            if target and target:IsA("ObjectValue") then target.Value = tree end
            if origin and origin:IsA("Vector3Value") then origin.Value = tree.Position end
            if axe.Enabled and root.CFrame.LookVector:Dot(heading.Unit) > 0.95 then axe:Activate() end
        end
        task.wait(math.max(0.3, tonumber(axe:GetAttribute("Cooldown")) or 0.6))
    end
    if not healthy(tree) then state.broken = state.broken + 1 end
    state.target = nil
    stopFacing()
end

local window = Luna:CreateWindow({Name = "Tree Farm", LoadingEnabled = false, ConfigSettings = {ConfigFolder = "MoneyTreeFarm"}, KeySystem = false})
local tab = window:CreateTab({Name = "Farm", Icon = "home_filled", ImageSource = "Material", ShowTitle = true})
statusLabel = tab:CreateLabel({Text = "Ready", Style = 1})
local toggle = tab:CreateToggle({Name = "Auto farm trees", CurrentValue = false, Callback = function(value) state:SetEnabled(value) end}, "AutoFarm")
tab:CreateToggle({Name = "Farm fruit below 10 hunger", Description = "Refill to 100, then resume money trees.", CurrentValue = true, Callback = function(value) state.autoFeed = value updateMode() end}, "AutoFeed")
tab:CreateToggle({Name = "Auto buy axes", Description = "Best affordable axe, with a free Basic Axe as fallback.", CurrentValue = true, Callback = function(value) state.autoBuy = value end}, "AutoBuyAxes")
tab:CreateToggle({Name = "WalkSpeed override", CurrentValue = false, Callback = function(value) state:SetSpeedEnabled(value) end}, "WalkSpeedEnabled")
tab:CreateSlider({Name = "WalkSpeed", Range = {16, 60}, Increment = 1, CurrentValue = 24, Callback = function(value) state.walkSpeed = value end}, "WalkSpeed")
tab:CreateButton({Name = "Stop", Callback = function() state:SetEnabled(false) toggle:Set({CurrentValue = false}) end})
tab:CreateButton({Name = "Unload", Callback = function() state:Destroy() end})
Luna:LoadAutoloadConfig()
task.spawn(function()
    while state.alive do
        if state.enabled then
            local ok, err = pcall(farmOne)
            if not ok then
                stopWalking()
                stopFacing()
                state.target = nil
                status("Retrying after error")
                warn("Tree Farm", err)
                task.wait(1)
            end
        end
        task.wait(0.15)
    end
end)
toggle:Set({CurrentValue = true})
state:SetEnabled(true)
print("Tree Farm walking version loaded")
