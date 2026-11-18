-- Source-derived 0.51 purchase charge, not an engine quote binding.
-- See docs/TRAINING_BACKEND.md for derivation and zero-skill behavior.
local M = {}

local function finite(value)
    assert(type(value) == 'number' and value == value and math.abs(value) < math.huge,
        'Non-finite or missing pricing input')
    return value
end

-- Round to IEEE binary32, ties to even. Native arithmetic uses float, Lua uses
-- double: skipping these conversions can change the final integer gold charge.
local function f32(value)
    finite(value)
    if value == 0 then return 0 end
    local sign = value < 0 and -1 or 1
    local magnitude = math.abs(value)
    local _, exponent = math.frexp(magnitude)
    local unit = math.ldexp(1, math.max(exponent - 24, -149))
    local scaled = magnitude / unit
    local rounded = math.floor(scaled)
    local fraction = scaled - rounded
    if fraction > 0.5 or (fraction == 0.5 and rounded % 2 == 1) then rounded = rounded + 1 end
    local result = rounded * unit
    assert(result < math.ldexp(1, 128), 'Pricing float overflow')
    return sign * result
end

local function add(a, b) return f32(f32(a) + f32(b)) end
local function sub(a, b) return f32(f32(a) - f32(b)) end
local function mul(a, b) return f32(f32(a) * f32(b)) end
local function trunc(value) return value < 0 and math.ceil(value) or math.floor(value) end

local function fatigue(actor, base, multiplier)
    local maximum = math.max(0, add(actor.fatigueBase, actor.fatigueModifier))
    local normalized = 1
    if math.floor(maximum) ~= 0 then
        normalized = math.max(0, f32(f32(actor.fatigueCurrent) / maximum))
    end
    return sub(base, mul(multiplier, sub(1, normalized)))
end

local function rating(actor)
    local mercantile = math.min(f32(actor.mercantile), 100)
    local luck = math.min(mul(0.1, actor.luck), 10)
    local personality = math.min(mul(0.2, actor.personality), 10)
    return mercantile, luck, personality
end

function M.calculate(skillBase, trainingMod, context)
    assert(finite(skillBase) >= 0, 'Negative skill base')
    assert(finite(trainingMod) >= 0 and trainingMod % 1 == 0 and trainingMod <= 2147483647,
        'Invalid iTrainingMod')
    local raw = mul(skillBase, trainingMod)
    assert(raw >= 0 and raw < 2147483648, 'Training base price outside int32 range')
    local basePrice = trunc(raw)
    -- Native selection does not use the native window's preliminary max(1,...).
    if basePrice == 0 then return 0 end
    local disposition = finite(context.disposition)
    assert(disposition % 1 == 0 and disposition >= 0 and disposition <= 100,
        'Invalid derived disposition')
    local a, b, c = rating(context.player)
    local d, e, f = rating(context.trainer)
    local pc = mul(add(add(add(disposition - 50, a), b), c),
        fatigue(context.player, context.fatigueBase, context.fatigueMult))
    local npc = mul(add(add(d, e), f),
        fatigue(context.trainer, context.fatigueBase, context.fatigueMult))
    local factor = mul(0.01, sub(100, mul(0.5, sub(pc, npc))))
    local offered = mul(basePrice, factor)
    assert(offered > -2147483649 and offered < 2147483648, 'Training price outside int32 range')
    return math.max(1, trunc(offered))
end

return M
