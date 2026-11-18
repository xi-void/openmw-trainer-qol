-- No mutations until native rest/effect advancement and commit support exist.
local model = require('scripts.TrainerQoL.model')
local log = require('scripts.TrainerQoL.log')
local M = { available = false }
local missing = 'Purchases unavailable: vanilla rest/effect processing is not exposed to Lua in OpenMW 0.51.'

local function eligibility(row, gold)
    if row.current + 1 > 100 then return 'maximum', 'Maximum skill level is 100.' end
    local lower = math.min(row.trainerBase, row.trainerModified)
    local upper = math.max(row.trainerBase, row.trainerModified)
    if row.current >= (row.trainerLimit or upper) then
        return 'trainer_limit', 'This trainer cannot increase this skill further.'
    end
    if row.current >= row.attributeValue then
        return 'attribute_limit', 'Increase your governing attribute (' .. row.attributeName .. ') first.'
    end
    if not row.trainerLimit and row.current >= lower then
        return 'trainer_setting_unknown', 'Trainer limit depends on the engine setting. Set trainerSkillBasis to match it.'
    end
    if row.price == nil then return 'price_unavailable', 'Training price could not be calculated.' end
    if gold < row.price then return 'insufficient_gold', 'Insufficient gold for this session.' end
end

local function inspect(trainer, player)
    local data, reason = model.snapshot(trainer, player)
    if not data then return nil, reason end
    for _, row in ipairs(data.rows) do
        row.blockCode, row.reason = eligibility(row, data.gold)
        row.eligible = row.blockCode == nil
        row.next = row.eligible and row.current + 1 or nil
        row.trainable = false
        if row.eligible then row.blockCode, row.reason = 'backend_unavailable', missing end
    end
    return data
end

function M.snapshot(trainer, player)
    local ok, data, reason = pcall(inspect, trainer, player)
    if not ok then
        log.error('Cannot read training data: ' .. tostring(data))
        return nil, 'Could not read trainer data. Close and reopen Training.'
    end
    return data, reason
end

function M.request(trainer, player, skillId)
    local data, reason = M.snapshot(trainer, player) -- Never trust a stale quote.
    if not data then return { success = false, code = 'trainer_unavailable', reason = reason } end
    for _, row in ipairs(data.rows) do
        if row.id == skillId then
            log.debug('Rejected ' .. skillId .. ': ' .. row.blockCode)
            return { success = false, code = row.blockCode, reason = row.reason, snapshot = data }
        end
    end
    return { success = false, code = 'skill_unavailable', snapshot = data,
        reason = data.notice or 'This trainer does not offer the selected skill.' }
end

return M
