-- Run from the repository root with Lua 5.1 or LuaJIT. No engine is launched.
package.path = './?.lua;' .. package.path
local layout = require('tests.ui_layout')
local revisions = { 129, 167 }
local cases = {}
local function test(name, fn)
    cases[#cases + 1] = { name = name, run = fn }
end
local function equal(actual, expected)
    assert(actual == expected, tostring(actual) .. ' ~= ' .. tostring(expected))
end
local function readonly(values)
    return setmetatable({}, {
        __index = values,
        __newindex = function() error('Gameplay mutation attempted') end,
    })
end

local key = { UpArrow = 1, DownArrow = 2, Enter = 3, NP_Enter = 4, E = 5, Escape = 6 }
local records = {
    { id = 'z', name = 'Z skill', attribute = 'strength' },
    { id = 'a', name = 'A skill', attribute = 'strength' },
    { id = 'b', name = 'B skill', attribute = 'strength' },
    { id = 'c', name = 'C skill', attribute = 'strength' },
}
local player = readonly({})
local config = { enabled = false, debug = false, trainerSkillBasis = 'auto' }
package.loaded['scripts.TrainerQoL.config'] = config
local valid, offersTraining, npcStats, playerStats, gold, attribute, reads, disposition, trainingMod, dead
local priceStats
local trainer = readonly({ isValid = function() return valid end })
local modes, windows, physicalKeys, registered, removals
local function resetData()
    valid, offersTraining, gold, attribute, reads = true, true, 123, 50, 0
    disposition, trainingMod, dead = 50, 10, false
    config.trainerSkillBasis = 'auto'
    priceStats = { mercantile = 40, luck = 40, personality = 40,
        base = 100, modifier = 0, current = 100 }
    npcStats, playerStats = {}, {}
    for i, record in ipairs(records) do
        npcStats[record.id] = readonly({ base = 90 - i, modified = 90 - i })
        playerStats[record.id] = readonly({ base = 20 + i, progress = 0.75 })
    end
end
resetData()

local types = {
    NPC = {
        objectIsInstance = function(object) return object == trainer end,
        record = function(object)
            equal(object, trainer)
            reads = reads + 1
            return readonly({ name = 'Test trainer', servicesOffered = readonly({ Training = offersTraining }) })
        end,
        stats = { skills = {} },
        getDisposition = function() return disposition end,
    },
    Actor = {
        isDead = function() return dead end,
        stats = { attributes = { strength = function(object)
            equal(object, player)
            return readonly({ modified = attribute })
        end } },
        inventory = function(object)
            equal(object, player)
            return readonly({ countOf = function(_, id) equal(id, 'gold_001'); return gold end })
        end,
    },
}
for _, record in ipairs(records) do
    local id = record.id
    types.NPC.stats.skills[id] = function(object)
        return object == player and playerStats[id] or npcStats[id]
    end
end
types.NPC.stats.skills.mercantile = function() return readonly({ modified = priceStats.mercantile }) end
for _, id in ipairs({ 'luck', 'personality' }) do
    local attributeId = id
    types.Actor.stats.attributes[id] = function() return readonly({ modified = priceStats[attributeId] }) end
end
types.Actor.stats.dynamic = { fatigue = function() return readonly(priceStats) end }
local core = {
    getGMST = function(name)
        return ({ iTrainingMod = trainingMod, fFatigueBase = 1.25, fFatigueMult = 0.5 })[name]
    end,
    stats = { Skill = { records = records }, Attribute = {
        record = function(id) equal(id, 'strength'); return readonly({ name = 'Strength' }) end,
    } },
}
local UI = { version = 3, MODE = { Training = 'Training' }, WINDOW = { Training = 'Training' } }
UI.getMode = function() return modes[#modes] end
UI.registerWindow = function(name, show, hide)
    equal(name, 'Training')
    assert(not registered, 'Registered more than once')
    registered = { show = show, hide = hide }
end
UI.removeMode = function(mode)
    equal(mode, 'Training')
    removals = removals + 1
    for i = #modes, 1, -1 do if modes[i] == mode then table.remove(modes, i) end end
    registered.hide()
end
package.loaded['openmw.core'] = core
package.loaded['openmw.types'] = types
package.loaded['openmw.self'] = player
package.loaded['openmw.input'] = { KEY = key, isKeyPressed = function(code) return physicalKeys[code] == true end }
package.loaded['openmw.async'] = { callback = function(_, fn) return fn end }
package.loaded['openmw.util'] = { vector2 = function(x, y) return { x = x, y = y } end }
package.loaded['openmw.interfaces'] = {
    UI = UI,
    MWUI = { templates = { textHeader = {}, textNormal = {}, boxSolid = {} } },
    SkillProgression = { skillLevelUp = function() error('Skill increase attempted') end },
}
package.loaded['openmw.ui'] = {
    TYPE = { Container = 'Container', Flex = 'Flex', Text = 'Text', Widget = 'Widget', Image = 'Image' },
    ALIGNMENT = { Start = 'Start', Center = 'Center', End = 'End' },
    layers = { indexOf = function() return 1 end, { size = { x = 800 } } },
    texture = function(options) return options end,
    content = function(items) return items end,
    create = function(layout)
        local element = { layout = layout, updates = 0 }
        function element:update() assert(not self.destroyed); self.updates = self.updates + 1 end
        function element:destroy() self.destroyed = true end
        windows[#windows + 1] = element
        return element
    end,
}
local model = require('scripts.TrainerQoL.model')
local backend = require('scripts.TrainerQoL.backend')
local function ids(snapshot)
    local result = {}
    for _, row in ipairs(snapshot.rows) do result[#result + 1] = row.id end
    return table.concat(result, ',')
end

test('real trainer data and source-derived purchase price', function()
    local snapshot = model.snapshot(trainer, player)
    equal(snapshot.trainerName, 'Test trainer')
    equal(snapshot.gold, 123)
    equal(ids(snapshot), 'z,a,b')
    equal(snapshot.rows[1].current, 21)
    equal(snapshot.rows[1].price, 210)
end)
test('ties preserve content order instead of alphabetical ID order', function()
    for _, record in ipairs(records) do npcStats[record.id] = readonly({ base = 80, modified = 80 }) end
    equal(ids(model.snapshot(trainer, player)), 'z,a,b')
    resetData()
end)
test('ambiguous offers include reordered lists and replaced third skills', function()
    npcStats.a = readonly({ base = 88, modified = 95 })
    equal(#model.snapshot(trainer, player).rows, 0)
    resetData()
    npcStats.c = readonly({ base = 86, modified = 87.5 })
    local snapshot = model.snapshot(trainer, player)
    equal(#snapshot.rows, 0)
    assert(snapshot.notice:find('rankings differ', 1, true))
    resetData()
end)
test('different caps with matching offer order retain both readings', function()
    npcStats.z = readonly({ base = 89, modified = 99 })
    local snapshot = model.snapshot(trainer, player)
    equal(ids(snapshot), 'z,a,b')
    equal(snapshot.rows[1].trainerBase, 89)
    equal(snapshot.rows[1].trainerModified, 99)
    resetData()
end)
test('missing, invalid, non-NPC and non-service targets are rejected', function()
    equal(model.snapshot(nil, player), nil)
    valid = false
    equal(model.snapshot(trainer, player), nil)
    valid = true
    equal(model.snapshot({ isValid = function() return true end }, player), nil)
    offersTraining = false
    equal(model.snapshot(trainer, player), nil)
    resetData()
end)

local function controller(enabled)
    resetData()
    modes, windows, physicalKeys, registered, removals = { 'Dialogue', 'Training' }, {}, {}, nil, 0
    UI.modes = modes
    config.enabled = enabled
    return dofile('scripts/TrainerQoL/player.lua')
end
local function current() return windows[#windows] end
local function findText(fragment) return layout.text(current().layout, fragment) end
local function row(name) return layout.row(current().layout, name) end
local function selected(name)
    equal(layout.named(row(name), 'marker').props.text, '>')
end
local function tap(handlers, code)
    handlers.onKeyPress({ code = code })
    handlers.onKeyRelease({ code = code })
end

test('disabled and pre-129 engines never register or create a window', function()
    equal(next(controller(false)), nil)
    equal(registered, nil)
    equal(#windows, 0)
    core.API_REVISION = 128
    equal(next(controller(true)), nil)
    equal(registered, nil)
end)
test('duplicate key routes and held keys select only once until release', function()
    local script = controller(true)
    physicalKeys[key.Enter] = true
    registered.show(trainer)
    local handlers = script.engineHandlers
    local before = reads
    handlers.onKeyPress({ code = key.Enter })
    equal(reads, before)
    handlers.onKeyRelease({ code = key.Enter })
    handlers.onKeyPress({ code = key.DownArrow })
    selected('A skill')
    current().layout.events.keyPress({ code = key.DownArrow })
    handlers.onKeyPress({ code = key.DownArrow })
    selected('A skill')
    handlers.onKeyRelease({ code = key.DownArrow })
    tap(handlers, key.DownArrow)
    selected('B skill')
    tap(handlers, key.DownArrow)
    selected('Z skill')
    tap(handlers, key.UpArrow)
    selected('B skill')
    equal(handlers.onFrame, nil)
    equal(handlers.onUpdate, nil)
end)
test('keyboard and mouse requests cannot partially apply a transaction', function()
    local script = controller(true)
    gold, attribute = 0, 10
    playerStats.z = readonly({ base = 100, progress = 0.75 })
    registered.show(trainer)
    for _ = 1, 10 do
        for _, code in ipairs({ key.Enter, key.NP_Enter, key.E }) do tap(script.engineHandlers, code) end
        findText('Enter / E: Check').events.mouseClick()
    end
    equal(playerStats.z.base, 100)
    equal(playerStats.z.progress, 0.75)
    equal(gold, 0)
    equal(removals, 0)
    equal(current().destroyed, nil)
    equal(layout.named(row('Z skill'), 'level').props.text, '100')
    findText('Maximum skill reached')
end)
test('mouse selection and stale callbacks after close/reopen', function()
    controller(true)
    registered.show(trainer)
    local skillRow = row('B skill')
    skillRow.events.mouseClick()
    selected('B skill')
    findText('Esc: Close').events.mouseClick()
    equal(removals, 1)
    equal(modes[1], 'Dialogue')
    equal(#modes, 1)
    assert(current().destroyed)
    modes[2] = 'Training'
    registered.show(trainer)
    skillRow.events.mouseClick()
    selected('Z skill')
end)
test('intervening modes hide the UI and can resume the active trainer', function()
    local script = controller(true)
    registered.show(trainer)
    modes[3] = 'Journal'
    registered.hide()
    script.eventHandlers.UiModeChanged()
    tap(script.engineHandlers, key.Enter)
    assert(current().destroyed)
    modes[3] = nil
    registered.show(nil)
    findText('Test trainer')
    tap(script.engineHandlers, key.Escape)
    equal(removals, 1)
    equal(modes[1], 'Dialogue')
    equal(#modes, 1)
end)
test('leaving Training forgets the target and stops input handling', function()
    local script = controller(true)
    registered.show(trainer)
    modes[2] = nil
    registered.hide()
    script.eventHandlers.UiModeChanged()
    local before = reads
    tap(script.engineHandlers, key.E)
    equal(reads, before)
    modes[2] = 'Training'
    registered.show(nil)
    findText('The trainer is unavailable')
    findText('Gold: Unavailable')
end)
test('invalid and failing reads remain closable without showing invented values', function()
    local script = controller(true)
    registered.show(nil)
    findText('Gold: Unavailable')
    findText('Esc: Close').events.mouseClick()
    modes[2] = 'Training'
    registered.show(trainer)
    valid = false
    tap(script.engineHandlers, key.Enter)
    findText('The trainer is unavailable')
    findText('Gold: Unavailable')
    valid = true
    npcStats.z = nil -- Deliberate API/read failure after previously valid data.
    tap(script.engineHandlers, key.E)
    findText('Could not read trainer data')
    findText('Esc: Close').events.mouseClick()
    equal(removals, 2)
end)
test('otherwise valid purchase remains explicitly read-only by default', function()
    resetData()
    gold = 10000
    local result = backend.request(trainer, player, 'z')
    equal(result.success, false)
    equal(result.code, 'read_only')
    equal(result.snapshot.rows[1].next, 22)
    equal(result.snapshot.rows[1].trainable, false)
    equal(playerStats.z.base, 21)
    equal(playerStats.z.progress, 0.75)
    equal(gold, 10000)
end)
test('insufficient gold differs from unavailable backend and unavailable price', function()
    resetData()
    equal(backend.request(trainer, player, 'z').code, 'insufficient_gold')
    gold = 10000
    equal(backend.request(trainer, player, 'z').code, 'read_only')
    trainingMod = nil
    equal(backend.request(trainer, player, 'z').code, 'price_unavailable')
end)
test('trainer, governing attribute and maximum limits', function()
    resetData()
    gold, attribute = 10000, 100
    playerStats.z = readonly({ base = 89, progress = 0.75 })
    equal(backend.request(trainer, player, 'z').code, 'trainer_limit')
    playerStats.z = readonly({ base = 40, progress = 0.75 })
    attribute = 40
    equal(backend.request(trainer, player, 'z').code, 'attribute_limit')
    playerStats.z = readonly({ base = 100, progress = 0.75 })
    local result = backend.request(trainer, player, 'z')
    equal(result.code, 'maximum')
    equal(result.snapshot.rows[1].next, nil)
    playerStats.z = readonly({ base = 99.5, progress = 0.75 })
    equal(backend.request(trainer, player, 'z').code, 'maximum')
end)
test('engine-setting ambiguity and explicitly selected skill basis', function()
    resetData()
    gold, attribute = 10000, 100
    npcStats.z = readonly({ base = 89, modified = 99 })
    playerStats.z = readonly({ base = 90, progress = 0.75 })
    equal(backend.request(trainer, player, 'z').code, 'trainer_setting_unknown')
    config.trainerSkillBasis = 'base'
    equal(backend.request(trainer, player, 'z').code, 'trainer_limit')
    config.trainerSkillBasis = 'modified'
    equal(backend.request(trainer, player, 'z').code, 'read_only')
    npcStats.c = readonly({ base = 86, modified = 101 })
    equal(ids(model.snapshot(trainer, player)), 'c,z,a')
    resetData()
end)
test('refresh reprices changed skills, disposition and training modifier', function()
    resetData()
    gold = 10000
    equal(backend.request(trainer, player, 'z').snapshot.rows[1].price, 210)
    playerStats.z = readonly({ base = 22, progress = 0.75 }) -- external change, not a purchase
    equal(backend.request(trainer, player, 'z').snapshot.rows[1].price, 220)
    disposition = 100
    local discounted = backend.request(trainer, player, 'z').snapshot.rows[1].price
    assert(discounted < 220)
    trainingMod = 20
    assert(backend.request(trainer, player, 'z').snapshot.rows[1].price > discounted)
end)
test('zero-skill and zero-GMST charge match native selection rather than UI clamp', function()
    resetData()
    playerStats.z = readonly({ base = 0, progress = 0.75 })
    equal(model.snapshot(trainer, player).rows[1].price, 0)
    trainingMod = 0
    equal(model.snapshot(trainer, player).rows[2].price, 0)
end)
test('non-offered skill and dead trainer cannot be used for requests', function()
    resetData()
    equal(backend.request(trainer, player, 'c').code, 'skill_unavailable')
    dead = true
    equal(backend.request(trainer, player, 'z').code, 'trainer_unavailable')
end)
test('request deduplication, repeated deliberate inputs, selection and gold formatting', function()
    local script = controller(true)
    gold = 1234567890
    registered.show(trainer)
    findText('Gold: 1,234,567,890')
    tap(script.engineHandlers, key.DownArrow)
    local before = reads
    script.engineHandlers.onKeyPress({ code = key.E })
    current().layout.events.keyPress({ code = key.E })
    script.engineHandlers.onKeyPress({ code = key.E })
    equal(reads, before + 1)
    selected('A skill')
    script.engineHandlers.onKeyRelease({ code = key.E })
    tap(script.engineHandlers, key.E)
    equal(reads, before + 2)
    selected('A skill')
    gold = 0
    tap(script.engineHandlers, key.E)
    findText('Gold: 0')
    findText('Not enough gold')
end)
test('debug logging is configurable; errors remain visible', function()
    local log = require('scripts.TrainerQoL.log')
    local original, messages = print, {}
    print = function(message) messages[#messages + 1] = message end
    config.debug = false
    log.debug('quiet')
    local quietCount = #messages
    config.debug = true
    log.debug('enabled')
    config.debug = false
    log.error('failure')
    print = original
    equal(quietCount, 0)
    equal(#messages, 2)
end)
test('eligibility read errors are contained before presenting a quote', function()
    resetData()
    gold = nil
    local result = backend.request(trainer, player, 'z')
    equal(result.success, false)
    equal(result.code, 'trainer_unavailable')
    equal(result.snapshot, nil)
    assert(result.reason:find('Could not read trainer data', 1, true))
end)
local total = 0
for _, revision in ipairs(revisions) do
    print('Model and preview tests for API ' .. revision)
    for _, case in ipairs(cases) do
        core.API_REVISION = revision
        resetData()
        case.run()
        print('ok - ' .. case.name)
    end
    total = total + #cases
end
for _, revision in ipairs(revisions) do
    print('Transaction tests for API ' .. revision)
    total = total + assert(loadfile('tests/transactions.lua'))(revision)
end
print(total .. ' total tests passed (API doubles).')
