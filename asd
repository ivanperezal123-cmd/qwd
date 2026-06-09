if _G.telekinesisloaded then return end
_G.telekinesisloaded = true

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer
local Mouse = LocalPlayer:GetMouse()
local Character = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
local HRP = Character:WaitForChild("HumanoidRootPart")
local Humanoid = Character:WaitForChild("Humanoid")

-- MODIFICAR SIMULATIONRADIUS PARA RANGO INFINITO
local con = getfenv().sethiddenproperty
local changed = "SimulationRadius"
local speed = 999999
if con then
	RunService.RenderStepped:Connect(function()
		pcall(function()
			con(LocalPlayer, changed, speed)
		end)
	end)
	print("🌐 SimulationRadius extendido a INFINITO")
end




-- VARIABLES
local selectedObjects = {}
local selectedSet     = {}  -- Set O(1) para duplicate check en selectObject
local allSelectedEver = {}  -- Set: allSelectedEver[obj] = true
local deletedObjects  = {}  -- Set: deletedObjects[obj]  = true
local throwPhase = 0          -- 0=off 1=1x 2=4x 3=8x
local currentThrowIndex = 1
local objectSlots = {}        -- object → slot number fijo al seleccionar
local wallMode = false
local guiVisible = true
local objectsGrouped = false
local ballMode  = false   -- P: bola de bloques adelante → 2do P lanza todo
local lastSelectedObjects = {}
local lastDeselectedObjects = {}
local lastThrownObjects = {}

local stairsScale = 1
local isFlying_Active = false
local flyConnection = nil
local lastSelectedSnapshot = {}
local visibleRangeRadius = math.huge
local maxObjectsPerAbility = 99999  -- soporte para miles de objetos
local rangeIndicatorVisible = false
local rangeIndicator = nil
local rightCtrlGrouped = false
local rainTargetPoint = nil
local rainTargetPart = nil
local frozenObjects = {}
local blockSpacing = 8
local waveActive = false
local wavePart = nil
local waveObjectsInside = {}
local orbitActive = false
local collisionStates = {}
local doubleJumpActive = false
local roofMode = false
local bodyPositions = {}
local objectCollisionTimers = {}
local infiniteActive = false
local infiniteRange = 7
local infiniteRangeIndicator = nil

-- MODO INTERCAMBIO (O+Click)
local swapMode   = false
local swapObject = nil
local swapBox    = nil

-- MODO LLUVIA: "rapido" (actual) | "controlado" (lento/bajo)
local rainMode = "rapido"

-- BRIDGE MODE
local bridgeMode    = false   -- toggle E
local bridgePhase   = "bridge" -- "bridge" | "stairs"
local bridgeAnchors = {}      -- partes que forman el puente, en orden
local bridgeDir     = Vector3.new(0,0,-1) -- dirección cardinal actual

-- CONFIGURACIÓN DEL EJE Z (altura y velocidad de flotación)
local zConfig = {
	heightOffset  = 2,     -- studs por encima de HRP
	bpP           = 12500, -- BodyPosition.P (rigidez/velocidad de mover)
	bpD           = 625,   -- BodyPosition.D (amortiguación)
}

-- SISTEMA DE GUARDADO (Click derecho + B)
-- savedObjects: tabla con { part, savedY, bp } — objetos "guardados" bajo el jugador
local savedObjects       = {}
local savedObjectBoxes   = {}
local savedPartsSet      = {}  -- Set: savedPartsSet[part] = true, para O(1) lookup
local isSavingMode       = false
local hPending           = {}   -- objetos seleccionados con H antes de soltar la tecla
local MIN_SPAWN_DIST     = 7    -- studs mínimos al otro jugador al sacar
local SAVED_REPEL        = 18   -- studs de repel mientras los objetos están guardados
local savedGroupCounter  = 0    -- contador para "Conjunto N" (grupos de varias partes)
local savedItemCounter   = 0    -- contador para "Item N" (partes individuales)
local toolToGroup        = {}   -- Tool → entry de savedObjects

-- GIZMO DE ROTACIÓN (ArcHandles)
local gizmoActive   = false
local arcHandles    = nil
local gizmoRefPart  = nil
local rotSnap       = 45   -- grados por paso de snap (editable desde la GUI)

-- SISTEMA DE GUARDADO RÁPIDO (H+L+drag)
local quickSaveMode = false   -- true cuando H está presionada al iniciar un drag
local dragStartPos = nil
local dragFrame = nil

local drawMode = false

-- TABLA DE HABILITACIÓN: cada habilidad viene ACTIVADA por defecto.
-- Cuando el toggle en CTRL+L está en OFF, la habilidad no puede usarse.
local abilEnabled = {
	pared     = true,
	techo     = true,
	bola      = true,
	orbita    = true,
	puente    = true,
	grupo     = true,
	infinito  = true,
	forma     = true,
	wave      = true,
	lluvia    = true,
	intercambio = true,
	mover     = true,
}
local drawGrid = {}
local gridRows = 15
local gridCols = 15

for row = 1, gridRows do
	drawGrid[row] = {}
	for col = 1, gridCols do
		drawGrid[row][col] = false
	end
end

print("✅ TELEKINESIS LOADED - Sistema iniciado")

-- FUNCIÓN PARA OBTENER EL MODELO RAÍZ
local function getRootModelWithParts(part)
	if not part then return nil end
	local rootModel = part
	local parent = part.Parent
	while parent and parent ~= workspace do
		rootModel = parent
		parent = parent.Parent
	end
	if rootModel:IsA("Model") or rootModel:IsA("Folder") then
		return rootModel
	end
	return part
end

