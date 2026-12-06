local mod = EdithRebuilt
local room = mod.Enums.Utils.Room
local game = mod.Enums.Utils.Game
local data = mod.DataHolder.GetEntityData
local Bounce = {}

---@enum BounceResult
Bounce.Result = {
    IGNORED = 0,    -- no intervenimos: el motor resuelve la colisión normal
    SUPPRESSED = 1, -- cancelar la resolución del motor, sin rebote nuevo
    BOUNCED = 2,    -- rebote real aplicado: cancelar resolución y disparar STRIKE_HIT_GRID
}

local Result = Bounce.Result

-------------------------------------------------------------------------------
-- CONSTANTES
-------------------------------------------------------------------------------
local DEBUG = true

local GRID_SIZE = 40
local BASE_PLAYER_SIZE = 10
local BOUNCE_WINDOW_BASE_MS = 300 -- ms de ventana "misma pared" con Size = BASE_PLAYER_SIZE (antes 18 frames a 60 fps)
local MIN_SPEED = 0.01
local SAME_WALL_DOT = 0.5
local RESTITUTION = 0.99
local ENEMY_PUSH_MARGIN = 2
local DOOR_PUSH_MARGIN = 2
local GRID_PUSH_MARGIN = 2
local ENEMY_REHIT_COOLDOWN_MS = 330 -- ms hasta poder golpear otra vez al mismo enemigo (antes 20 frames a 60 fps)

-------------------------------------------------------------------------------
-- UTILIDADES
-------------------------------------------------------------------------------

---@param tag string
---@param fmt string
local function Log(tag, fmt, ...)
    if not DEBUG then return end
    print(string.format("[%s f=%d] " .. fmt, tag, Isaac.GetFrameCount(), ...))
end

---@param velocity Vector
---@param normal Vector
---@param restitution number
---@return Vector
local function ReflectVelocity(velocity, normal, restitution)
    restitution = restitution or 1
    local d = velocity:Dot(normal)
    return (velocity - normal * (2 * d)) * restitution
end

---Intersección rayo-caja. Devuelve t y la normal del lado por el que se entra.
---@param origin Vector
---@param dir Vector
---@param boxMin Vector
---@param boxMax Vector
---@return number? t
---@return Vector? normal
local function RaySweptAABBIntersect(origin, dir, boxMin, boxMax)
    local invDirX = dir.X ~= 0 ? 1 / dir.X : math.huge
    local invDirY = dir.Y ~= 0 ? 1 / dir.Y : math.huge

    local tx1 = (boxMin.X - origin.X) * invDirX
    local tx2 = (boxMax.X - origin.X) * invDirX
    local ty1 = (boxMin.Y - origin.Y) * invDirY
    local ty2 = (boxMax.Y - origin.Y) * invDirY

    local txMin, txMax = math.min(tx1, tx2), math.max(tx1, tx2)
    local tyMin, tyMax = math.min(ty1, ty2), math.max(ty1, ty2)

    local tmin = math.max(0, txMin, tyMin)
    local tmax = math.min(txMax, tyMax)

    if tmin > tmax then return nil end

    local normal
    if txMin > tyMin then
        normal = Vector(dir.X > 0 and -1 or 1, 0)
    else
        normal = Vector(0, dir.Y > 0 and -1 or 1)
    end

    return tmin, normal
end

---Frame de juego actual. No avanza en pausa y es el mismo durante toda una actualización:
---sirve para saber si algo ya pasó en este frame.
---@return integer
local function CurrentFrame()
    return game:GetFrameCount()
end

---Tiempo actual en milisegundos (REPENTOGON). Sirve para medir duraciones;
---no sirve para comparar frames, porque cambia en cada llamada.
---@return number
local function NowMs()
    return Isaac.GetNanoTime() / 1e6
end

