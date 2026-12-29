local config = require('scripts.TrainerQoL.config')
if not config.enabled then return {} end
local compat = require('scripts.TrainerQoL.compat')
if not compat.supported('player') then return {} end

local core = require('openmw.core')
local I = require('openmw.interfaces')
local input = require('openmw.input')
local self = require('openmw.self')
local ui = require('openmw.ui')
local backend = require('scripts.TrainerQoL.backend')
local log = require('scripts.TrainerQoL.log')
local progression = require('scripts.TrainerQoL.progression')
local view = require('scripts.TrainerQoL.view')

local KEY = input.KEY
local keys = { KEY.UpArrow, KEY.DownArrow, KEY.Enter, KEY.NP_Enter, KEY.E, KEY.Escape }
local held = {}
local element, trainer, snapshot
local selected = 1
local selectedId
local pending, fault
local sequence = 0
local generation = 0
local status
local updateView

local function active()
    return element ~= nil and I.UI.getMode() == I.UI.MODE.Training
end

local function cancelPending()
    if not pending then return end
    pending.cancelled = true
    local ok, err = pcall(core.sendGlobalEvent, 'TrainerQoL_Cancel', { id = pending.id })
    if not ok then log.error('Cancellation delivery failed: ' .. tostring(err)) end
end

local function hide()
    generation = generation + 1
    if element then element:destroy(); element = nil end
    updateView = nil
    snapshot = nil
    held = {}
end

local function close()
    if not active() then return end
    cancelPending()
    hide()
    trainer = nil
    selectedId = nil
    I.UI.removeMode(I.UI.MODE.Training)
end

local function render()
    updateView(snapshot, selected, status, fault)
    element:update()
end

local function selectRow(index)
    if not active() or pending or not snapshot.rows[index] then return end
    selected = index
    selectedId = snapshot.rows[index].id
    status = nil
    render()
end

local function acceptSnapshot(data, reason)
    snapshot = data or { trainerName = 'Training unavailable', rows = {}, notice = reason,
        purchasesEnabled = config.enablePurchases == true }
    selected = 1
    for index, row in ipairs(snapshot.rows) do
        if row.id == selectedId then selected = index; break end
    end
    selectedId = snapshot.rows[selected] and snapshot.rows[selected].id or nil
end

local function requestTraining()
    if not active() or pending then return end
    if fault then status = fault; render(); return end
    local previous = snapshot.rows[selected]
    local ok, result = pcall(backend.request, trainer, self, selectedId)
    if not ok then
        log.error('Training request failed: ' .. tostring(result))
        result = { reason = 'Training data could not be refreshed. Close and reopen Training.' }
    end
    acceptSnapshot(result.snapshot, result.reason)
    status = not result.ready and view.resultMessage(result) or nil
    if result.ready then
        if not previous or previous.current ~= result.row.current or previous.price ~= result.row.price then
            status = view.resultMessage({ code = 'quote_changed' })
        elseif not compat.canProgress(I) then
            log.error('Trainer progression is unavailable.')
            status = 'Training unavailable.'
        else
            sequence = sequence + 1
            pending = { id = sequence, trainer = trainer, skillId = selectedId,
                price = result.row.price, level = result.row.current }
            log.debug(string.format('Request %d: %s at base %.2f, price %.0f gold.',
                pending.id, pending.skillId, pending.level, pending.price))
            local sent, err = pcall(core.sendGlobalEvent, 'TrainerQoL_Request', {
                id = pending.id, player = self.object, trainer = trainer, skillId = selectedId,
                price = pending.price, level = pending.level,
            })
            status = 'Training...'
            if not sent then
                log.error(tostring(err))
                fault = 'Request delivery failed. Purchases stopped; reload a pre-training save.'
                status = fault
            end
        end
    end
    render()
end

local function clickRow(index)
    if not active() or pending or not snapshot.rows[index] then return end
    selectRow(index)
    if snapshot.rows[index].trainable then requestTraining() end
end

local function keyPress(key)
    if not active() then return end
    local code = key.code
    if held[code] then return end
    held[code] = true
    if key.withAlt or key.withCtrl or key.withSuper then return end
    if code == KEY.UpArrow or code == KEY.DownArrow then
        local count = #snapshot.rows
        if count > 0 then selectRow((selected - 1 + (code == KEY.UpArrow and -1 or 1)) % count + 1) end
    elseif code == KEY.Enter or code == KEY.NP_Enter or code == KEY.E then
        requestTraining()
    elseif code == KEY.Escape then
        close()
    end
