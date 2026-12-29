-- Global payment coordinator. Public events provide phase boundaries, not atomicity.
local config = require('scripts.TrainerQoL.config')
if not config.enabled or not config.enablePurchases then return {} end
local compat = require('scripts.TrainerQoL.compat')
if not compat.supported('global') then return {} end
local core = require('openmw.core')

local world = require('openmw.world')
local types = require('openmw.types')
local backend = require('scripts.TrainerQoL.backend')
local progression = require('scripts.TrainerQoL.progression')
local log = require('scripts.TrainerQoL.log')
local tx, fault, lastResult
local ready = false
local lastId = 0
local function integer(n) return type(n) == 'number' and n >= 0 and n <= 2147483647 and n == math.floor(n) end
local function gold(player) return types.Actor.inventory(player):countOf('gold_001') end
-- Sampling is advisory. Keep the lookup inside pcall for strict API tables.
local function gameTime() return core.getGameTime() end

local function traceBalances(current)
    local goldOk, playerGold = pcall(gold, current.player)
    local poolOk, pool = pcall(types.Actor.getBarterGold, current.trainer)
    return { playerGold = goldOk and playerGold or tostring(playerGold),
        trainerPool = poolOk and pool or tostring(pool),
        goldBefore = current.goldBefore, poolBefore = current.poolBefore }
end

local function reply(player, result)
    local ok, err = pcall(function() player:sendEvent('TrainerQoL_Result', result) end)
    if not ok then log.error('Result delivery failed; do not retry: ' .. tostring(err)) end
end

local function finish(success, code, reason, critical)
    local current = tx
    tx = nil
    if critical then fault = reason .. ' Purchases stopped; load a save from before this transaction.' end
    lastResult = { id = current.id, success = success, code = code,
        reason = fault or reason, fault = critical or false }
    log.debug('Request ' .. current.id .. ': ' .. code)
    log.trace('global.result', current, function()
        return { success = success, code = code, fault = lastResult.fault, reason = lastResult.reason }
    end)
    if critical then log.error(lastResult.reason) end
    reply(current.player, lastResult)
end

local function defer(phase)
    tx.phase = phase
    tx.processing = nil
    core.sendGlobalEvent('TrainerQoL_Step', { id = tx.id, phase = phase })
end

local function fail(reason, critical)
    tx.reason, tx.critical = reason, critical or tx.critical
    defer('refund') -- Let queued financial actions settle before compensating them.
end

local function trained(note)
    local level = string.format('%.2f', tx.before.base + 1):gsub('0+$', ''):gsub('%.$', '')
    local summary = string.format('Trained %s to %s for %.0f gold.', tx.skillName, level, tx.price)
    finish(true, 'trained', note and (summary .. ' ' .. note) or summary)
end

