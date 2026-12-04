local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local player = Players.LocalPlayer
local env = getgenv()
local previous = env.MoneyTreeFarm
local initialMode = previous and previous.mode or "Money"
if previous then
    previous.alive = false
    pcall(function() previous:Destroy() end)
end
local Luna = loadstring(game:HttpGet("https://raw.githubusercontent.com/Nebula-Softworks/Luna-Interface-Suite/refs/heads/master/source.lua"))()
local state = {enabled = false, alive = true, status = "Ready", broken = 0, mode = initialMode, autoFeed = true, autoBuy = true, avoidThreats = true}
env.MoneyTreeFarm = state
local skipped = setmetatable({}, {__mode = "k"})
local statusLabel
local runId = 0

local function status(text)
    state.status = text
    if statusLabel then statusLabel:Set(text) end
end

local input = game:GetService("VirtualInputManager")
local inputService = game:GetService("UserInputService")
local guiService = game:GetService("GuiService")
local keybinds = require(player.PlayerScripts.Modules.Keybinds)
local heldKeys = {}
local mouseHeld = false
local lastMousePosition = Vector2.zero
local window
local launcherGui
local launcherButton
local panelRequested = false
local panelBusy = false

local function setKey(key, down)
    if (heldKeys[key] == true) == down then return end
    input:SendKeyEvent(down, key, false, game)
    heldKeys[key] = down or nil
end

local function releaseKeys()
    for key in pairs(heldKeys) do pcall(function() input:SendKeyEvent(false, key, false, game) end) end
    table.clear(heldKeys)
    if mouseHeld then
        pcall(function() input:SendMouseButtonEvent(lastMousePosition.X, lastMousePosition.Y, 0, false, game, 0) end)
        mouseHeld = false
    end
end

local function pressKey(key, duration)
    setKey(key, true)
    task.wait(duration or 0.08)
    setKey(key, false)
end

local function clickAt(position)
    lastMousePosition = position
    input:SendMouseMoveEvent(position.X, position.Y, game)
    input:SendMouseButtonEvent(position.X, position.Y, 0, true, game, 0)
    mouseHeld = true
    task.wait(0.06)
    input:SendMouseButtonEvent(position.X, position.Y, 0, false, game, 0)
    mouseHeld = false
end

local function visible(gui)
    if gui.AbsoluteSize.X < 1 or gui.AbsoluteSize.Y < 1 then return false end
    local parent = gui
    while parent do
        if parent:IsA("GuiObject") and not parent.Visible then return false end
        if parent:IsA("ScreenGui") and not parent.Enabled then return false end
        parent = parent.Parent
    end
    return true
end

local function guiCenter(gui)
    local center = gui.AbsolutePosition + gui.AbsoluteSize / 2
    return center + guiService:GetGuiInset()
end

local function hideFarmWindow()
    if not window or not window.State then return end
    local parent = gethui and gethui() or game:GetService("CoreGui")
    for _, gui in ipairs(parent:GetChildren()) do
        local main = gui:FindFirstChild("SmartWindow")
        local controls = main and main:FindFirstChild("Controls")
        local close = controls and controls:FindFirstChild("Close")
        local button = close and close:FindFirstChild("ImageLabel")
        if button and visible(button) then
            local point = guiCenter(button)
            local viewport = workspace.CurrentCamera.ViewportSize
            if point.X > viewport.X or point.X < 0 then
                local start = Vector2.new(math.clamp(main.AbsolutePosition.X + 100, 30, viewport.X - 30), main.AbsolutePosition.Y + 15) + guiService:GetGuiInset()
                lastMousePosition = start
                input:SendMouseMoveEvent(start.X, start.Y, game)
                input:SendMouseButtonEvent(start.X, start.Y, 0, true, game, 0)
                mouseHeld = true
                local delta = Vector2.new(viewport.X / 2 - (main.AbsolutePosition.X + main.AbsoluteSize.X / 2), 0)
                for step = 1, 12 do
                    lastMousePosition = start + delta * (step / 12)
                    input:SendMouseMoveEvent(lastMousePosition.X, lastMousePosition.Y, game)
                    task.wait(0.02)
                end
                input:SendMouseButtonEvent(lastMousePosition.X, lastMousePosition.Y, 0, false, game, 0)
                mouseHeld = false
                task.wait(0.4)
                point = guiCenter(button)
            end
            clickAt(point)
            task.wait(0.4)
            local mobile = gui:FindFirstChild("MobileSupport")
            if mobile then mobile.Visible = false end
            panelRequested = false
            return
        end
    end
