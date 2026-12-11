---@diagnostic disable: undefined-global
--[[
	Pseudotrail: Pseudoregalia-like afterimages for REPENTOGON.
	Loading scheme based on CustomShockwaveAPI by BrakeDude.

	Each afterimage is a snapshot of the entity's sprites rendered into an `Image`,
	then drawn behind the entity while it fades out. Only players and NPCs are supported.

	Usage:
		include("path.to.Pseudotrail")
		Pseudotrail.Start(player, { Spacing = 16, Lifetime = 10 })
		Pseudotrail.Stop(player)

	Rules:
	- Load it with `include()`, not `require()`: `require` caches across mods and would
	  skip the version check.
	- Always call it through the `Pseudotrail` global. Don't store it in a local: a newer
	  version replaces the global with a different table.
	- Config changes are applied when `Start` is called again.
]]

local function Log(str)
	local text = "[Pseudotrail] " .. str
	print(text)
	Isaac.DebugString(text)
end

if not REPENTOGON then
	Log("REPENTOGON not detected! Pseudotrail requires REPENTOGON to work properly, check repentogon.com for more details")
	return
end

local game = Game()

---{ major, minor, patch }
local LOCAL_VERSION = { 1, 0, 0 }

---@param a integer[]
---@param b integer[]
---@return integer # `-1` if `a` is older than `b`, `0` if equal, `1` if newer
local function CompareVersions(a, b)
	for i = 1, 3 do
		local x, y = a[i] or 0, b[i] or 0
		if x ~= y then return x < y and -1 or 1 end
	end

	return 0
end

---@param version integer[]
---@return string
local function VersionToString(version)
	return table.concat(version, ".")
end

