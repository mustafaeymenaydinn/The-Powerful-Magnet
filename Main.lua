local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local mouse = player:GetMouse()
local camera = workspace.CurrentCamera

local PULL_RADIUS = 500
local PULL_SPEED = 199
local THROW_FORCE = 5000
local MAX_PARTS = 500
local COOLDOWN = 1.5
local SCAN_INTERVAL = 0.25
local MAX_ADD_PER_SCAN = 120

local equipped = false
local collectedParts = {}
local collectedSet = {}
local cooldowns = {}
local pullConn = nil
local uiGui = nil
local tool = nil
local handle = nil
local lastScan = 0
local lastSimSet = 0

local overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Exclude

local function updateFilterInstances(char)
	if char and tool then
		overlapParams.FilterDescendantsInstances = { char, tool }
	elseif char then
		overlapParams.FilterDescendantsInstances = { char }
	elseif tool then
		overlapParams.FilterDescendantsInstances = { tool }
	else
		overlapParams.FilterDescendantsInstances = {}
	end
end

local function trySetSimulationRadius(radius)
	local now = os.clock()
	if (now - lastSimSet) < 1 then return end
	lastSimSet = now

	local clamped = math.clamp(radius, 250, 2000)
	if typeof(setsimulationradius) == "function" then
		pcall(setsimulationradius, clamped, clamped)
	end
	if typeof(sethiddenproperty) == "function" then
		pcall(sethiddenproperty, player, "SimulationRadius", clamped)
		pcall(sethiddenproperty, player, "MaxSimulationRadius", clamped)
	end
end

local function isValidPart(part, char, now)
	if not part:IsA("BasePart") then return false end
	if part.Anchored then return false end
	if char and part:IsDescendantOf(char) then return false end
	if tool and part:IsDescendantOf(tool) then return false end

	local parent = part.Parent
	if parent and parent:FindFirstChildOfClass("Humanoid") then return false end

	local cd = cooldowns[part]
	if cd and (now - cd) < COOLDOWN then
		return false
	end
	return true
end

local function trimCollectedToMax()
	if #collectedParts <= MAX_PARTS then return end
	for i = #collectedParts, MAX_PARTS + 1, -1 do
		local part = collectedParts[i]
		collectedSet[part] = nil
		if part and part.Parent then
			pcall(function()
				part.CanCollide = true
			end)
		end
		table.remove(collectedParts, i)
	end
end

local function stopPull()
	if pullConn then
		pullConn:Disconnect()
		pullConn = nil
	end
	for _, part in ipairs(collectedParts) do
		if part and part.Parent then
			pcall(function()
				part.CanCollide = true
			end)
		end
	end
	table.clear(collectedParts)
	table.clear(collectedSet)
end

local function throwParts(targetPosition)
	if not equipped or typeof(targetPosition) ~= "Vector3" then return end

	local toThrow = table.clone(collectedParts)
	table.clear(collectedParts)
	table.clear(collectedSet)

	local now = os.clock()
	local upOffset = Vector3.new(0, 25, 0)

	for _, part in ipairs(toThrow) do
		if part and part.Parent and not part.Anchored then
			cooldowns[part] = now
			local dir = targetPosition - part.Position
			local mag = dir.Magnitude
			pcall(function()
				part.CanCollide = true
				if mag > 0.001 then
					part.AssemblyLinearVelocity = (dir / mag) * THROW_FORCE + upOffset
				end
			end)
		end
	end
end

local function removeUI()
	if uiGui then
		uiGui:Destroy()
		uiGui = nil
	end
end