---@class BounceState
---@field PrevPosition Vector?
---@field PrevVelocity Vector?
---@field PrevMotionFrame integer?
---@field LastProcessedFrame integer?
---@field LastBounceFrame integer?
---@field LastRealBounceNormal Vector?
---@field LastRealBounceTime number? ms
---@field FlingOwner table?
---@field EnemyRehitAt table<integer, number> ms

---Estado del rebote del jugador, agrupado en data(player).Bounce.
---@param player EntityPlayer
---@return BounceState
local function GetState(player)
    local pData = data(player)
    pData.Bounce = pData.Bounce or { EnemyRehitAt = {} }
    return pData.Bounce
end

-------------------------------------------------------------------------------
-- ESTADO PREVIO
-------------------------------------------------------------------------------
---Reinicia el estado del rebote cuando empieza un Fling nuevo.
---ClearFlingState crea una tabla StruckEntities nueva al terminar cada Fling,
---así que si la tabla cambió, el estado guardado es de un Fling anterior.
---@param state BounceState
---@param flingParams TREdithFlingStrikeParams
local function SyncFlingState(state, flingParams)
    if state.FlingOwner == flingParams.StruckEntities then return end

    state.FlingOwner = flingParams.StruckEntities
    state.LastRealBounceNormal = nil
    state.LastRealBounceTime = nil
    state.EnemyRehitAt = {}
end

---Vuelve a permitir golpear a los enemigos cuya espera ya terminó.
---@param state BounceState
---@param flingParams TREdithFlingStrikeParams
local function ReleaseStruckEnemies(state, flingParams)
    local nowMs = NowMs()

    for hash, rehitTime in pairs(state.EnemyRehitAt) do
        if nowMs >= rehitTime then
            flingParams.StruckEntities[hash] = nil
            state.EnemyRehitAt[hash] = nil
        end
    end
end

---Guarda posición y velocity ANTES de que el motor mueva al jugador este frame.
---Con flingParams, además reinicia el estado si es un Fling nuevo y libera a los enemigos
---que ya se pueden volver a golpear.
---@param player EntityPlayer
---@param flingParams TREdithFlingStrikeParams?
function Bounce.SnapshotMotion(player, flingParams)
    local state = GetState(player)
    local now = CurrentFrame()

    state.PrevPosition = Vector(player.Position.X, player.Position.Y)
    state.PrevVelocity = Vector(player.Velocity.X, player.Velocity.Y)
    state.PrevMotionFrame = now

    if not flingParams then return end

    SyncFlingState(state, flingParams)
    ReleaseStruckEnemies(state, flingParams)
end

---Estado antes de moverse. Si la instantánea no es de este frame (p. ej. primer frame
---del Fling), se estima a partir del estado actual en vez de usar una de otro Fling.
---@param player EntityPlayer
---@param state BounceState
---@param now integer
---@return Vector prevPos
---@return Vector prevVel
local function GetPreviousState(player, state, now)
    if state.PrevMotionFrame ~= now or not state.PrevPosition then
        return player.Position - player.Velocity, player.Velocity
    end

    return state.PrevPosition, state.PrevVelocity
end

-------------------------------------------------------------------------------
-- REFLEXIÓN COMPARTIDA
-------------------------------------------------------------------------------
---Única función que refleja la velocity (grid y enemigos).
---@param player EntityPlayer
---@param flingParams TREdithFlingStrikeParams
---@param vel Vector
---@param normal Vector
local function ApplyReflection(player, flingParams, vel, normal)
    local reflectVel = ReflectVelocity(vel, normal, RESTITUTION)

    player.Velocity = reflectVel
    flingParams.FlingDirection = reflectVel:Normalized()
    flingParams.FlingVel = reflectVel
end

-------------------------------------------------------------------------------
-- GRID
-------------------------------------------------------------------------------
---
---¿Hay otra celda sólida pegada a esta cara? Si la hay, la cara es interna y no se puede golpear.
---@param grid GridEntity
---@param normal Vector
---@return boolean
local function IsFaceBlocked(grid, normal)
    local neighbor = room:GetGridEntityFromPos(grid.Position + normal * GRID_SIZE)
    if not neighbor then return false end
    if neighbor:ToDoor() then return true end

    local collClass = neighbor.CollisionClass
    return collClass ~= GridCollisionClass.COLLISION_NONE and collClass ~= GridCollisionClass.COLLISION_PIT