end

local movementKeys = {Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D}
local function steerToward(position, root, run, turnCamera)
    local camera = workspace.CurrentCamera
    local direction = Vector3.new(position.X - root.Position.X, 0, position.Z - root.Position.Z)
    if not camera or direction.Magnitude < 0.1 then return end
    direction = direction.Unit
    local forward = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
    if forward.Magnitude < 0.01 then return end
    forward = forward.Unit
    local right = Vector3.new(-forward.Z, 0, forward.X)
    local frontDot, sideDot = direction:Dot(forward), direction:Dot(right)
    local wanted = {
        [Enum.KeyCode.W] = frontDot > 0.38,
        [Enum.KeyCode.S] = frontDot < -0.38,
        [Enum.KeyCode.D] = sideDot > 0.38,
        [Enum.KeyCode.A] = sideDot < -0.38
    }
    for _, key in ipairs(movementKeys) do setKey(key, wanted[key]) end
    local angle = math.atan2(sideDot, frontDot)
    setKey(Enum.KeyCode.Left, turnCamera and angle < -0.35)
    setKey(Enum.KeyCode.Right, turnCamera and angle > 0.35)
    setKey(Enum.KeyCode.Q, run)
end

local function equipFromHotbar(axe, character)
    if axe.Parent == character then return true end
    hideFarmWindow()
    local gui = player.PlayerGui:FindFirstChild("BackpackGui")
    local hotbar = gui and gui:FindFirstChild("Hotbar", true)
    local numberKeys = {Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four, Enum.KeyCode.Five, Enum.KeyCode.Six, Enum.KeyCode.Seven, Enum.KeyCode.Eight, Enum.KeyCode.Nine}
    if hotbar then
        for _, slot in ipairs(hotbar:GetChildren()) do
            local name = slot:FindFirstChild("ToolName")
            local index = tonumber(slot.Name)
            if name and name.Text == axe.Name and index and numberKeys[index] and visible(slot) then
                pressKey(numberKeys[index])
                task.wait(0.2)
                return axe.Parent == character
            end
        end
    end
    status("Waiting for axe in hotbar slots 1–9")
    return false
end

local function clickSit(seat)
    local prompt = seat:FindFirstChildOfClass("ProximityPrompt")
    local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if prompt and prompt.Enabled and root and (root.Position - seat.Position).Magnitude <= prompt.MaxActivationDistance then
        pressKey(prompt.KeyboardKeyCode, math.max(0.15, prompt.HoldDuration + 0.1))
        return true
    end
    local projected, onScreen = workspace.CurrentCamera:WorldToViewportPoint(seat.Position)
    if not onScreen then return false end
    local best, distance
    for _, parent in ipairs({player.PlayerGui, game:GetService("CoreGui")}) do
        for _, gui in ipairs(parent:GetDescendants()) do
            if (gui:IsA("TextLabel") or gui:IsA("TextButton")) and gui.Text:lower() == "sit" and visible(gui) then
                local d = (guiCenter(gui) - (Vector2.new(projected.X, projected.Y) + guiService:GetGuiInset())).Magnitude
                if d < 180 and (not distance or d < distance) then best, distance = gui, d end
            end
        end
    end
    if best then clickAt(guiCenter(best)) return true end
    return false
end

local function worldClickBlocked(position)
    local localPoint = position - guiService:GetGuiInset()
    for _, parent in ipairs({player.PlayerGui, game:GetService("CoreGui")}) do
        local ok, objects = pcall(function() return parent:GetGuiObjectsAtPosition(localPoint.X, localPoint.Y) end)
        if ok then
            for _, gui in ipairs(objects) do
                if visible(gui) and (gui:IsA("GuiButton") or gui:IsA("TextBox")) then return true end
            end
        end
    end
    if window and window.State then return true end
    if launcherButton and visible(launcherButton) then
        local topLeft = launcherButton.AbsolutePosition
        local size = launcherButton.AbsoluteSize
        if localPoint.X >= topLeft.X and localPoint.Y >= topLeft.Y and localPoint.X <= topLeft.X + size.X and localPoint.Y <= topLeft.Y + size.Y then return true end
    end
    return false
end