local function createUI()
	removeUI()

	local playerGui = player:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "MagnetToolGui"
	gui.ResetOnSpawn = false
	gui.Parent = playerGui

	local panel = Instance.new("Frame")
	panel.Size = UDim2.new(0, 210, 0, 118)
	panel.Position = UDim2.new(0, 16, 0.5, -59)
	panel.BackgroundColor3 = Color3.fromRGB(24, 26, 32)
	panel.BorderSizePixel = 0
	panel.Active = true
	panel.Draggable = true
	panel.Parent = gui

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 10)
	pCorner.Parent = panel

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -16, 0, 24)
	title.Position = UDim2.new(0, 8, 0, 4)
	title.BackgroundTransparency = 1
	title.Text = "Powerful Magnet Settings"
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 14
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = panel

	local function makeInputRow(labelText, defaultVal, yPos, onApply)
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(0, 72, 0, 28)
		lbl.Position = UDim2.new(0, 8, 0, yPos)
		lbl.BackgroundTransparency = 1
		lbl.Text = labelText
		lbl.TextColor3 = Color3.fromRGB(210, 215, 225)
		lbl.Font = Enum.Font.Gotham
		lbl.TextSize = 12
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Parent = panel

		local box = Instance.new("TextBox")
		box.Size = UDim2.new(0, 74, 0, 28)
		box.Position = UDim2.new(0, 82, 0, yPos)
		box.BackgroundColor3 = Color3.fromRGB(40, 44, 54)
		box.TextColor3 = Color3.fromRGB(255, 255, 255)
		box.Font = Enum.Font.GothamMedium
		box.TextSize = 12
		box.Text = tostring(defaultVal)
		box.ClearTextOnFocus = false
		box.Parent = panel

		local bCorner = Instance.new("UICorner")
		bCorner.CornerRadius = UDim.new(0, 6)
		bCorner.Parent = box

		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(0, 38, 0, 28)
		btn.Position = UDim2.new(0, 162, 0, yPos)
		btn.BackgroundColor3 = Color3.fromRGB(0, 145, 230)
		btn.TextColor3 = Color3.fromRGB(255, 255, 255)
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 11
		btn.Text = "OK"
		btn.Parent = panel

		local btnCorner = Instance.new("UICorner")
		btnCorner.CornerRadius = UDim.new(0, 6)
		btnCorner.Parent = btn

		btn.Activated:Connect(function()
			local num = tonumber(box.Text)
			if num and num > 0 then
				onApply(num)
			else
				box.Text = tostring(defaultVal)
			end
		end)
	end

	makeInputRow("Radius:", PULL_RADIUS, 34, function(val)
		PULL_RADIUS = val
	end)

	makeInputRow("Speed:", PULL_SPEED, 72, function(val)
		PULL_SPEED = val
	end)

	if UserInputService.TouchEnabled then
		local throwBtn = Instance.new("TextButton")
		throwBtn.Size = UDim2.new(0, 124, 0, 50)
		throwBtn.Position = UDim2.new(1, -144, 1, -124)
		throwBtn.BackgroundColor3 = Color3.fromRGB(215, 55, 55)
		throwBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		throwBtn.Font = Enum.Font.GothamBold
		throwBtn.TextSize = 20
		throwBtn.Text = "Fling"
		throwBtn.Parent = gui

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 10)
		corner.Parent = throwBtn

		throwBtn.Activated:Connect(function()
			local targetPos = camera.CFrame.Position + camera.CFrame.LookVector * 120
			throwParts(targetPos)
		end)
	end

	uiGui = gui
end

local function buildTool()
	if tool then
		pcall(function() tool:Destroy() end)
	end

	local newTool = Instance.new("Tool")
	newTool.Name = "MagnetTool"
	newTool.RequiresHandle = true
	newTool.CanBeDropped = true

	local newHandle = Instance.new("Part")
	newHandle.Name = "Handle"
	newHandle.Size = Vector3.new(0.8, 0.8, 0.8)
	newHandle.Material = Enum.Material.Neon
	newHandle.Color = Color3.fromRGB(0, 170, 255)
	newHandle.CanCollide = false
	newHandle.Massless = true
	newHandle.Parent = newTool

	newTool.Equipped:Connect(function()
		equipped = true
		lastScan = 0
		createUI()

		if pullConn then pullConn:Disconnect() end
		pullConn = RunService.Heartbeat:Connect(function()
			if not equipped or not handle or not handle.Parent then return end

			local now = os.clock()
			local char = player.Character

			trySetSimulationRadius(PULL_RADIUS * 2)

			if (now - lastScan) >= SCAN_INTERVAL and #collectedParts < MAX_PARTS then
				lastScan = now
				updateFilterInstances(char)

				local ok, parts = pcall(function()
					return workspace:GetPartBoundsInRadius(handle.Position, PULL_RADIUS, overlapParams)
				end)

				if ok and parts then
					local added = 0
					for _, part in ipairs(parts) do
						if #collectedParts >= MAX_PARTS or added >= MAX_ADD_PER_SCAN then break end
						if not collectedSet[part] and isValidPart(part, char, now) then
							collectedSet[part] = true
							table.insert(collectedParts, part)
							pcall(function()
								part.CanCollide = false
							end)
							added += 1
						end
					end
				end
			end

			trimCollectedToMax()

			local handlePos = handle.Position
			local speedFactor = PULL_SPEED / 10
			local closeFactor = PULL_SPEED / 12

			for i = #collectedParts, 1, -1 do
				local part = collectedParts[i]
				if not part or not part.Parent or part.Anchored then
					collectedSet[part] = nil
					table.remove(collectedParts, i)
				else
					local toHandle = handlePos - part.Position
					local dist = toHandle.Magnitude
					local vel
					if dist > 2 then
						local speed = dist * speedFactor
						if speed < 12 then
							speed = 12
						elseif speed > PULL_SPEED then
							speed = PULL_SPEED
						end
						vel = (toHandle / dist) * speed
					else
						vel = toHandle * closeFactor
					end

					pcall(function()
						part.AssemblyLinearVelocity = vel
					end)
				end
			end
		end)
	end)

	newTool.Unequipped:Connect(function()
		equipped = false
		stopPull()
		removeUI()
	end)

	newTool.Activated:Connect(function()
		if UserInputService.MouseEnabled and mouse and mouse.Hit then
			throwParts(mouse.Hit.Position)
		end
	end)

	tool = newTool
	handle = newHandle
	return newTool
end

local function giveToolToBackpack()
	local backpack = player:WaitForChild("Backpack")
	local char = player.Character

	if tool and tool.Parent then
		if char and tool.Parent == char then
			return
		end
		tool.Parent = backpack
		return
	end

	local created = buildTool()
	created.Parent = backpack
end

player.CharacterAdded:Connect(function()
	equipped = false
	stopPull()
	removeUI()
	task.wait(0.2)
	giveToolToBackpack()
end)

giveToolToBackpack()