-- CREAR GUI
pcall(function()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	
	local oldGui = playerGui:FindFirstChild("TelekinesisGUI")
	if oldGui then
		oldGui:Destroy()
		print("🗑️ GUI anterior eliminada")
	end
	
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "TelekinesisGUI"
	screenGui.ResetOnSpawn = false
	screenGui.Parent = playerGui
	
	dragFrame = Instance.new("Frame")
	dragFrame.Name = "DragSelectionFrame"
	dragFrame.BackgroundColor3 = Color3.fromRGB(0, 200, 255)
	dragFrame.BackgroundTransparency = 0.7
	dragFrame.BorderColor3 = Color3.fromRGB(0, 255, 255)
	dragFrame.BorderSizePixel = 2
	dragFrame.Visible = false
	dragFrame.ZIndex = 10
	dragFrame.Parent = screenGui

	local mainFrame = Instance.new("Frame")
	mainFrame.Name = "MainPanel"
	mainFrame.Size = UDim2.new(0, 220, 0, 262)
	mainFrame.Position = UDim2.new(0.8, 0, 0.1, 0)
	mainFrame.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	mainFrame.BorderColor3 = Color3.fromRGB(0, 200, 100)
	mainFrame.BorderSizePixel = 2
	mainFrame.Parent = screenGui
	mainFrame.Active = true
	mainFrame.Draggable = true
	mainFrame.Visible = true

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Size = UDim2.new(1, -10, 0, 50)
	statusLabel.Position = UDim2.new(0, 5, 0, 5)
	statusLabel.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
	statusLabel.TextColor3 = Color3.fromRGB(100, 200, 255)
	statusLabel.TextSize = 9
	statusLabel.Font = Enum.Font.Gotham
	statusLabel.Text = "Objetos: 0\nModo: NORMAL\nEspaciado: " .. blockSpacing
	statusLabel.TextWrapped = true
	statusLabel.Parent = mainFrame

	local btnInfo = Instance.new("TextButton")
	btnInfo.Size = UDim2.new(1, -10, 0, 22)
	btnInfo.Position = UDim2.new(0, 5, 0, 60)
	btnInfo.BackgroundColor3 = Color3.fromRGB(100, 100, 100)
	btnInfo.TextColor3 = Color3.fromRGB(255, 255, 255)
	btnInfo.TextSize = 9
	btnInfo.Font = Enum.Font.GothamBold
	btnInfo.Text = "CTRL+L: Panel Control"
	btnInfo.Parent = mainFrame

	local btnToggle = Instance.new("TextButton")
	btnToggle.Size = UDim2.new(0.48, -3, 0, 22)
	btnToggle.Position = UDim2.new(0, 5, 0, 88)
	btnToggle.BackgroundColor3 = Color3.fromRGB(150, 50, 0)
	btnToggle.TextColor3 = Color3.fromRGB(255, 255, 255)
	btnToggle.TextSize = 8
	btnToggle.Font = Enum.Font.GothamBold
	btnToggle.Text = "T: Ocultar"
	btnToggle.Parent = mainFrame

	local btnClear = Instance.new("TextButton")
	btnClear.Size = UDim2.new(0.48, -3, 0, 22)
	btnClear.Position = UDim2.new(0.52, 3, 0, 88)
	btnClear.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
	btnClear.TextColor3 = Color3.fromRGB(255, 255, 255)
	btnClear.TextSize = 8
	btnClear.Font = Enum.Font.GothamBold
	btnClear.Text = "V: Limpiar"
	btnClear.Parent = mainFrame

	-- Label de espaciado
	local spacingLabel = Instance.new("TextLabel")
	spacingLabel.Size = UDim2.new(1, -10, 0, 14)
	spacingLabel.Position = UDim2.new(0, 5, 0, 117)
	spacingLabel.BackgroundTransparency = 1
	spacingLabel.Text = "Espaciado:"
	spacingLabel.TextColor3 = Color3.fromRGB(160, 200, 255)
	spacingLabel.TextSize = 8
	spacingLabel.Font = Enum.Font.GothamBold
	spacingLabel.TextXAlignment = Enum.TextXAlignment.Left
	spacingLabel.Parent = mainFrame

	-- TextBox para escribir el espaciado directamente
	local spacingBox = Instance.new("TextBox")
	spacingBox.Size = UDim2.new(0.6, -3, 0, 22)
	spacingBox.Position = UDim2.new(0, 5, 0, 133)
	spacingBox.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
	spacingBox.BorderColor3 = Color3.fromRGB(0, 200, 100)
	spacingBox.BorderSizePixel = 1
	spacingBox.Text = tostring(blockSpacing)
	spacingBox.PlaceholderText = "Ej: 8"
	spacingBox.TextColor3 = Color3.fromRGB(255, 255, 255)
	spacingBox.TextSize = 10
	spacingBox.Font = Enum.Font.Gotham
	spacingBox.ClearTextOnFocus = false
	spacingBox.Parent = mainFrame

	-- Aplicar al perder foco o presionar Enter
	spacingBox.FocusLost:Connect(function(enterPressed)
		local val = tonumber(spacingBox.Text)
		if val then
			blockSpacing = math.clamp(val, 1, 500)
			spacingBox.Text = tostring(blockSpacing)
		else
			spacingBox.Text = tostring(blockSpacing) -- restaurar valor válido
		end
	end)

	-- Botones +/- pequeños al lado del TextBox
	local btnSpacingUp = Instance.new("TextButton")
	btnSpacingUp.Size = UDim2.new(0.18, -2, 0, 22)
	btnSpacingUp.Position = UDim2.new(0.62, 2, 0, 133)
	btnSpacingUp.BackgroundColor3 = Color3.fromRGB(0, 150, 100)
	btnSpacingUp.TextColor3 = Color3.fromRGB(255, 255, 255)
	btnSpacingUp.TextSize = 10
	btnSpacingUp.Font = Enum.Font.GothamBold
	btnSpacingUp.Text = "+"
	btnSpacingUp.Parent = mainFrame

	local btnSpacingDown = Instance.new("TextButton")
	btnSpacingDown.Size = UDim2.new(0.18, -2, 0, 22)
	btnSpacingDown.Position = UDim2.new(0.82, 2, 0, 133)
	btnSpacingDown.BackgroundColor3 = Color3.fromRGB(150, 50, 0)
	btnSpacingDown.TextColor3 = Color3.fromRGB(255, 255, 255)
	btnSpacingDown.TextSize = 10
	btnSpacingDown.Font = Enum.Font.GothamBold
	btnSpacingDown.Text = "-"
	btnSpacingDown.Parent = mainFrame

	local drawFrame = Instance.new("Frame")
	drawFrame.Name = "DrawPanel"
	drawFrame.Size = UDim2.new(0, 465, 0, 490)
	drawFrame.Position = UDim2.new(0.5, -232, 0.5, -245)
	drawFrame.BackgroundColor3 = Color3.fromRGB(25, 25, 35)
	drawFrame.BorderColor3 = Color3.fromRGB(255, 100, 0)
	drawFrame.BorderSizePixel = 2
	drawFrame.Parent = screenGui
	drawFrame.Active = true
	drawFrame.Draggable = true
	drawFrame.Visible = false

	local drawTitle = Instance.new("TextLabel")
	drawTitle.Size = UDim2.new(1, 0, 0, 25)
	drawTitle.Position = UDim2.new(0, 0, 0, 0)
	drawTitle.BackgroundColor3 = Color3.fromRGB(255, 100, 0)
	drawTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
	drawTitle.TextSize = 12
	drawTitle.Font = Enum.Font.GothamBold
	drawTitle.Text = "🎨 DIBUJAR FORMA 15x15 (M para aplicar)"
	drawTitle.Parent = drawFrame

	local gridContainer = Instance.new("Frame")
	gridContainer.Size = UDim2.new(1, -10, 1, -60)
	gridContainer.Position = UDim2.new(0, 5, 0, 30)
	gridContainer.BackgroundColor3 = Color3.fromRGB(15, 15, 25)
	gridContainer.BorderSizePixel = 0
	gridContainer.Parent = drawFrame

	local cellWidth = 30
	local cellHeight = 28
	local gridButtons = {}

	for row = 1, gridRows do
		gridButtons[row] = {}
		for col = 1, gridCols do
			local btn = Instance.new("TextButton")
			btn.Size = UDim2.new(0, cellWidth - 2, 0, cellHeight - 2)
			btn.Position = UDim2.new(0, (col - 1) * cellWidth + 1, 0, (row - 1) * cellHeight + 1)
			btn.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
			btn.BorderSizePixel = 1
			btn.BorderColor3 = Color3.fromRGB(60, 60, 70)
			btn.Text = ""
			btn.Parent = gridContainer

			gridButtons[row][col] = btn

			btn.MouseButton1Click:Connect(function()
				drawGrid[row][col] = not drawGrid[row][col]
				if drawGrid[row][col] then
					btn.BackgroundColor3 = Color3.fromRGB(0, 255, 100)
				else
					btn.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
				end
			end)
		end
	end

	local btnClearGrid = Instance.new("TextButton")
	btnClearGrid.Size = UDim2.new(0.48, -3, 0, 20)
	btnClearGrid.Position = UDim2.new(0, 5, 1, -25)
	btnClearGrid.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
	btnClearGrid.TextColor3 = Color3.fromRGB(255, 255, 255)
	btnClearGrid.TextSize = 9
	btnClearGrid.Font = Enum.Font.GothamBold
	btnClearGrid.Text = "Limpiar Grid"
	btnClearGrid.Parent = drawFrame

	btnClearGrid.MouseButton1Click:Connect(function()
		for row = 1, gridRows do
			for col = 1, gridCols do
				drawGrid[row][col] = false
				gridButtons[row][col].BackgroundColor3 = Color3.fromRGB(40, 40, 50)
			end
		end
		print("🗑️ Grid de dibujo limpiado")
	end)

	local btnToggleDraw = Instance.new("TextButton")
	btnToggleDraw.Size = UDim2.new(0.48, -3, 0, 20)
	btnToggleDraw.Position = UDim2.new(0.52, 3, 1, -25)
	btnToggleDraw.BackgroundColor3 = Color3.fromRGB(100, 100, 255)
	btnToggleDraw.TextColor3 = Color3.fromRGB(255, 255, 255)
	btnToggleDraw.TextSize = 9
	btnToggleDraw.Font = Enum.Font.GothamBold
	btnToggleDraw.Text = "Ocultar Panel"
	btnToggleDraw.Parent = drawFrame

	btnToggleDraw.MouseButton1Click:Connect(function()
		drawFrame.Visible = not drawFrame.Visible
	end)

	local btnToggleMain = Instance.new("TextButton")
	btnToggleMain.Size = UDim2.new(1, -10, 0, 22)
	btnToggleMain.Position = UDim2.new(0, 5, 0, 161)
	btnToggleMain.BackgroundColor3 = Color3.fromRGB(100, 100, 150)
	btnToggleMain.TextColor3 = Color3.fromRGB(255, 255, 255)
	btnToggleMain.TextSize = 8
	btnToggleMain.Font = Enum.Font.GothamBold
	btnToggleMain.Text = "O: Mostrar/Ocultar Grid"
	btnToggleMain.Parent = mainFrame

	btnToggleMain.MouseButton1Click:Connect(function()
		drawFrame.Visible = not drawFrame.Visible
	end)

	-- Botón único que abre el panel de rotación
	local btnRotPanel = Instance.new("TextButton")
	btnRotPanel.Size = UDim2.new(1, -10, 0, 22)
	btnRotPanel.Position = UDim2.new(0, 5, 0, 190)
	btnRotPanel.BackgroundColor3 = Color3.fromRGB(160, 60, 180)
	btnRotPanel.TextColor3 = Color3.fromRGB(255, 255, 255)
	btnRotPanel.TextSize = 8
	btnRotPanel.Font = Enum.Font.GothamBold
	btnRotPanel.Text = "⟳ Rotación"
	btnRotPanel.Parent = mainFrame

	-- Botón único que abre el panel de mover
	-- Modo Mover: activado con X+Click (sin botón en panel principal)

	-- Placeholder para btnGizmo (referenciado en funciones gizmo más abajo)
	local btnGizmo = Instance.new("TextButton")
	btnGizmo.Visible = false
	btnGizmo.Parent = screenGui

	-- ── GIZMO ────────────────────────────────────────────────────────────────
	-- Tabla para guardar las orientaciones originales pre-alineación
	local preAlignCFrames = {}
	-- Tabla de SelectionBoxes de preview (se vuelven amarillas durante el drag)
	local previewBoxes = {}

	local function hideGizmo()
		gizmoActive = false
		if arcHandles then arcHandles:Destroy(); arcHandles = nil end
		if gizmoRefPart then gizmoRefPart:Destroy(); gizmoRefPart = nil end
		-- Limpiar preview boxes extra
		for _, b in pairs(previewBoxes) do pcall(function() b:Destroy() end) end
		previewBoxes = {}
		preAlignCFrames = {}
		btnGizmo.BackgroundColor3 = Color3.fromRGB(180, 60, 0)
		btnGizmo.Text = "⟳ Gizmo Rotacion: OFF"
	end

	-- Alinea todos los objetos seleccionados al mundo (rotation = identidad)
	-- preservando solo su posición, y guarda el CFrame original para poder revertir
	local function alignObjectsToWorld()
		preAlignCFrames = {}
		for i, obj in pairs(selectedObjects) do
			if obj and obj.Parent then
				preAlignCFrames[i] = obj.CFrame  -- guardar original
				local bg = obj:FindFirstChild("StabilizeGyro_" .. i)
				if bg then
					-- Resetear el gyro a identidad manteniendo la posición
					bg.CFrame = CFrame.new(obj.Position)
				end
			end
		end
	end

	local function showGizmo()
		if #selectedObjects == 0 then
			print("⟳ Seleccioná objetos antes de activar el Gizmo")
			return
		end

		-- PASO 1: Alinear objetos al mundo para que los ejes sean consistentes
		alignObjectsToWorld()

		if gizmoRefPart then gizmoRefPart:Destroy() end
		gizmoRefPart = Instance.new("Part")
		gizmoRefPart.Name = "GizmoRef"
		gizmoRefPart.Size = Vector3.new(1, 1, 1)
		gizmoRefPart.Anchored = true
		gizmoRefPart.CanCollide = false
		gizmoRefPart.Transparency = 1
		gizmoRefPart.Parent = workspace

		local center = Vector3.new(0, 0, 0)
		for _, obj in pairs(selectedObjects) do
			center = center + obj.Position
		end
		center = center / #selectedObjects
		-- El gizmoRefPart también alineado al mundo
		gizmoRefPart.CFrame = CFrame.new(center)

		if arcHandles then arcHandles:Destroy() end
		arcHandles = Instance.new("ArcHandles")
		arcHandles.Axes = Axes.new(Enum.Axis.X, Enum.Axis.Y, Enum.Axis.Z)
		arcHandles.Adornee = gizmoRefPart
		arcHandles.Parent = playerGui

		-- Estado de la rotación de preview en curso
		local isDraggingGizmo = false
		local accumulated = 0
		local prevAngle = 0
		-- CFrame de preview acumulado por eje durante el drag actual
		local previewRotCF = CFrame.new()
		local activeAxis = nil

		-- Mostrar cajas amarillas de preview al inicio del drag
		local function startPreview(axis)
			isDraggingGizmo = true
			activeAxis = axis
			prevAngle = 0
			accumulated = 0
			previewRotCF = CFrame.new()
			-- Crear/reutilizar SelectionBoxes amarillas
			for _, b in pairs(previewBoxes) do pcall(function() b:Destroy() end) end
			previewBoxes = {}
			for _, obj in pairs(selectedObjects) do
				if obj and obj.Parent then
					local box = Instance.new("SelectionBox")
					box.Adornee = obj
					box.Color3 = Color3.fromRGB(255, 220, 0)   -- amarillo = preview
					box.LineThickness = 0.2
					box.SurfaceTransparency = 0.7
					box.SurfaceColor3 = Color3.fromRGB(255, 220, 0)
					box.Parent = obj
					table.insert(previewBoxes, box)
				end
			end
		end

		-- Aplicar la rotación definitiva cuando se suelta
		local function commitRotation()
			if not isDraggingGizmo then return end
			isDraggingGizmo = false
			-- Limpiar preview boxes
			for _, b in pairs(previewBoxes) do pcall(function() b:Destroy() end) end
			previewBoxes = {}
			-- La rotación acumulada ya fue aplicada en los gyros step a step
			-- Solo restablecer colores de selection box
			for _, obj in pairs(selectedObjects) do
				if obj and obj.Parent then
					local box = obj:FindFirstChildOfClass("SelectionBox")
					if box then
						box.Color3 = Color3.fromRGB(0, 255, 100)
					end
				end
			end
		end

		arcHandles.MouseButton1Down:Connect(function(axis)
			startPreview(axis)
		end)

		arcHandles.MouseDrag:Connect(function(axis, relativeAngle, _deltaRadius)
			local delta = relativeAngle - prevAngle
			prevAngle = relativeAngle
			accumulated = accumulated + math.deg(delta)

			-- Snap: solo rotar al acumular suficiente ángulo
			local snapDeg = rotSnap
			if math.abs(accumulated) < snapDeg then return end

			local steps = math.floor(math.abs(accumulated) / snapDeg)
			local sign  = accumulated >= 0 and 1 or -1
			local applyRad = math.rad(steps * snapDeg * sign)
			accumulated = accumulated - (steps * snapDeg * sign)

			-- Eje en espacio MUNDO (no local al objeto) para que sea consistente
			-- X (rojo)  = pitch (inclinar adelante/atrás)
			-- Y (verde) = yaw   (girar izquierda/derecha)
			-- Z (azul)  = roll  (ladear)
			local worldAxis
			if axis == Enum.Axis.X then
				worldAxis = Vector3.new(1, 0, 0)
			elseif axis == Enum.Axis.Y then
				worldAxis = Vector3.new(0, 1, 0)
			else
				worldAxis = Vector3.new(0, 0, 1)
			end

			-- Construir CFrame de rotación sobre el eje mundo
			local rotCF = CFrame.fromAxisAngle(worldAxis, applyRad)

			for i, obj in pairs(selectedObjects) do
				if obj and obj.Parent then
					local bg = obj:FindFirstChild("StabilizeGyro_" .. i)
					if bg then
						-- Rotar en espacio mundo: rotCF * orientación_actual (sin mover posición)
						local pos = bg.CFrame.Position
						local _, _, _, r00, r01, r02,
							r10, r11, r12,
							r20, r21, r22 = bg.CFrame:GetComponents()
						local orientOnly = CFrame.new(0,0,0, r00,r01,r02, r10,r11,r12, r20,r21,r22)
						bg.CFrame = CFrame.new(pos) * (rotCF * orientOnly)
					end
				end
			end
		end)

		arcHandles.MouseButton1Up:Connect(function()
			commitRotation()
		end)

		gizmoActive = true
		btnGizmo.BackgroundColor3 = Color3.fromRGB(255, 120, 0)
		btnGizmo.Text = "⟳ Gizmo Rotacion: ON"
		print("⟳ GIZMO activado — objetos alineados al mundo — snap: " .. rotSnap .. "°")
	end


	btnGizmo.MouseButton1Click:Connect(function()
		if gizmoActive then hideGizmo() else showGizmo() end
	end)
	-- ─────────────────────────────────────────────────────────────────────────

	-- ══ PANEL ROTACIÓN ═══════════════════════════════════════════════════════
	local rotPanel = Instance.new("Frame")
	rotPanel.Name = "RotPanel"
	rotPanel.Size = UDim2.new(0, 240, 0, 330)
	rotPanel.Position = UDim2.new(0.6, -120, 0.15, 0)
	rotPanel.BackgroundColor3 = Color3.fromRGB(25, 15, 40)
	rotPanel.BorderColor3 = Color3.fromRGB(180, 60, 220)
	rotPanel.BorderSizePixel = 2
	rotPanel.Active = true
	rotPanel.Draggable = true
	rotPanel.Visible = false
	rotPanel.ZIndex = 8
	rotPanel.Parent = screenGui

	local rotTitle = Instance.new("TextLabel")
	rotTitle.Size = UDim2.new(1, 0, 0, 28)
	rotTitle.BackgroundColor3 = Color3.fromRGB(160, 40, 200)
	rotTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
	rotTitle.TextSize = 12
	rotTitle.Font = Enum.Font.GothamBold
	rotTitle.Text = "⟳ ROTACIÓN"
	rotTitle.ZIndex = 9
	rotTitle.Parent = rotPanel

	-- Snap input
	local rSnapLbl = Instance.new("TextLabel")
	rSnapLbl.Size = UDim2.new(1, -10, 0, 14)
	rSnapLbl.Position = UDim2.new(0, 5, 0, 34)
	rSnapLbl.BackgroundTransparency = 1
	rSnapLbl.Text = "Snap (grados por paso):"
	rSnapLbl.TextColor3 = Color3.fromRGB(200, 160, 255)
	rSnapLbl.TextSize = 9
	rSnapLbl.Font = Enum.Font.GothamBold
	rSnapLbl.TextXAlignment = Enum.TextXAlignment.Left
	rSnapLbl.ZIndex = 9
	rSnapLbl.Parent = rotPanel

	local rSnapBox = Instance.new("TextBox")
	rSnapBox.Size = UDim2.new(0.55, -3, 0, 22)
	rSnapBox.Position = UDim2.new(0, 5, 0, 50)
	rSnapBox.BackgroundColor3 = Color3.fromRGB(20, 10, 35)
	rSnapBox.BorderColor3 = Color3.fromRGB(180, 60, 220)
	rSnapBox.Text = tostring(rotSnap)
	rSnapBox.TextColor3 = Color3.fromRGB(255, 255, 255)
	rSnapBox.TextSize = 11
	rSnapBox.Font = Enum.Font.Gotham
	rSnapBox.ClearTextOnFocus = false
	rSnapBox.ZIndex = 9
	rSnapBox.Parent = rotPanel

	local rSnapUnit = Instance.new("TextLabel")
	rSnapUnit.Size = UDim2.new(0.42, -3, 0, 22)
	rSnapUnit.Position = UDim2.new(0.58, 3, 0, 50)
	rSnapUnit.BackgroundTransparency = 1
	rSnapUnit.Text = "° / paso"
	rSnapUnit.TextColor3 = Color3.fromRGB(180, 140, 220)
	rSnapUnit.TextSize = 9
	rSnapUnit.Font = Enum.Font.Gotham
	rSnapUnit.ZIndex = 9
	rSnapUnit.Parent = rotPanel

	rSnapBox.FocusLost:Connect(function()
		local val = tonumber(rSnapBox.Text)
		if val and val > 0 then
			rotSnap = math.clamp(val, 1, 360)
			rSnapBox.Text = tostring(rotSnap)
		else
			rSnapBox.Text = tostring(rotSnap)
		end
	end)

	-- Gizmo toggle dentro del panel
	local rBtnGizmo = Instance.new("TextButton")
	rBtnGizmo.Size = UDim2.new(1, -10, 0, 26)
	rBtnGizmo.Position = UDim2.new(0, 5, 0, 78)
	rBtnGizmo.BackgroundColor3 = Color3.fromRGB(130, 40, 160)
	rBtnGizmo.TextColor3 = Color3.fromRGB(255, 255, 255)
	rBtnGizmo.TextSize = 10
	rBtnGizmo.Font = Enum.Font.GothamBold
	rBtnGizmo.Text = "⟳ Gizmo (ArcHandles): OFF"
	rBtnGizmo.ZIndex = 9
	rBtnGizmo.Parent = rotPanel

	rBtnGizmo.MouseButton1Click:Connect(function()
		if gizmoActive then
			hideGizmo()
			rBtnGizmo.BackgroundColor3 = Color3.fromRGB(130, 40, 160)
			rBtnGizmo.Text = "⟳ Gizmo (ArcHandles): OFF"
		else
			showGizmo()
			rBtnGizmo.BackgroundColor3 = Color3.fromRGB(220, 80, 255)
			rBtnGizmo.Text = "⟳ Gizmo (ArcHandles): ON"
		end
	end)

	-- Separador
	local rSep = Instance.new("TextLabel")
	rSep.Size = UDim2.new(1, -10, 0, 14)
	rSep.Position = UDim2.new(0, 5, 0, 110)
	rSep.BackgroundTransparency = 1
	rSep.Text = "── Snap rápido ──"
	rSep.TextColor3 = Color3.fromRGB(160, 100, 200)
	rSep.TextSize = 9
	rSep.Font = Enum.Font.GothamBold
	rSep.ZIndex = 9
	rSep.Parent = rotPanel

	-- Helper: rotar todos los objetos seleccionados en un eje dado
	local function snapRotateAll(axis, sign)
		local rad = math.rad(rotSnap * sign)
		local worldAxis = axis == "X" and Vector3.new(1,0,0)
			or axis == "Y" and Vector3.new(0,1,0)
			or Vector3.new(0,0,1)
		local rotCF = CFrame.fromAxisAngle(worldAxis, rad)
		for i, obj in ipairs(selectedObjects) do
			if obj and obj.Parent then
				local bg = obj:FindFirstChild("StabilizeGyro_" .. i)
				if bg then
					local pos = bg.CFrame.Position
					local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = bg.CFrame:GetComponents()
					local orientOnly = CFrame.new(0,0,0, r00,r01,r02, r10,r11,r12, r20,r21,r22)
					bg.CFrame = CFrame.new(pos) * (rotCF * orientOnly)
				else
					obj.CFrame = CFrame.new(obj.Position) * rotCF * CFrame.new(0,0,0, obj.CFrame:GetComponents())
				end
			end
		end
	end

	-- 6 botones de snap rápido
	local snapAxes = {
		{"+X", "X",  1}, {"-X", "X", -1},
		{"+Y", "Y",  1}, {"-Y", "Y", -1},
		{"+Z", "Z",  1}, {"-Z", "Z", -1},
	}
	local snapColors = {
		Color3.fromRGB(200,60,60),  Color3.fromRGB(160,40,40),
		Color3.fromRGB(60,180,60),  Color3.fromRGB(40,130,40),
		Color3.fromRGB(60,100,220), Color3.fromRGB(40,70,180),
	}
	for idx, info in ipairs(snapAxes) do
		local col = (idx - 1) % 2
		local row = math.floor((idx - 1) / 2)
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(0.47, -3, 0, 26)
		btn.Position = UDim2.new(col == 0 and 0 or 0.52, col == 0 and 5 or 3, 0, 128 + row * 30)
		btn.BackgroundColor3 = snapColors[idx]
		btn.TextColor3 = Color3.fromRGB(255,255,255)
		btn.TextSize = 11
		btn.Font = Enum.Font.GothamBold
		btn.Text = info[1]
		btn.ZIndex = 9
		btn.Parent = rotPanel
		local axisName, axisSign = info[2], info[3]
		btn.MouseButton1Click:Connect(function()
			snapRotateAll(axisName, axisSign)
		end)
	end

	local rClose = Instance.new("TextButton")
	rClose.Size = UDim2.new(1, -10, 0, 22)
	rClose.Position = UDim2.new(0, 5, 1, -27)
	rClose.BackgroundColor3 = Color3.fromRGB(160, 30, 30)
	rClose.TextColor3 = Color3.fromRGB(255,255,255)
	rClose.TextSize = 9
	rClose.Font = Enum.Font.GothamBold
	rClose.Text = "Cerrar"
	rClose.ZIndex = 9
	rClose.Parent = rotPanel
	rClose.MouseButton1Click:Connect(function() rotPanel.Visible = false end)

	btnRotPanel.MouseButton1Click:Connect(function()
		rotPanel.Visible = not rotPanel.Visible
		-- movePanel removed
	end)
	-- ═════════════════════════════════════════════════════════════════════════

	-- ══ PANEL MOVER ══════════════════════════════════════════════════════════
	local moveMode    = false
	local moveHandles = nil
	local moveAdornee = nil
	local moveDragStartDists = {}
	local moveDragStartBPs   = {}

	-- Panel de mover ELIMINADO — controles ahora son solo teclas:
	--   X+Click  → activar modo mover en el objeto clickeado
	--   K        → toggle colisión en seleccionados (también en modo mover)
	--   U        → anclar / desanclar todos los seleccionados
	--   V        → quitar último objeto del modo mover
	--   Arrastrar flechas → mover

	-- Estado de colisión y anclaje para los atajos de teclado
	local mCollideState = true  -- true = con colisión
	local mAnchorState  = false -- false = desanclado

	-- Lógica de Handles (flechas de movimiento)
	local _moveObjects     = {}
	local _moveBPs         = {}
	local _moveBGs         = {}
	local _moveTargetPos   = {}
	local _moveTargetCF    = {}
	local _moveIsRotate    = false
	local _moveActiveInst  = {}
	local _masterHBConn    = nil

	-- Fix: destruir correctamente los connection wrappers {Destroy = fn}
	local function _destroyCurrentHandles()
		for _, inst in ipairs(_moveActiveInst) do
			if typeof(inst) == "Instance" then
				pcall(function() inst:Destroy() end)
			elseif type(inst) == "table" and type(inst.Destroy) == "function" then
				pcall(inst.Destroy)
			end
		end
		_moveActiveInst = {}
	end

	-- Construye Handles de MOVIMIENTO por objeto (original v7)
	local function _buildMoveHandles()
		_destroyCurrentHandles()
		_moveIsRotate = false
		for _, obj in ipairs(_moveObjects) do
			if not (obj and obj.Parent) then continue end
			local adornee = Instance.new("Part")
			adornee.Name = "MoveAdornee"
			adornee.Size = Vector3.new(1,1,1)
			adornee.Anchored = true
			adornee.CanCollide = false
			adornee.Transparency = 1
			adornee.CFrame = CFrame.new(_moveTargetPos[obj] or obj.Position)
			adornee.Parent = workspace
			table.insert(_moveActiveInst, adornee)

			local handles = Instance.new("Handles")
			handles.Adornee = adornee
			handles.Style = Enum.HandlesStyle.Movement
			handles.Color3 = Color3.fromRGB(0, 200, 255)
			handles.Parent = screenGui
			table.insert(_moveActiveInst, handles)

			local dragging = false
			local initAdorneeCF = adornee.CFrame
			local initObjPos    = _moveTargetPos[obj] or obj.Position

			local trackConn = RunService.Heartbeat:Connect(function()
				if not dragging and obj and obj.Parent then
					adornee.CFrame = CFrame.new(_moveTargetPos[obj] or obj.Position)
				end
			end)
			table.insert(_moveActiveInst, {Destroy = function() trackConn:Disconnect() end})

			handles.MouseButton1Down:Connect(function()
				dragging = true
				_G.moveDragging = true
				initAdorneeCF = adornee.CFrame
				initObjPos    = _moveTargetPos[obj] or obj.Position
			end)
			handles.MouseDrag:Connect(function(face, distance)
				if not dragging then return end
				local offset = Vector3.fromNormalId(face) * distance
				adornee.CFrame = initAdorneeCF * CFrame.new(offset)
				local newPos = initObjPos + offset
				_moveTargetPos[obj] = newPos
				local cf = _moveTargetCF[obj]
				local rx, ry, rz = cf:ToEulerAnglesXYZ()
				_moveTargetCF[obj] = CFrame.new(newPos) * CFrame.Angles(rx, ry, rz)
			end)
			handles.MouseButton1Up:Connect(function()
				dragging = false
				_G.moveDragging = false
			end)
		end
		if moveHandles then moveHandles:Destroy() end
		moveHandles = _moveActiveInst[2]
		print("⬆ Modo: MOVER")
	end

	-- Construye ArcHandles de ROTACIÓN por objeto (original v7)
	local function _buildRotateHandles()
		_destroyCurrentHandles()
		_moveIsRotate = true
		for _, obj in ipairs(_moveObjects) do
			if not (obj and obj.Parent) then continue end
			local arc = Instance.new("ArcHandles")
			arc.Adornee = obj
			arc.Axes = Axes.new(Enum.Axis.X, Enum.Axis.Y, Enum.Axis.Z)
			arc.Color3 = Color3.fromRGB(255, 180, 0)
			arc.Parent = screenGui
			table.insert(_moveActiveInst, arc)
			local initCF = obj.CFrame
			arc.MouseButton1Down:Connect(function()
				initCF = obj.CFrame
			end)
			arc.MouseDrag:Connect(function(axis, relAngle, _delta)
				local rot
				if axis == Enum.Axis.X then rot = CFrame.Angles(relAngle, 0, 0)
				elseif axis == Enum.Axis.Y then rot = CFrame.Angles(0, relAngle, 0)
				else rot = CFrame.Angles(0, 0, relAngle) end
				local newCF = CFrame.new(initCF.Position) * rot * CFrame.Angles(
					select(1, initCF:ToEulerAnglesXYZ()),
					select(2, initCF:ToEulerAnglesXYZ()),
					select(3, initCF:ToEulerAnglesXYZ())
				)
				_moveTargetCF[obj] = newCF
				local bg = _moveBGs[obj]
				if bg and bg.Parent then bg.CFrame = newCF end
			end)
		end
		print("⟳ Modo: ROTAR (C para volver a mover)")
	end

	local function activateMoveHandles(externalObjects)
		local source = externalObjects or selectedObjects
		if #source == 0 then
			print("⬆ Seleccioná objetos antes de activar el modo mover")
			return
		end

		if _G.moveModeCleanup then _G.moveModeCleanup(); _G.moveModeCleanup = nil end

		-- Snapshot ANTES de cualquier limpieza (fix multiselect)
		_moveObjects = {}
		for _, obj in ipairs(source) do
			if obj and obj.Parent then table.insert(_moveObjects, obj) end
		end

		for _, obj in ipairs(_moveObjects) do
			for _, child in ipairs(obj:GetChildren()) do
				if child.Name:match("^FloatBP_") or child.Name:match("^StabilizeGyro_") then child:Destroy() end
			end
			obj.CFrame = CFrame.new(obj.Position)
			obj.Velocity = Vector3.new(0,0,0)
			obj.RotVelocity = Vector3.new(0,0,0)
		end
		selectedObjects = {}; selectedSet = {}; objectSlots = {}

		for _, obj in ipairs(_moveObjects) do
			local box = obj:FindFirstChildOfClass("SelectionBox")
			if box then
				box.Color3 = Color3.fromRGB(0,180,255)
				box.SurfaceColor3 = Color3.fromRGB(0,180,255)
				box.SurfaceTransparency = 0.7
			else
				local b = Instance.new("SelectionBox")
				b.Adornee = obj; b.Color3 = Color3.fromRGB(0,180,255)
				b.LineThickness = 0.15; b.SurfaceTransparency = 0.7
				b.SurfaceColor3 = Color3.fromRGB(0,180,255); b.Parent = obj
			end
		end

		-- Noclip: objetos en mover no colisionan con otros objetos (Default)
		-- pero SÍ colisionan con el jugador local (grupo "PlayerClip")
		local PhysicsService = game:GetService("PhysicsService")
		pcall(function()
			-- Registrar grupos si no existen
			if not PhysicsService:IsCollisionGroupRegistered("MoveNoclip") then
				PhysicsService:RegisterCollisionGroup("MoveNoclip")
			end
			if not PhysicsService:IsCollisionGroupRegistered("PlayerClip") then
				PhysicsService:RegisterCollisionGroup("PlayerClip")
			end
			-- MoveNoclip no colisiona con Default (otros objetos del mapa/jugadores ajenos)
			PhysicsService:CollisionGroupSetCollidable("MoveNoclip", "Default", false)
			-- MoveNoclip SÍ colisiona consigo mismo y con el jugador local
			PhysicsService:CollisionGroupSetCollidable("MoveNoclip", "MoveNoclip", true)
			PhysicsService:CollisionGroupSetCollidable("MoveNoclip", "PlayerClip", true)
			-- PlayerClip sí colisiona con Default también (normal)
			PhysicsService:CollisionGroupSetCollidable("PlayerClip", "Default", true)
			-- Poner todas las partes del Character local en "PlayerClip"
			for _, part in ipairs(Character:GetDescendants()) do
				if part:IsA("BasePart") then
					pcall(function() part.CollisionGroup = "PlayerClip" end)
				end
			end
		end)

		_moveBPs = {}; _moveBGs = {}; _moveTargetPos = {}; _moveTargetCF = {}

		for _, obj in ipairs(_moveObjects) do
			for _, child in ipairs(obj:GetChildren()) do
				if child:IsA("BodyPosition") or child:IsA("BodyGyro")
					or child:IsA("BodyVelocity") or child:IsA("BodyAngularVelocity") then
					child:Destroy()
				end
			end
			obj.Velocity = Vector3.new(0,0,0)
			obj.RotVelocity = Vector3.new(0,0,0)

			pcall(function() obj.CollisionGroup = "MoveNoclip" end)

			local bp = Instance.new("BodyPosition")
			bp.Name = "MoveModeBP"
			bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
			bp.P = 2e9; bp.D = 2e5
			bp.Position = obj.Position
			bp.Parent = obj
			_moveBPs[obj] = bp
			_moveTargetPos[obj] = obj.Position

			local bg = Instance.new("BodyGyro")
			bg.Name = "MoveModeGyro"
			bg.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
			bg.P = 2e9; bg.D = 2e5
			bg.CFrame = obj.CFrame
			bg.Parent = obj
			_moveBGs[obj] = bg
			_moveTargetCF[obj] = obj.CFrame
		end

		if _masterHBConn then _masterHBConn:Disconnect() end
		local _tick = 0
		_masterHBConn = RunService.RenderStepped:Connect(function(dt)
			_tick = _tick + dt
			local jitter = math.sin(_tick * 3) * 0.00005
			for _, obj in ipairs(_moveObjects) do
				if obj and obj.Parent then
					local bp = _moveBPs[obj]
					if bp and bp.Parent then
						local base = _moveTargetPos[obj]
						bp.Position = Vector3.new(base.X, base.Y + jitter, base.Z)
					end
					local bg = _moveBGs[obj]
					if bg and bg.Parent then
						local dist = (obj.Position - HRP.Position).Magnitude
						if dist < 150 or _G.moveDragging then
							bg.CFrame = _moveTargetCF[obj]
						end
					end
				end
			end
		end)

		if moveHandles then moveHandles:Destroy(); moveHandles = nil end
		if moveAdornee then moveAdornee:Destroy(); moveAdornee = nil end

		_buildMoveHandles()

		moveMode = true
		_G.moveMode         = true
		_G.moveObjectsRef   = _moveObjects
		_G.moveBuildMove    = _buildMoveHandles
		_G.moveBuildRotate  = _buildRotateHandles
		_G.moveIsRotate     = function() return _moveIsRotate end
		print("⬆ MODO MOVER activado — " .. #_moveObjects .. " objeto(s) — K=colisión U=anclar")

		local function cleanupMoveMode()
			_destroyCurrentHandles()
			if _masterHBConn then _masterHBConn:Disconnect(); _masterHBConn = nil end
			for _, obj in ipairs(_moveObjects) do
				if obj and obj.Parent then
					local box = obj:FindFirstChildOfClass("SelectionBox")
					if box then box:Destroy() end
					local bp = obj:FindFirstChild("MoveModeBP")
					if bp then bp:Destroy() end
					local bg = obj:FindFirstChild("MoveModeGyro")
					if bg then bg:Destroy() end
					pcall(function() obj.CollisionGroup = "Default" end)
				end
			end
			-- Restaurar Character al grupo Default
			pcall(function()
				for _, part in ipairs(Character:GetDescendants()) do
					if part:IsA("BasePart") then
						pcall(function() part.CollisionGroup = "Default" end)
					end
				end
			end)
			_moveObjects = {}; _moveBPs = {}; _moveBGs = {}
			_moveTargetPos = {}; _moveTargetCF = {}
			_moveIsRotate = false; moveHandles = nil; moveAdornee = nil
		end
		_G.moveModeCleanup = cleanupMoveMode
	end

	local function deactivateMoveHandles()
		if _G.moveModeCleanup then _G.moveModeCleanup(); _G.moveModeCleanup = nil end
		moveHandles = nil; moveAdornee = nil
		moveMode = false; _G.moveMode = false
		print("⬆ MODO MOVER desactivado")
	end

	_G.activateMoveHandles   = activateMoveHandles
	_G.deactivateMoveHandles = deactivateMoveHandles

	RunService.Heartbeat:Connect(function()
		if moveMode and moveAdornee and moveAdornee.Parent and #selectedObjects > 0 then
		end
	end)

	local origDeselectAll = deselectAll
	function deselectAll()
		origDeselectAll()
		if moveMode then deactivateMoveHandles() end
		mAnchorState  = false
		mCollideState = true
	end

	-- K y U en modo mover son gestionados en el InputBegan global (ver abajo)
	-- ═════════════════════════════════════════════════════════════════════════


	-- ── BOTÓN CONFIGURACIÓN Z ────────────────────────────────────────────────
	-- mainFrame ya fue redimensionado arriba a 350
	-- mainFrame.Size = UDim2.new(0, 220, 0, 296)  ← reemplazado

	local btnZConfig = Instance.new("TextButton")
	btnZConfig.Size = UDim2.new(1, -10, 0, 22)
	btnZConfig.Position = UDim2.new(0, 5, 0, 243)
	btnZConfig.BackgroundColor3 = Color3.fromRGB(30, 80, 180)
	btnZConfig.TextColor3 = Color3.fromRGB(255, 255, 255)
	btnZConfig.TextSize = 8
	btnZConfig.Font = Enum.Font.GothamBold
	btnZConfig.Text = "⬆ Config Z (Altura / Velocidad)"
	btnZConfig.Parent = mainFrame

	-- GUI flotante de config Z
	local zPanel = Instance.new("Frame")
	zPanel.Name = "ZConfigPanel"
	zPanel.Size = UDim2.new(0, 230, 0, 220)
	zPanel.Position = UDim2.new(0.8, -115, 0.35, 0)
	zPanel.BackgroundColor3 = Color3.fromRGB(20, 25, 50)
	zPanel.BorderColor3 = Color3.fromRGB(60, 120, 255)
	zPanel.BorderSizePixel = 2
	zPanel.Active = true
	zPanel.Draggable = true
	zPanel.Visible = false
	zPanel.ZIndex = 5
	zPanel.Parent = screenGui

	local zTitle = Instance.new("TextLabel")
	zTitle.Size = UDim2.new(1, 0, 0, 28)
	zTitle.BackgroundColor3 = Color3.fromRGB(30, 80, 200)
	zTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
	zTitle.TextSize = 11
	zTitle.Font = Enum.Font.GothamBold
	zTitle.Text = "⬆ Configuración Z"
	zTitle.ZIndex = 6
	zTitle.Parent = zPanel

	-- Helper para crear una fila label + textbox dentro del zPanel
	local function makeZRow(labelText, yPos, defaultVal, onConfirm)
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -10, 0, 16)
		lbl.Position = UDim2.new(0, 5, 0, yPos)
		lbl.BackgroundTransparency = 1
		lbl.Text = labelText
		lbl.TextColor3 = Color3.fromRGB(160, 210, 255)
		lbl.TextSize = 9
		lbl.Font = Enum.Font.GothamBold
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.ZIndex = 6
		lbl.Parent = zPanel

		local box = Instance.new("TextBox")
		box.Size = UDim2.new(0.62, -3, 0, 24)
		box.Position = UDim2.new(0, 5, 0, yPos + 17)
		box.BackgroundColor3 = Color3.fromRGB(15, 15, 30)
		box.BorderColor3 = Color3.fromRGB(60, 120, 255)
		box.BorderSizePixel = 1
		box.Text = tostring(defaultVal)
		box.TextColor3 = Color3.fromRGB(255, 255, 255)
		box.TextSize = 11
		box.Font = Enum.Font.Gotham
		box.ClearTextOnFocus = false
		box.ZIndex = 6
		box.Parent = zPanel

		local applyBtn = Instance.new("TextButton")
		applyBtn.Size = UDim2.new(0.35, -2, 0, 24)
		applyBtn.Position = UDim2.new(0.65, 3, 0, yPos + 17)
		applyBtn.BackgroundColor3 = Color3.fromRGB(0, 140, 60)
		applyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		applyBtn.TextSize = 9
		applyBtn.Font = Enum.Font.GothamBold
		applyBtn.Text = "Aplicar"
		applyBtn.ZIndex = 6
		applyBtn.Parent = zPanel

		local function tryApply()
			local val = tonumber(box.Text)
			if val then
				onConfirm(val)
				box.BackgroundColor3 = Color3.fromRGB(0, 50, 20)
				task.delay(0.5, function() box.BackgroundColor3 = Color3.fromRGB(15, 15, 30) end)
			else
				box.BackgroundColor3 = Color3.fromRGB(80, 0, 0)
				task.delay(0.5, function() box.BackgroundColor3 = Color3.fromRGB(15, 15, 30) end)
			end
		end

		box.FocusLost:Connect(function(enter) if enter then tryApply() end end)
		applyBtn.MouseButton1Click:Connect(tryApply)
		return box
	end

	makeZRow("Altura sobre jugador (studs):", 32, zConfig.heightOffset, function(v)
		zConfig.heightOffset = math.clamp(v, -50, 200)
		print("⬆ Z altura → " .. zConfig.heightOffset)
	end)
	makeZRow("Velocidad / Rigidez (P):", 84, zConfig.bpP, function(v)
		zConfig.bpP = math.clamp(v, 100, 100000)
		-- Actualizar todos los BodyPositions activos
		for _, obj in pairs(selectedObjects) do
			if obj and obj.Parent then
				for _, child in pairs(obj:GetChildren()) do
					if child.Name:match("^FloatBP_") then
						child.P = zConfig.bpP
					end
				end
			end
		end
		print("⬆ Z P (rigidez) → " .. zConfig.bpP)
	end)
	makeZRow("Amortiguación (D):", 136, zConfig.bpD, function(v)
		zConfig.bpD = math.clamp(v, 10, 10000)
		for _, obj in pairs(selectedObjects) do
			if obj and obj.Parent then
				for _, child in pairs(obj:GetChildren()) do
					if child.Name:match("^FloatBP_") then
						child.D = zConfig.bpD
					end
				end
			end
		end
		print("⬆ Z D (amortiguación) → " .. zConfig.bpD)
	end)

	local zCloseBtn = Instance.new("TextButton")
	zCloseBtn.Size = UDim2.new(1, -10, 0, 20)
	zCloseBtn.Position = UDim2.new(0, 5, 1, -25)
	zCloseBtn.BackgroundColor3 = Color3.fromRGB(180, 40, 40)
	zCloseBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	zCloseBtn.TextSize = 9
	zCloseBtn.Font = Enum.Font.GothamBold
	zCloseBtn.Text = "Cerrar"
	zCloseBtn.ZIndex = 6
	zCloseBtn.Parent = zPanel
	zCloseBtn.MouseButton1Click:Connect(function() zPanel.Visible = false end)

	btnZConfig.MouseButton1Click:Connect(function()
		zPanel.Visible = not zPanel.Visible
	end)
	-- ─────────────────────────────────────────────────────────────────────────

	-- ── PANEL DE HABILIDADES — movido al CTRL+L ──────────────────────────────
	-- Los botones de Habilidades ON/OFF, Lluvia y U+Click ahora están solo en CTRL+L
	mainFrame.Size = UDim2.new(0, 220, 0, 270)
	-- Variable para referencia de lluvia (usada en CTRL+L)
	local btnRainMode = nil

	-- ══ PANEL CTRL+L — PANEL DE CONTROL UNIFICADO ═══════════════════════════
	-- Contiene: Lluvia, U+Click intercambio, y TODAS las habilidades con toggle
	-- Altura total: 30 título + 36 lluvia + 36 swap + 18 sep + (10 habilidades * 32) + 30 cerrar = ~470
	local ctrlLPanel = Instance.new("Frame")
	ctrlLPanel.Name = "CtrlLPanel"
	ctrlLPanel.Size = UDim2.new(0, 300, 0, 620)
	ctrlLPanel.Position = UDim2.new(0.5, -150, 0.5, -280)
	ctrlLPanel.BackgroundColor3 = Color3.fromRGB(15, 25, 40)
	ctrlLPanel.BorderColor3 = Color3.fromRGB(0, 200, 100)
	ctrlLPanel.BorderSizePixel = 2
	ctrlLPanel.Active = true
	ctrlLPanel.Draggable = true
	ctrlLPanel.Visible = false
	ctrlLPanel.ZIndex = 12
	ctrlLPanel.Parent = screenGui

	local ctrlLTitle = Instance.new("TextLabel")
	ctrlLTitle.Size = UDim2.new(1, 0, 0, 30)
	ctrlLTitle.BackgroundColor3 = Color3.fromRGB(0, 150, 80)
	ctrlLTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
	ctrlLTitle.TextSize = 13
	ctrlLTitle.Font = Enum.Font.GothamBold
	ctrlLTitle.Text = "⚡ CTRL+L — PANEL DE CONTROL"
	ctrlLTitle.ZIndex = 13
	ctrlLTitle.Parent = ctrlLPanel

	-- ── Lluvia rápido/controlado ─────────────────────────────────────────────
	local ctrlRainBtn = Instance.new("TextButton")
	ctrlRainBtn.Size = UDim2.new(1, -10, 0, 32)
	ctrlRainBtn.Position = UDim2.new(0, 5, 0, 36)
	ctrlRainBtn.BackgroundColor3 = Color3.fromRGB(180, 100, 0)
	ctrlRainBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	ctrlRainBtn.TextSize = 11
	ctrlRainBtn.Font = Enum.Font.GothamBold
	ctrlRainBtn.Text = "🌧️ Lluvia: RÁPIDO"
	ctrlRainBtn.ZIndex = 13
	ctrlRainBtn.Parent = ctrlLPanel
	ctrlRainBtn.MouseButton1Click:Connect(function()
		if rainMode == "rapido" then
			rainMode = "controlado"
			ctrlRainBtn.BackgroundColor3 = Color3.fromRGB(0, 130, 180)
			ctrlRainBtn.Text = "🌧️ Lluvia: CONTROLADO"
		else
			rainMode = "rapido"
			ctrlRainBtn.BackgroundColor3 = Color3.fromRGB(180, 100, 0)
			ctrlRainBtn.Text = "🌧️ Lluvia: RÁPIDO"
		end
		print("🌧️ Modo lluvia → " .. rainMode)
	end)

	-- ── U+Click intercambio (toggle / info) ──────────────────────────────────
	local ctrlSwapBtn = Instance.new("TextButton")
	ctrlSwapBtn.Size = UDim2.new(1, -10, 0, 32)
	ctrlSwapBtn.Position = UDim2.new(0, 5, 0, 74)
	ctrlSwapBtn.BackgroundColor3 = Color3.fromRGB(0, 100, 160)
	ctrlSwapBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	ctrlSwapBtn.TextSize = 11
	ctrlSwapBtn.Font = Enum.Font.GothamBold
	ctrlSwapBtn.Text = "🔵 U+Click: Intercambio OFF"
	ctrlSwapBtn.ZIndex = 13
	ctrlSwapBtn.Parent = ctrlLPanel
	-- El swap se activa en el mundo con U+Click; este botón muestra el estado en tiempo real
	RunService.Heartbeat:Connect(function()
		if swapMode and swapObject then
			ctrlSwapBtn.BackgroundColor3 = Color3.fromRGB(0, 200, 255)
			ctrlSwapBtn.Text = "🔵 U+Click: Intercambio ON → " .. (swapObject and swapObject.Name or "?")
		else
			ctrlSwapBtn.BackgroundColor3 = Color3.fromRGB(0, 100, 160)
			ctrlSwapBtn.Text = "🔵 U+Click: Intercambio OFF"
		end
	end)

	-- ── Separador habilidades ────────────────────────────────────────────────
	local ctrlSep = Instance.new("TextLabel")
	ctrlSep.Size = UDim2.new(1, -10, 0, 18)
	ctrlSep.Position = UDim2.new(0, 5, 0, 112)
	ctrlSep.BackgroundTransparency = 1
	ctrlSep.Text = "── HABILIDADES (tecla — toggle) ──"
	ctrlSep.TextColor3 = Color3.fromRGB(100, 200, 100)
	ctrlSep.TextSize = 10
	ctrlSep.Font = Enum.Font.GothamBold
	ctrlSep.ZIndex = 13
	ctrlSep.Parent = ctrlLPanel

	-- ── Habilidades con nombre y toggle (habilitada/deshabilitada) ──────────
	-- ON = habilidad disponible para usar; OFF = bloqueada aunque se presione la tecla
	local clrOn  = Color3.fromRGB(30, 180, 60)
	local clrOff = Color3.fromRGB(80, 40, 40)

	local ctrlAbils = {
		-- {nombre, tecla, key en abilEnabled}
		{"🧱 PARED",             "R",  "pared"},
		{"🏠 TECHO",             "G",  "techo"},
		{"⚽ BOLA",              "P",  "bola"},
		{"🔄 ÓRBITA circular",   "N",  "orbita"},
		{"🌉 PUENTE / Escaleras","E",  "puente"},
		{"📦 GRUPO selección",   "",   "grupo"},
		{"❄️ INFINITO select",  "",   "infinito"},
		{"🎨 FORMA custom",      "M",  "forma"},
		{"🌊 WAVE mode",         "",   "wave"},
		{"🌧️ LLUVIA",           "Z",  "lluvia"},
		{"🔵 U+Click Intercambio","U", "intercambio"},
		{"⬆️ MODO MOVER",       "X",  "mover"},
	}

	for idx, abil in ipairs(ctrlAbils) do
		local nombre, tecla, key = abil[1], abil[2], abil[3]
		local yRow = 136 + (idx - 1) * 36

		-- Label con nombre de la habilidad (lado izquierdo)
		local nameLbl = Instance.new("TextLabel")
		nameLbl.Size = UDim2.new(0.55, -5, 0, 32)
		nameLbl.Position = UDim2.new(0, 5, 0, yRow)
		nameLbl.BackgroundColor3 = Color3.fromRGB(25, 35, 50)
		nameLbl.BorderColor3 = Color3.fromRGB(0, 150, 80)
		nameLbl.BorderSizePixel = 1
		nameLbl.TextColor3 = Color3.fromRGB(200, 240, 200)
		nameLbl.TextSize = 10
		nameLbl.Font = Enum.Font.GothamBold
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		local teclaStr = tecla ~= "" and (" [" .. tecla .. "]") or ""
		nameLbl.Text = "  " .. nombre .. teclaStr
		nameLbl.ZIndex = 13
		nameLbl.Parent = ctrlLPanel

		-- Botón toggle HABILITADA/DESHABILITADA (lado derecho)
		local ab = Instance.new("TextButton")
		ab.Size = UDim2.new(0.43, -5, 0, 32)
		ab.Position = UDim2.new(0.57, 0, 0, yRow)
		ab.BackgroundColor3 = abilEnabled[key] and clrOn or clrOff
		ab.TextColor3 = Color3.fromRGB(255, 255, 255)
		ab.TextSize = 11
		ab.Font = Enum.Font.GothamBold
		ab.Text = abilEnabled[key] and "✅ ON" or "❌ OFF"
		ab.ZIndex = 13
		ab.Parent = ctrlLPanel
		local abKey = key
		ab.MouseButton1Click:Connect(function()
			abilEnabled[abKey] = not abilEnabled[abKey]
			local st = abilEnabled[abKey]
			ab.BackgroundColor3 = st and clrOn or clrOff
			ab.Text = st and "✅ ON" or "❌ OFF"
			-- Si se desactiva, apagar la habilidad inmediatamente si estaba activa
			if not st then
				if abKey == "pared"    then wallMode = false
				elseif abKey == "techo"    then roofMode = false
				elseif abKey == "bola"     then ballMode = false
				elseif abKey == "orbita"   then orbitActive = false
				elseif abKey == "puente"   then bridgeMode = false
				elseif abKey == "grupo"    then objectsGrouped = false
				elseif abKey == "infinito" then infiniteActive = false
				elseif abKey == "forma"    then drawMode = false
				elseif abKey == "wave"     then waveActive = false
				elseif abKey == "intercambio" then
					if swapBox and swapBox.Parent then swapBox:Destroy(); swapBox = nil end
					swapObject = nil; swapMode = false
				end
			end
		end)
	end

	local ctrlLClose = Instance.new("TextButton")
	ctrlLClose.Size = UDim2.new(1, -10, 0, 26)
	ctrlLClose.Position = UDim2.new(0, 5, 1, -31)
	ctrlLClose.BackgroundColor3 = Color3.fromRGB(180, 40, 40)
	ctrlLClose.TextColor3 = Color3.fromRGB(255, 255, 255)
	ctrlLClose.TextSize = 10
	ctrlLClose.Font = Enum.Font.GothamBold
	ctrlLClose.Text = "Cerrar"
	ctrlLClose.ZIndex = 13
	ctrlLClose.Parent = ctrlLPanel
	ctrlLClose.MouseButton1Click:Connect(function() ctrlLPanel.Visible = false end)

	-- Exponer para CTRL+L hotkey
	_G.ctrlLPanel = ctrlLPanel
	-- ═════════════════════════════════════════════════════════════════════════

	btnToggle.MouseButton1Click:Connect(function()
		guiVisible = not guiVisible
		mainFrame.Visible = guiVisible
	end)

	btnClear.MouseButton1Click:Connect(function()
		deselectAll()
	end)

	btnSpacingUp.MouseButton1Click:Connect(function()
		blockSpacing = math.min(blockSpacing + 2, 500)
		spacingBox.Text = tostring(blockSpacing)
	end)

	btnSpacingDown.MouseButton1Click:Connect(function()
		blockSpacing = math.max(blockSpacing - 2, 1)
		spacingBox.Text = tostring(blockSpacing)
	end)

	RunService.Heartbeat:Connect(function()
		if not HRP or not HRP.Parent then return end
		
		if UserInputService:IsKeyDown(Enum.KeyCode.Plus) or UserInputService:IsKeyDown(Enum.KeyCode.Equals) then
			blockSpacing = math.min(blockSpacing + 2, 500)
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.Minus) then
			blockSpacing = math.max(blockSpacing - 2, 2)
		end
		
		local modeText = "NORMAL"
		if throwPhase == 1 then modeText = "DISPARO F1"
		elseif throwPhase == 2 then modeText = "DISPARO F2 4x"
		elseif throwPhase == 3 then modeText = "DISPARO F3 8x"
		elseif throwPhase == 4 then modeText = "DISPARO F4 16x"
		elseif throwPhase == 5 then modeText = "DISPARO F5 32x"
		end
		if wallMode then modeText = "WALL" end
		if ballMode then modeText = "BOLA" end
		if objectsGrouped then modeText = "GROUP" end
		if roofMode then modeText = "ROOF" end
		if orbitActive then modeText = "ORBIT" end
		if waveActive then modeText = "WAVE ACTIVE" end
		if drawMode then modeText = "DIBUJO CUSTOM" end
		if infiniteActive then modeText = "INFINITO" end
		if bridgeMode then modeText = "PUENTE " .. (bridgePhase == "stairs" and "🪜" or "🌉") end
		
		statusLabel.Text = "Objetos: " .. #selectedObjects .. "\nModo: " .. modeText .. "\nEspaciado: " .. blockSpacing .. "\nGuardados: " .. #savedObjects
	end)

	btnInfo.MouseButton1Click:Connect(function()
		local helpGui = playerGui:FindFirstChild("HelpGui")
		if helpGui then helpGui:Destroy() return end
		
		local help = Instance.new("ScreenGui")
		help.Name = "HelpGui"
		help.ResetOnSpawn = false
		help.Parent = playerGui
		
		local hFrame = Instance.new("Frame")
		hFrame.Size = UDim2.new(0, 550, 0, 750)
		hFrame.Position = UDim2.new(0.5, -275, 0.5, -375)
		hFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 40)
		hFrame.BorderColor3 = Color3.fromRGB(0, 200, 100)
		hFrame.BorderSizePixel = 2
		hFrame.Parent = help
		hFrame.Active = true
		hFrame.Draggable = true
		
		local title = Instance.new("TextLabel")
		title.Size = UDim2.new(1, 0, 0, 30)
		title.BackgroundColor3 = Color3.fromRGB(0, 150, 100)
		title.TextColor3 = Color3.fromRGB(255, 255, 255)
		title.TextSize = 14
		title.Font = Enum.Font.GothamBold
		title.Text = "📖 CONTROLES — Telekinesis v7.5"
		title.Parent = hFrame
		
		local scroll = Instance.new("ScrollingFrame")
		scroll.Size = UDim2.new(1, -10, 1, -45)
		scroll.Position = UDim2.new(0, 5, 0, 35)
		scroll.BackgroundColor3 = Color3.fromRGB(25, 25, 45)
		scroll.ScrollBarThickness = 8
		scroll.CanvasSize = UDim2.new(0, 0, 0, 1800)
		scroll.Parent = hFrame
		
		local text = Instance.new("TextLabel")
		text.Size = UDim2.new(1, -20, 0, 1800)
		text.Position = UDim2.new(0, 10, 0, 0)
		text.BackgroundTransparency = 1
		text.TextColor3 = Color3.fromRGB(200, 255, 200)
		text.TextSize = 11
		text.Font = Enum.Font.Gotham
		text.TextYAlignment = Enum.TextYAlignment.Top
		text.TextXAlignment = Enum.TextXAlignment.Left
		text.TextWrapped = true
		text.Text = [[
═══════════════════════════════════
🎮 SELECCIÓN / AGARRE
═══════════════════════════════════
B + Click         → Seleccionar objeto (aura verde)
L + Arrastrar     → Selección rectángulo
H + Click         → Marcar para guardar (aura naranja)
  2do click       → Escanear partes conectadas
  Soltar H        → Guardar y bajar el grupo
H + L + Arrastrar → Guardar rectángulo completo (guardar rápido)
CTRL+S            → Guardar todos los seleccionados
X + Click         → Modo Mover (flechas de arrastre)
U + Click         → Marcar objeto para INTERCAMBIO (aura celeste)
U (sin click)     → Intercambiar posición jugador ↔ objeto marcado (si hay marcado)
U (sin marcado)   → CONGELAR / Descongelar último objeto seleccionado
F                 → Re-seleccionar todo lo que seleccionaste antes

═══════════════════════════════════
💥 LANZAR
═══════════════════════════════════
Q + Click         → Fase 1 (200 vel) · repite para F2/F3/F4/F5
Throwphase activo → Click para lanzar uno por uno al cursor

═══════════════════════════════════
⚡ HABILIDADES (tecla / GUI)
═══════════════════════════════════
R                 → Modo PARED (toggle)
P / Shift Der     → Modo ESCALERA / AGRUPAR
G                 → Modo TECHO 9x9
N                 → Modo ÓRBITA circular
M                 → Modo FORMA CUSTOM (15x15 grid)
(U combinado: ver arriba)
J                 → PEGAR objetos (WeldConstraint)
E                 → Modo PUENTE · 2do E = escaleras
Z + Click         → Marcar punto de LLUVIA
Z (sin click)     → Ejecutar lluvia al punto marcado

═══════════════════════════════════
🌧️ MODOS DE LLUVIA
═══════════════════════════════════
Rápido (defecto) → Sube 300 studs · baja a -2000 vel (dramático)
Controlado        → Sube 80 studs · baja lento, posicionado (preciso)
Cambiar modo      → Botón "Lluvia: RÁPIDO/LENTO" en panel principal

═══════════════════════════════════
🔧 OTROS
═══════════════════════════════════
K                 → Toggle colisión en seleccionados
T                 → Ocultar/Mostrar GUI principal
V                 → Limpiar selección (o quitar último en Modo Mover)
C                 → Toggle Modo Mover: MOVER ↔ ROTAR
CTRL+L            → Esta ventana de ayuda
+  /  -           → Aumentar / Bajar espaciado entre bloques

═══════════════════════════════════
💾 GUARDADO (inventario)
═══════════════════════════════════
Equipar "Item N"  → Sacar ese grupo al frente del jugador
Equipar "★ SACAR TODO" → Sacar todos los grupos guardados
]]
		text.Parent = scroll
		
		local close = Instance.new("TextButton")
		close.Size = UDim2.new(1, -10, 0, 25)
		close.Position = UDim2.new(0, 5, 1, -30)
		close.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
		close.TextColor3 = Color3.fromRGB(255, 255, 255)
		close.TextSize = 11
		close.Font = Enum.Font.GothamBold
		close.Text = "Cerrar"
		close.Parent = hFrame
		close.MouseButton1Click:Connect(function() help:Destroy() end)
	end)
	
	print("✅ GUI CREADA EXITOSAMENTE")
