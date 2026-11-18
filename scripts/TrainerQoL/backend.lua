-- Shared validation and save compatibility. Mutations belong to the coordinator.
local model = require('scripts.TrainerQoL.model')
local log = require('scripts.TrainerQoL.log')
local config = require('scripts.TrainerQoL.config')
local M = {}
local missing = 'Read-only preview: enablePurchases is disabled.'

-- Older builds persisted this clock-only warning as a transaction fault.
function M.isLegacyClockFault(fault)
    return fault == 'Training was paid and applied, but the two-hour clock advance could not be verified.'
        .. ' Purchases stopped; load a save from before this transaction.'
end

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

local function inspect(trainer, player, reservedGold)
    local data, reason = model.snapshot(trainer, player)
    if not data then return nil, reason end
    for _, row in ipairs(data.rows) do
        row.blockCode, row.reason = eligibility(row, data.gold + (reservedGold or 0))
        row.eligible = row.blockCode == nil
        row.next = row.eligible and row.current + 1 or nil
        row.trainable = row.eligible and config.enablePurchases == true
        if row.eligible then
            if row.trainable then row.reason = 'Ready to train.'
            else row.blockCode, row.reason = 'read_only', missing end
        end
    end
    data.purchasesEnabled = config.enablePurchases == true
    return data
end

function M.snapshot(trainer, player, reservedGold)
    local ok, data, reason = pcall(inspect, trainer, player, reservedGold)
    if not ok then
        log.error('Cannot read training data: ' .. tostring(data))
        return nil, 'Could not read trainer data. Close and reopen Training.'
    end
    return data, reason
end

function M.request(trainer, player, skillId, reservedGold)
    -- reservedGold is used only while an acknowledged payment is held.
    local data, reason = M.snapshot(trainer, player, reservedGold)
    if not data then return { success = false, code = 'trainer_unavailable', reason = reason } end
    for _, row in ipairs(data.rows) do
        if row.id == skillId then
            if row.trainable then return { ready = true, row = row, snapshot = data } end
            log.debug('Rejected ' .. skillId .. ': ' .. row.blockCode)
            return { success = false, code = row.blockCode, reason = row.reason, snapshot = data }
        end
    end
    return { success = false, code = 'skill_unavailable', snapshot = data,
        reason = data.notice or 'This trainer does not offer the selected skill.' }
end

return M