local function clickTree(tree, character)
    local camera = workspace.CurrentCamera
    local screen, onScreen = camera:WorldToViewportPoint(tree.Position)
    if not onScreen then return false end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {character}
    local ray = camera:ViewportPointToRay(screen.X, screen.Y)
    local hit = workspace:Raycast(ray.Origin, ray.Direction * ((tree.Position - ray.Origin).Magnitude + 3), params)
    local visuals = workspace:FindFirstChild("TreeVisuals")
    if not hit or (hit.Instance ~= tree and not (visuals and hit.Instance:IsDescendantOf(visuals))) then return false end
    local position = Vector2.new(screen.X, screen.Y) + guiService:GetGuiInset()
    if worldClickBlocked(position) then return false end
    clickAt(position)
    return true
end

local threatCache = {}
local threatCacheTime = 0
local damageConnection
local watchedHumanoid
local lastHealth
local lastDamageTime = -math.huge
local recentAttacker
local recentAttackerUntil = 0

local function actorRoot(model)
    if not model or not model:IsA("Model") then return nil end
    local humanoid = model:FindFirstChildOfClass("Humanoid")
    if humanoid and humanoid.Health <= 0 then return nil end
    local health = model:GetAttribute("Health")
    if type(health) == "number" and health <= 0 then return nil end
    return model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
end

local function threats()
    if os.clock() - threatCacheTime < 0.3 then return threatCache end
    threatCacheTime = os.clock()
    table.clear(threatCache)
    local seen = {}
    local function add(model, radius)
        local root = actorRoot(model)
        if root and model ~= player.Character and not seen[model] then
            seen[model] = true
            table.insert(threatCache, {model = model, root = root, radius = radius})
        end
    end
    for _, name in ipairs({"Barbarians", "TreeEntity", "Entities"}) do
        local folder = workspace:FindFirstChild(name)
        if folder then
            for _, model in ipairs(folder:GetChildren()) do
                local kind = tostring(model:GetAttribute("EntityType") or model.Name):lower()
                if kind:find("barbarian", 1, true) or kind:find("treeminion", 1, true) then add(model, 60)
                elseif kind:find("treelord", 1, true) and not kind:find("board", 1, true) then add(model, 100) end
            end
        end
    end
    for _, other in ipairs(Players:GetPlayers()) do
        if other ~= player and other.Team and other.Team.Name == "Barbarian" then add(other.Character, 60) end
    end
    if state.needRetreat or os.clock() < recentAttackerUntil then add(recentAttacker, 80) end
    return threatCache
end

local function treeSafe(position)
    if not state.avoidThreats then return true end
    for _, threat in ipairs(threats()) do
        if threat.root.Parent and (threat.root.Position - position).Magnitude < threat.radius then return false end
    end
    return true
end

local function requestRetreat()
    if not state.avoidThreats then return end
    if state.target then skipped[state.target] = os.clock() + 120 end
    if state.destinationTree then skipped[state.destinationTree] = os.clock() + 120 end
    state.needRetreat = true
    releaseKeys()
end

local function watchDamage(humanoid, root)
    if watchedHumanoid == humanoid then return end
    if damageConnection then damageConnection:Disconnect() end
    watchedHumanoid = humanoid
    lastHealth = humanoid.Health
    damageConnection = humanoid.HealthChanged:Connect(function(health)
        if health < lastHealth and health > 0 and state.enabled then
            lastDamageTime = os.clock()
            local closest, distance
            for _, object in ipairs(workspace:GetDescendants()) do
                local model = object:IsA("Humanoid") and object.Parent
                local otherRoot = actorRoot(model)
                if otherRoot and model ~= player.Character and model:FindFirstChildOfClass("Humanoid") then
                    local d = (otherRoot.Position - root.Position).Magnitude
                    if d < 80 and (not distance or d < distance) then closest, distance = model, d end
                end
            end
            recentAttacker = closest
            recentAttackerUntil = os.clock() + 30
            threatCacheTime = 0
            requestRetreat()
        end
        lastHealth = health
    end)
end

local function imminentThreat(position)
    if not state.avoidThreats then return false end
    for _, threat in ipairs(threats()) do
        if threat.root.Parent and (threat.root.Position - position).Magnitude < 22 then return true end
    end
    return false
end

local function stopWalking()
    releaseKeys()
end

function state:SetEnabled(value)
    runId = runId + 1
    self.enabled = value
    if value then
        task.defer(function() if state.alive and state.enabled then hideFarmWindow() end end)
    end
    stopWalking()
    releaseKeys()
    if not value then status("Stopped") end
end