end

---Normal de impacto contra la celda: swept test, con fallback por diferencia de posición.
---Si el swept test cae en una cara interna (celda vecina sólida), se usa la normal del otro eje.
---@param prevPos Vector
---@param prevVel Vector
---@param grid GridEntity
---@param playerSize number
---@return Vector normal
---@return number? t distancia desde prevPos hasta el contacto (nil si no hubo intersección)
local function ComputeBounceNormal(prevPos, prevVel, grid, playerSize)
    local dir = prevVel:Normalized()
    local half = GRID_SIZE / 2 + playerSize
    local center = grid.Position
    local halfExtent = Vector(half, half)

    local t, normal = RaySweptAABBIntersect(prevPos, dir, center - halfExtent, center + halfExtent)

    if not normal then
        local diff = prevPos - center
        if math.abs(diff.X) > math.abs(diff.Y) then
            normal = Vector(diff.X > 0 and 1 or -1, 0)
        else
            normal = Vector(0, diff.Y > 0 and 1 or -1)
        end
    end

    if not IsFaceBlocked(grid, normal) then return normal end

    local altNormal = normal.X ~= 0
        and Vector(0, dir.Y > 0 and -1 or 1)
        or Vector(dir.X > 0 and -1 or 1, 0)

    if IsFaceBlocked(grid, altNormal) then return normal, t end

    Log("GRID", "CARA_INTERNA n=(%.0f,%.0f) -> n=(%.0f,%.0f)", normal.X, normal.Y, altNormal.X, altNormal.Y)

    return altNormal, t
end

---Coloca un punto justo fuera de la cara `normal` de la celda, a GRID_PUSH_MARGIN de ella.
---Solo cambia la coordenada del eje de la normal; la otra se conserva.
---@param point Vector punto de contacto (o posición previa si no lo hay)
---@param center Vector centro de la celda
---@param normal Vector
---@param playerSize number
---@return Vector
local function PlaceOutsideFace(point, center, normal, playerSize)
    local dist = GRID_SIZE / 2 + playerSize + GRID_PUSH_MARGIN

    if normal.X ~= 0 then
        return Vector(center.X + normal.X * dist, point.Y)
    end

    return Vector(point.X, center.Y + normal.Y * dist)
end

---¿Esta colisión es la misma pared (celda vecina) que el último rebote real?
---@param state BounceState
---@param normal Vector
---@param playerSize number
---@return boolean
local function IsSameWallAsLastBounce(state, normal, playerSize)
    local lastNormal = state.LastRealBounceNormal
    if not lastNormal then return false end

    local window = BOUNCE_WINDOW_BASE_MS * (playerSize / BASE_PLAYER_SIZE)
    local elapsed = NowMs() - (state.LastRealBounceTime or -math.huge)

    return elapsed <= window and lastNormal:Dot(normal) > SAME_WALL_DOT
end

---@param player EntityPlayer
---@param flingParams TREdithFlingStrikeParams
---@param state BounceState
---@param grid GridEntity
---@param prevPos Vector
---@param prevVel Vector
---@param normal Vector
---@param t number?
---@param now integer
local function ApplyGridBounce(player, flingParams, state, grid, prevPos, prevVel, normal, t, now)
    -- Punto de contacto sobre el recorrido de este frame (sin pasarse de lo que se movió)
    local contact = t ? (prevPos + prevVel:Normalized() * math.min(t, prevVel:Length())) : prevPos

    ApplyReflection(player, flingParams, prevVel, normal)
    player.Position = PlaceOutsideFace(contact, grid.Position, normal, player.Size)

    state.LastRealBounceNormal = normal
    state.LastRealBounceTime = NowMs()
    state.LastBounceFrame = now -- compartido con el rebote contra enemigos
