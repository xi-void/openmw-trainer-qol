package.path = './?.lua;' .. package.path
local pricing = require('scripts.TrainerQoL.pricing')
local function actor(values, offset)
    return { mercantile = values[offset], luck = values[offset + 1], personality = values[offset + 2],
        fatigueBase = values[offset + 3], fatigueModifier = values[offset + 4], fatigueCurrent = values[offset + 5] }
end
local count = 0
local path = assert(arg[1], 'Expected reference data path')
for line in io.lines(path) do
    local values = {}
    for value in line:gmatch('%S+') do values[#values + 1] = assert(tonumber(value)) end
    assert(#values == 18)
    local price = pricing.calculate(values[1], values[2], {
        disposition = values[3], fatigueBase = values[4], fatigueMult = values[5],
        player = actor(values, 6), trainer = actor(values, 12),
    })
    count = count + 1
    assert(price == values[18], 'Case ' .. count .. ': ' .. price .. ' ~= ' .. values[18])
end
print(count .. ' price cases matched the C++ float reference.')