function state:Destroy()
    self:SetEnabled(false)
    self.alive = false
    if damageConnection then damageConnection:Disconnect() end
    if launcherGui then launcherGui:Destroy() end
    if window then window.State = true end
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

local function matchesMode(tree)
    if state.mode == "Fruit" then return tree:GetAttribute("TreeType") == "Fruit" or tree:GetAttribute("RewardType") == "Hunger" end
    return tree:GetAttribute("TreeType") == "Money" or tree:GetAttribute("RewardType") == "Money"
end

local function nearest(root)
    local folder = workspace:FindFirstChild("Trees")
    local best, distance
    if not folder then return end
    for _, tree in ipairs(folder:GetChildren()) do
        if tree:IsA("BasePart") and matchesMode(tree) and healthy(tree) and allowed(tree) and treeSafe(tree.Position) and (skipped[tree] or 0) < os.clock() then
            local d = (tree.Position - root.Position).Magnitude
            if not distance or d < distance then best, distance = tree, d end
        end
    end
    return best
end

local function navigationParams(character)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {character}
    params.RespectCanCollide = true
    params.IgnoreWater = false
    return params
end

local function rootHeight(character, humanoid, root)
    local height = humanoid.HipHeight + root.Size.Y / 2
    local leg = character:FindFirstChild("Left Leg")
    if humanoid.RigType == Enum.HumanoidRigType.R6 then height = height + (leg and leg.Size.Y or 2) end
    return height
end

local function waterSurface()
    local water = workspace:FindFirstChild("Water")
    if water and water:IsA("BasePart") then return (workspace:GetAttribute("WaterY") or water.Position.Y) + water.Size.Y / 2 end
    return -math.huge
end

local function dryFloor(position, params)
    local hit = workspace:Raycast(position + Vector3.new(0, 5, 0), Vector3.new(0, -14, 0), params)
    return hit and hit.Material ~= Enum.Material.Water and hit.Position.Y > waterSurface() + 0.2 and hit.Normal.Y > 0.5 and hit
end

local function inWater(humanoid, root, params)
    if humanoid:GetState() == Enum.HumanoidStateType.Swimming then return true end
    local hit = workspace:Raycast(root.Position + Vector3.new(0, 2, 0), Vector3.new(0, -6, 0), params)
    return hit ~= nil and hit.Material == Enum.Material.Water
end

local function clearWalkSegment(root, position, height, params)
    local target = position + Vector3.new(0, height, 0)
    local delta = target - root.Position
    if delta.Magnitude < 0.1 then return true end
    if workspace:Blockcast(CFrame.new(root.Position), Vector3.new(3.2, 4, 3.2), delta, params) then return false end
    for step = 1, math.max(1, math.ceil(delta.Magnitude / 4)) do
        local point = root.Position:Lerp(target, step / math.max(1, math.ceil(delta.Magnitude / 4)))
        local floor = dryFloor(point, params)
        if not floor or math.abs(point.Y - height - floor.Position.Y) > 2.5 then return false end
    end
    return true
end

local function recoverStuck(root, destination, params, valid)
    local delta = Vector3.new(destination.X - root.Position.X, 0, destination.Z - root.Position.Z)
    if delta.Magnitude < 0.1 then return end
    local side = Vector3.new(-delta.Z, 0, delta.X).Unit
    for _, sign in ipairs({1, -1}) do
        local target = root.Position + side * sign * 3
        local floor = dryFloor(target, params)
        if floor and not workspace:Blockcast(CFrame.new(root.Position), Vector3.new(3, 4, 3), target - root.Position, params) then
            local deadline = os.clock() + 0.35
            while valid() and os.clock() < deadline do steerToward(target, root, true, false) task.wait(0.04) end
            return
        end
    end
    if valid() then
        setKey(Enum.KeyCode.Space, true)
        steerToward(destination, root, true, false)
        task.wait(0.18)
        setKey(Enum.KeyCode.Space, false)
    end
end