end

---Llamar desde MC_PRE_PLAYER_GRID_COLLISION (solo si IsFlinging).
---Si devuelve IGNORED, no retornar nada en el callback; en cualquier otro caso, retornar true.
---@param player EntityPlayer
---@param flingParams TREdithFlingStrikeParams
---@param grid GridEntity
---@return BounceResult
function Bounce.ResolveGridCollision(player, flingParams, grid)
    if not grid or grid:ToDoor() ~= nil then return Result.IGNORED end

    local state = GetState(player)
    local now = CurrentFrame()

    -- Un solo rebote por frame. Si ya se reflejó este frame (otra celda, una puerta o un enemigo),
    -- no se refleja de nuevo, pero el motor sí resuelve la colisión para que no se meta en el bloque
    if state.LastProcessedFrame == now or state.LastBounceFrame == now then
        Log("GRID", "IGNORED (ya procesado este frame, resuelve el motor)")
        return Result.IGNORED
    end
    state.LastProcessedFrame = now

    SyncFlingState(state, flingParams)

    local prevPos, prevVel = GetPreviousState(player, state, now)
    if prevVel:Length() < MIN_SPEED then return Result.IGNORED end

    local normal, t = ComputeBounceNormal(prevPos, prevVel, grid, player.Size)

    if IsSameWallAsLastBounce(state, normal, player.Size) then
        player.Position = PlaceOutsideFace(prevPos, grid.Position, state.LastRealBounceNormal, player.Size)
        Log("GRID", "SAME_WALL n=(%.0f,%.0f)", normal.X, normal.Y)
        return Result.SUPPRESSED
    end

    Log("GRID", "REFLECT prevPos=(%.1f,%.1f) prevVel=(%.2f,%.2f) n=(%.0f,%.0f)",
        prevPos.X, prevPos.Y, prevVel.X, prevVel.Y, normal.X, normal.Y)

    ApplyGridBounce(player, flingParams, state, grid, prevPos, prevVel, normal, t, now)

    return Result.BOUNCED
end

-------------------------------------------------------------------------------
-- PUERTAS (detección predictiva, sin callback de grid)
-------------------------------------------------------------------------------
-- Normal hacia el interior de la sala según el lado de la puerta (slot % 4):
-- izquierda, arriba, derecha, abajo
local DOOR_NORMALS = { [0] = Vector(1, 0), Vector(0, 1), Vector(-1, 0), Vector(0, -1) }

---Puerta más cercana contra la que choca el movimiento de este frame.
---Abiertas o cerradas: durante el Fling ninguna puerta se puede atravesar.
---Solo cuenta si el jugador se mueve hacia la puerta (vel · normal < 0).
---@param pos Vector
---@param vel Vector
---@param playerSize number
---@return GridEntityDoor? door
---@return Vector? normal
---@return number? t distancia hasta el impacto
local function FindDoorHit(pos, vel, playerSize)
    local dir = vel:Normalized()
    local half = GRID_SIZE / 2 + playerSize
    local halfExtent = Vector(half, half)

    local bestDoor, bestNormal, bestT = nil, nil, vel:Length()

    for slot = 0, DoorSlot.DOWN1 do
        local door = room:GetDoor(slot)

        if not door then continue end

        local normal = DOOR_NORMALS[slot % 4]

        if vel:Dot(normal) >= 0 then continue end

        local center = door.Position
        local t = RaySweptAABBIntersect(pos, dir, center - halfExtent, center + halfExtent)

        if not t then continue end
        if t > bestT then continue end

        bestDoor, bestNormal, bestT = door, normal, t
    end

    return bestDoor, bestNormal, bestT
end

