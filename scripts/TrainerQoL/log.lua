local config = require('scripts.TrainerQoL.config')

local function fields(value)
    local kind = type(value)
    if kind == 'number' then return string.format('%.17g', value) end
    if kind == 'string' then return string.format('%q', value) end
    if kind ~= 'table' then return tostring(value) end
    local entries = {}
    for key, field in pairs(value) do
        entries[#entries + 1] = tostring(key) .. '=' .. fields(field)
    end
    table.sort(entries)
    return '{' .. table.concat(entries, ', ') .. '}'
end

return {
    debug = function(message)
        if config.debug then print('[TrainerQoL] ' .. message) end
    end,
    trace = function(stage, request, collect)
        if not config.debug then return end
        -- Diagnostic reads must never affect a transaction decision.
        local ok, message = pcall(function()
            local trainer = request.trainer
            local valid = trainer and trainer:isValid() or false
            return fields({
                id = request.id, trainerRef = trainer and trainer.id, trainerValid = valid,
                trainerRecord = valid and trainer.recordId or nil,
                skillId = request.skillId, price = request.price, detail = collect(),
            })
        end)
        print('[TrainerQoL] TRACE ' .. stage .. ' ' .. (ok and message or ('diagnostic unavailable: ' .. tostring(message))))
    end,
    error = function(message)
        print('[TrainerQoL] ERROR: ' .. message)
    end,
    warn = function(message)
        print('[TrainerQoL] WARNING: ' .. message)
    end,
}