local function recoverWater(character, humanoid, root, baseValid)
    releaseKeys()
    status("Swimming to dry ground")
    local params = navigationParams(character)
    local shore
    local nextShoreCheck = 0
    local drySince
    local rejected = {}
    local bestShoreDistance = math.huge
    local lastShoreProgress = os.clock()
    local nextExitJump = 0
    local function shoreKey(point) return math.floor(point.X / 16) .. ":" .. math.floor(point.Z / 16) end
    while baseValid() do
        if not inWater(humanoid, root, params) and humanoid.FloorMaterial ~= Enum.Material.Air and dryFloor(root.Position, params) then
            drySince = drySince or os.clock()
            if os.clock() - drySince > 0.4 then break end
        else drySince = nil end
        if os.clock() >= nextShoreCheck then
            nextShoreCheck = os.clock() + 2
            local best, score
            for _, radius in ipairs({12, 24, 40, 64, 96, 144, 208, 288}) do
                for index = 0, 15 do
                    local angle = index * math.pi / 8
                    local point = root.Position + Vector3.new(math.cos(angle) * radius, 45, math.sin(angle) * radius)
                    local hit = workspace:Raycast(point, Vector3.new(0, -120, 0), params)
                    if hit and hit.Material ~= Enum.Material.Water and hit.Normal.Y > 0.6 and hit.Position.Y > waterSurface() + 0.2 and (rejected[shoreKey(hit.Position)] or 0) < os.clock() then
                        local elevation = hit.Position.Y - waterSurface()
                        local cost = radius + math.max(elevation, 0) * 3
                        if not treeSafe(hit.Position) then cost = cost + 200 end
                        if elevation < 18 and (not score or cost < score) then best, score = hit.Position, cost end
                    end
                end
                if best and score < radius + 10 then break end
            end
            if best and (not shore or (best - shore).Magnitude > 3) then
                bestShoreDistance = math.huge
                lastShoreProgress = os.clock()
            end
            shore = best
        end
        setKey(Enum.KeyCode.Space, false)
        if shore then
            local distance = (Vector3.new(shore.X, 0, shore.Z) - Vector3.new(root.Position.X, 0, root.Position.Z)).Magnitude
            if distance < bestShoreDistance - 0.3 then bestShoreDistance = distance lastShoreProgress = os.clock() end
            if distance > 7 then
                status("Swimming to shore")
                steerToward(shore, root, true, true)
            elseif root.Position.Y < waterSurface() - 1 then
                status("Floating up at shoreline")
                releaseKeys()
                lastShoreProgress = os.clock()
            else
                status("Jumping onto shore")
                steerToward(shore, root, true, true)
                if os.clock() >= nextExitJump then
                    pressKey(Enum.KeyCode.Space, 0.12)
                    nextExitJump = os.clock() + 1
                end
            end
            if os.clock() - lastShoreProgress > 4 then
                rejected[shoreKey(shore)] = os.clock() + 12
                nextShoreCheck = 0
            end
        else
            releaseKeys()
            status("Floating up; looking for shoreline")
        end
        task.wait(0.05)
    end
    releaseKeys()
    state.waterRecovery = false
end