local function step(data)
    if not tx or data.id ~= tx.id or data.phase ~= tx.phase then return end
    local phase = tx.phase
    tx.processing = phase
    tx.phase = 'processing' -- A duplicated event cannot execute a phase twice.
    if phase == 'payment' then
        log.trace('global.payment_observed', tx, function() return traceBalances(tx) end)
        if gold(tx.player) ~= tx.goldBefore - tx.price
            or types.Actor.getBarterGold(tx.trainer) ~= tx.poolBefore + tx.price then
            return fail('Payment did not match the requested amount.', true)
        end
        if tx.cancelled then return fail('Training cancelled before the skill increase.') end
        tx.phase = 'grant'
        tx.processing = nil
        tx.player:sendEvent('TrainerQoL_Grant', { id = tx.id, trainer = tx.trainer,
            skillId = tx.skillId, price = tx.price, before = tx.before })
    elseif phase == 'refund' then
        if tx.checkCompensation
            and not progression.equal(progression.capture(tx.player, tx.skillId), tx.before) then
            return finish(false, 'progression_unresolved', 'Progression could not be restored. Payment retained.', true)
        end
        -- Do not overwrite unrelated inventory/pool changes or guess a refund amount.
        local moneyOk, moneyError = pcall(function()
            local money = gold(tx.player)
            if money == tx.goldBefore - tx.removed then
                if tx.removed > 0 then world.createObject('gold_001', tx.removed):moveInto(tx.player) end
            else assert(money == tx.goldBefore, 'Gold changed unexpectedly; automatic refund was not safe') end
        end)
        if not moneyOk then
            tx.critical = true
            tx.reason = tx.reason .. ' Refund error: ' .. tostring(moneyError)
        end
        local poolOk, poolError = pcall(function()
            local pool = types.Actor.getBarterGold(tx.trainer)
            if tx.price > 0 and pool == tx.poolBefore + tx.price then
                types.Actor.setBarterGold(tx.trainer, tx.poolBefore)
            else assert(pool == tx.poolBefore, 'Trainer gold changed; its pool was not overwritten') end
        end)
        if not poolOk then
            tx.critical = true
            tx.reason = tx.reason .. ' Trainer refund error: ' .. tostring(poolError)
        end
        defer('refundCheck')
    elseif phase == 'refundCheck' then
        local readOk, restored = pcall(function()
            return gold(tx.player) == tx.goldBefore and types.Actor.getBarterGold(tx.trainer) == tx.poolBefore
                and (not tx.checkCompensation or progression.equal(progression.capture(tx.player, tx.skillId), tx.before))
        end)
        restored = readOk and restored
        log.trace('global.refund_observed', tx, function()
            local ok, state = pcall(progression.capture, tx.player, tx.skillId)
            return { balances = traceBalances(tx), progression = ok and state or tostring(state),
                restored = restored, progressionWasChecked = tx.checkCompensation == true }
        end)
        finish(false, 'transaction_failed', tx.reason .. (restored and ' Payment restored.' or ' Compensation could not be verified.'),
            tx.critical or not restored)
    elseif phase == 'time' then
        -- The next event batch normally observes the queued advance. This shared
        -- clock can also move for other reasons and gives no per-action result.
        local ok, after = pcall(gameTime)
        if ok and type(after) == 'number' and type(tx.timeBefore) == 'number' then
            local elapsed = after - tx.timeBefore
            local observation = string.format('Request %d clock delta: %.3f s (before %.3f, after %.3f, requested 7200 s).',
                tx.id, elapsed, tx.timeBefore, after)
            if math.abs(elapsed - 7200) <= 1 then log.debug(observation)
            else log.warn(observation) end
        else
            log.warn('Request ' .. tx.id .. ': could not sample the clock after requesting advancement.')
        end
        trained()
    end
end

local function request(data)
    if not ready or type(data) ~= 'table' or data.player ~= world.players[1]
        or not integer(data.id) or data.id == 0 then return end
    if fault then return reply(data.player, { id = data.id, success = false, code = 'fault', reason = fault, fault = true }) end
    if data.id <= lastId then
        if lastResult and data.id == lastResult.id then reply(data.player, lastResult) end
        return
    end
    lastId = data.id
    if tx then
        return reply(data.player, { id = data.id, success = false, code = 'busy', reason = 'A training request is already pending.' })
    end
    local result = backend.request(data.trainer, data.player, data.skillId)
    if not result.ready then
        result.id, result.snapshot = data.id, nil
        return reply(data.player, result)
    end
    local row = result.row
    if row.current ~= data.level or row.price ~= data.price then
        return reply(data.player, { id = data.id, success = false, code = 'quote_changed',
            reason = 'Training values changed. Review the refreshed price and try again.' })
    end
    local pool = types.Actor.getBarterGold(data.trainer)
    assert(integer(pool) and integer(pool + row.price), 'Trainer gold would overflow the engine integer range')
    local before = progression.capture(data.player, data.skillId)
    assert(before.base == row.current, 'Skill changed during validation')
    tx = { id = data.id, player = data.player, trainer = data.trainer, skillId = data.skillId,
        skillName = row.name, price = row.price, before = before, goldBefore = result.snapshot.gold,
        poolBefore = pool, removed = 0, phase = 'reserve' }
    log.trace('global.before_payment', tx, function()
        return { playerGold = tx.goldBefore, trainerPool = tx.poolBefore, progression = before }
    end)
    -- remove() updates counts immediately; setBarterGold() is deferred.
    local left = tx.price
    for _, stack in ipairs(types.Actor.inventory(tx.player):findAll('gold_001')) do
        if left == 0 then break end
        local count = math.min(left, stack.count)
        if count > 0 then
            stack:remove(count)
            tx.removed = tx.removed + count
            left = left - count
        end
    end
    assert(left == 0 and gold(tx.player) == tx.goldBefore - tx.price, 'Gold removal was incomplete')
    if tx.price > 0 then types.Actor.setBarterGold(tx.trainer, tx.poolBefore + tx.price) end
    defer('payment')
end

