local mod = EdithRebuilt
local loader = {}

---@class Patch
---@field Mod string
---@field PatchFunc function
---@field FailsafeFunc function?
---@field Loaded boolean

loader.Patches = {}
loader.AppliedPatches = false

-- Registers a mod patch
---@param modName string Name of mod global
---@param patchFunc function Takes 0 arguments and applies the patch
---@param failsafeFunc function? Takes 0 arguments, called if the mod global is `nil`
function loader.RegisterPatch(modName, patchFunc, failsafeFunc)
	table.insert(loader.Patches, { Mod = modName, PatchFunc = patchFunc, FailsafeFunc = failsafeFunc, Loaded = false })
end

---@function
function loader.ApplyPatches()
	for _, patch in pairs(loader.Patches) do
		-- check if mod reference is valid by getting it by name from the table of globals
		-- we cannot directly pass the mod reference to RegisterPatch
		-- and then check for it because that mod reference will be nil
		-- if that mod is loaded after ours
		local modExists
		if type(patch.Mod) == "function" then
			modExists = patch.Mod()
		else
			modExists = _G[patch.Mod]
		end

		if modExists and not patch.Loaded then
			patch.PatchFunc()
			patch.Loaded = true
		else
			if patch.FailsafeFunc then
				patch.FailsafeFunc()
			end
		end
	end

	loader.AppliedPatches = true
end

---@class CompatCallbackEntry
---@field callback ModCallbacks|string
---@field func function
---@field param any?
---@field priority CallbackPriority?

---@alias CompatScript CompatCallbackEntry|CompatCallbackEntry[]|function

---@param entry CompatCallbackEntry
---@param modRef? ModReference modreference of the module, defaults to `EdithRebuilt`
function loader.RegisterCallbackEntry(entry, modRef)
	modRef = modRef or mod

	if entry.priority then
		modRef:AddPriorityCallback(entry.callback, entry.priority, entry.func, entry.param)
	else
		modRef:AddCallback(entry.callback, entry.func, entry.param)
	end
end

---@param script CompatCallbackEntry|CompatCallbackEntry[]
---@param modRef? ModReference
local function RegisterScriptEntries(script, modRef)
	for _, entry in ipairs(script.callback ? { script } : script) do
		loader.RegisterCallbackEntry(entry, modRef)
	end
end

-- Solo usar durante la carga del mod (nivel superior del archivo)
---@param paths string[]
---@return CompatScript[]
function loader.PreloadScripts(paths)
	local scripts = {}

	for _, path in ipairs(paths) do
		local script = include(path)
		if script then table.insert(scripts, script) end
	end

	return scripts
end

local var = 12

-- Ejecuta las funciones devueltas y registra las entradas de callbacks
---@param scripts CompatScript[]
---@param modRef? ModReference
function loader.ApplyScripts(scripts, modRef)
	for _, script in ipairs(scripts) do
		if type(script) == "function" then
			script()
		else
			RegisterScriptEntries(script, modRef)
		end
	end
end

-- Comportamiento original: include y registro inmediatos
---@param paths string[]
---@param modRef? ModReference
function loader.LoadScripts(paths, modRef)
	loader.ApplyScripts(loader.PreloadScripts(paths), modRef)
end

EdithRebuilt.PatchesLoader = loader

local patches = {
	"EID.main",
	"CommunityRemix.main",
	"Birthwrong.main",
	"FiendFolio.main",
	"Epiphany.main",
	"Birthcake",
	"RunicTablet",
	"TheFuture",
}

for _, fileName in ipairs(patches) do
	include("resources.scripts.compat." .. fileName)
end

mod:AddPriorityCallback(ModCallbacks.MC_POST_MODS_LOADED, CallbackPriority.LATE, loader.ApplyPatches)

mod:AddCallback(ModCallbacks.MC_POST_RENDER, function ()
	if loader.AppliedPatches then return end
	loader:ApplyPatches()
end)