local function walkTo(character, humanoid, root, destination, valid)
    releaseKeys()
    hideFarmWindow()
    if inputService:GetFocusedTextBox() then status("Waiting for text input to close") return false end
    if humanoid.Sit then pressKey(Enum.KeyCode.Space) task.wait(0.2) end
    local params = navigationParams(character)
    local height = rootHeight(character, humanoid, root)
    local arrived = false
    for attempt = 1, 4 do
        if not valid() then break end
        local path = PathfindingService:CreatePath({AgentRadius = 3, AgentHeight = 5, AgentCanJump = true, AgentCanClimb = true, WaypointSpacing = 4, Costs = {Water = math.huge}})
        local ok = pcall(function() path:ComputeAsync(root.Position, destination) end)
        if not ok or path.Status ~= Enum.PathStatus.Success then task.wait(0.15) continue end
        local blocked = false
        local stalled = false
        local nextIndex = 2
        local connection = path.Blocked:Connect(function(index)
            if index >= nextIndex then blocked = true end
        end)
        arrived = true
        local points = path:GetWaypoints()
        local index = 2
        local previousPosition = root.Position
        while index <= #points and valid() and not blocked do
            nextIndex = index
            local waypoint = points[index]
            if waypoint.Action ~= Enum.PathWaypointAction.Jump then
                for lookahead = index + 1, math.min(#points, index + 8) do
                    if points[lookahead].Action == Enum.PathWaypointAction.Jump then break end
                    if (points[lookahead].Position - root.Position).Magnitude > 35 then break end
                    if not clearWalkSegment(root, points[lookahead].Position, height, params) then break end
                    index = lookahead
                end
                waypoint = points[index]
                nextIndex = index
            end
            if not dryFloor(waypoint.Position + Vector3.new(0, height, 0), params) then blocked = true break end
            if waypoint.Action == Enum.PathWaypointAction.Jump then pressKey(Enum.KeyCode.Space) end
            local deadline = os.clock() + math.max(4, (root.Position - waypoint.Position).Magnitude / math.max(humanoid.WalkSpeed, 1) * 2 + 2)
            local progressPosition = root.Position
            local lastProgress = os.clock()
            while valid() and not blocked do
                if inWater(humanoid, root, params) then state.waterRecovery = true blocked = true break end
                local delta = root.Position - waypoint.Position
                local horizontal = Vector3.new(delta.X, 0, delta.Z).Magnitude
                local tolerance = index == #points and 1.6 or math.clamp(humanoid.WalkSpeed * 0.08, 1.6, 2.4)
                if horizontal < tolerance and math.abs(delta.Y - height) < 3 then break end
                if inputService:GetFocusedTextBox() or (root.Position - previousPosition).Magnitude > math.max(12, humanoid.WalkSpeed * 0.3) then blocked = true break end
                previousPosition = root.Position
                if (root.Position - progressPosition).Magnitude > 0.4 then progressPosition = root.Position lastProgress = os.clock() end
                if os.clock() > deadline or os.clock() - lastProgress > 0.75 then stalled = true blocked = true break end
                steerToward(waypoint.Position, root, true, true)
                task.wait(0.04)
            end
            if not valid() or blocked then arrived = false break end
            index = index + 1
        end
        connection:Disconnect()
        if blocked or not valid() then arrived = false end
        if arrived then break end
        if state.waterRecovery then break end
        if stalled and valid() then recoverStuck(root, destination, params, valid) end
        for _, key in ipairs(movementKeys) do setKey(key, false) end
        setKey(Enum.KeyCode.Left, false)
        setKey(Enum.KeyCode.Right, false)
    end
    releaseKeys()
    return arrived and valid()
end

local function faceTree(root, tree, valid)
    local deadline = os.clock() + 0.8
    while valid() and os.clock() < deadline do
        local delta = Vector3.new(tree.Position.X - root.Position.X, 0, tree.Position.Z - root.Position.Z)
        if delta.Magnitude < 0.1 then break end
        if root.CFrame.LookVector:Dot(delta.Unit) > 0.95 then break end
        steerToward(tree.Position, root, false, true)
        task.wait(0.03)
    end
    releaseKeys()
end

local function retreat(character, humanoid, root, baseValid)
    state.target = nil
    state.destinationTree = nil
    status("Running away from danger")
    local away = Vector3.zero
    local nearest = math.huge
    for _, threat in ipairs(threats()) do
        if threat.root.Parent then
            local delta = root.Position - threat.root.Position
            local horizontal = Vector3.new(delta.X, 0, delta.Z)
            nearest = math.min(nearest, delta.Magnitude)
            if horizontal.Magnitude > 0.1 then away = away + horizontal.Unit / math.max(horizontal.Magnitude, 1) end
        end
    end
    if nearest > 110 and os.clock() - lastDamageTime > 6 then state.needRetreat = false return end
    if away.Magnitude < 0.01 then away = -Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z) end
    away = away.Unit
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {character}
    local candidates = {}
    for _, angle in ipairs({0, 45, -45, 90, -90, 135, -135, 180}) do
        local direction = CFrame.Angles(0, math.rad(angle), 0):VectorToWorldSpace(away)
        local position = root.Position + direction * 55
        local floor = workspace:Raycast(position + Vector3.new(0, 40, 0), Vector3.new(0, -120, 0), params)
        if floor then
            local score = 250
            for _, threat in ipairs(threats()) do
                if threat.root.Parent then score = math.min(score, (floor.Position - threat.root.Position).Magnitude) end
            end
            table.insert(candidates, {position = floor.Position, score = score})
        end
    end
    table.sort(candidates, function(a, b) return a.score > b.score end)
    for _, candidate in ipairs(candidates) do
        if not baseValid() then return end
        if walkTo(character, humanoid, root, candidate.position, baseValid) then return end
    end
    status("Looking for a clear escape route")
    task.wait(0.5)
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
    for _, tier in ipairs({{name = "Best Axe", seat = "3"}, {name = "Good Axe", seat = "2"}}) do
        local sign = signs and signs:FindFirstChild(tier.seat)
        local gui = sign and sign:FindFirstChildOfClass("SurfaceGui")
        local label = gui and gui:FindFirstChild("WorkStatus")
        local seat = seats and seats:FindFirstChild(tier.seat)
        local price = label and signPrice(label.Text)
        if seat then table.insert(options, {name = tier.name, seat = seat, price = price, rank = axeRanks[tier.name]}) end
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
    if humanoid.Sit and state.enabled and not (window and window.State) then pressKey(Enum.KeyCode.Space) end