local function progressResult(data)
    if not tx or data.id ~= tx.id or tx.phase ~= 'grant' then return end
    tx.phase = 'progressCheck'
    if not data.granted then
        if data.fault then
            return finish(false, 'progression_unresolved', (data.reason or 'Progression could not be verified.')
                .. ' Payment retained.', true)
        end
        tx.checkCompensation = data.attempted
        return fail(data.reason or 'Training cancelled.')
    end
    tx.grantAcknowledged = true
    -- The player's self-stat cache is not enough: read engine state globally.
    local applied, matched, field, observed, expected
    if not data.after then
        field = 'missing acknowledgement'
    elseif data.after.base ~= tx.before.base + 1 then
        field, observed, expected = 'acknowledged.base', data.after.base, tx.before.base + 1
    else
        applied = progression.capture(tx.player, tx.skillId)
        matched, field, observed, expected = progression.equalApplied(applied, data.after, tx.before)
    end
    log.trace('global.verify_applied', tx, function()
        return { progression = applied, acknowledged = data.after, balances = traceBalances(tx),
            mismatch = field, observed = observed, expected = expected }
    end)
    if not matched then
        return finish(false, 'progression_unresolved',
            'Applied progression differs from the acknowledged increase. Payment retained.', true)
    end
    if gold(tx.player) ~= tx.goldBefore - tx.price
        or types.Actor.getBarterGold(tx.trainer) ~= tx.poolBefore + tx.price then
        return finish(false, 'payment_changed', 'The skill increased, but payment changed before completion.', true)
    end
    if config.advanceTrainingTime then
        local sampled, before = pcall(gameTime)
        if sampled then tx.timeBefore = before end
        local queued, err = pcall(world.advanceTime, 2)
        if not queued then
            log.warn('Request ' .. tx.id .. ': time advance reported an error: ' .. tostring(err))
            return trained('The optional time advance reported an error.')
        end
        log.trace('global.time_queued', tx, function() return { hours = 2 } end)
        local scheduled, scheduleError = pcall(defer, 'time')
        if not scheduled then
            log.warn('Request ' .. tx.id .. ': could not schedule clock observation: ' .. tostring(scheduleError))
            return trained()
        end
    else trained() end
end

local function guarded(fn)
    return function(data)
        if not config.enabled or not config.enablePurchases then return end
        local ok, err = pcall(fn, data)
        if ok then return end
        log.error(tostring(err))
        if tx then
            log.trace('global.handler_error', tx, function()
                return { phase = tx.phase, processing = tx.processing, error = tostring(err) }
            end)
            if tx.phase == 'reserve' then
                -- A synchronous remove may fail after earlier stacks were debited.
                local readOk, amount = pcall(function() return tx.goldBefore - gold(tx.player) end)
                if readOk and integer(amount) and amount <= tx.price then tx.removed = amount
                else tx.critical = true end
                fail('Payment error: ' .. tostring(err), tx.critical)
            elseif tx.phase == 'grant' then
                fail('Could not deliver the progression request: ' .. tostring(err))
            elseif not tx.grantAcknowledged and tx.processing ~= 'refund' and tx.processing ~= 'refundCheck' then
                fail('Transaction verification error: ' .. tostring(err), true)
            else
                finish(false, 'transaction_error', 'Transaction error: ' .. tostring(err), true)
            end
        elseif type(data) == 'table' and data.player == world.players[1] then
            reply(data.player, { id = data.id, success = false, code = 'transaction_error',
                reason = 'Training validation failed: ' .. tostring(err) })
        end
    end
end

return {
    eventHandlers = {
        TrainerQoL_Request = guarded(request),
        TrainerQoL_Step = guarded(step),
        TrainerQoL_Progress = guarded(progressResult),
        TrainerQoL_Cancel = guarded(function(data)
            if tx and data.id == tx.id then tx.cancelled = true end
        end),
    },
    engineHandlers = {
        onSave = function() return { lastId = lastId, pending = tx ~= nil, fault = fault, lastResult = lastResult } end,
        onLoad = function(data)
            data = data or {}
            lastId, lastResult, tx = data.lastId or 0, data.lastResult, nil
            fault = data.fault
            if backend.isLegacyClockFault(fault) then
                fault = nil
                if lastResult and lastResult.code == 'time_failed' then lastResult = nil end
            end
            if data.pending then
                fault = 'Save loaded during pending training. Purchases stopped; load a save from before that transaction.'
            end
        end,
        onPlayerAdded = function(player)
            local ok, err = pcall(function()
                assert(player == world.players[1], 'Cannot identify the current player')
                compat.checkPayment(player, types.Actor.inventory(player))
                player:sendEvent('TrainerQoL_Ready', {})
            end)
            ready = ok
            if not ok then
                log.warn('Payment unavailable, keeping native Training. ' .. tostring(err))
                return
            end
            if fault then log.error(fault); player:sendEvent('TrainerQoL_Fault', fault) end
        end,
    },
}