end)

-- FUNCIONES CORE
-- Verifica si un objeto puede ser seleccionado y movido
local function isValidObject(object)
	if not object or not object.Parent then return false end
	if object.Anchored then return false end
	if object:IsDescendantOf(Character) then return false end
	if savedPartsSet[object] then return false end  -- O(1) check
	local p = object.Parent
	while p and p ~= workspace do
		if p:FindFirstChildOfClass("Humanoid") then return false end
		p = p.Parent
	end
	return true
end

-- Versión para selección visual (rectángulo): acepta todo lo visible
-- incluyendo partes de modelos, excluyendo solo personajes y propios
local function isSelectableForRect(object)
	if not object or not object.Parent then return false end
	if object.Anchored then return false end
	if object:IsDescendantOf(Character) then return false end
	if savedPartsSet[object] then return false end  -- O(1) check
	local p = object.Parent
	while p and p ~= workspace do
		if p:FindFirstChildOfClass("Humanoid") then return false end
		p = p.Parent
	end
	return true
end

local function createOrUpdateBodyPosition(object, index)
	for _, child in pairs(object:GetChildren()) do
		if child.Name:match("^FloatBP_") or child.Name:match("^StabilizeGyro_") then
			child:Destroy()
		end
	end
	
	local bp = Instance.new("BodyPosition")
	bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
	bp.P = zConfig.bpP
	bp.D = zConfig.bpD
	bp.Name = "FloatBP_" .. index
	-- Calcular posición destino inmediata para que el objeto vaya DIRECTO al jugador
	-- sin pasar primero por otro lugar
	local slot = objectSlots[object] or index
	local side = (slot % 2 == 0) and blockSpacing or -blockSpacing
	if HRP and HRP.Parent then
		bp.Position = HRP.Position + HRP.CFrame.RightVector * side + Vector3.new(0, zConfig.heightOffset, 0)
	else
		bp.Position = object.Position
	end
	bp.Parent = object
	
	-- Solo crear BodyGyro para grupos pequeños (≤200 objetos) para no lagear con miles
	if #selectedObjects <= 200 then
		local bg = Instance.new("BodyGyro")
		bg.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
		bg.P = 7500
		bg.D = 375
		bg.Name = "StabilizeGyro_" .. index
		bg.CFrame = object.CFrame
		bg.Parent = object
	end
	
	bodyPositions[object] = bp
	return bp