end

local function obtainAxe(option, character, humanoid, root, valid)
    local seat = option.seat
    if not seat.Parent or seat.Disabled or (seat.Occupant and seat.Occupant ~= humanoid) then return nil end
    if option.price and moneyBalance() < option.price then return nil end
    status("Walking to get " .. option.name)
    leaveSeat(humanoid)
    if not walkTo(character, humanoid, root, seat.Position, valid) then return nil end
    if not valid() or (option.price and moneyBalance() < option.price) then return nil end
    local existing = getAxe(character)
    if humanoid.SeatPart ~= seat then
        local deadline = os.clock() + 2
        while valid() and os.clock() < deadline and humanoid.SeatPart ~= seat do
            if clickSit(seat) then task.wait(0.3) else task.wait(0.1) end
        end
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
    local attemptedShop = false
    for _, option in ipairs(paidOptions()) do
        if option.rank > rank and (not option.price or option.price <= moneyBalance()) and (moneyBalance() > 0 or option.price == 0) and not option.seat.Occupant then
            attemptedShop = true
            nextShopCheck = os.clock() + 30
            local axe = obtainAxe(option, character, humanoid, root, valid)
            if axe then state.lastPurchase = axe.Name return axe end
            if not valid() then return nil end
            current = getAxe(character)
            rank = current and (axeRanks[current.Name] or 1) or 0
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
    nextShopCheck = os.clock() + (attemptedShop and 60 or 10)
    return getAxe(character)
end

local function farmOne()
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not humanoid or not root or humanoid.Health <= 0 then status("Waiting for character") task.wait(1) return end
    if player:GetAttribute("IsInCutscene") then status("Waiting for cutscene") task.wait(1) return end
    watchDamage(humanoid, root)
    local generation = runId
    local function baseValid()
        return state.alive and state.enabled and runId == generation and player.Character == character and humanoid.Health > 0 and not player:GetAttribute("IsInCutscene") and not panelRequested and not (window and window.State)
    end
    local waterParams = navigationParams(character)
    if state.waterRecovery or inWater(humanoid, root, waterParams) then
        state.waterRecovery = true
        recoverWater(character, humanoid, root, baseValid)
        return
    end
    if imminentThreat(root.Position) then requestRetreat() end
    if state.needRetreat then retreat(character, humanoid, root, baseValid) return end
    local function valid()
        if inWater(humanoid, root, waterParams) then state.waterRecovery = true return false end
        if imminentThreat(root.Position) then requestRetreat() end
        return baseValid() and not state.needRetreat
    end
    local axe = ensureAxe(character, humanoid, root, valid)
    if not axe then task.wait(1) return end
    if not valid() then return end
    local mode = updateMode()
    local tree = nearest(root)
    if not tree then status("Waiting for accessible " .. mode:lower() .. " trees") task.wait(1) return end
    local retarget = false
    local nextTargetCheck = 0
    local function treeValid()
        if not valid() or not healthy(tree) or not allowed(tree) or not treeSafe(tree.Position) or updateMode() ~= mode then return false end
        if not state.target and os.clock() >= nextTargetCheck then
            nextTargetCheck = os.clock() + 1
            local closer = nearest(root)
            if closer and closer ~= tree then
                local currentDistance = (tree.Position - root.Position).Magnitude
                local closerDistance = (closer.Position - root.Position).Magnitude
                if currentDistance > 20 and closerDistance + 8 < currentDistance * 0.8 then retarget = true end
            end
        end
        return not retarget
    end
    if not equipFromHotbar(axe, character) then task.wait(0.5) return end
    state.destinationTree = tree
    local horizontal = Vector3.new(root.Position.X - tree.Position.X, 0, root.Position.Z - tree.Position.Z)
    local direction = horizontal.Magnitude > 0.1 and horizontal.Unit or Vector3.zAxis
    local position = tree.Position + direction * 4
    position = Vector3.new(position.X, tree.Position.Y - tree.Size.Y / 2, position.Z)
    status("Walking to " .. mode:lower() .. " tree")
    if not walkTo(character, humanoid, root, position, treeValid) then
        state.destinationTree = nil
        if retarget then status("Switching to a closer target")
        elseif treeValid() then skipped[tree] = os.clock() + 10 status("Walking route blocked; trying another tree") end
        return
    end
    if not treeValid() then return end
    state.target = tree
    state.startHealth = tree:GetAttribute("Health")
    local health = state.startHealth
    local lastProgress = os.clock()
    faceTree(root, tree, treeValid)
    status("Chopping " .. mode:lower() .. " tree")
    while treeValid() and usable(axe) and axe.Parent == character do
        if (root.Position - tree.Position).Magnitude > 10 then break end
        local current = tree:GetAttribute("Health")
        if current < health then health = current lastProgress = os.clock() end
        if os.clock() - lastProgress > 20 then skipped[tree] = os.clock() + 30 break end
        local heading = Vector3.new(tree.Position.X - root.Position.X, 0, tree.Position.Z - root.Position.Z)
        if heading.Magnitude > 0.01 then
            if root.CFrame.LookVector:Dot(heading.Unit) < 0.95 then faceTree(root, tree, treeValid) end
            if treeValid() and axe.Enabled then clickTree(tree, character) end
        end
        task.wait(math.max(0.3, tonumber(axe:GetAttribute("Cooldown")) or 0.6))
    end
    if not healthy(tree) then state.broken = state.broken + 1 end
    state.target = nil
    state.destinationTree = nil
    releaseKeys()