---@param previous table?
---@return table
local function Load(previous)
	local previousInternal = previous and previous.Internal

	local Pseudotrail = RegisterMod("Pseudotrail", 1)
	Pseudotrail.Version = LOCAL_VERSION
	Pseudotrail.Loaded = false
	Pseudotrail.Internal = {
		CallbackEntries = {},
		-- Data provided by other mods survives a version replacement
		Shaders = previousInternal and previousInternal.Shaders or {},
		HeightProvider = previousInternal and previousInternal.HeightProvider or nil,
	}

	local internal = Pseudotrail.Internal

	---Registers a callback and keeps it so a newer version can remove it.
	---@param callback ModCallbacks|string
	---@param fn function
	---@param priority? CallbackPriority|integer
	---@param param? any
	local function AddCallback(callback, fn, priority, param)
		priority = priority or CallbackPriority.DEFAULT
		local entries = internal.CallbackEntries
		entries[#entries + 1] = { callback, priority, fn, param }
		Pseudotrail:AddPriorityCallback(callback, priority, fn, param)
	end

	local MAX_PER_UPDATE = 3
	local MIN_IMAGE_SIZE = 64
	local MAX_IMAGE_SIZE = 1024
	-- Custom attributes per shader. Each needs a varying, and the minimum guaranteed by every GPU
	-- leaves about 6 after Color0 and TexCoord0
	local MAX_SHADER_ATTRIBUTES = 6

	---@alias PseudotrailShaderValue number|number[]|fun(image: PseudotrailImage, t: number): number|number[]

	---@class PseudotrailConfig
	---@field Lifetime? number           Frames each afterimage lasts. Default: `10`
	---@field Spacing? number            Distance in pixels between afterimages. Default: `16`
	---@field Interval? number           Frames between afterimages while not covering `Spacing`. `0` disables it. Default: `0`
	---@field MaxImages? integer         Max afterimages alive per entity. Default: `16`
	---@field Color? Color               Color applied over the snapshot. Default: `Color.Default`
	---@field StartAlpha? number         Default: `0.6`
	---@field EndAlpha? number           Default: `0`
	---@field StartScale? number         Default: `1`
	---@field EndScale? number           Default: `1`
	---@field Velocity? Vector|fun(entity: Entity): Vector  Initial velocity of each afterimage. Default: `Vector.Zero`
	---@field InheritVelocity? number    Fraction of the entity's velocity each afterimage inherits. Default: `0`
	---@field Friction? number           Velocity multiplier per frame. Default: `1`
	---@field ImageSize? integer         Snapshot side in pixels at scale 1, grows with `SpriteScale`. Default: `128`
	---@field Shader? string             Name of a shader registered with `Pseudotrail.RegisterShader`
	---@field ShaderParams? table<string, PseudotrailShaderValue>  Values for the shader attributes

	---@type PseudotrailConfig
	local DEFAULT = {
		Lifetime = 10,
		Spacing = 16,
		Interval = 0,
		MaxImages = 16,
		Color = Color.Default,
		StartAlpha = 0.6,
		EndAlpha = 0,
		StartScale = 1,
		EndScale = 1,
		Velocity = Vector.Zero,
		InheritVelocity = 0,
		Friction = 1,
		ImageSize = 128,
	}

	---@class PseudotrailSnapshot
	---@field Image Image
	---@field Size integer
	---@field Anchor Vector  Point of the snapshot where the entity's feet are
	---@field Refs integer   Afterimages using this snapshot

	---@class PseudotrailImage
	---@field Snapshot PseudotrailSnapshot?  `nil` until it gets captured on the next render
	---@field SpawnFrame integer
	---@field Position Vector
	---@field Velocity Vector
	---@field HeightOffset Vector
	---@field Color Color
	---@field Config PseudotrailConfig
	---@field Age integer

	---@class PseudotrailOwner
	---@field Entity Entity
	---@field Config PseudotrailConfig?
	---@field Active boolean
	---@field LastPosition Vector
	---@field Accumulated number
	---@field Timer integer
	---@field Images PseudotrailImage[]
	---@field LastRender integer

	---@class PseudotrailShader
	---@field Path string
	---@field Attributes { Name: string, Default: number|number[], Size: integer }[]
	---@field Params table           Reused attribute table
	---@field Shader Shader|false?   `nil`: not loaded yet. `false`: failed to load

	local function Lerp(a, b, t)
		return a + (b - a) * t
	end

	local function EaseOutQuad(t)
		return 1 - (1 - t) * (1 - t)
	end

	---@param source Color
	---@return Color
	local function CopyColor(source)
		local copy = Color(source.R, source.G, source.B, source.A, source.RO, source.GO, source.BO)
		local colorize = source:GetColorize()
		copy:SetColorize(colorize.R, colorize.G, colorize.B, colorize.A)
		return copy
	end

	---Values and tables (compared key by key, recursively).
	---@return boolean
	local function DeepEqual(a, b)
		if a == b then return true end
		if type(a) ~= "table" or type(b) ~= "table" then return false end

		for key, value in pairs(a) do
			if not DeepEqual(value, b[key]) then return false end
		end
		for key in pairs(b) do
			if a[key] == nil then return false end
		end

		return true
	end

	---@param a Color
	---@param b Color
	---@return boolean
	local function ColorsEqual(a, b)
		return DeepEqual(a:GetTint(), b:GetTint())
			and DeepEqual(a:GetOffset(), b:GetOffset())
			and DeepEqual(a:GetColorize(), b:GetColorize())
	end

	---@param key string
	---@return boolean
	local function FieldEqual(key, a, b)
		if a == b then return true end
		if key == "Color" then return ColorsEqual(a, b) end
		if key == "Velocity" then
			return type(a) ~= "function" and type(b) ~= "function" and a.X == b.X and a.Y == b.Y
		end

		return DeepEqual(a, b)
	end

	---Compares the requested config with the one in use, value by value.
	---@param current PseudotrailConfig?
	---@param config PseudotrailConfig?
	---@return boolean
	local function ConfigChanged(current, config)
		if not current then return true end
		config = config or {}

		for key, value in pairs(config) do
			if not FieldEqual(key, current[key], value) then return true end
		end

		-- A field that was passed before and is now omitted goes back to its default
		for key, value in pairs(current) do
			if config[key] == nil and not FieldEqual(key, value, DEFAULT[key]) then return true end
		end

		return false
	end

	---@param source table
	---@param target table?
	---@return table
	local function CopyInto(source, target)
		target = target or {}
		for key, value in pairs(source) do target[key] = value end
		return target
	end

	---Merges the config over the defaults. Objects are copied, so modifying the original table
	---afterwards doesn't affect the trail until `Start` is called again.
	---@param config PseudotrailConfig?
	---@return PseudotrailConfig
	local function ResolveConfig(config)
		local resolved = CopyInto(config or {}, CopyInto(DEFAULT))

		resolved.Color = CopyColor(resolved.Color)

		local params = resolved.ShaderParams
		if not params then return resolved end

		resolved.ShaderParams = {}
		for key, value in pairs(params) do
			resolved.ShaderParams[key] = type(value) == "table" and CopyInto(value) or value
		end

		return resolved
	end

	---@param entity Entity
	---@return Vector
	local function GetHeightOffset(entity)
		if internal.HeightProvider then return internal.HeightProvider(entity) end
		return JumpLib and JumpLib:GetOffset(entity) or Vector.Zero
	end

	---Snapshot side: base size times the sprite scale, rounded up to a power of two, so grown
	---entities don't get cut and there are few sizes to reuse.
	---@param baseSize number
	---@param scale Vector
	---@return integer
	local function GetSnapshotSize(baseSize, scale)
		local needed = baseSize * math.max(math.abs(scale.X), math.abs(scale.Y), 1)
		local size = MIN_IMAGE_SIZE

		while size < needed and size < MAX_IMAGE_SIZE do
			size = size * 2
		end

		return size
	end

	-- Images are GPU textures: they're reused instead of created per snapshot
	---@type table<integer, Image[]>
	local freeImages = {}
	local createdImages = 0

	---@type table<integer, SourceQuad>
	local sources = {}

	---@param size integer
	---@return Image
	local function TakeImage(size)
		local pool = freeImages[size]
		local image = pool and table.remove(pool)
		if image then return image end

		createdImages = createdImages + 1
		return Renderer.CreateImage(size, size, "Pseudotrail" .. createdImages)
	end

	---@param snapshot PseudotrailSnapshot?
	local function ReleaseSnapshot(snapshot)
		if not snapshot then return end

		snapshot.Refs = snapshot.Refs - 1
		if snapshot.Refs > 0 then return end

		-- AUDIT: misma lógica, el pool se obtiene una sola vez
		local pool = freeImages[snapshot.Size] or {}
		freeImages[snapshot.Size] = pool
		pool[#pool + 1] = snapshot.Image
	end

	---Releases every afterimage of an owner.
	---@param owner PseudotrailOwner
	local function ReleaseAll(owner)
		for _, image in ipairs(owner.Images) do
			ReleaseSnapshot(image.Snapshot)
		end
		owner.Images = {}
	end

	---@param size integer
	---@return SourceQuad
	local function GetSource(size)
		sources[size] = sources[size] or SourceQuad.NewFromRectangle(Vector.Zero, size, size, false)
		return sources[size]
	end

	---Trails of living entities, by `GetPtrHash`
	---@type table<integer, PseudotrailOwner>
	local owners = {}

	-- Trails of removed entities, left to fade out. They leave `owners` on removal, before the
	-- game can reuse the pointer (and the hash) for a new entity
	---@type PseudotrailOwner[]
	local orphans = {}

	---@param entity Entity
	---@return PseudotrailOwner
	local function GetOwner(entity)
		local hash = GetPtrHash(entity)
		owners[hash] = owners[hash] or {
			Entity = entity,
			Config = nil,
			Active = false,
			LastPosition = entity.Position,
			Accumulated = 0,
			Timer = 0,
			Images = {},
			LastRender = -1,
		}

		return owners[hash]
	end

	---@param hash integer
	---@param owner PseudotrailOwner
	local function RemoveOwner(hash, owner)
		owners[hash] = nil
		owner.Active = false

		if #owner.Images == 0 then return end
		orphans[#orphans + 1] = owner
	end

	---@param owner PseudotrailOwner
	---@param config PseudotrailConfig
	---@param position Vector
	local function SpawnImage(owner, config, position)
		local entity = owner.Entity
		local velocity = config.Velocity
		if type(velocity) == "function" then velocity = velocity(entity) end

		local inherited = entity.Velocity * config.InheritVelocity
		local images = owner.Images

		images[#images + 1] = {
			Snapshot = nil,
			SpawnFrame = game:GetFrameCount(),
			Position = position,
			Velocity = velocity and velocity + inherited or Vector.Zero,
			HeightOffset = Vector.Zero,
			Color = CopyColor(config.Color),
			Config = config,
			Age = 0,
		}

		while #images > config.MaxImages do
			ReleaseSnapshot(table.remove(images, 1).Snapshot)
		end
	end

	---Renders a whole sprite with the entity's color and scale, then restores them.
	---@param sprite Sprite
	---@param position Vector
	---@param color Color
	---@param scale Vector
	local function RenderSprite(sprite, position, color, scale)
		local oldColor, oldScale = sprite.Color, sprite.Scale

		sprite.Color = color
		sprite.Scale = scale
		sprite:Render(position)

		sprite.Color = oldColor
		sprite.Scale = oldScale
	end

	---Renders the player layer by layer like the game does: each player layer, then the costume
	---layer `GetCostumeLayerMap` assigns to it. This keeps the back parts of a costume behind the
	---body. Only visible layers are drawn, and each costume layer only once.
	---@param player EntityPlayer
	---@param position Vector
	---@param color Color
	---@param scale Vector
	local function RenderPlayerLayered(player, position, color, scale)
		local body = player:GetSprite()
		local descs = player:GetCostumeSpriteDescs()
		local map = player:GetCostumeLayerMap()

		-- `GetSprite` may return a different Lua object per call: each sprite is fetched once so
		-- the color and scale get restored on the same object they were changed on
		local costumeSprites = {}
		local saved = {}
		local drawnCostumeLayers = {}

		local function Prepare(sprite)
			saved[#saved + 1] = { sprite, sprite.Color, sprite.Scale }
			sprite.Color = color
			sprite.Scale = scale
			return sprite
		end

		local function DrawLayer(sprite, layerId)
			local layer = sprite:GetLayer(layerId)
			if not (layer and layer:IsVisible()) then return end
			sprite:RenderLayer(layerId, position)
		end

		-- AUDIT: la parte del disfraz salió del bucle principal a su propia función con guardas,
		-- en lugar de tres `if` anidados
		---@param costumeIndex integer
		---@return Sprite|false
		local function GetCostumeSprite(costumeIndex)
			if costumeSprites[costumeIndex] == nil then
				local desc = descs[costumeIndex + 1]
				costumeSprites[costumeIndex] = desc and Prepare(desc:GetSprite()) or false
			end
			return costumeSprites[costumeIndex]
		end

		local function DrawCostumeLayer(entry)
			local costumeIndex, layerId = entry.costumeIndex, entry.layerID
			if costumeIndex < 0 or layerId < 0 then return end

			local key = costumeIndex .. ":" .. layerId
			if drawnCostumeLayers[key] then return end
			drawnCostumeLayers[key] = true

			local sprite = GetCostumeSprite(costumeIndex)
			if not sprite then return end
			DrawLayer(sprite, layerId)
		end

		Prepare(body)

		local layerCount = body:GetLayerCount()

		for layer = 0, math.max(layerCount, #map) - 1 do
			if layer < layerCount then DrawLayer(body, layer) end
			if map[layer + 1] then DrawCostumeLayer(map[layer + 1]) end
		end

		for _, entry in ipairs(saved) do
			entry[1].Color = entry[2]
			entry[1].Scale = entry[3]
		end
	end

	---Snapshots the entity by rendering its sprites directly. `Sprite:Render` doesn't run render
	---callbacks, so nothing other mods draw gets into the snapshot. The jump height isn't applied
	---either: it's stored apart and added when drawing.
	---@param entity Entity
	---@param baseSize number
	---@return PseudotrailSnapshot
	local function TakeSnapshot(entity, baseSize)
		local scale = entity.SpriteScale
		local size = GetSnapshotSize(baseSize, scale)
		local anchor = Vector(size / 2, size * 0.75)
		local image = TakeImage(size)
		local position = anchor + entity.PositionOffset
		local color = entity:GetColor()
		local player = entity:ToPlayer()

		Renderer.RenderToImage(image, function(controller)
			controller:Clear()

			if player then
				RenderPlayerLayered(player, position, color, scale)
			else
				RenderSprite(entity:GetSprite(), position, color, scale)
			end
		end)

		return { Image = image, Size = size, Anchor = anchor, Refs = 0 }
	end

	---Takes a single snapshot shared by every afterimage created since the last render.
	---@param owner PseudotrailOwner
	local function CapturePending(owner)
		local images = owner.Images
		local newest = images[#images]
		if not newest or newest.Snapshot then return end

		local entity = owner.Entity
		local snapshot = TakeSnapshot(entity, newest.Config.ImageSize)
		local heightOffset = GetHeightOffset(entity)

		for i = #images, 1, -1 do
			local image = images[i]
			if image.Snapshot then break end

			image.Snapshot = snapshot
			image.HeightOffset = heightOffset
			snapshot.Refs = snapshot.Refs + 1
		end
	end

	---Spawns an afterimage every `Spacing` pixels travelled, spread along the path covered this
	---frame. Returns how many were spawned.
	---@param owner PseudotrailOwner
	---@param config PseudotrailConfig
	---@param position Vector
	---@param delta Vector
	---@param distance number
	---@return integer
	local function EmitAlongPath(owner, config, position, delta, distance)
		owner.Accumulated = owner.Accumulated + distance

		local direction = delta / distance
		local emitted = 0

		while owner.Accumulated >= config.Spacing and emitted < MAX_PER_UPDATE do
			owner.Accumulated = owner.Accumulated - config.Spacing
			SpawnImage(owner, config, position - direction * math.min(owner.Accumulated, distance))
			emitted = emitted + 1
		end

		-- Too sudden (teleport): drop the rest instead of spawning a burst
		if owner.Accumulated >= config.Spacing then
			owner.Accumulated = 0
		end

		return emitted
	end

	---Emits along the path when moving, or every `Interval` frames when moving slower than that.
	---@param owner PseudotrailOwner
	local function UpdateEmission(owner)
		local config = owner.Config
		if not config then return end

		local position = owner.Entity.Position
		local delta = position - owner.LastPosition
		local distance = delta:Length()

		owner.LastPosition = position
		owner.Timer = owner.Timer + 1

		local emitted = distance > 0 and EmitAlongPath(owner, config, position, delta, distance) or 0

		if emitted > 0 then
			owner.Timer = 0
		elseif config.Interval > 0 and owner.Timer >= config.Interval then
			owner.Timer = 0
			SpawnImage(owner, config, position)
		end
	end

	---@param image PseudotrailImage
	local function MoveImage(image)
		local velocity = image.Velocity
		if velocity.X == 0 and velocity.Y == 0 then return end

		local position = image.Position
		local friction = image.Config.Friction

		position.X = position.X + velocity.X
		position.Y = position.Y + velocity.Y
		velocity.X = velocity.X * friction
		velocity.Y = velocity.Y * friction
	end

	---@param owner PseudotrailOwner
	local function AgeImages(owner)
		local images = owner.Images

		for i = #images, 1, -1 do
			local image = images[i]
			image.Age = image.Age + 1

			if image.Age >= image.Config.Lifetime then
				ReleaseSnapshot(table.remove(images, i).Snapshot)
			else
				MoveImage(image)
			end
		end
	end

	---@type table<string, PseudotrailShader>
	local shaders = internal.Shaders
	local warnedShaders = {}

	---@param entry PseudotrailShader
	---@return Shader|false
	local function LoadShader(entry)
		if entry.Shader ~= nil then return entry.Shader end

		local format = Renderer.VertexAttributeFormat
		local formatBySize = { format.FLOAT, format.VEC2, format.VEC3, format.VEC4 }
		local descriptor = {
			{ "Position", format.POSITION },
			{ "Color", format.COLOR },
			{ "TexCoord", format.TEX_COORD },
		}

		for _, attribute in ipairs(entry.Attributes) do
			descriptor[#descriptor + 1] = { attribute.Name, formatBySize[attribute.Size] }
		end

		local ok, shader = pcall(Renderer.LoadShader, entry.Path, descriptor)
		entry.Shader = ok and shader or false

		if not entry.Shader then
			Log("Unable to load shader " .. entry.Path .. ": " .. tostring(shader))
		end

		return entry.Shader
	end

	---@param name string
	---@return PseudotrailShader?
	local function GetShaderEntry(name)
		local entry = shaders[name]

		if not entry and not warnedShaders[name] then
			warnedShaders[name] = true
			Log("Shader not registered: " .. tostring(name))
		end

		return entry
	end

	---Builds the attributes of an afterimage into the shader's reused table.
	---@param entry PseudotrailShader
	---@param overrides table<string, PseudotrailShaderValue>?
	---@param image PseudotrailImage
	---@param t number
	---@return table
	local function BuildShaderParams(entry, overrides, image, t)
		local params = entry.Params

		for _, attribute in ipairs(entry.Attributes) do
			local value = overrides and overrides[attribute.Name]
			if value == nil then value = attribute.Default end
			if type(value) == "function" then value = value(image, t) end
			params[attribute.Name] = value
		end

		return params
	end

	-- Render frame of the last update: moving afterimages get half a step ahead on the render
	-- frame between updates (the game updates at 30 fps and renders at 60)
	local lastUpdateRenderFrame = 0

	---@param image PseudotrailImage
	local function RenderImage(image)
		local snapshot = image.Snapshot
		if not snapshot then return end

		local config = image.Config
		local t = EaseOutQuad(math.min(image.Age / config.Lifetime, 1))
		local alpha = Lerp(config.StartAlpha, config.EndAlpha, t)
		if alpha <= 0 then return end

		local subframe = math.min(Isaac.GetFrameCount() - lastUpdateRenderFrame, 1) * 0.5
		local drawPosition = image.Position + image.Velocity * subframe

		local scale = Lerp(config.StartScale, config.EndScale, t)
		local size = snapshot.Size * scale
		local topLeft = Isaac.WorldToScreen(drawPosition) + image.HeightOffset - snapshot.Anchor * scale
		local dest = DestinationQuad.NewFromRectangle(topLeft, size, size)
		local source = GetSource(snapshot.Size)

		local entry = config.Shader and GetShaderEntry(config.Shader)
		local shader = entry and LoadShader(entry)

		if not shader then
			snapshot.Image:Render(source, dest, KColor(1, 1, 1, alpha), image.Color)
			return
		end

		local params = BuildShaderParams(entry, config.ShaderParams, image, t)
		snapshot.Image:RenderWithShader(source, dest, KColor(1, 1, 1, alpha), shader, params)
	end

	---Draws an owner's afterimages once per render frame.
	---@param owner PseudotrailOwner
	local function RenderOwner(owner)
		local frame = Isaac.GetFrameCount()
		if owner.LastRender == frame then return end
		owner.LastRender = frame

		for _, image in ipairs(owner.Images) do
			RenderImage(image)
		end
	end

	--[[Starts leaving a trail, or updates its config if it's already active.
		Cheap to call every frame: the config is only re-applied when a value changed.
		Omitted fields use their default value.]]
	local warnedTypes = {}

	---Only players and NPCs are supported. Warns once per entity type otherwise.
	---@param entity Entity
	---@return boolean
	local function IsSupported(entity)
		if entity:ToPlayer() or entity:ToNPC() then return true end

		if not warnedTypes[entity.Type] then
			warnedTypes[entity.Type] = true
			Log("Only players and NPCs can have afterimages (entity type " .. entity.Type .. ")")
		end

		return false
	end

	---@param entity Entity
	---@param config PseudotrailConfig?
	function Pseudotrail.Start(entity, config)
		if not IsSupported(entity) then return end

		local owner = GetOwner(entity)

		if ConfigChanged(owner.Config, config) then
			owner.Config = ResolveConfig(config)
		end

		if owner.Active then return end
		owner.Active = true
		owner.LastPosition = Vector(entity.Position.X, entity.Position.Y)
		owner.Accumulated = 0
		owner.Timer = 0
	end

	---Stops spawning afterimages. The existing ones fade out on their own.
	---@param entity Entity
	function Pseudotrail.Stop(entity)
		local owner = owners[GetPtrHash(entity)]
		if not owner then return end
		owner.Active = false
	end

	---@param entity Entity
	---@return boolean
	function Pseudotrail.IsActive(entity)
		local owner = owners[GetPtrHash(entity)]
		return owner and owner.Active or false
	end

	---Spawns a single afterimage right now, `Start` isn't needed.
	---@param entity Entity
	---@param config PseudotrailConfig?
	function Pseudotrail.Emit(entity, config)
		if not IsSupported(entity) then return end
		SpawnImage(GetOwner(entity), ResolveConfig(config), entity.Position)
	end

	---Removes the afterimages of an entity, or every afterimage if `entity` is `nil`.
	---@param entity Entity?
	function Pseudotrail.Clear(entity)
		if entity then
			local owner = owners[GetPtrHash(entity)]
			if owner then ReleaseAll(owner) end
			return
		end

		for _, owner in pairs(owners) do
			ReleaseAll(owner)
		end

		for _, orphan in ipairs(orphans) do
			ReleaseAll(orphan)
		end
		orphans = {}
	end

	---Sets how the jump height of an entity is obtained. The height isn't drawn into the
	---snapshot: it's stored apart and added when drawing.
	---@param provider? fun(entity: Entity): Vector  `nil` goes back to `JumpLib:GetOffset` if JumpLib exists
	function Pseudotrail.SetHeightProvider(provider)
		internal.HeightProvider = provider
	end

	--[[Registers a shader to be used with `Shader = name`. It's loaded the first time it's drawn.

		The `.vs` file must declare `attribute vec3 Position`, `attribute vec4 Color` and
		`attribute vec2 TexCoord` (filled automatically), plus one attribute per key of `defaults`
		with the same name: a number is a `float`, a table of 2 to 4 numbers is a `vec2` to `vec4`.
		The fragment shader samples the snapshot through `uniform sampler2D Texture0`.

		Shaders are shared between mods: prefix the name with your mod's (`"MyMod.Rainbow"`).]]
	---@param name string
	---@param path string  Path without extension, relative to `resources/` (`"shaders/my_shader"`)
	---@param defaults table<string, number|number[]>?
	function Pseudotrail.RegisterShader(name, path, defaults)
		local attributes = {}

		for attributeName, default in pairs(defaults or {}) do
			local size = type(default) == "table" and #default or 1
			local valid = type(default) == "number" or (type(default) == "table" and size >= 2 and size <= 4)

			assert(valid, "[Pseudotrail] Shader attribute '" .. attributeName .. "' must be a number or a table of 2 to 4 numbers")
			attributes[#attributes + 1] = { Name = attributeName, Default = default, Size = size }
		end

		assert(#attributes <= MAX_SHADER_ATTRIBUTES, "[Pseudotrail] Shader '" .. name .. "' has " .. #attributes
			.. " attributes, the max is " .. MAX_SHADER_ATTRIBUTES)

		table.sort(attributes, function(a, b) return a.Name < b.Name end)

		shaders[name] = { Path = path, Attributes = attributes, Params = {}, Shader = nil }
	end

	---@param hash integer
	---@param owner PseudotrailOwner
	local function UpdateOwner(hash, owner)
		if not owner.Entity:Exists() then
			RemoveOwner(hash, owner)
			return
		end

		AgeImages(owner)
		if not owner.Active then return end
		UpdateEmission(owner)
	end

	AddCallback(ModCallbacks.MC_POST_UPDATE, function()
		lastUpdateRenderFrame = Isaac.GetFrameCount()

		for hash, owner in pairs(owners) do
			UpdateOwner(hash, owner)
		end

		for i = #orphans, 1, -1 do
			AgeImages(orphans[i])
			if #orphans[i].Images == 0 then table.remove(orphans, i) end
		end
	end)

	AddCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, function(_, entity)
		local hash = GetPtrHash(entity)
		local owner = owners[hash]
		if not owner then return end
		RemoveOwner(hash, owner)
	end)

	local function RenderBehind(_, entity)
		local owner = owners[GetPtrHash(entity)]
		if not owner then return end
		if game:GetRoom():GetRenderMode() == RenderMode.RENDER_WATER_REFLECT then return end
		RenderOwner(owner)
	end

	local PRE_RENDER_CALLBACKS = {
		ModCallbacks.MC_PRE_PLAYER_RENDER,
		ModCallbacks.MC_PRE_NPC_RENDER,
	}

	for _, callback in ipairs(PRE_RENDER_CALLBACKS) do
		AddCallback(callback, RenderBehind)
	end

	AddCallback(ModCallbacks.MC_POST_RENDER, function()
		for _, owner in pairs(owners) do
			CapturePending(owner)
			RenderOwner(owner) -- Fallback for owners not drawn behind their entity this frame
		end

		for _, orphan in ipairs(orphans) do
			RenderOwner(orphan)
		end
	end)

	AddCallback(ModCallbacks.MC_POST_NEW_ROOM, function()
		Pseudotrail.Clear()

		for _, owner in pairs(owners) do
			owner.LastPosition = owner.Entity.Position
			owner.Accumulated = 0
			owner.Timer = 0
		end
	end)

	AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, function()
		owners = {}
		orphans = {}
		freeImages = {}
	end)

	AddCallback(ModCallbacks.MC_PRE_MOD_UNLOAD, function()
		Pseudotrail.Loaded = false
	end)

	AddCallback(ModCallbacks.MC_POST_MODS_LOADED, function()
		Pseudotrail:ModLoad()
	end)

	function Pseudotrail:ModLoad()
		if Pseudotrail.Loaded then return end
		Log("v" .. VersionToString(Pseudotrail.Version) .. " loaded correctly")
		Pseudotrail.Loaded = true
	end

	_G.Pseudotrail = Pseudotrail
	return Pseudotrail
end

---@param lib table
local function Unload(lib)
	for _, entry in ipairs(lib.Internal.CallbackEntries) do
		lib:RemoveCallback(entry[1], entry[3])
	end
end

---Replaces the loaded copy with this file's.
---@param previous table
local function Replace(previous)
	Unload(previous)
	Load(previous):ModLoad()
end

---Registers again the callbacks of a newer version that got unloaded (`luamod` on the mod that
---included it), instead of downgrading to this file's version.
---@param lib table
local function Revive(lib)
	Unload(lib)

	for _, entry in ipairs(lib.Internal.CallbackEntries) do
		lib:AddPriorityCallback(entry[1], entry[2], entry[3], entry[4])
	end

	lib.Loaded = true
end

local current = Pseudotrail

if not current then
	Load():ModLoad()
elseif CompareVersions(current.Version, LOCAL_VERSION) < 0 then
	Log("Found old script v" .. VersionToString(current.Version) .. ". Replacing with v" .. VersionToString(LOCAL_VERSION))
	Replace(current)
elseif not current.Loaded then
	if CompareVersions(current.Version, LOCAL_VERSION) == 0 then
		Log("Reloading...")
		Replace(current)
	else
		Revive(current)
	end
end