end

-- Set para O(1) lookup de objetos ya seleccionados
local selectedSet = {}

local function selectObject(object)
	if not isValidObject(object) then return false end
	if selectedSet[object] then return false end  -- O(1) en vez de O(n)
	if #selectedObjects >= maxObjectsPerAbility then return false end
	
	table.insert(selectedObjects, object)
	selectedSet[object] = true
	allSelectedEver[object] = true
	collisionStates[object] = true
	-- CanCollide se gestiona en el loop principal según el modo activo

	if not objectSlots[object] then
		objectSlots[object] = #selectedObjects
	end
	
	-- Solo crear SelectionBox si no tiene ya una — sin límite de cantidad,
	-- SurfaceTransparency=1 = solo borde verde, costo muy bajo
	local existing = object:FindFirstChildOfClass("SelectionBox")
	if not existing then
		local box = Instance.new("SelectionBox")
		box.Adornee             = object
		box.Color3              = Color3.fromRGB(0, 255, 100)
		box.LineThickness       = 0.12
		box.SurfaceTransparency = 1.0
		box.Parent              = object
	end

	-- Network ownership para que el BP funcione sin pelear con el servidor
	pcall(function()
		if object:CanSetNetworkOwnership() then
			object:SetNetworkOwner(LocalPlayer)
		end
	end)
	
	local index = #selectedObjects
	createOrUpdateBodyPosition(object, index)
	
	return true
end