---Llamar al inicio de MC_PRE_PLAYER_UPDATE (antes de SnapshotMotion) mientras haya Fling.
---Refleja contra cualquier puerta (abierta o cerrada) ANTES de que el motor mueva al jugador.
---Devuelve la puerta contra la que rebotó, o nil si no hubo rebote.
---@param player EntityPlayer
---@param flingParams TREdithFlingStrikeParams
---@return GridEntityDoor?
function Bounce.ResolveDoorCollision(player, flingParams)
    local state = GetState(player)
    local now = CurrentFrame()
    if state.LastBounceFrame == now then return nil end

    SyncFlingState(state, flingParams)

    local vel = player.Velocity
    if vel:Length() < MIN_SPEED then return nil end

    local door, normal, t = FindDoorHit(player.Position, vel, player.Size)
    if not (door and normal and t) then return nil end

    Log("DOOR", "REFLECT vel=(%.2f,%.2f) n=(%.0f,%.0f) t=%.1f", vel.X, vel.Y, normal.X, normal.Y, t)

    ApplyReflection(player, flingParams, vel, normal)
    player.Position = player.Position + vel:Normalized() * t + normal * DOOR_PUSH_MARGIN

    state.LastRealBounceNormal = normal
    state.LastRealBounceTime = NowMs()
    state.LastBounceFrame = now

    return door
end

-------------------------------------------------------------------------------
-- ENEMIGOS
-------------------------------------------------------------------------------
---Normal radial (centro del enemigo hacia el jugador) y penetración.
---@param player EntityPlayer
---@param ent Entity
---@return Vector? normal
---@return number penetration
local function ComputeEnemyNormal(player, ent)
    local diff = player.Position - ent.Position
    local dist = diff:Length()
    if dist < MIN_SPEED then return nil, 0 end

    return diff:Normalized(), math.max(player.Size + ent.Size - dist, 0)
end

---¿El golpe mata al enemigo? No depende de cuándo aplique el juego el daño:
---si la vida ya bajó, se mira si murió; si no cambió, se predice con el daño del golpe.
---@param ent Entity
---@param hpBefore number vida antes del golpe
---@param damage number
---@return boolean
local function IsKillingBlow(ent, hpBefore, damage)
    if ent:IsDead() or ent.HitPoints <= 0 then return true end
    if ent.HitPoints < hpBefore then return false end -- daño ya aplicado y sigue vivo

    return damage >= hpBefore
end

---Llamar tras golpear a un enemigo durante el Fling.
---@param player EntityPlayer
---@param flingParams TREdithFlingStrikeParams
---@param ent Entity
---@param hash integer
---@param hpBefore number vida del enemigo justo antes del golpe
function Bounce.TriggerEnemyBounce(player, flingParams, ent, hash, hpBefore)
    -- Si el golpe lo mata, se atraviesa sin rebotar
    if IsKillingBlow(ent, hpBefore or ent.HitPoints, flingParams.StrikeDamage) then return end

    local state = GetState(player)
    local now = CurrentFrame()

    SyncFlingState(state, flingParams)

    -- Se puede volver a golpear tras una espera (antes se liberaba al instante: un golpe por frame)
    state.EnemyRehitAt[hash] = NowMs() + ENEMY_REHIT_COOLDOWN_MS

    if state.LastBounceFrame == now then
        Log("ENEMY", "SKIP (ya rebotó este frame)")
        return
    end

    local vel = player.Velocity
    if vel:Length() < MIN_SPEED then return end

    local normal, penetration = ComputeEnemyNormal(player, ent)
    if not normal then return end

    -- Solo se refleja si se acerca al enemigo; si ya se aleja, reflejar lo devolvería contra él
    if vel:Dot(normal) >= 0 then
        Log("ENEMY", "SKIP (ya se aleja)")
        return
    end

    Log("ENEMY", "REFLECT vel=(%.2f,%.2f) n=(%.2f,%.2f) pen=%.1f",
        vel.X, vel.Y, normal.X, normal.Y, penetration)

    ApplyReflection(player, flingParams, vel, normal)
    player.Position = player.Position + normal * (penetration + ENEMY_PUSH_MARGIN)

    state.LastBounceFrame = now
    state.LastRealBounceNormal = nil -- la pared del rebote anterior deja de contar como "la misma"
end

return Bounce