end

local function keyRelease(key) held[key.code] = nil end

local function show(target)
    hide()
    if target and target ~= trainer then selectedId = nil end
    trainer = target or trainer
    acceptSnapshot(backend.snapshot(trainer, self))
    status = pending and 'Training...' or nil
    log.debug('Opened Training for ' .. snapshot.trainerName)
    -- Ignore the Enter/E that opened the service until it is released.
    for _, code in ipairs(keys) do held[code] = input.isKeyPressed(code) end
    local currentGeneration = generation
    local function guarded(callback)
        return function(...)
            if currentGeneration == generation then return callback(...) end
        end
    end
    local actions = {
        select = guarded(clickRow), train = guarded(requestTraining), close = guarded(close),
        keyPress = guarded(keyPress), keyRelease = guarded(keyRelease),
    }
    local layout
    layout, updateView = view.build(actions)
    updateView(snapshot, selected, status, fault)
    element = ui.create(layout)
end

-- Registration disables native Training. Wait for the global-only payment
-- and refund checks so a missing coordinator cannot leave a request pending.
local registered = false
local function register()
    if registered then return end
    local ok, err = pcall(I.UI.registerWindow, 'Training', show, hide)
    if not ok then log.warn('Cannot register Training: ' .. tostring(err)) end
    registered = ok
end
if not config.enablePurchases then register() end

local function grant(data)
    if not pending or data.id ~= pending.id or pending.grantHandled then return end
    pending.grantHandled = true -- Set before dispatch, even if a handler throws.
    local result
    local ok, err = pcall(function()
        if pending.cancelled or not active() or trainer ~= pending.trainer or data.trainer ~= trainer
            or data.skillId ~= pending.skillId or data.price ~= pending.price
            or not config.enablePurchases then
            result = { granted = false, reason = 'Training closed or cancelled before the skill increase.' }
            return
        end
        local check = backend.request(trainer, self, pending.skillId, pending.price)
        if not check.ready or check.row.current ~= pending.level or check.row.price ~= pending.price then
            result = { granted = false, reason = check.reason or 'Training values changed while payment was pending.' }
            return
        end
        result = progression.grant(self, pending.skillId, data.before, pending)
    end)
    if not ok then
        log.error(tostring(err))
        result = { granted = false, fault = true, reason = 'Progression error: ' .. tostring(err) }
    end
    result.id = data.id
    log.trace('player.grant_ack', pending, function()
        return { granted = result.granted, attempted = result.attempted, fault = result.fault,
            reason = result.reason, uiMode = I.UI.getMode() }
    end)
    local sent, sendError = pcall(core.sendGlobalEvent, 'TrainerQoL_Progress', result)
    if not sent then
        log.error('Progression result delivery failed: ' .. tostring(sendError))
        fault = 'Progression result delivery failed. Purchases stopped; load a pre-training save.'
        if active() then status = fault; render() end
    end
end

return {
    engineHandlers = {
        onKeyPress = keyPress, onKeyRelease = keyRelease,
        onSave = function() return { sequence = sequence, pending = pending ~= nil, fault = fault } end,
        onLoad = function(data)
            data = data or {}
            sequence, pending, fault = data.sequence or 0, nil, data.fault
            if backend.isLegacyClockFault(fault) then fault = nil end
            if data.pending then fault = 'Save loaded during pending training. Load a pre-training save before purchasing.' end
        end,
    },
    eventHandlers = {
        TrainerQoL_Ready = register,
        TrainerQoL_Grant = grant,
        TrainerQoL_Result = function(result)
            if not pending or result.id ~= pending.id then return end
            pending = nil
            if result.fault then fault = result.reason end
            log.debug('Request result: ' .. tostring(result.code))
            if active() then
                acceptSnapshot(backend.snapshot(trainer, self))
                status = view.resultMessage(result)
                render()
            else
                ui.showMessage(view.resultMessage(result))
            end
        end,
        TrainerQoL_Fault = function(reason)
            fault = reason
            log.error(reason)
            if active() then status = reason; render() end
        end,
        UiModeChanged = function()
            for _, mode in ipairs(I.UI.modes) do
                if mode == I.UI.MODE.Training then return end
            end
            cancelPending()
            hide()
            trainer = nil
            selectedId = nil
        end,
    },
}