-- ── SISTEMA DE GUARDADO ──────────────────────────────────────────────────────
local function saveSelectedObjects()
	if #hPending == 0 then return end
	local frozenY = HRP.Position.Y - 10
	for _, obj in ipairs(hPending) do
		if obj and obj.Parent then
			-- NO tocar colisión — el objeto sigue siendo normal
			local bp = Instance.new("BodyPosition")
			bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
			bp.P = 5000
			bp.D = 500
			bp.Name = "SavedBP"
			bp.Position = Vector3.new(HRP.Position.X, frozenY, HRP.Position.Z)
			bp.Parent = obj

			local box = obj:FindFirstChildOfClass("SelectionBox")
			if box then table.insert(savedObjectBoxes, box) end

			table.insert(savedObjects, {
					anchor    = obj,
					parts     = {obj},
					savedY    = frozenY,
					tempWelds = {},
					name      = "",
				})
				-- Registrar en Set
				savedPartsSet[obj] = true
		end
	end
	print("💾 " .. #savedObjects .. " objetos GUARDADOS — bajando 10 studs")
	hPending = {}
end

-- Forward declarations: restoreGroupEntry las usa pero se definen después
local freeSlot
local updateSacaTodo

-- Restaura un grupo específico por su entry. Llamado desde el Tool del inventario.
local function restoreGroupEntry(entry, sourceTool)
	-- Sacar de savedObjects
	for i, e in ipairs(savedObjects) do
		if e == entry then table.remove(savedObjects, i); break end
	end
	-- Limpiar toolToGroup y liberar slot
	if sourceTool then toolToGroup[sourceTool] = nil end
	if entry.slot then freeSlot(entry.slot) end
	updateSacaTodo()

	-- Limpiar cajas naranjas del grupo de la lista global
	for i = #savedObjectBoxes, 1, -1 do
		local b = savedObjectBoxes[i]
		if b then
			local isOurs = false
			for _, p in ipairs(entry.parts) do
				if b.Adornee == p then isOurs = true; break end
			end
			if isOurs then
				pcall(function() b:Destroy() end)
				table.remove(savedObjectBoxes, i)
			end
		end
	end
	-- Limpiar del Set
	for _, part in ipairs(entry.parts) do
		savedPartsSet[part] = nil
	end

	local anchor = entry.anchor
	if not anchor or not anchor.Parent then
		for _, w in ipairs(entry.tempWelds or {}) do pcall(function() w:Destroy() end) end
		if sourceTool and sourceTool.Parent then sourceTool:Destroy() end
		if entry.slot then freeSlot(entry.slot) end
		updateSacaTodo()
		print("⚠️ Grupo inválido, saltando...")
		isSavingMode = #savedObjects > 0
		return
	end

	-- Calcular posición de spawn con repel de MIN_SPAWN_DIST
	local spawnOffset = HRP.CFrame.LookVector * 5
	local goalX = HRP.Position.X + spawnOffset.X
	local goalZ = HRP.Position.Z + spawnOffset.Z
	local goalY = HRP.Position.Y + zConfig.heightOffset

	for _, p in pairs(Players:GetPlayers()) do
		if p ~= LocalPlayer and p.Character then
			local otherHRP = p.Character:FindFirstChild("HumanoidRootPart")
			if otherHRP then
				local toOwner2D = Vector3.new(goalX - otherHRP.Position.X, 0, goalZ - otherHRP.Position.Z)
				if toOwner2D.Magnitude < MIN_SPAWN_DIST then
					local pushDir = (toOwner2D.Magnitude > 0.01) and toOwner2D.Unit
						or Vector3.new(HRP.CFrame.LookVector.X, 0, HRP.CFrame.LookVector.Z).Unit
					goalX = otherHRP.Position.X + pushDir.X * MIN_SPAWN_DIST
					goalZ = otherHRP.Position.Z + pushDir.Z * MIN_SPAWN_DIST
				end
			end
		end
	end

	-- Destruir SavedBP y cajas naranjas
	local savedBP = anchor:FindFirstChild("SavedBP")
	if savedBP then savedBP:Destroy() end
	for _, part in ipairs(entry.parts) do
		if part and part.Parent then
			local box = part:FindFirstChildOfClass("SelectionBox")
			if box then box:Destroy() end
			-- Tomar ownership para que el cliente pueda moverlos en cualquier servidor
			pcall(function()
				if part:CanSetNetworkOwnership() then
					part:SetNetworkOwner(LocalPlayer)
				end
			end)
		end
	end

	-- Destruir el tool del inventario ahora que se activó
	if sourceTool and sourceTool.Parent then sourceTool:Destroy() end

	-- Teletransportar al punto de spawn
	anchor.CFrame = CFrame.new(Vector3.new(goalX, entry.savedY, goalZ))

	-- BodyPosition lento hacia el jugador (arrastra todo via welds temporales)
	local liftBP = Instance.new("BodyPosition")
	liftBP.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
	liftBP.P = 900
	liftBP.D = 220
	liftBP.Name = "LiftBP"
	liftBP.Position = Vector3.new(goalX, goalY, goalZ)
	liftBP.Parent = anchor

	local conn
	conn = RunService.Heartbeat:Connect(function()
		if not anchor or not anchor.Parent then conn:Disconnect(); return end
		local fwd  = HRP.CFrame.LookVector * 5
		local tX = HRP.Position.X + fwd.X
		local tZ = HRP.Position.Z + fwd.Z
		local tY = HRP.Position.Y + zConfig.heightOffset
		for _, p in pairs(Players:GetPlayers()) do
			if p ~= LocalPlayer and p.Character then
				local oHRP = p.Character:FindFirstChild("HumanoidRootPart")
				if oHRP then
					local d2D = Vector3.new(tX - oHRP.Position.X, 0, tZ - oHRP.Position.Z)
					if d2D.Magnitude < MIN_SPAWN_DIST then
						local pDir = (d2D.Magnitude > 0.01) and d2D.Unit or Vector3.new(1, 0, 0)
						tX = oHRP.Position.X + pDir.X * MIN_SPAWN_DIST
						tZ = oHRP.Position.Z + pDir.Z * MIN_SPAWN_DIST
					end
				end
			end
		end
		liftBP.Position = Vector3.new(tX, tY, tZ)

		if math.abs(anchor.Position.Y - tY) < 1.5 then
			conn:Disconnect()
			liftBP:Destroy()
			for _, w in ipairs(entry.tempWelds or {}) do
				pcall(function() w:Destroy() end)
			end
			for _, part in ipairs(entry.parts) do
				if part and part.Parent then
					part.CanCollide = true
					local rb = part:FindFirstChildOfClass("SelectionBox")
					if rb then rb:Destroy() end
				end
			end
			isSavingMode = #savedObjects > 0
			print("✅ Soltado: " .. #entry.parts .. " parte(s) — quedan " .. #savedObjects .. " grupo(s)")
		end
	end)

	print("⬆ Sacando '" .. (entry.name or "?") .. "' (" .. #entry.parts .. " parte(s)) — quedan " .. #savedObjects .. " grupo(s)")
end
-- ─────────────────────────────────────────────────────────────────────────────

-- ─────────────────────────────────────────────────────────────────────────────

-- SISTEMA DE SLOTS DE INVENTARIO: conserva el orden y recicla slots liberados
local inventorySlots = {}   -- slot number → entry (nil si libre)
local function allocateSlot()
	-- Buscar el slot más bajo libre
	local i = 1
	while inventorySlots[i] do i = i + 1 end
	return i
end
freeSlot = function(slotNum)
	inventorySlots[slotNum] = nil
end

-- Tool especial "Sacar Todo" — siempre en el inventario mientras hay guardados
local sacaTodoTool = nil
updateSacaTodo = function()
	local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
	if not backpack then return end
	if #savedObjects > 0 then
		if not sacaTodoTool or not sacaTodoTool.Parent then
			local handle = Instance.new("Part")
			handle.Name = "Handle"
			handle.Size = Vector3.new(0.1, 0.1, 0.1)
			handle.Transparency = 1
			handle.CanCollide = false
			handle.Anchored = false
			handle.Massless = true
			sacaTodoTool = Instance.new("Tool")
			sacaTodoTool.Name = "★ SACAR TODO"
			sacaTodoTool.ToolTip = "Saca todos los grupos guardados de una vez"
			sacaTodoTool.RequiresHandle = true
			sacaTodoTool.CanBeDropped = false
			handle.Parent = sacaTodoTool
			sacaTodoTool.Parent = backpack
			sacaTodoTool.Equipped:Connect(function()
				task.defer(function()
					local humanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
					if humanoid then humanoid:UnequipTools() end
					local all = {}
					for _, e in ipairs(savedObjects) do table.insert(all, e) end
					-- Construir mapa inverso entry → tool para pasarlo a restoreGroupEntry
					local entryToTool = {}
					for tool, entry in pairs(toolToGroup) do
						entryToTool[entry] = tool
					end
					for _, e in ipairs(all) do
						restoreGroupEntry(e, entryToTool[e])
					end
					print("★ SACAR TODO — " .. #all .. " grupo(s) soltados")
				end)
			end)
		end
	else
		if sacaTodoTool and sacaTodoTool.Parent then
			sacaTodoTool:Destroy()
			sacaTodoTool = nil
		end
	end
end

-- Crea un Tool invisible local en el Backpack del jugador para un grupo guardado
local function createInventoryTool(entry)
	local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
	if not backpack then return end

	-- Asignar slot reciclado
	local slot = allocateSlot()
	inventorySlots[slot] = entry
	entry.slot = slot

	-- Nombre según cantidad de partes
	local toolName
	if #entry.parts == 1 then
		toolName = "Item " .. slot
	else
		toolName = "Conjunto " .. slot
	end
	entry.name = toolName

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.1, 0.1, 0.1)
	handle.Transparency = 1
	handle.CanCollide = false
	handle.Anchored = false
	handle.Massless = true

	local tool = Instance.new("Tool")
	tool.Name = toolName
	tool.ToolTip = toolName .. " — " .. #entry.parts .. " parte(s). Click para sacar."
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	handle.Parent = tool
	tool.Parent = backpack

	toolToGroup[tool] = entry

	tool.Equipped:Connect(function()
		task.defer(function()
			local myEntry = toolToGroup[tool]
			if myEntry then
				local humanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
				if humanoid then humanoid:UnequipTools() end
				restoreGroupEntry(myEntry, tool)
			end
		end)
	end)

	-- Detección de eliminación: si el anchor desaparece, destruir el tool automáticamente
	task.spawn(function()
		while tool and tool.Parent do
			task.wait(1)
			local myEntry = toolToGroup[tool]
			if not myEntry then break end
			if not myEntry.anchor or not myEntry.anchor.Parent then
				for _, w in ipairs(myEntry.tempWelds or {}) do
					pcall(function() w:Destroy() end)
				end
				for i, e in ipairs(savedObjects) do
					if e == myEntry then table.remove(savedObjects, i); break end
				end
				for _, part in ipairs(myEntry.parts) do
					savedPartsSet[part] = nil
				end
				freeSlot(myEntry.slot)
				toolToGroup[tool] = nil
				pcall(function() tool:Destroy() end)
				updateSacaTodo()
				print("🗑️ " .. toolName .. " eliminado — bloque destruido externamente")
				break
			end
		end
	end)

	print("🎒 Tool creado: '" .. toolName .. "' (" .. #entry.parts .. " parte(s))")
	return tool
end

function deselectAll()
	for _, object in pairs(selectedObjects) do
		if object and object.Parent then
			local box = object:FindFirstChildOfClass("SelectionBox")
			if box then box:Destroy() end
			for _, child in pairs(object:GetChildren()) do
				if child.Name:match("^FloatBP_") or child.Name:match("^StabilizeGyro_") then 
					child:Destroy() 
				end
			end
			-- Restaurar colisión al deseleccionar
			object.CanCollide = true
		end
	end
	
	for _, obj in pairs(selectedObjects) do
		deletedObjects[obj] = true
	end
	
	selectedObjects = {}; selectedSet = {}
	selectedSet     = {}   -- limpiar set O(1)
	objectSlots     = {}

	if gizmoActive then
		gizmoActive = false
		if arcHandles then arcHandles:Destroy(); arcHandles = nil end
		if gizmoRefPart then gizmoRefPart:Destroy(); gizmoRefPart = nil end
	end
end



local THROW_SPEEDS = {200, 800, 1600, 3200, 6400}  -- fase 1/2/3/4(16x)/5(32x)

local function throwObjectsOneByOne()
	if #selectedObjects == 0 then throwPhase = 0; return end
	if currentThrowIndex > #selectedObjects then currentThrowIndex = 1 end

	local object = selectedObjects[currentThrowIndex]
	if object and object.Parent then
		-- PRIMERO: sacar el objeto de selectedObjects y limpiar slots
		-- antes de cualquier otra cosa, para que el Heartbeat no lo toque más
		objectSlots[object] = nil
		table.remove(selectedObjects, currentThrowIndex)
		if currentThrowIndex > #selectedObjects and #selectedObjects > 0 then
			currentThrowIndex = 1
		end

		-- DESPUÉS: destruir BodyPosition/Gyro y lanzar
		-- El Heartbeat ya no tiene el objeto en la lista → no puede pisar la velocidad
		for _, child in pairs(object:GetChildren()) do
			if child:IsA("BodyPosition") or child:IsA("BodyGyro") or child:IsA("BodyVelocity") then
				child:Destroy()
			end
		end

		local box = object:FindFirstChildOfClass("SelectionBox")
		if box then box:Destroy() end

		local dir = Mouse.Hit.p - object.Position
		dir = (dir.Magnitude > 0.01) and dir.Unit or HRP.CFrame.LookVector
		local speed = THROW_SPEEDS[throwPhase] or 200

		-- Aplicar velocidad pura — el script ya no tiene referencia a este objeto
		object.Velocity = dir * speed

		table.insert(lastThrownObjects, object)

		-- Si se lanzaron todos, desactivar throwPhase
		if #selectedObjects == 0 then
			throwPhase = 0
			print("🔫 Todos lanzados — modo disparo OFF")
		end
	end
end

-- Devuelve true si una parte pertenece a un jugador (para excluirla)
local function isPlayerPart(part)
	if not part or not part.Parent then return false end
	local p = part.Parent
	while p and p ~= workspace do
		if p:FindFirstChildOfClass("Humanoid") then return true end
		p = p.Parent
	end
	return false
end

-- Recolecta todas las BasePart no ancladas del modelo INMEDIATO del objeto,
-- sin subir más de un nivel (para no agarrar todo el mapa).
-- Excluye partes de jugadores.
local function collectAllParts(object)
	local parts = {}
	if not object or not object.Parent then return parts end
	
	-- Solo subir al padre directo si es Model o Folder (el modelo del objeto)
	local root = object
	local parent = object.Parent
	if parent and parent ~= workspace and (parent:IsA("Model") or parent:IsA("Folder")) then
		root = parent
	end
	-- Si el root encontrado sigue siendo un modelo dentro de otro modelo,
	-- subimos un nivel más pero NUNCA hasta workspace
	if root ~= object and root.Parent and root.Parent ~= workspace
		and (root.Parent:IsA("Model") or root.Parent:IsA("Folder")) then
		root = root.Parent
	end
	
	-- Recolectar solo los descendants directos del root encontrado
	if root:IsA("Model") or root:IsA("Folder") then
		for _, desc in pairs(root:GetDescendants()) do
			if desc:IsA("BasePart") and not desc.Anchored and not isPlayerPart(desc) then
				table.insert(parts, desc)
			end
		end
	else
		-- Part suelta sin modelo padre — solo esa part
		if not object.Anchored and not isPlayerPart(object) then
			table.insert(parts, object)
		end
	end
	
	return parts
end

-- Escanea BasePart conectadas via welds desde startPart.
-- Solo mira el padre DIRECTO (un nivel) — nunca sube hasta workspace.
-- BFS con puntero de cabeza (O(n)), cap de 150 partes, yield cada 30 para no lagear.
local SCAN_CAP = 150
local function scanConnectedParts(startPart)
	if not startPart or not startPart.Parent then return {startPart} end

	-- Subir solo UN nivel si el padre es Model/Folder (no hasta workspace)
	local root = startPart
	local par = startPart.Parent
	if par and par ~= workspace and (par:IsA("Model") or par:IsA("Folder")) then
		root = par
	end

	-- Si es una Part suelta, nada que escanear
	if root:IsA("BasePart") then return {startPart} end

	-- Construir tabla de adyacencia solo de los hijos directos del root
	-- (GetChildren en vez de GetDescendants — mucho más rápido)
	local adj = {}
	local function ensureAdj(p)
		if p and not adj[p] then adj[p] = {} end
	end
	local function link(p0, p1)
		if not p0 or not p1 then return end
		if p0.Anchored or p1.Anchored then return end
		if isPlayerPart(p0) or isPlayerPart(p1) then return end
		ensureAdj(p0); ensureAdj(p1)
		table.insert(adj[p0], p1)
		table.insert(adj[p1], p0)
	end

	-- Iterar solo descendants del root (un modelo concreto, no el mapa)
	-- Con yield cada 30 para no congelar el frame
	local descs = root:GetDescendants()
	for i, desc in ipairs(descs) do
		if desc:IsA("WeldConstraint") then
			link(desc.Part0, desc.Part1)
		elseif desc:IsA("Weld") or desc:IsA("Motor6D") then
			link(desc.Part0, desc.Part1)
		elseif desc:IsA("RigidConstraint") then
			local p0 = desc.Attachment0 and desc.Attachment0.Parent
			local p1 = desc.Attachment1 and desc.Attachment1.Parent
			if p0 and p0:IsA("BasePart") and p1 and p1:IsA("BasePart") then
				link(p0, p1)
			end
		end
		if i % 30 == 0 then task.wait() end
	end

	-- BFS con puntero de cabeza (O(n), sin table.remove)
	ensureAdj(startPart)
	local visited = {[startPart] = true}
	local queue   = {startPart}
	local head    = 1
	local result  = {startPart}

	while head <= #queue do
		local cur = queue[head]; head = head + 1
		if adj[cur] then
			for _, nb in ipairs(adj[cur]) do
				if not visited[nb] then
					visited[nb] = true
					table.insert(queue, nb)
					table.insert(result, nb)
					if #result >= SCAN_CAP then
						print("⚠️ Scan limitado a " .. SCAN_CAP .. " partes")
						return result
					end
				end
			end
		end
	end

	return result
end

-- Encuentra el grupo de hPending que contiene la parte dada
local function hFindGroup(part)
	for _, group in ipairs(hPending) do
		for _, p in ipairs(group.parts) do
			if p == part then return group end
		end
	end
	return nil
end

local function meteorRain()
	if #selectedObjects == 0 or not rainTargetPoint then return end

	local targetPos = rainTargetPoint

	local validParts = {}
	for _, part in pairs(selectedObjects) do
		if part and part.Parent and not part.Anchored then
			table.insert(validParts, part)
		end
	end
	if #validParts == 0 then return end

	-- Limpiar BodyMovers y selection boxes de telekinesis
	for _, part in pairs(validParts) do
		for _, child in pairs(part:GetChildren()) do
			if child:IsA("BodyPosition") or child:IsA("BodyVelocity") or child:IsA("BodyGyro") then
				child:Destroy()
			end
		end
		local box = part:FindFirstChildOfClass("SelectionBox")
		if box then box:Destroy() end
		table.insert(lastDeselectedObjects, part)
	end

	if rainMode == "controlado" then
		-- ── MODO CONTROLADO: altura baja, caída lenta, preciso ──────────────
		-- Sube solo 80 studs, delay corto, velocidad de caída suave
		local stagingPos = Vector3.new(targetPos.X, targetPos.Y + 80 + 100, targetPos.Z)

		local anchor = validParts[1]
		local tempWelds = {}
		for i = 2, #validParts do
			pcall(function()
				local w = Instance.new("WeldConstraint")
				w.Part0 = anchor; w.Part1 = validParts[i]; w.Parent = anchor
				table.insert(tempWelds, w)
			end)
		end

		local stageBP = Instance.new("BodyPosition")
		stageBP.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
		stageBP.P = 80000
		stageBP.D = 2000
		stageBP.Position = stagingPos
		stageBP.Parent = anchor

		-- Delay corto: 0.4s (sube rápido igual)
		task.delay(0.4, function()
			pcall(function() stageBP:Destroy() end)
			for _, w in pairs(tempWelds) do pcall(function() w:Destroy() end) end
			-- Caída lenta y controlada hacia el target
			for _, part in pairs(validParts) do
				if part and part.Parent then
					local toTarget = Vector3.new(
						targetPos.X - part.Position.X,
						0,
						targetPos.Z - part.Position.Z
					)
					local lateralPush = toTarget.Magnitude > 0.1 and toTarget.Unit * 8 or Vector3.new(0,0,0)
					part.Velocity = Vector3.new(lateralPush.X, -120, lateralPush.Z)
					part.RotVelocity = Vector3.new(0, 0, 0)
				end
			end
		end)

		print("🌧️ Lluvia CONTROLADA — " .. #validParts .. " partes (altura 80, vel -120)")
	else
		-- ── MODO RÁPIDO: comportamiento original ─────────────────────────────
		local stagingPos = Vector3.new(targetPos.X, targetPos.Y + 300, targetPos.Z)

		local anchor = validParts[1]
		local tempWelds = {}
		for i = 2, #validParts do
			pcall(function()
				local w = Instance.new("WeldConstraint")
				w.Part0 = anchor; w.Part1 = validParts[i]; w.Parent = anchor
				table.insert(tempWelds, w)
			end)
		end

		local stageBP = Instance.new("BodyPosition")
		stageBP.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
		stageBP.P = 50000
		stageBP.D = 1000
		stageBP.Position = stagingPos
		stageBP.Parent = anchor

		task.delay(1.2, function()
			pcall(function() stageBP:Destroy() end)
			for _, w in pairs(tempWelds) do pcall(function() w:Destroy() end) end
			for _, part in pairs(validParts) do
				if part and part.Parent then
					local toTarget = Vector3.new(
						targetPos.X - part.Position.X,
						0,
						targetPos.Z - part.Position.Z
					).Unit * 20
					part.Velocity = Vector3.new(toTarget.X, -2000, toTarget.Z)
					part.RotVelocity = Vector3.new(0, 0, 0)
				end
			end
		end)

		print("🌧️ Lluvia RÁPIDA — " .. #validParts .. " partes subiendo al staging")
	end

	selectedObjects = {}; selectedSet = {}

	if rainTargetPart then rainTargetPart:Destroy() end
	rainTargetPart  = nil
	rainTargetPoint = nil
end

local function toggleFreeze()
	if #selectedObjects == 0 then
		print("⚠️ No hay objetos seleccionados")
		return
	end
	
	local lastObject = selectedObjects[#selectedObjects]
	if not lastObject or not lastObject.Parent then return end
	
	local isFrozen = false
	local frozenIndex = -1
	for i, obj in pairs(frozenObjects) do
		if obj == lastObject then
			isFrozen = true
			frozenIndex = i
			break
		end
	end
	
	if isFrozen then
		table.remove(frozenObjects, frozenIndex)
		lastObject.Anchored = false
		
		for _, child in pairs(lastObject:GetChildren()) do
			if child.Name == "FrozenStabilizer" or child.Name == "FrozenStabilizerGyro" then
				child:Destroy()
			end
		end
		
		local index = #selectedObjects
		createOrUpdateBodyPosition(lastObject, index)
		
		print("❌ Bloque DESCONGELADO")
	else
		table.insert(frozenObjects, lastObject)
		
		for _, child in pairs(lastObject:GetChildren()) do
			if child.Name:match("^FloatBP_") or child.Name:match("^StabilizeGyro_") then
				child:Destroy()
			end
		end
		
		lastObject.Anchored = true
		lastObject.Velocity = Vector3.new(0, 0, 0)
		lastObject.RotVelocity = Vector3.new(0, 0, 0)
		
		local frozenMarker = Instance.new("Part")
		frozenMarker.Name = "FrozenStabilizer"
		frozenMarker.Transparency = 1
		frozenMarker.CanCollide = false
		frozenMarker.Parent = lastObject
		
		local frozenGyro = Instance.new("BodyGyro")
		frozenGyro.Name = "FrozenStabilizerGyro"
		frozenGyro.MaxTorque = Vector3.new(0, 0, 0)
		frozenGyro.Parent = lastObject
		
		-- Si un jugador toca el bloque congelado, se descongela automáticamente
		pcall(function()
			lastObject.Touched:Connect(function(hit)
				if not hit or not hit.Parent then return end
				local hum = hit.Parent:FindFirstChildOfClass("Humanoid")
						or (hit.Parent.Parent and hit.Parent.Parent:FindFirstChildOfClass("Humanoid"))
				if not hum then return end
				-- Descongelar: quitar de frozenObjects y desanclar
				for i, obj in ipairs(frozenObjects) do
					if obj == lastObject then
						table.remove(frozenObjects, i)
						break
					end
				end
				lastObject.Anchored = false
				for _, child in pairs(lastObject:GetChildren()) do
					if child.Name == "FrozenStabilizer" or child.Name == "FrozenStabilizerGyro" then
						child:Destroy()
					end
				end
			end)
		end)
		
		print("❄️ Bloque CONGELADO — se descongela si alguien lo toca")
	end
end

local function toggleCollision()
	if #selectedObjects == 0 then
		print("⚠️ No hay objetos seleccionados")
		return
	end
	
	-- Leer el estado lógico guardado (no CanCollide real que siempre está en false durante selección)
	local currentState = collisionStates[selectedObjects[1]]
	if currentState == nil then currentState = true end
	local newState = not currentState
	
	for _, object in pairs(selectedObjects) do
		if object and object.Parent then
			collisionStates[object] = newState
			-- No tocamos CanCollide ahora — el Heartbeat lo maneja en base a nearPlayer
			-- Pero guardamos en collisionStates para que se aplique correctamente
		end
	end
	
	if newState then
		print("💥 Objetos CON COLISIÓN (se aplica cuando no hay jugadores cerca)")
	else
		print("👻 Objetos SIN COLISIÓN")
	end
end

local function applyDrawnShape()
	if #selectedObjects == 0 then
		print("⚠️ No hay objetos seleccionados")
		return
	end
	
	local activeCount = 0
	for row = 1, gridRows do
		for col = 1, gridCols do
			if drawGrid[row][col] then
				activeCount = activeCount + 1
			end
		end
	end
	
	if activeCount == 0 then
		print("⚠️ No hay forma dibujada")
		return
	end
	
	drawMode = true
	print("🎨 FORMA PERSONALIZADA ACTIVADA")
end

local function toggleWeldMode()
	if #selectedObjects == 0 then
		print("⚠️ No hay objetos seleccionados para pegar")
		return
	end
	
	if weldMode then
		for _, weld in pairs(welds) do
			if weld and weld.Parent then
				pcall(function() weld:Destroy() end)
			end
		end
		welds = {}
		weldMode = false
		print("🔓 Todos los welds ELIMINADOS")
		return
	end
	
	local weldCount = 0
	
	for _, selectedObj in pairs(selectedObjects) do
		if selectedObj and selectedObj.Parent then
			local touching = {}
			
			for _, part in pairs(workspace:FindPartBoundsInRadius(selectedObj.Position, selectedObj.Size.Magnitude)) do
				if part ~= selectedObj and part.Parent and not part.Parent:FindFirstChild("Humanoid") and not part:IsDescendantOf(Character) then
					local isSelected = false
					for _, selObj in pairs(selectedObjects) do
						if selObj == part then
							isSelected = true
							break
						end
					end
					
					if not isSelected then
						table.insert(touching, part)
					end
				end
			end
			
			for _, touchingPart in pairs(touching) do
				pcall(function()
					local weld = Instance.new("WeldConstraint")
					weld.Part0 = selectedObj
					weld.Part1 = touchingPart
					weld.Parent = selectedObj
					table.insert(welds, weld)
					weldCount = weldCount + 1
				end)
			end
		end
	end
	
	if weldCount == 0 then
		print("⚠️ Ningún objeto seleccionado está tocando otro. Acércalos.")
		return
	end
	
	weldMode = true
	print("🔗 " .. weldCount .. " WELDS CREADOS - Objetos pegados a lo que tocan")
end

local function updateInfinito()
	if not infiniteActive or not HRP or not HRP.Parent then return end
	
	for _, part in pairs(workspace:GetDescendants()) do
		if part:IsA("BasePart") and not part.Anchored and not part:IsDescendantOf(Character) then
			local partPos = part.Position
			local holeHeadPos = Character:FindFirstChild("Head") and Character.Head.Position or HRP.Position + Vector3.new(0, 3, 0)
			
			local horizontalDist = math.sqrt((partPos.X - holeHeadPos.X)^2 + (partPos.Z - holeHeadPos.Z)^2)
			local verticalDist = math.abs(partPos.Y - holeHeadPos.Y)
			
			if horizontalDist <= infiniteRange and verticalDist <= 2 then
				local direction = (partPos - holeHeadPos).Unit
				part.Velocity = direction * 100
			end
		end
	end
end

RunService.Heartbeat:Connect(function(dt)
	if not HRP or not HRP.Parent then return end
	
	-- Actualizar posición de objetos GUARDADOS con REPEL de 50 studs de jugadores ajenos
	for _, entry in pairs(savedObjects) do
		local obj = entry.anchor
		if obj and obj.Parent then
			local bp = obj:FindFirstChild("SavedBP")
			if bp then
				-- Posición objetivo base: bajo el owner (X/Z del HRP, Y guardada)
				local tX = HRP.Position.X
				local tZ = HRP.Position.Z
				local tY = entry.savedY

				-- Repel: si el punto objetivo cae dentro de 50 studs de otro jugador,
				-- empujarlo hacia afuera hasta estar a exactamente 50 studs
				for _, p in pairs(Players:GetPlayers()) do
					if p ~= LocalPlayer and p.Character then
						local oHRP = p.Character:FindFirstChild("HumanoidRootPart")
						if oHRP then
							local delta2D = Vector3.new(tX - oHRP.Position.X, 0, tZ - oHRP.Position.Z)
							local dist2D = delta2D.Magnitude
							if dist2D < SAVED_REPEL then
								-- Calcular dirección de empuje
								local pushDir
								if dist2D > 0.01 then
									pushDir = delta2D.Unit
								else
									-- Si owner está exactamente encima del otro jugador,
									-- empujar en la dirección en la que mira el owner
									local lv = HRP.CFrame.LookVector
									pushDir = Vector3.new(lv.X, 0, lv.Z)
									if pushDir.Magnitude < 0.01 then pushDir = Vector3.new(1, 0, 0) end
									pushDir = pushDir.Unit
								end
								tX = oHRP.Position.X + pushDir.X * SAVED_REPEL
								tZ = oHRP.Position.Z + pushDir.Z * SAVED_REPEL
							end
						end
					end
				end

				bp.Position = Vector3.new(tX, tY, tZ)
			end
		end
	end

	updateInfinito()

	-- Actualizar posición del gizmoRefPart para seguir el centro de los objetos
	if gizmoActive and gizmoRefPart and gizmoRefPart.Parent and #selectedObjects > 0 then
		local center = Vector3.new(0, 0, 0)
		for _, obj in pairs(selectedObjects) do
			if obj and obj.Parent then
				center = center + obj.Position
			end
		end
		center = center / #selectedObjects
		gizmoRefPart.CFrame = CFrame.new(center)
	end
	
	if infiniteActive then
		local headPos = Character:FindFirstChild("Head") and Character.Head.Position or HRP.Position + Vector3.new(0, 3, 0)
		
		if not infiniteRangeIndicator or not infiniteRangeIndicator.Parent then
			infiniteRangeIndicator = Instance.new("Part")
			infiniteRangeIndicator.Name = "InfiniteRangeIndicator"
			infiniteRangeIndicator.Shape = Enum.PartType.Block
			infiniteRangeIndicator.Size = Vector3.new(infiniteRange * 2, 4, infiniteRange * 2)
			infiniteRangeIndicator.Color = Color3.fromRGB(100, 100, 255)
			infiniteRangeIndicator.Material = Enum.Material.Neon
			infiniteRangeIndicator.CanCollide = false
			infiniteRangeIndicator.Transparency = 0.6
			infiniteRangeIndicator.TopSurface = Enum.SurfaceType.Smooth
			infiniteRangeIndicator.BottomSurface = Enum.SurfaceType.Smooth
			infiniteRangeIndicator.CFrame = CFrame.new(headPos + Vector3.new(0, 1, 0))
			infiniteRangeIndicator.Parent = workspace
		else
			infiniteRangeIndicator.CFrame = CFrame.new(headPos + Vector3.new(0, 1, 0))
		end
	elseif infiniteRangeIndicator and infiniteRangeIndicator.Parent then
		infiniteRangeIndicator:Destroy()
		infiniteRangeIndicator = nil
	end
	
	-- rangeIndicator visual eliminado (era la orbe verde gigante)
	
	-- frozenObjects: solo reforzar Anchored/Velocity, sin escanear children cada frame
	if #frozenObjects > 0 then
		local ft = math.floor(tick() * 20) % 3
		if ft == 0 then
			for _, frozenObj in pairs(frozenObjects) do
				if frozenObj and frozenObj.Parent then
					frozenObj.Anchored = true
					frozenObj.Velocity = Vector3.new(0, 0, 0)
					frozenObj.RotVelocity = Vector3.new(0, 0, 0)
				end
			end
		end
	end
	
	-- Throttle: calcular nearPlayer una sola vez para todos los objetos (no por objeto)
	local nearPlayerGlobal = false
	local frameCount = math.floor(tick() * 20) % 6  -- recalcular nearPlayer cada 6 frames
	if frameCount == 0 then
		for _, p in pairs(Players:GetPlayers()) do
			if p ~= LocalPlayer and p.Character then
				local otherHRP = p.Character:FindFirstChild("HumanoidRootPart")
				if otherHRP and (HRP.Position - otherHRP.Position).Magnitude < 10 then
					nearPlayerGlobal = true
					break
				end
			end
		end
	end

	-- LOOP PRINCIPAL DE POSICIONAMIENTO
	-- Procesar TODOS los objetos cada frame — el costo por objeto es bajo
	-- (solo una asignación de Vector3 a bp.Position).
	-- Con 5000 objetos a 60fps esto es 300k asignaciones/seg, perfectamente manejable.
	local total = #selectedObjects
	if total > 0 then
		-- Pre-calcular constantes fuera del loop
		local hrpPos    = HRP.Position
		local hrpRight  = HRP.CFrame.RightVector
		local hrpLook   = HRP.CFrame.LookVector
		local hrpCF     = HRP.CFrame
		local heightOff = zConfig.heightOffset
		local bpP_val   = zConfig.bpP
		local bpD_val   = zConfig.bpD
		local sp        = blockSpacing
		local tNow      = tick() % (2 * math.pi * 100)  -- evitar float gigante en órbita

		-- P/D para objetos lejanos: mucho más alto para compensar ownership lejano
		local bpP_far = math.max(bpP_val * 80, 1000000)  -- 80x para objetos lejanos
		local bpD_far = math.max(bpD_val * 40, 25000)

		local ballCenter, ballRadius
		if ballMode then
			ballRadius = math.max(1.5, (total ^ (1/3)) * 1.5)
			ballCenter = hrpPos + hrpLook * 20 + Vector3.new(0, heightOff, 0)
		end

		local activeCells
		if drawMode then
			activeCells = {}
			for row = 1, gridRows do
				for col = 1, gridCols do
					if drawGrid[row][col] then
						activeCells[#activeCells+1] = {row=row, col=col}
					end
				end
			end
		end

		-- Modos que fuerzan CanCollide = false
		local modeForceNoCollide = ballMode or drawMode or orbitActive

		for i = 1, total do
			local object = selectedObjects[i]
			if not object or not object.Parent then continue end

			-- CanCollide: respetar el estado guardado por K, excepto en modos especiales
			local desiredCollide
			if modeForceNoCollide then
				desiredCollide = false
			else
				-- collisionStates[object] = true/false según lo que el usuario puso con K
				-- nil = nunca se tocó = mantener colisión ON por defecto
				local stored = collisionStates[object]
				desiredCollide = (stored == nil) and true or stored
				-- Si hay un jugador cerca, quitar colisión para no ser lanzado
				if nearPlayerGlobal then desiredCollide = false end
			end
			if object.CanCollide ~= desiredCollide then
				object.CanCollide = desiredCollide
			end

			-- NetworkOwnership: asegurarse de que el cliente local tenga control
			-- Solo intentar cuando el BP se va a crear o ya existe
			local bpName = "FloatBP_" .. i
			local bp = object:FindFirstChild(bpName)

			if not bp or bp.Parent ~= object then
				-- Limpiar BPs viejos de este objeto (índice cambió o huérfano)
				for _, child in ipairs(object:GetChildren()) do
					if child.Name:match("^FloatBP_") then child:Destroy() end
				end
				-- Tomar network ownership antes de crear el BP
				pcall(function()
					if object:CanSetNetworkOwnership() then
						object:SetNetworkOwner(LocalPlayer)
					end
				end)
				bp = Instance.new("BodyPosition")
				bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
				bp.P = bpP_val
				bp.D = bpD_val
				bp.Name = bpName
				bp.Position = object.Position
				bp.Parent = object
				bodyPositions[object] = bp
			end

			-- P/D dinámico: distancia² para evitar sqrt
			local dx = object.Position.X - hrpPos.X
			local dy = object.Position.Y - hrpPos.Y
			local dz = object.Position.Z - hrpPos.Z
			local dist2 = dx*dx + dy*dy + dz*dz
			if dist2 > 400 then  -- >20 studs: fuerza máxima
				if bp.P ~= bpP_far then bp.P = bpP_far; bp.D = bpD_far end
			else
				if bp.P ~= bpP_val then bp.P = bpP_val; bp.D = bpD_val end
			end

			-- Posición destino
			local slot = objectSlots[object] or i
			local targetPos

			if drawMode and activeCells then
				if #activeCells == 0 then
					targetPos = (hrpCF * CFrame.new(0, 2, -10)).Position
				else
					local cell = activeCells[((i-1) % #activeCells) + 1]
					targetPos = (hrpCF * CFrame.new(
						(cell.col - gridCols/2) * sp,
						-(cell.row - gridRows/2) * sp + 2,
						-10
					)).Position
				end
			elseif roofMode then
				if i == 1 then
					targetPos = hrpPos + Vector3.new(0, sp * 3, 0)
				else
					local ri = i - 2
					targetPos = hrpPos + Vector3.new(
						(ri % 9 - 4) * sp,
						sp * 2.5,
						(math.floor(ri / 9) - 4) * sp
					)
				end
			elseif objectsGrouped then
				targetPos = hrpPos + hrpLook * 15
			elseif orbitActive then
				local angle = tNow * 7 + (i-1) * (2 * math.pi / total)
				targetPos = hrpPos + Vector3.new(math.cos(angle)*sp, heightOff, math.sin(angle)*sp)
			elseif rightCtrlGrouped then
				targetPos = hrpPos + Vector3.new(0, heightOff, 0)
			elseif ballMode then
				local phi   = math.acos(1 - 2*(i/total))
				local theta = math.pi*(1+math.sqrt(5))*i
				targetPos = ballCenter + Vector3.new(
					ballRadius*math.sin(phi)*math.cos(theta),
					ballRadius*math.sin(phi)*math.sin(theta),
					ballRadius*math.cos(phi)
				)
			elseif wallMode then
				targetPos = (hrpCF * CFrame.new(
					math.floor((i-1)/3)*sp - 2,
					((i-1)%3)*sp - 4,
					-15
				)).Position
			else
				local side = (slot % 2 == 0) and sp or -sp
				targetPos = hrpPos + hrpRight * side + Vector3.new(0, heightOff, 0)
			end

			bp.Position = targetPos
		end
	end

	-- ── BRIDGE MODE ──────────────────────────────────────────────────────────
	if bridgeMode and #bridgeAnchors > 0 and HRP and HRP.Parent then
		local look = HRP.CFrame.LookVector
		local absx, absz = math.abs(look.X), math.abs(look.Z)
		if absx > absz then
			bridgeDir = Vector3.new(look.X > 0 and 1 or -1, 0, 0)
		else
			bridgeDir = Vector3.new(0, 0, look.Z > 0 and 1 or -1)
		end

		local firstPart = bridgeAnchors[1]
		local partLen   = (firstPart and firstPart.Size.Magnitude) or 4
		local stepSize  = partLen + 0.05
		local halfH     = (firstPart and firstPart.Size.Y / 2) or 0.5
		local bridgeY   = HRP.Position.Y - 3 - halfH  -- suelo bajo el jugador

		local n = #bridgeAnchors

		if bridgePhase == "bridge" then
			-- Auto-avance: cuando el jugador llega sobre el penúltimo bloque,
			-- el primero salta al frente
			if n >= 2 then
				local secondLast = bridgeAnchors[n - 1]
				if secondLast then
					local delta   = HRP.Position - secondLast.Position
					local proj    = delta:Dot(bridgeDir)
					local lateral = (delta - bridgeDir * proj).Magnitude
					if math.abs(proj) < stepSize * 1.2 and lateral < stepSize * 1.8 then
						local last   = bridgeAnchors[n]
						local newPos = last.Position + bridgeDir * stepSize
						local first  = table.remove(bridgeAnchors, 1)
						first.CFrame = CFrame.new(Vector3.new(newPos.X, bridgeY, newPos.Z))
						table.insert(bridgeAnchors, first)
					end
				end
			end
			-- Mantener anclados y corregir deriva vertical
			for _, part in ipairs(bridgeAnchors) do
				if part and part.Parent then
					part.Anchored = true
					if math.abs(part.Position.Y - bridgeY) > 0.6 then
						part.CFrame = CFrame.new(part.Position.X, bridgeY, part.Position.Z)
					end
				end
			end

		elseif bridgePhase == "stairs" then
			-- Fase escalera: igual que puente pero cada bloque nuevo sube un escalón
			local stairH = (firstPart and firstPart.Size.Y) or 1
			if n >= 2 then
				local secondLast = bridgeAnchors[n - 1]
				if secondLast then
					local delta   = HRP.Position - secondLast.Position
					local proj    = delta:Dot(bridgeDir)
					local lateral = (delta - bridgeDir * proj).Magnitude
					if math.abs(proj) < stepSize * 1.2 and lateral < stepSize * 1.8 then
						local last   = bridgeAnchors[n]
						local newPos = last.Position + bridgeDir * stepSize + Vector3.new(0, stairH, 0)
						local first  = table.remove(bridgeAnchors, 1)
						first.CFrame = CFrame.new(newPos)
						table.insert(bridgeAnchors, first)
					end
				end
			end
			for _, part in ipairs(bridgeAnchors) do
				if part and part.Parent then part.Anchored = true end
			end
		end
	end
	-- ─────────────────────────────────────────────────────────────────────────
end)

-- H + Click: sistema de guardado
-- Mientras H está presionado: cada click agrega el modelo raíz a hPending (naranja, colisión intacta)
-- Al soltar H: los pendientes se guardan (bajan 10 studs, siguen X/Z del jugador)
-- H + Click cuando ya hay guardados: los restaura uno por uno subiéndolos

Mouse.Button1Down:Connect(function()
	-- Si el modo mover está activo, los clicks son para las flechas — no hacer nada más
	if moveMode then return end

	if UserInputService:IsKeyDown(Enum.KeyCode.H) then
		if Mouse.Target then
			local target = Mouse.Target
			if not target or not target.Parent then return end
			if target:IsDescendantOf(Character) then return end
			if target.Parent:FindFirstChild("Humanoid") then return end
			if target.Anchored then return end

			-- Buscar si hay algún grupo con modo open activo
			local openGroup = nil
			for _, g in ipairs(hPending) do
				if g.open then openGroup = g; break end
			end

			local existingGroup = hFindGroup(target)

			if existingGroup then
				-- Click en una parte que ya pertenece a un grupo
				if not existingGroup.scanned then
					-- 2do click: escanear conexiones en background para no lagear
					existingGroup.scanned = true
					existingGroup.open = false
					task.spawn(function()
						local connected = scanConnectedParts(target)
						local newCount = 0
						for _, cp in ipairs(connected) do
							local alreadyIn = false
							for _, ep in ipairs(existingGroup.parts) do
								if ep == cp then alreadyIn = true; break end
							end
							if not alreadyIn and not cp.Anchored and not isPlayerPart(cp) then
								for i, sel in ipairs(selectedObjects) do
									if sel == cp then table.remove(selectedObjects, i); break end
								end
								for _, child in pairs(cp:GetChildren()) do
									if child.Name:match("^FloatBP_") or child.Name:match("^StabilizeGyro_") then
										child:Destroy()
									end
								end
								local oldBox = cp:FindFirstChildOfClass("SelectionBox")
								if oldBox then oldBox:Destroy() end
								local oBox = Instance.new("SelectionBox")
								oBox.Adornee = cp
								oBox.Color3 = Color3.fromRGB(255, 140, 0)
								oBox.LineThickness = 0.18
								oBox.SurfaceTransparency = 0.7
								oBox.SurfaceColor3 = Color3.fromRGB(255, 140, 0)
								oBox.Parent = cp
								table.insert(existingGroup.parts, cp)
								newCount = newCount + 1
							end
						end
						print("🔍 Escaneado: " .. #existingGroup.parts .. " partes (" .. newCount .. " nuevas) — clickeá de nuevo para agregar manualmente")
					end)
				elseif not existingGroup.open then
					-- 3er click: abrir grupo para agregar UNA parte manual
					existingGroup.open = true
					for _, part in ipairs(existingGroup.parts) do
						if part and part.Parent then
							local box = part:FindFirstChildOfClass("SelectionBox")
							if box then
								box.Color3 = Color3.fromRGB(255, 255, 0)
								box.SurfaceColor3 = Color3.fromRGB(255, 255, 0)
							end
						end
					end
					print("✏️ Grupo ABIERTO (" .. #existingGroup.parts .. " partes) — clickeá UNA parte para agregarla")
				else
					-- Click en parte del propio grupo estando abierto: no hacer nada
					print("⚠️ Esa parte ya está en el grupo — clickeá una parte NUEVA para agregarla")
				end

			elseif openGroup then
				-- Hay un grupo abierto: agregar UNA parte nueva y cerrar automáticamente
				local alreadyIn = false
				for _, ep in ipairs(openGroup.parts) do
					if ep == target then alreadyIn = true; break end
				end
				if not alreadyIn and not isPlayerPart(target) then
					for i, sel in ipairs(selectedObjects) do
						if sel == target then table.remove(selectedObjects, i); break end
					end
					for _, child in pairs(target:GetChildren()) do
						if child.Name:match("^FloatBP_") or child.Name:match("^StabilizeGyro_") then
							child:Destroy()
						end
					end
					local oldBox = target:FindFirstChildOfClass("SelectionBox")
					if oldBox then oldBox:Destroy() end
					-- Caja naranja directamente (ya se cierra solo)
					local oBox = Instance.new("SelectionBox")
					oBox.Adornee = target
					oBox.Color3 = Color3.fromRGB(255, 140, 0)
					oBox.LineThickness = 0.18
					oBox.SurfaceTransparency = 0.7
					oBox.SurfaceColor3 = Color3.fromRGB(255, 140, 0)
					oBox.Parent = target
					table.insert(openGroup.parts, target)

					-- Cerrar el grupo: volver todas las cajas a naranja
					openGroup.open = false
					for _, part in ipairs(openGroup.parts) do
						if part and part.Parent then
							local box = part:FindFirstChildOfClass("SelectionBox")
							if box then
								box.Color3 = Color3.fromRGB(255, 140, 0)
								box.SurfaceColor3 = Color3.fromRGB(255, 140, 0)
							end
						end
					end
					print("➕ Parte agregada — total: " .. #openGroup.parts .. ". 3er click de nuevo para agregar otra.")
				end

			else
				-- 1er click: nuevo grupo de una sola parte
				local alreadySaved = false
				for _, e in ipairs(savedObjects) do
					for _, ep in ipairs(e.parts) do
						if ep == target then alreadySaved = true; break end
					end
					if alreadySaved then break end
				end

				if not alreadySaved then
					for i, sel in ipairs(selectedObjects) do
						if sel == target then table.remove(selectedObjects, i); break end
					end
					for _, child in pairs(target:GetChildren()) do
						if child.Name:match("^FloatBP_") or child.Name:match("^StabilizeGyro_") then
							child:Destroy()
						end
					end
					local oldBox = target:FindFirstChildOfClass("SelectionBox")
					if oldBox then oldBox:Destroy() end
					local orangeBox = Instance.new("SelectionBox")
					orangeBox.Adornee = target
					orangeBox.Color3 = Color3.fromRGB(255, 140, 0)
					orangeBox.LineThickness = 0.18
					orangeBox.SurfaceTransparency = 0.7
					orangeBox.SurfaceColor3 = Color3.fromRGB(255, 140, 0)
					orangeBox.Parent = target

					table.insert(hPending, { anchor = target, parts = {target}, scanned = false, open = false })
					print("🟠 1er click — marcado. 2do click = escanear conexiones. Soltá H para guardar solo esta.")
				end
			end
		end
	elseif UserInputService:IsKeyDown(Enum.KeyCode.L) then
		isDragging = true
		quickSaveMode = UserInputService:IsKeyDown(Enum.KeyCode.H)
		dragStartPos = UserInputService:GetMouseLocation()
		dragFrame.Position = UDim2.new(0, dragStartPos.X, 0, dragStartPos.Y)
		dragFrame.Size = UDim2.new(0, 0, 0, 0)
		dragFrame.Visible = true
		if quickSaveMode then
			dragFrame.BackgroundColor3 = Color3.fromRGB(255, 140, 0)  -- naranja = modo guardar
			print("💾 Arrastre de GUARDADO RÁPIDO iniciado (H+L)...")
		else
			dragFrame.BackgroundColor3 = Color3.fromRGB(0, 120, 255)
			print("🖱️ Iniciando selección por arrastre...")
		end
	elseif UserInputService:IsKeyDown(Enum.KeyCode.X) and Mouse.Target and abilEnabled.mover then
		local target = Mouse.Target
		if target and target.Parent
			and not target:IsDescendantOf(Character)
			and not target.Parent:FindFirstChild("Humanoid")
			and _G.activateMoveHandles then
			-- Acumular objetos: si ya hay modo mover, agregar al grupo
			local objList = {}
			if _G.moveMode and _G.moveObjectsRef and #_G.moveObjectsRef > 0 then
				for _, o in ipairs(_G.moveObjectsRef) do table.insert(objList, o) end
			end
			local already = false
			for _, o in ipairs(objList) do if o == target then already = true; break end end
			if not already then table.insert(objList, target) end
			_G.activateMoveHandles(objList)
			print("✦ X+Click — " .. #objList .. " objeto(s) en modo mover")
		end
	elseif UserInputService:IsKeyDown(Enum.KeyCode.B) and Mouse.Target then 
		local target = Mouse.Target
		if target and target.Parent then
			if not target.Anchored and not target:IsDescendantOf(Character) and not target.Parent:FindFirstChild("Humanoid") then
				selectObject(target)
				print("✓ OBJETO SELECCIONADO: " .. target.Name)
			end
		end
	elseif UserInputService:IsKeyDown(Enum.KeyCode.U) and Mouse.Target and abilEnabled.intercambio then
		-- U + Click: marcar objeto para INTERCAMBIO (aura celeste)
		local target = Mouse.Target
		if not target or not target.Parent then return end
		if target:IsDescendantOf(Character) then return end
		if target.Parent:FindFirstChildOfClass("Humanoid") then return end

		-- Si ya había un objeto marcado, desmarcarlo primero
		if swapObject then
			if swapBox and swapBox.Parent then swapBox:Destroy(); swapBox = nil end
			if swapObject == target then
				-- Click en el mismo objeto = desmarcar
				swapObject = nil
				swapMode = false
				-- Actualizar label
				local swapLbl = playerGui:FindFirstChild("TelekinesisGUI") and
					playerGui.TelekinesisGUI.MainPanel:FindFirstChild("SwapInfoBtn")
				print("🔵 Intercambio cancelado")
				return
			end
		end

		-- Marcar nuevo objeto
		swapObject = target
		swapMode   = true

		-- Aura CELESTE
		if swapBox and swapBox.Parent then swapBox:Destroy() end
		swapBox = Instance.new("SelectionBox")
		swapBox.Adornee = target
		swapBox.Color3 = Color3.fromRGB(0, 220, 255)
		swapBox.LineThickness = 0.22
		swapBox.SurfaceTransparency = 0.55
		swapBox.SurfaceColor3 = Color3.fromRGB(0, 220, 255)
		swapBox.Parent = target

		print("🔵 Intercambio marcado: " .. target.Name .. " — presioná U (sin click) para intercambiar posición")
	elseif throwPhase > 0 then
		throwObjectsOneByOne()
	elseif UserInputService:IsKeyDown(Enum.KeyCode.Z) and abilEnabled.lluvia then
		rainTargetPoint = Mouse.Hit.p
		if rainTargetPart then rainTargetPart:Destroy() end
		rainTargetPart = Instance.new("Part")
		rainTargetPart.Name = "RainTarget"
		rainTargetPart.Shape = Enum.PartType.Ball
		rainTargetPart.Size = Vector3.new(2, 2, 2)
		rainTargetPart.Color = Color3.fromRGB(255, 200, 0)
		rainTargetPart.Material = Enum.Material.Neon
		rainTargetPart.CanCollide = false
		rainTargetPart.CFrame = CFrame.new(rainTargetPoint)
		rainTargetPart.TopSurface = Enum.SurfaceType.Smooth
		rainTargetPart.BottomSurface = Enum.SurfaceType.Smooth
		rainTargetPart.Anchored = true
		rainTargetPart.Parent = workspace
		print("🎯 Punto de lluvia establecido")
	end
end)

Mouse.Button1Up:Connect(function()
	if not isDragging then return end
	isDragging = false
	dragFrame.Visible = false
	dragFrame.BackgroundColor3 = Color3.fromRGB(0, 120, 255)

	local mousePos = UserInputService:GetMouseLocation()
	local startPos = dragStartPos
	dragStartPos   = nil
	if not startPos then return end

	local minX = math.min(startPos.X, mousePos.X)
	local maxX = math.max(startPos.X, mousePos.X)
	local minY = math.min(startPos.Y, mousePos.Y)
	local maxY = math.max(startPos.Y, mousePos.Y)
	if (maxX - minX) < 4 or (maxY - minY) < 4 then return end

	local camera   = workspace.CurrentCamera
	-- Spatial pre-filter: solo partes dentro del frustum aproximado de la camara
	-- Evita iterar todo workspace (puede ser 50k+ instancias en mapas grandes)
	local allParts = {}
	do
		local overlapP = OverlapParams.new()
		overlapP.FilterType = Enum.RaycastFilterType.Exclude
		overlapP.FilterDescendantsInstances = {Character}
		overlapP.MaxParts = 8000
		local camCF   = camera.CFrame
		local camDist = 700
		local boxCF   = camCF * CFrame.new(0, 0, -camDist/2)
		local boxSize = Vector3.new(camDist*1.5, camDist, camDist)
		local ok = pcall(function()
			allParts = workspace:GetPartBoundsInBox(boxCF, boxSize, overlapP)
		end)
		if not ok or #allParts == 0 then
			-- Fallback: hijos directos hasta depth 3 (evita profundidad infinita)
			local function grab(inst, d)
				if d > 3 then return end
				for _, c in ipairs(inst:GetChildren()) do
					if c:IsA("BasePart") then allParts[#allParts+1] = c
					elseif c:IsA("Model") or c:IsA("Folder") then grab(c, d+1) end
				end
			end
			grab(workspace, 0)
		end
	end

	if quickSaveMode then
		quickSaveMode = false
		local seenParts = {}
		local groups    = {}
		for _, obj in ipairs(allParts) do
			if not obj:IsA("BasePart") then continue end
			if seenParts[obj] then continue end
			if not isSelectableForRect(obj) then continue end
			local sp, on = camera:WorldToViewportPoint(obj.Position)
			if not on or sp.Z <= 0 then continue end
			if sp.X < minX or sp.X > maxX or sp.Y < minY or sp.Y > maxY then continue end
			local connected = scanConnectedParts(obj)
			for _, p in ipairs(connected) do seenParts[p] = true end
			groups[#groups+1] = { anchor = connected[1], parts = connected }
		end
		if #groups == 0 then print("⚠️ Sin objetos"); return end
		local frozenY = HRP.Position.Y - 10
		for _, group in ipairs(groups) do
			local anchor = group.anchor
			if not anchor or not anchor.Parent then continue end
			for _, part in ipairs(group.parts) do if part and part.Parent then part.CanCollide = false end end
			for _, part in ipairs(group.parts) do
				if part and part.Parent then
					local box = part:FindFirstChildOfClass("SelectionBox") or Instance.new("SelectionBox")
					box.Adornee=part; box.Parent=part
					box.Color3=Color3.fromRGB(255,140,0); box.LineThickness=0.1; box.SurfaceTransparency=0.8
					table.insert(savedObjectBoxes, box)
				end
			end
			local tempWelds = {}
			for _, part in ipairs(group.parts) do
				if part ~= anchor and part and part.Parent then
					pcall(function()
						local w=Instance.new("WeldConstraint"); w.Name="SaveGroupWeld"; w.Part0=anchor; w.Part1=part; w.Parent=anchor
						table.insert(tempWelds,w)
					end)
				end
			end
			local bp=Instance.new("BodyPosition"); bp.MaxForce=Vector3.new(math.huge,math.huge,math.huge)
			bp.P=18000; bp.D=900; bp.Name="SavedBP"
			bp.Position=Vector3.new(HRP.Position.X,frozenY,HRP.Position.Z)
			pcall(function() if anchor:CanSetNetworkOwnership() then anchor:SetNetworkOwner(LocalPlayer) end end)
			bp.Parent=anchor
			local isItem=(#group.parts==1)
			local entryName=isItem and ("Item "..(savedItemCounter+1)) or ("Conjunto "..(savedGroupCounter+1))
			if isItem then savedItemCounter+=1 else savedGroupCounter+=1 end
			local entry={anchor=anchor,parts=group.parts,savedY=frozenY,tempWelds=tempWelds,name=entryName}
			table.insert(savedObjects,entry)
			for _, part in ipairs(group.parts) do savedPartsSet[part]=true end
			createInventoryTool(entry)
		end
		isSavingMode=true
		print("💾 GUARDADO RÁPIDO: "..#groups.." grupo(s)")
	else
		quickSaveMode = false
		local seenParts = {}
		local baseIdx   = #selectedObjects
		local toSelect  = {}

		for _, obj in ipairs(allParts) do
			if not obj:IsA("BasePart") then continue end
			if seenParts[obj] then continue end
			if not isSelectableForRect(obj) then continue end
			local sp, on = camera:WorldToViewportPoint(obj.Position)
			if not on or sp.Z <= 0 then continue end
			if sp.X < minX or sp.X > maxX or sp.Y < minY or sp.Y > maxY then continue end
			local connected = scanConnectedParts(obj)
			for _, p in ipairs(connected) do seenParts[p] = true end
			local anchor = connected[1]
			if not anchor or not anchor.Parent then continue end
			if selectedSet[anchor] then continue end
			if not isValidObject(anchor) then continue end
			toSelect[#toSelect+1] = anchor
		end

		for k, obj in ipairs(toSelect) do
			if selectedSet[obj] then continue end
			local idx = baseIdx + k
			table.insert(selectedObjects, obj)
			selectedSet[obj]=true; allSelectedEver[obj]=true; collisionStates[obj]=true; objectSlots[obj]=idx
			if not obj:FindFirstChildOfClass("SelectionBox") then
				local box=Instance.new("SelectionBox"); box.Adornee=obj; box.Parent=obj
				box.Color3=Color3.fromRGB(0,255,100); box.LineThickness=0.12; box.SurfaceTransparency=1.0
			end
			pcall(function() if obj:CanSetNetworkOwnership() then obj:SetNetworkOwner(LocalPlayer) end end)
			for _, child in ipairs(obj:GetChildren()) do
				if child.Name:match("^FloatBP_") or child.Name:match("^StabilizeGyro_") then child:Destroy() end
			end
			local side=(idx%2==0) and blockSpacing or -blockSpacing
			local bp=Instance.new("BodyPosition"); bp.MaxForce=Vector3.new(math.huge,math.huge,math.huge)
			bp.P=zConfig.bpP; bp.D=zConfig.bpD; bp.Name="FloatBP_"..idx
			bp.Position=HRP.Position+HRP.CFrame.RightVector*side+Vector3.new(0,zConfig.heightOffset,0)
			bp.Parent=obj; bodyPositions[obj]=bp
		end
		print("✅ L-drag: "..#toSelect.." seleccionados ("..#selectedObjects.." total)")
	end
end)


RunService.RenderStepped:Connect(function()
	if isDragging and dragStartPos then
		local mousePos = UserInputService:GetMouseLocation()
		local minX = math.min(dragStartPos.X, mousePos.X)
		local minY = math.min(dragStartPos.Y, mousePos.Y)
		local width = math.abs(mousePos.X - dragStartPos.X)
		local height = math.abs(mousePos.Y - dragStartPos.Y)
		
		dragFrame.Position = UDim2.new(0, minX, 0, minY)
		dragFrame.Size = UDim2.new(0, width, 0, height)
	end
end)

-- Mantener adornee centrado en los objetos del modo mover
RunService.RenderStepped:Connect(function()
	if moveMode and moveAdornee and moveAdornee.Parent and not _G.moveDragging then
		local c = Vector3.new(0, 0, 0)
		local n = 0
		-- moveObjects está en scope local, accedemos via _G
		local mo = _G.moveObjectsRef
		if mo then
			for _, obj in ipairs(mo) do
				if obj and obj.Parent then
					c = c + obj.Position
					n = n + 1
				end
			end
			if n > 0 then
				moveAdornee.CFrame = CFrame.new(c / n)
			end
		end
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	
	if input.KeyCode == Enum.KeyCode.Q then
		if #selectedObjects == 0 then return end
		throwPhase = throwPhase + 1
		if throwPhase > 5 then throwPhase = 0 end
		local labels = {"OFF", "FASE 1 (1x)", "FASE 2 (4x)", "FASE 3 (8x)", "FASE 4 (16x)", "FASE 5 (32x)"}
		print("🔫 Disparo: " .. labels[throwPhase + 1])
	elseif input.KeyCode == Enum.KeyCode.E then
		if not abilEnabled.puente then
			-- habilidad desactivada, no hacer nada
		elseif not bridgeMode then
			-- Activar puente
			if #selectedObjects == 0 then return end
			bridgeMode  = true
			bridgePhase = "bridge"
			bridgeAnchors = {}
			for _, obj in ipairs(selectedObjects) do
				if obj and obj.Parent then table.insert(bridgeAnchors, obj) end
			end
			for _, obj in ipairs(bridgeAnchors) do
				for _, child in pairs(obj:GetChildren()) do
					if child.Name:match("^FloatBP_") or child.Name:match("^StabilizeGyro_") then
						child:Destroy()
					end
				end
				local selBox = obj:FindFirstChildOfClass("SelectionBox")
				if selBox then selBox:Destroy() end
				objectSlots[obj] = nil
			end
			selectedObjects = {}; selectedSet = {}
			local look = HRP.CFrame.LookVector
			if math.abs(look.X) > math.abs(look.Z) then
				bridgeDir = Vector3.new(look.X > 0 and 1 or -1, 0, 0)
			else
				bridgeDir = Vector3.new(0, 0, look.Z > 0 and 1 or -1)
			end
			local bridgeY = HRP.Position.Y - 2
			for idx, part in ipairs(bridgeAnchors) do
				part.Anchored   = true
				part.CanCollide = true
				local offset = bridgeDir * ((idx - 1) * (part.Size.X + 0.1) + 10)
				part.CFrame = CFrame.new(HRP.Position + offset + Vector3.new(0, bridgeY - HRP.Position.Y, 0))
			end
			print("🌉 PUENTE — saltá para ESCALERA, mantené E + saltá para desactivar")
		elseif bridgePhase == "bridge" then
			-- Puente → Escalera
			bridgePhase = "stairs"
			print("🪜 ESCALERA — mantené E + saltá para desactivar")
		else
			-- En escalera: E solo → volver a puente
			bridgePhase = "bridge"
			print("🌉 ESCALERA → PUENTE")
		end
	elseif input.KeyCode == Enum.KeyCode.P then
		if not abilEnabled.bola then
			-- habilidad desactivada
		elseif not ballMode then
			-- 1er press: activar bola
			if #selectedObjects == 0 then return end
			ballMode = true
			print("🟣 BOLA ACTIVADA — " .. #selectedObjects .. " bloques. Presioná P de nuevo para lanzar.")
		else
			-- 2do press: lanzar TODO hacia adelante junto
			ballMode = false
			local launchDir = HRP.CFrame.LookVector
			for _, obj in ipairs(selectedObjects) do
				if obj and obj.Parent then
					for _, child in pairs(obj:GetChildren()) do
						if child:IsA("BodyPosition") or child:IsA("BodyGyro") or child:IsA("BodyVelocity") then
							child:Destroy()
						end
					end
					-- Limpiar SelectionBox para que no quede verde al volar
					local box = obj:FindFirstChildOfClass("SelectionBox")
					if box then box:Destroy() end
					-- Restaurar colisión ANTES de lanzar (no quitarla)
					obj.CanCollide = true
					collisionStates[obj] = true
					obj.Velocity = launchDir * 3000  -- 5x (600 * 5)
					objectSlots[obj] = nil
				end
			end
			local count = #selectedObjects
			selectedObjects = {}; selectedSet = {}
			print("🟣 BOLA LANZADA — " .. count .. " bloques hacia adelante a 16x")
		end
	elseif input.KeyCode == Enum.KeyCode.R then if abilEnabled.pared then wallMode = not wallMode end
	elseif input.KeyCode == Enum.KeyCode.K then
		-- Toggle colisión en todos los seleccionados y en modo mover
		mCollideState = not mCollideState
		local targets = {}
		for _, o in ipairs(selectedObjects) do targets[#targets+1] = o end
		if _G.moveMode and _G.moveObjectsRef then
			for _, o in ipairs(_G.moveObjectsRef) do targets[#targets+1] = o end
		end
		for _, obj in ipairs(targets) do
			if obj and obj.Parent then
				obj.CanCollide = mCollideState
				collisionStates[obj] = mCollideState
			end
		end
		print(mCollideState and "💥 Colisión ON" or "👻 Colisión OFF")
	elseif input.KeyCode == Enum.KeyCode.G then 
		if abilEnabled.techo then
		roofMode = not roofMode
		drawMode = false
		if roofMode then print("🏠 MODO TECHO ACTIVADO") else print("🏠 Modo TECHO DESACTIVADO") end
		end
	elseif input.KeyCode == Enum.KeyCode.F then
		-- Snapshot ANTES de deselectAll (que vaciaría selectedObjects)
		local snapshot = {}
		for obj, _ in pairs(allSelectedEver) do
			if obj and obj.Parent then
				table.insert(snapshot, obj)
			end
		end
		deselectAll()
		-- Limpiar deletedObjects para que los objetos del snapshot sean re-seleccionables
		deletedObjects = {}
		local reselectedCount = 0
		for _, obj in ipairs(snapshot) do
			if obj and obj.Parent and selectObject(obj) then
				reselectedCount = reselectedCount + 1
			end
		end
		print("↩️ Reseleccionados " .. reselectedCount .. " objetos")
	elseif input.KeyCode == Enum.KeyCode.Space then
		if bridgeMode and UserInputService:IsKeyDown(Enum.KeyCode.E) then
			-- Mantener E + saltar = desactivar completamente
			for _, part in ipairs(bridgeAnchors) do
				if part and part.Parent then
					part.Anchored   = false
					part.CanCollide = true
				end
			end
			bridgeAnchors = {}
			bridgeMode    = false
			bridgePhase   = "bridge"
			print("🌉 PUENTE DESACTIVADO")
		elseif bridgeMode and bridgePhase == "bridge" then
			-- Saltar en puente → escalera
			bridgePhase = "stairs"
			print("🪜 ESCALERA — E para volver a puente, E+saltar para desactivar")
		end
	elseif input.KeyCode == Enum.KeyCode.LeftShift then 
		if UserInputService:IsKeyDown(Enum.KeyCode.RightShift) then objectsGrouped = not objectsGrouped end
	elseif input.KeyCode == Enum.KeyCode.RightControl then
		if rightCtrlGrouped then
			local targetPos = HRP.Position + HRP.CFrame.LookVector * 100
			-- Capturar lista y vaciar ANTES de aplicar velocidad
			local toThrow = selectedObjects
			selectedObjects = {}; selectedSet = {}
			rightCtrlGrouped = false
			for _, object in pairs(toThrow) do
				if object and object.Parent then
					for _, child in pairs(object:GetChildren()) do
						if child:IsA("BodyPosition") or child:IsA("BodyVelocity") or child:IsA("BodyGyro") then
							child:Destroy()
						end
					end
					local direction = (targetPos - object.Position).Unit
					object.Velocity = direction * 250
				end
			end
			print("💥 Objetos LANZADOS")
		else
			for i, object in pairs(selectedObjects) do
				if object and object.Parent then
					local bp = createOrUpdateBodyPosition(object, i)
					object.Velocity = Vector3.new(0, 0, 0)
					object.RotVelocity = Vector3.new(0, 0, 0)
					bp.Position = HRP.Position + HRP.CFrame.LookVector * 10
				end
			end
			print("🔗 Objetos MOVIDOS 10 STUDS")
			rightCtrlGrouped = true
		end
	elseif input.KeyCode == Enum.KeyCode.S and UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
		if #selectedObjects == 0 then
			print("⚠️ Ctrl+S: no hay objetos seleccionados")
			return
		end

		-- Capturar snapshot y vaciar selectedObjects ANTES de todo
		-- para que el Heartbeat no pise las posiciones mientras guardamos
		local toSave = {}
		for _, obj in ipairs(selectedObjects) do
			if obj and obj.Parent then table.insert(toSave, obj) end
		end
		selectedObjects = {}; selectedSet = {}
		objectSlots = {}

		-- Destruir BPs/Gyros del Heartbeat que pudieran quedar
		for _, obj in ipairs(toSave) do
			for _, child in ipairs(obj:GetChildren()) do
				if child.Name:match("^FloatBP_") or child.Name:match("^StabilizeGyro_") then
					child:Destroy()
				end
			end
		end

		-- Detectar grupos weldados usando scanConnectedParts (detecta TODO lo conectado,
		-- incluso partes fuera de la selección original)
		local visited = {}
		local groups  = {}

		for _, obj in ipairs(toSave) do
			if not visited[obj] then
				-- scanConnectedParts escanea todos los welds del objeto y sus conectados
				local connected = scanConnectedParts(obj)
				for _, p in ipairs(connected) do visited[p] = true end
				table.insert(groups, { anchor = obj, parts = connected })
			end
		end

		-- Guardar cada grupo
		local frozenY = HRP.Position.Y - 10
		local savedCount = 0

		for _, group in ipairs(groups) do
			local anchor = group.anchor
			if not anchor or not anchor.Parent then continue end

			for _, part in ipairs(group.parts) do
				if part and part.Parent then part.CanCollide = false end
			end

			local tempWelds = {}
			for _, part in ipairs(group.parts) do
				if part ~= anchor and part and part.Parent then
					pcall(function()
						local w = Instance.new("WeldConstraint")
						w.Name = "SaveGroupWeld"
						w.Part0 = anchor
						w.Part1 = part
						w.Parent = anchor
						table.insert(tempWelds, w)
					end)
				end
			end

			pcall(function()
				if anchor:CanSetNetworkOwnership() then
					anchor:SetNetworkOwner(LocalPlayer)
				end
			end)

			local bp = Instance.new("BodyPosition")
			bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
			bp.P = 18000
			bp.D = 900
			bp.Name = "SavedBP"
			bp.Position = Vector3.new(HRP.Position.X, frozenY, HRP.Position.Z)
			bp.Parent = anchor

			-- SelectionBox NARANJA en todas las partes del grupo
			for _, part in ipairs(group.parts) do
				if part and part.Parent then
					local box = part:FindFirstChildOfClass("SelectionBox")
					if box then
						box.Color3 = Color3.fromRGB(255, 140, 0)
						box.SurfaceColor3 = Color3.fromRGB(255, 140, 0)
						box.SurfaceTransparency = 0.6
					else
						local newBox = Instance.new("SelectionBox")
						newBox.Adornee = part
						newBox.Color3 = Color3.fromRGB(255, 140, 0)
						newBox.LineThickness = 0.15
						newBox.SurfaceTransparency = 0.6
						newBox.SurfaceColor3 = Color3.fromRGB(255, 140, 0)
						newBox.Parent = part
						box = newBox
					end
					table.insert(savedObjectBoxes, box)
				end
			end

			local entry = {
				anchor    = anchor,
				parts     = group.parts,
				savedY    = frozenY,
				tempWelds = tempWelds,
				name      = "",
			}
			table.insert(savedObjects, entry)
			-- Registrar en Set
			for _, part in ipairs(group.parts) do
				savedPartsSet[part] = true
			end
			createInventoryTool(entry)
			savedCount = savedCount + 1
		end

		print("💾 Ctrl+S — " .. savedCount .. " grupo(s) guardados (" .. #toSave .. " seleccionados)")
		updateSacaTodo()

	elseif input.KeyCode == Enum.KeyCode.L and UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
		-- CTRL+L: abrir panel de control con botones
		if _G.ctrlLPanel then
			_G.ctrlLPanel.Visible = not _G.ctrlLPanel.Visible
		end
	elseif input.KeyCode == Enum.KeyCode.Z then if abilEnabled.lluvia then meteorRain() end
	elseif input.KeyCode == Enum.KeyCode.M then
		if abilEnabled.forma then
		roofMode = false
		wallMode = false
		ballMode = false
		objectsGrouped = false
		orbitActive = false
		drawMode = true
		applyDrawnShape()
		end
	elseif input.KeyCode == Enum.KeyCode.U then
		if swapMode and abilEnabled.intercambio and swapObject and swapObject.Parent then
			-- Ejecutar intercambio de posición
			local objCF    = swapObject.CFrame
			local playerCF = HRP.CFrame
			swapObject.Velocity    = Vector3.new(0, 0, 0)
			swapObject.RotVelocity = Vector3.new(0, 0, 0)
			swapObject.CFrame      = CFrame.new(playerCF.Position) * (objCF - objCF.Position)
			HRP.CFrame = CFrame.new(objCF.Position + Vector3.new(0, swapObject.Size.Y / 2 + 2, 0)) *
				CFrame.Angles(0, select(2, playerCF:ToEulerAnglesXYZ()), 0)
			if swapBox and swapBox.Parent then swapBox:Destroy(); swapBox = nil end
			local greenBox = swapObject:FindFirstChildOfClass("SelectionBox")
			if greenBox then greenBox:Destroy() end
			for i = #selectedObjects, 1, -1 do
				if selectedObjects[i] == swapObject then
					table.remove(selectedObjects, i)
					selectedSet[swapObject] = nil
					objectSlots[swapObject] = nil
					for _, child in pairs(swapObject:GetChildren()) do
						if child:IsA("BodyPosition") or child:IsA("BodyGyro") then child:Destroy() end
					end
					break
				end
			end
			print("✅ Intercambio ejecutado con: " .. swapObject.Name)
			swapObject = nil; swapMode = false
		elseif swapMode then
			if swapBox and swapBox.Parent then swapBox:Destroy(); swapBox = nil end
			swapObject = nil; swapMode = false
			print("🔵 Intercambio cancelado")
		else
			-- U sin swap = toggle anclar en todos los seleccionados y en modo mover
			mAnchorState = not mAnchorState
			local targets = {}
			for _, o in ipairs(selectedObjects) do targets[#targets+1] = o end
			if _G.moveMode and _G.moveObjectsRef then
				for _, o in ipairs(_G.moveObjectsRef) do targets[#targets+1] = o end
			end
			for _, obj in ipairs(targets) do
				if obj and obj.Parent then
					obj.Anchored = mAnchorState
					if mAnchorState then
						obj.Velocity    = Vector3.new(0,0,0)
						obj.RotVelocity = Vector3.new(0,0,0)
					end
				end
			end
			print(mAnchorState and "⚓ Objetos ANCLADOS" or "🔓 Objetos DESANCLADOS")
		end
	elseif input.KeyCode == Enum.KeyCode.N then 
		if abilEnabled.orbita then
		orbitActive = not orbitActive
		drawMode = false
		if orbitActive then print("🔄 ÓRBITA ACTIVADA") else print("🔄 Órbita DESACTIVADA") end
		end
	elseif input.KeyCode == Enum.KeyCode.T then guiVisible = not guiVisible
	elseif input.KeyCode == Enum.KeyCode.V then
		if _G.moveMode and _G.moveObjectsRef and #_G.moveObjectsRef > 0 then
			-- En modo mover: quitar el último objeto agregado
			local ref = _G.moveObjectsRef
			local removed = ref[#ref]
			local newList = {}
			for i = 1, #ref - 1 do table.insert(newList, ref[i]) end
			-- Limpiar BP/gyro/caja del objeto removido
			if removed and removed.Parent then
				local box = removed:FindFirstChildOfClass("SelectionBox")
				if box then box:Destroy() end
				local bp = removed:FindFirstChild("MoveModeBP")
				if bp then bp:Destroy() end
				local bg = removed:FindFirstChild("MoveModeGyro")
				if bg then bg:Destroy() end
			end
			if #newList > 0 then
				_G.activateMoveHandles(newList)
				print("✦ V — removido " .. (removed and removed.Name or "?") .. ", quedan " .. #newList)
			else
				_G.deactivateMoveHandles()
				print("✦ V — modo mover desactivado (sin objetos)")
			end
		else
			deselectAll()
		end
	elseif input.KeyCode == Enum.KeyCode.C then
		if _G.moveMode then
			if _G.moveIsRotate and _G.moveIsRotate() then
				if _G.moveBuildMove then _G.moveBuildMove() end
				-- btnToggleMove removed
			else
				if _G.moveBuildRotate then _G.moveBuildRotate() end
				-- btnToggleMove removed
			end
		end
		-- orbe de rango eliminada
	elseif input.KeyCode == Enum.KeyCode.J then
		toggleWeldMode()
	end  -- closes the if/elseif chain

end)

UserInputService.InputEnded:Connect(function(input, gameProcessed)
	if input.KeyCode == Enum.KeyCode.Space then doubleJumpActive = false
	elseif input.KeyCode == Enum.KeyCode.H then
		-- Al soltar H: guardar todos los grupos pendientes
		if #hPending > 0 then
			local frozenY = HRP.Position.Y - 10
			local savedCount = 0

			for _, group in ipairs(hPending) do
				local anchor = group.anchor
				if anchor and anchor.Parent then

				-- Sacar colisión a TODAS las partes del grupo
				for _, part in ipairs(group.parts) do
					if part and part.Parent then
						part.CanCollide = false
					end
				end

				-- Crear welds temporales de todas las partes satélite al ancla
				local tempWelds = {}
				for _, part in ipairs(group.parts) do
					if part ~= anchor and part and part.Parent then
						local ok, w = pcall(function()
							local weld = Instance.new("WeldConstraint")
							weld.Name = "SaveGroupWeld"
							weld.Part0 = anchor
							weld.Part1 = part
							weld.Parent = anchor
							return weld
						end)
						if ok then table.insert(tempWelds, w) end
					end
				end

				-- BodyPosition solo en el ancla (arrastra a las demás por los welds)
				local bp = Instance.new("BodyPosition")
				bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
				bp.P = 18000
				bp.D = 900
				bp.Name = "SavedBP"
				bp.Position = Vector3.new(HRP.Position.X, frozenY, HRP.Position.Z)
				-- Tomar ownership antes de meter el BodyPosition
				pcall(function()
					if anchor:CanSetNetworkOwnership() then
						anchor:SetNetworkOwner(LocalPlayer)
					end
				end)
				bp.Parent = anchor

				-- Guardar cajas naranjas para cleanup
				for _, part in ipairs(group.parts) do
					if part and part.Parent then
						local box = part:FindFirstChildOfClass("SelectionBox")
						if box then table.insert(savedObjectBoxes, box) end
					end
				end

				table.insert(savedObjects, {
					anchor    = anchor,
					parts     = group.parts,
					savedY    = frozenY,
					tempWelds = tempWelds,
					name      = "",   -- será asignado por createInventoryTool
				})
				-- Registrar en Set para O(1) lookup en isValidObject
				for _, part in ipairs(group.parts) do
					savedPartsSet[part] = true
				end
				createInventoryTool(savedObjects[#savedObjects])
				savedCount = savedCount + 1
				end -- if anchor and anchor.Parent
			end

			print("💾 " .. savedCount .. " grupo(s) GUARDADOS — bajando 10 studs")
			hPending = {}
			updateSacaTodo()
			isSavingMode = true
		end
	end
end)

LocalPlayer.CharacterAdded:Connect(function(newCharacter)
	Character = newCharacter
	HRP = Character:WaitForChild("HumanoidRootPart")
	Humanoid = Character:WaitForChild("Humanoid")
	deselectAll()
	wallMode = false
	ballMode = false
	roofMode = false
	objectsGrouped = false
	drawMode = false
	currentThrowIndex = 1
	throwPhase = 0
	isFlying_Active = false
	rightCtrlGrouped = false
	orbitActive = false
	waveActive = false
	infiniteActive = false
	weldMode = false
	-- Limpiar puente
	for _, part in ipairs(bridgeAnchors) do
		if part and part.Parent then part.Anchored = false end
	end
	bridgeAnchors = {}
	bridgeMode    = false
	bridgePhase   = "bridge"
	-- Limpiar guardados al respawnear
	for _, entry in pairs(savedObjects) do
		local anchor = entry.anchor
		if anchor and anchor.Parent then
			local bp = anchor:FindFirstChild("SavedBP")
			if bp then bp:Destroy() end
		end
		for _, w in ipairs(entry.tempWelds or {}) do
			pcall(function() w:Destroy() end)
		end
		for _, part in ipairs(entry.parts or {}) do
			if part and part.Parent then
				part.CanCollide = true
				local box = part:FindFirstChildOfClass("SelectionBox")
				if box then box:Destroy() end
			end
		end
	end
	savedObjects     = {}
	savedObjectBoxes = {}
	-- Destruir todos los tools de inventario huérfanos
	for tool, _ in pairs(toolToGroup) do
		pcall(function() if tool and tool.Parent then tool:Destroy() end end)
	end
	toolToGroup = {}
	savedGroupCounter = 0
	savedItemCounter  = 0
	-- Limpiar grupos pendientes también
	for _, group in ipairs(hPending) do
		for _, part in ipairs(group.parts or {}) do
			if part and part.Parent then
				local box = part:FindFirstChildOfClass("SelectionBox")
				if box then box:Destroy() end
				part.CanCollide = true
			end
		end
	end
	hPending = {}
	if wavePart then wavePart:Destroy() end
	wavePart = nil

	if rangeIndicatorVisible then 
		if rangeIndicator then rangeIndicator:Destroy() end
		rangeIndicator = nil
	end
	if infiniteRangeIndicator then infiniteRangeIndicator:Destroy() end
	infiniteRangeIndicator = nil
end)

if rangeIndicatorVisible then 
	if rangeIndicator then rangeIndicator:Destroy() end
	rangeIndicator = nil
end

print("✅ TELEKINESIS v7.4 — Rotación preview + Config Z + Sistema Guardado")

-- ══════════════════════════════════════════════════════════════════════════════
-- BOTELE — Telekinesis de bots v1 (integrado en tlegui)
-- ══════════════════════════════════════════════════════════════════════════════
do
local BOTELE_SERVER = "http://127.0.0.1:5757"
local _bFn = request or (http and http.request) or nil

local function bPost(path, body)
	if not _bFn then return end
	task.spawn(function()
		pcall(_bFn, {Url=BOTELE_SERVER..path, Method="POST",
			Headers={["Content-Type"]="application/json"}, Body=body})
	end)
end
local function bGet(path)
	if not _bFn then return nil end
	local ok, res = pcall(_bFn, {Url=BOTELE_SERVER..path, Method="GET"})
	if ok and res and res.StatusCode==200 then return res.Body end
	return nil
end

-- Lista de bots conocidos
local boteleBotList = {}
local function boteleRefreshBotList()
	local body = bGet("/botele/bots")
	if not body then return end
	local new = {}
	for name in body:gmatch('"([^"]+)"') do
		if name ~= "bots" then table.insert(new, name:lower()) end
	end
	boteleBotList = new
end
task.spawn(boteleRefreshBotList)

local function boteleIsBot(playerName)
	local low = playerName:lower()
	for _, n in ipairs(boteleBotList) do
		if n == low then return true end
	end
	return false
end

-- Estado
local boteleActive   = false
local boteleSelected = {}
local boteleCount    = 0
local boteleRagdoll  = false
local boteleBoxes    = {}
local boteleClickConn = nil

local BOTELE_HEIGHT = 4
local BOTELE_DIST   = 6
local BOTELE_SPREAD = 3

-- SelectionBoxes (naranja igual que tlegui)
local function boteleAddBox(botName)
	if boteleBoxes[botName] then return end
	local p    = Players:FindFirstChild(botName)
	local char = p and p.Character
	if not char then return end
	local box = Instance.new("SelectionBox")
	box.Color3              = Color3.fromRGB(255, 100, 0)
	box.LineThickness       = 0.06
	box.SurfaceTransparency = 0.7
	box.Adornee             = char
	box.Parent              = workspace
	boteleBoxes[botName]    = box
end
local function boteleRemoveBox(botName)
	local box = boteleBoxes[botName]
	if box then pcall(function() box:Destroy() end); boteleBoxes[botName] = nil end
end

-- Selección
local function boteleSelect(botName)
	botName = botName:lower()
	if boteleSelected[botName] then return end
	boteleSelected[botName] = true
	boteleCount = boteleCount + 1
	boteleAddBox(botName)
end
local function boteleDeselect(botName)
	botName = botName:lower()
	if not boteleSelected[botName] then return end
	boteleSelected[botName] = nil
	boteleCount = boteleCount - 1
	boteleRemoveBox(botName)
	bPost("/botele/clear/"..botName, "{}")
end
local function boteleDeselectAll()
	for name in pairs(boteleSelected) do
		boteleRemoveBox(name)
		bPost("/botele/clear/"..name, "{}")
	end
	boteleSelected = {}
	boteleCount    = 0
	boteleRagdoll  = false
end

-- Ragdoll
local function boteleSetRagdoll(val)
	boteleRagdoll = val
	for name in pairs(boteleSelected) do
		bPost("/botele/ragdoll/"..name,
			string.format('{"ragdoll":%s}', val and "true" or "false"))
	end
end

-- B + Click
local function boteleConnectClick()
	if boteleClickConn then return end
	boteleClickConn = UserInputService.InputBegan:Connect(function(inp, gp)
		if gp then return end
		if inp.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
		if not UserInputService:IsKeyDown(Enum.KeyCode.B) then return end

		local cam      = workspace.CurrentCamera
		if not cam then return end
		local mousePos = UserInputService:GetMouseLocation()
		local ray      = cam:ViewportPointToRay(mousePos.X, mousePos.Y)
		local rcp      = RaycastParams.new()
		rcp.FilterType = Enum.RaycastFilterType.Exclude
		local excl = {}
		if LocalPlayer.Character then table.insert(excl, LocalPlayer.Character) end
		rcp.FilterDescendantsInstances = excl

		local result = workspace:Raycast(ray.Origin, ray.Direction * 500, rcp)
		if not result then return end

		-- Buscar el personaje tocado
		local hitModel = result.Instance
		local parent   = hitModel.Parent
		while parent and parent ~= workspace do
			hitModel = parent; parent = parent.Parent
		end

		local hitPlayer = nil
		for _, p in ipairs(Players:GetPlayers()) do
			if p.Character == hitModel then hitPlayer = p; break end
		end
		if not hitPlayer or hitPlayer == LocalPlayer then return end

		local isBot = boteleIsBot(hitPlayer.Name)
		if not isBot then
			boteleRefreshBotList()
			task.wait(0.1)
			isBot = boteleIsBot(hitPlayer.Name)
		end
		if not isBot then
			print("[BOTELE] "..hitPlayer.Name.." no es un bot conocido")
			return
		end

		local low = hitPlayer.Name:lower()
		if boteleSelected[low] then boteleDeselect(low) else boteleSelect(low) end
	end)
end
local function boteleDisconnectClick()
	if boteleClickConn then boteleClickConn:Disconnect(); boteleClickConn = nil end
end

-- Loop envío de posiciones (Heartbeat, 20/seg)
local boteleLastSend = 0
RunService.Heartbeat:Connect(function()
	if not boteleActive or boteleCount == 0 then return end
	local now = tick()
	if now - boteleLastSend < 0.05 then return end
	boteleLastSend = now

	local hrp = HRP
	if not hrp then return end
	local cam = workspace.CurrentCamera
	if not cam then return end

	local look = cam.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 then flat = Vector3.new(0,0,-1) end
	flat = flat.Unit
	local right = Vector3.new(flat.Z, 0, -flat.X)
	local base  = hrp.Position + flat*BOTELE_DIST + Vector3.new(0, BOTELE_HEIGHT, 0)

	local names = {}
	for name in pairs(boteleSelected) do table.insert(names, name) end
	local n = #names
	for i, name in ipairs(names) do
		local offset = (i - 1 - (n-1)/2) * BOTELE_SPREAD
		local pos    = base + right * offset
		bPost("/botele/pos/"..name,
			string.format('{"x":%.4f,"y":%.4f,"z":%.4f}', pos.X, pos.Y, pos.Z))
	end
end)

-- Actualizar SelectionBoxes si el bot respawnea
task.spawn(function()
	while true do
		task.wait(1)
		for name in pairs(boteleSelected) do
			local p    = Players:FindFirstChild(name)
			local char = p and p.Character
			local box  = boteleBoxes[name]
			if box and char and box.Adornee ~= char then box.Adornee = char end
		end
	end
end)

-- ── GUI — se añade al ScreenGui existente de tlegui ──────────────────────────
pcall(function()
	local pGui      = LocalPlayer:WaitForChild("PlayerGui")
	local screenGui = pGui:WaitForChild("TelekinesisGUI")
	local mainFrame = screenGui:WaitForChild("MainPanel")

	-- Expandir el panel
	local BASE_Y = 268
	mainFrame.Size = UDim2.new(0, 220, 0, BASE_Y + 128)

	-- Separador
	local sep = Instance.new("Frame")
	sep.Size             = UDim2.new(1,-10,0,1)
	sep.Position         = UDim2.new(0,5,0,BASE_Y-6)
	sep.BackgroundColor3 = Color3.fromRGB(0,160,80)
	sep.BorderSizePixel  = 0
	sep.Parent           = mainFrame

	-- Label sección
	local secLbl = Instance.new("TextLabel")
	secLbl.Size                 = UDim2.new(1,-10,0,14)
	secLbl.Position             = UDim2.new(0,5,0,BASE_Y+2)
	secLbl.BackgroundTransparency = 1
	secLbl.Text                 = "🤖 TELEKINESIS BOTS"
	secLbl.TextColor3           = Color3.fromRGB(0,200,100)
	secLbl.TextSize             = 9
	secLbl.Font                 = Enum.Font.GothamBold
	secLbl.TextXAlignment       = Enum.TextXAlignment.Left
	secLbl.Parent               = mainFrame

	-- Botón ON/OFF
	local btnBotele = Instance.new("TextButton")
	btnBotele.Size             = UDim2.new(1,-10,0,26)
	btnBotele.Position         = UDim2.new(0,5,0,BASE_Y+18)
	btnBotele.BackgroundColor3 = Color3.fromRGB(8,8,8)
	btnBotele.TextColor3       = Color3.fromRGB(120,140,190)
	btnBotele.TextSize         = 10
	btnBotele.Font             = Enum.Font.GothamBold
	btnBotele.Text             = "🤖 BOTS: OFF"
	btnBotele.Parent           = mainFrame
	do local c=Instance.new("UICorner");c.CornerRadius=UDim.new(0,0);c.Parent=btnBotele end
	do local s=Instance.new("UIStroke");s.Color=Color3.fromRGB(55,75,130);s.Thickness=1;s.Parent=btnBotele end

	-- Label contador
	local countLbl = Instance.new("TextLabel")
	countLbl.Size                 = UDim2.new(1,-10,0,14)
	countLbl.Position             = UDim2.new(0,5,0,BASE_Y+46)
	countLbl.BackgroundTransparency = 1
	countLbl.Text                 = "Bots: 0  |  B+Click para seleccionar"
	countLbl.TextColor3           = Color3.fromRGB(100,200,255)
	countLbl.TextSize             = 9
	countLbl.Font                 = Enum.Font.Gotham
	countLbl.TextXAlignment       = Enum.TextXAlignment.Left
	countLbl.TextWrapped          = true
	countLbl.Parent               = mainFrame

	-- Botón RAGDOLL
	local btnRag = Instance.new("TextButton")
	btnRag.Size             = UDim2.new(0.48,-3,0,26)
	btnRag.Position         = UDim2.new(0,5,0,BASE_Y+62)
	btnRag.BackgroundColor3 = Color3.fromRGB(8,8,8)
	btnRag.TextColor3       = Color3.fromRGB(180,100,100)
	btnRag.TextSize         = 9
	btnRag.Font             = Enum.Font.GothamBold
	btnRag.Text             = "☠ RAGDOLL: OFF"
	btnRag.Parent           = mainFrame
	do local c=Instance.new("UICorner");c.CornerRadius=UDim.new(0,0);c.Parent=btnRag end
	do local s=Instance.new("UIStroke");s.Color=Color3.fromRGB(130,40,40);s.Thickness=1;s.Parent=btnRag end

	-- Botón LIMPIAR
	local btnClr = Instance.new("TextButton")
	btnClr.Size             = UDim2.new(0.48,-3,0,26)
	btnClr.Position         = UDim2.new(0.52,3,0,BASE_Y+62)
	btnClr.BackgroundColor3 = Color3.fromRGB(8,8,8)
	btnClr.TextColor3       = Color3.fromRGB(200,100,50)
	btnClr.TextSize         = 9
	btnClr.Font             = Enum.Font.GothamBold
	btnClr.Text             = "🗑 LIMPIAR"
	btnClr.Parent           = mainFrame
	do local c=Instance.new("UICorner");c.CornerRadius=UDim.new(0,0);c.Parent=btnClr end
	do local s=Instance.new("UIStroke");s.Color=Color3.fromRGB(100,50,20);s.Thickness=1;s.Parent=btnClr end

	-- Botón REFRESH
	local btnRef = Instance.new("TextButton")
	btnRef.Size             = UDim2.new(1,-10,0,20)
	btnRef.Position         = UDim2.new(0,5,0,BASE_Y+92)
	btnRef.BackgroundColor3 = Color3.fromRGB(8,8,8)
	btnRef.TextColor3       = Color3.fromRGB(60,200,100)
	btnRef.TextSize         = 9
	btnRef.Font             = Enum.Font.GothamBold
	btnRef.Text             = "↺ Actualizar lista de bots"
	btnRef.Parent           = mainFrame
	do local c=Instance.new("UICorner");c.CornerRadius=UDim.new(0,0);c.Parent=btnRef end
	do local s=Instance.new("UIStroke");s.Color=Color3.fromRGB(30,100,40);s.Thickness=1;s.Parent=btnRef end

	-- Refresh de UI
	local function refreshMain()
		if boteleActive then
			btnBotele.Text             = "🤖 BOTS: ON"
			btnBotele.TextColor3       = Color3.fromRGB(80,255,120)
			btnBotele.BackgroundColor3 = Color3.fromRGB(8,30,8)
		else
			btnBotele.Text             = "🤖 BOTS: OFF"
			btnBotele.TextColor3       = Color3.fromRGB(120,140,190)
			btnBotele.BackgroundColor3 = Color3.fromRGB(8,8,8)
		end
	end
	local function refreshRag()
		if boteleRagdoll then
			btnRag.Text             = "☠ RAGDOLL: ON"
			btnRag.TextColor3       = Color3.fromRGB(255,60,60)
			btnRag.BackgroundColor3 = Color3.fromRGB(40,8,8)
		else
			btnRag.Text             = "☠ RAGDOLL: OFF"
			btnRag.TextColor3       = Color3.fromRGB(180,100,100)
			btnRag.BackgroundColor3 = Color3.fromRGB(8,8,8)
		end
	end
	local function refreshCount()
		local names = {}
		for n in pairs(boteleSelected) do table.insert(names, n) end
		if #names == 0 then
			countLbl.Text = "Bots: 0  |  B+Click para seleccionar"
		else
			countLbl.Text = "Bots: "..#names.."  →  "..table.concat(names, ", ")
		end
	end

	-- Click handlers
	btnBotele.MouseButton1Click:Connect(function()
		boteleActive = not boteleActive
		if boteleActive then
			boteleConnectClick()
		else
			boteleDisconnectClick()
			boteleDeselectAll()
			bPost("/botele/clearall", "{}")
			refreshCount()
			refreshRag()
		end
		refreshMain()
	end)

	btnRag.MouseButton1Click:Connect(function()
		if boteleCount == 0 then return end
		boteleSetRagdoll(not boteleRagdoll)
		refreshRag()
	end)

	btnClr.MouseButton1Click:Connect(function()
		boteleDeselectAll()
		bPost("/botele/clearall", "{}")
		refreshCount()
		refreshRag()
	end)

	btnRef.MouseButton1Click:Connect(function()
		btnRef.Text = "⏳ Actualizando..."
		task.spawn(function()
			boteleRefreshBotList()
			task.wait(0.5)
			btnRef.Text = "↺ Lista actualizada ("..#boteleBotList.." bots)"
			task.delay(3, function() btnRef.Text = "↺ Actualizar lista de bots" end)
		end)
	end)

	-- Loop contador
	task.spawn(function()
		while true do task.wait(0.5); refreshCount() end
	end)

	print("[BOTELE] GUI cargada ✅")
end)
end -- do botele
