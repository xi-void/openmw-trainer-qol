local config = require('scripts.TrainerQoL.config')
if not config.enabled then return {} end

local core = require('openmw.core')
local I = require('openmw.interfaces')
local input = require('openmw.input')
local self = require('openmw.self')
local ui = require('openmw.ui')
local backend = require('scripts.TrainerQoL.backend')
local log = require('scripts.TrainerQoL.log')
local view = require('scripts.TrainerQoL.view')

-- Fail before registering: unsupported engines retain their original window.
if core.API_REVISION ~= 129 or not I.UI or I.UI.version ~= 3 or not I.MWUI then
    print('[TrainerQoL] Read-only prototype requires the OpenMW 0.51 API (v129, UI v3).')
    return {}
end

local KEY = input.KEY
local keys = { KEY.UpArrow, KEY.DownArrow, KEY.Enter, KEY.NP_Enter, KEY.E, KEY.Escape }
local held = {}
local element, trainer, snapshot
local selected = 1
local selectedId
local busy = false
local generation = 0
local status = 'Purchases unavailable on stock 0.51. Training attempts refresh costs and restrictions.'
local actions

local function active()
    return element ~= nil and I.UI.getMode() == I.UI.MODE.Training
end

local function hide()
    generation = generation + 1
    if element then element:destroy(); element = nil end
    snapshot = nil
    held = {}
end

local function close()
    if not active() then return end
    hide()
    trainer = nil
    selectedId = nil
    I.UI.removeMode(I.UI.MODE.Training)
end

local function render()
    element.layout = view.layout(snapshot, selected, status, actions)
    element:update()
end

local function selectRow(index)
    if not active() or not snapshot.rows[index] then return end
    selected = index
    selectedId = snapshot.rows[index].id
    status = snapshot.rows[index].reason
    render()
end

local function acceptSnapshot(data, reason)
    snapshot = data or { trainerName = 'Training unavailable', rows = {}, notice = reason }
    selected = 1
    for index, row in ipairs(snapshot.rows) do
        if row.id == selectedId then selected = index; break end
    end
    selectedId = snapshot.rows[selected] and snapshot.rows[selected].id or nil
end

local function requestTraining()
    if not active() or busy then return end
    busy = true
    local ok, result = pcall(backend.request, trainer, self, selectedId)
    busy = false
    if not ok then
        log.error('Training request failed: ' .. tostring(result))
        result = { reason = 'Training data could not be refreshed. Close and reopen Training.' }
    end
    acceptSnapshot(result.snapshot, result.reason)
    status = result.reason
    render()
end

local function clickRow(index)
    selectRow(index)
    requestTraining()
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
    status = snapshot.rows[selected] and snapshot.rows[selected].reason or snapshot.notice
    log.debug('Opened Training for ' .. snapshot.trainerName)
    -- Ignore the Enter/E that opened the service until it is released.
    for _, code in ipairs(keys) do held[code] = input.isKeyPressed(code) end
    local currentGeneration = generation
    local function guarded(callback)
        return function(...)
            if currentGeneration == generation then return callback(...) end
        end
    end
    actions = {
        select = guarded(clickRow), train = guarded(requestTraining), close = guarded(close),
        keyPress = guarded(keyPress), keyRelease = guarded(keyRelease),
    }
    element = ui.create(view.layout(snapshot, selected, status, actions))
end

I.UI.registerWindow('Training', show, hide)

return {
    engineHandlers = { onKeyPress = keyPress, onKeyRelease = keyRelease },
    eventHandlers = {
        UiModeChanged = function()
            for _, mode in ipairs(I.UI.modes) do
                if mode == I.UI.MODE.Training then return end
            end
            hide()
            trainer = nil
            selectedId = nil
        end,
    },
}
