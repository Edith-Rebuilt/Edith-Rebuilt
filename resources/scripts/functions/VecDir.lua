local mod = EdithRebuilt
local VecDir = {}

local DIRECTION_BY_QUADRANT = {
    [0] = Direction.RIGHT,
    [1] = Direction.DOWN,
    [2] = Direction.LEFT,
    [3] = Direction.UP,
}

---@param angleDegrees number
---@return Direction
function VecDir.AngleToDirection(angleDegrees)
    return DIRECTION_BY_QUADRANT[math.floor(((angleDegrees + 45) % 360) / 90)]
end

---@param vector Vector
---@return Direction
function VecDir.VectorToDirection(vector)
	return VecDir.AngleToDirection(vector:GetAngleDegrees())
end

---@param v1 Vector
---@param v2 Vector
---@return boolean
function VecDir.VectorEquals(v1, v2)
    return v1.X == v2.X and v1.Y == v2.Y
end

local DEAD_ZONE = 0.3

---@param negative number
---@param positive number
---@return number
local function GetAxisValue(negative, positive)
    if negative > DEAD_ZONE then return -negative end
    if positive > DEAD_ZONE then return positive end
    return 0
end

local INNER_DEAD_ZONE = 0.3
local OUTER_DEAD_ZONE = 0.85 -- From here on the stick counts as fully tilted
local RESPONSE_CURVE = 1.5

---Movement vector from the analog input, its length goes from 0 to 1 depending on how far the stick is tilted.
---Keyboard and d-pad input always have full length, diagonals included.
---@param input table
---@param resizer? number
---@return Vector
function VecDir.GetMovementVector(input, resizer)
    local mirrorMult = mod.Modules.HELPERS.IsMirrorWorld() ? -1 : 1
    local vec = Vector((input.right - input.left) * mirrorMult, input.down - input.up)
    local length = vec:Length()

    if length <= INNER_DEAD_ZONE then return Vector.Zero end

    local tilt = math.min((length - INNER_DEAD_ZONE) / (OUTER_DEAD_ZONE - INNER_DEAD_ZONE), 1)
    local strength = tilt ^ RESPONSE_CURVE

    return vec:Resized(strength * (resizer or 1))
end

return VecDir