end

window = Luna:CreateWindow({Name = "Tree Farm", LoadingEnabled = false, ConfigSettings = {ConfigFolder = "MoneyTreeFarm"}, KeySystem = false})
window.Bind = Enum.KeyCode.F8
local tab = window:CreateTab({Name = "Farm", Icon = "home_filled", ImageSource = "Material", ShowTitle = true})
statusLabel = tab:CreateLabel({Text = "Ready", Style = 1})
local toggle = tab:CreateToggle({Name = "Auto farm trees", CurrentValue = false, Callback = function(value) state:SetEnabled(value) end}, "AutoFarm")
tab:CreateToggle({Name = "Farm fruit below 10 hunger", Description = "Refill to 100, then resume money trees.", CurrentValue = true, Callback = function(value) state.autoFeed = value updateMode() end}, "AutoFeed")
tab:CreateToggle({Name = "Auto buy axes", Description = "Best affordable axe, with a free Basic Axe as fallback.", CurrentValue = true, Callback = function(value) state.autoBuy = value end}, "AutoBuyAxes")
tab:CreateToggle({Name = "Avoid threats", Description = "Skip unsafe trees and run away after damage or a close hostile.", CurrentValue = true, Callback = function(value)
    state.avoidThreats = value
    if not value then state.needRetreat = false end
end}, "AvoidThreats")
tab:CreateButton({Name = "Stop", Callback = function() state:SetEnabled(false) toggle:Set({CurrentValue = false}) end})
tab:CreateButton({Name = "Unload", Callback = function() state:Destroy() end})
Luna:LoadAutoloadConfig()
launcherGui = Instance.new("ScreenGui")
launcherGui.Name = "TreeFarmLauncher"
launcherGui.ResetOnSpawn = false
launcherGui.IgnoreGuiInset = true
launcherGui.DisplayOrder = 1000000001
launcherGui.Parent = player.PlayerGui
launcherButton = Instance.new("TextButton")
launcherButton.Name = "Farm"
launcherButton.Size = UDim2.fromOffset(72, 44)
launcherButton.Position = UDim2.new(0, 12, 1, -56)
launcherButton.BackgroundColor3 = Color3.fromRGB(28, 32, 38)
launcherButton.TextColor3 = Color3.new(1, 1, 1)
launcherButton.Text = "Farm"
launcherButton.TextSize = 16
launcherButton.Parent = launcherGui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = launcherButton
launcherButton.Activated:Connect(function()
    if panelBusy then return end
    panelBusy = true
    releaseKeys()
    if window.State then
        hideFarmWindow()
    else
        panelRequested = true
        pressKey(Enum.KeyCode.F8)
    end
    task.wait(0.4)
    panelBusy = false
end)

task.spawn(function()
    while state.alive do
        launcherButton.Text = window.State and "Close" or "Farm"
        if state.enabled and (window.State or panelRequested) then
            releaseKeys()
            status("Panel open; farming paused")
        elseif state.enabled then
            local ok, err = xpcall(farmOne, debug.traceback)
            if not ok then
                stopWalking()
                releaseKeys()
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
print("Tree Farm input version loaded; F8 opens the farm panel")
