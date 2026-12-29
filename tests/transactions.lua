-- Engine doubles enforce contexts and defer events, barter/time writes and self stats.
-- They deliberately do not certify OpenMW's actual scheduling or third-party mods.
package.path = './?.lua;' .. package.path
local layout = require('tests.ui_layout')
local revision = ... or 129
local count = 0
local S, config, player, trainer, core, types, I, P, G, context
local function eq(a, b) assert(a == b, tostring(a) .. ' ~= ' .. tostring(b)) end
local function test(name, fn) fn(); count = count + 1; print('ok - purchase: ' .. name) end
local key = { UpArrow = 1, DownArrow = 2, Enter = 3, NP_Enter = 4, E = 5, Escape = 6 }
local ids = { 'z', 'a', 'b', 'c' }
local function enqueue(target, event, data) S.events[#S.events + 1] = { target, event, data } end
local function invoke(where, fn, ...)
    local previous = context
    context = where
    local result = fn(...)
    context = previous
    return result
end
local function deferred(fn) S.actions[#S.actions + 1] = fn end
local function proxy(values)
    return setmetatable({}, {
        __index = function(_, k)
            local cache = S.cache[values]
            if cache and cache[k] ~= nil then return cache[k] end
            return values[k]
        end,
        __newindex = function(_, k, v)
            eq(context, 'player')
            S.cache[values] = S.cache[values] or {}
            S.cache[values][k] = v
        end,
    })
end
local function money()
    local total = 0
    for _, stack in ipairs(S.stacks) do total = total + stack.count end
    return total
end
local function stack(n)
    return { count = n, remove = function(self, amount)
        eq(context, 'global')
        S.removes = S.removes + 1
        if S.failRemove == S.removes then error('injected removal failure') end
        assert(amount > 0 and amount <= self.count)
        self.count = self.count - amount
    end }
end
local function text(fragment) return layout.text(S.window.layout, fragment) end
local function row(name) return layout.row(S.window.layout, name) end
local function selected(name) eq(layout.named(row(name), 'marker').props.text, '>') end
local function frame()
    local events = S.events
    S.events = {}
    for _, event in ipairs(events) do
        local script = event[1] == 'global' and G or P
        local handler = script.eventHandlers and script.eventHandlers[event[2]]
        if handler then invoke(event[1], handler, event[3]) end
    end
    local actions = S.actions
    S.actions = {}
    for _, fn in ipairs(actions) do fn() end
    for values, cache in pairs(S.cache) do
        -- The immediate player read still uses the old base for unchanged XP.
        if cache.base and cache.progress == nil then
            values.progress = values.progress * (values.base + 1) / (cache.base + 1)
        end
        for k, v in pairs(cache) do values[k] = v end
    end
    S.cache = {}
end
local function drain()
    for _ = 1, 30 do
        if #S.events == 0 and #S.actions == 0 then return end
        frame()
    end
    error('Transaction event loop did not settle')
end
local function press(code) invoke('player', P.engineHandlers.onKeyPress, { code = code or key.Enter }) end
local function release(code) invoke('player', P.engineHandlers.onKeyRelease, { code = code or key.Enter }) end
local function tap(code) press(code); release(code) end
local function open() invoke('player', S.show, trainer) end

local function addPlayer()
    if G.engineHandlers then
        invoke('global', G.engineHandlers.onPlayerAdded, player)
        drain()
    end
end

local function setup(purchases, viewportWidth, fontSize, beforeLoad)
    for name in pairs(package.loaded) do
        if name:match('^scripts%.TrainerQoL%.') then package.loaded[name] = nil end
    end
    S = { events = {}, actions = {}, cache = {}, calls = 0, removes = 0, pool = 500,
        time = 100000, timeCalls = 0, poolCalls = 0, messages = {}, results = {},
        modes = { 'Dialogue', 'Training' }, skills = {}, npc = {}, valid = true,
        service = true, attribute = 100, level = { progress = 3 }, attr = { strength = 2 },
        spec = { combat = 2, magic = 0, stealth = 0 }, role = 'major', fatigue = 75 }
    S.stacks = { stack(10000) }
    config = { enabled = true, enablePurchases = purchases ~= false, advanceTrainingTime = false,
        trainerSkillBasis = 'auto', debug = false }
    player = { id = 'player', isValid = function() return true end,
        sendEvent = function(_, event, data)
            if event == 'TrainerQoL_Result' then S.results[#S.results + 1] = data end
            enqueue('player', event, data)
        end }
    player.object = player
    player.remove = function() error('Cannot remove the player') end
    player.moveInto = function() error('Cannot move the player into an inventory') end
    trainer = { id = 'trainer', isValid = function() return S.valid end }
    local records = {}
    for i, id in ipairs(ids) do
        records[i] = { id = id, name = id:upper() .. ' skill', attribute = 'strength', specialization = 'combat' }
        S.skills[id] = { base = 20 + i, progress = 0.75 }
        S.npc[id] = { base = 90 - i, modified = 90 - i }
    end
    core = { API_REVISION = revision, stats = { Skill = { records = records }, Attribute = {
        records = { { id = 'strength' } }, record = function() return { name = 'Strength' } end } },
        getGameTime = function()
            if S.throwClockRead then error('injected clock read error') end
            return S.time
        end,
        getGMST = function(id) return ({ iTrainingMod = 10, fFatigueBase = 1.25, fFatigueMult = 0.5 })[id] end,
        sendGlobalEvent = function(event, data) enqueue('global', event, data) end }
    types = { NPC = { objectIsInstance = function(obj) return obj == trainer end,
        record = function(obj) eq(obj, trainer); return { name = 'Test trainer', servicesOffered = { Training = S.service } } end,
        getDisposition = function() return 50 end, stats = { skills = {} } },
        Actor = { isDead = function(obj) return obj == trainer and S.dead or false end,
            stats = { attributes = {}, dynamic = { fatigue = function()
                return { base = 100, modifier = 0, current = S.fatigue }
            end } },
            getBarterGold = function(obj) eq(obj, trainer); assert(S.valid, 'trainer gone'); return S.pool end,
            setBarterGold = function(obj, value)
                eq(context, 'global'); eq(obj, trainer); assert(S.valid, 'trainer gone')
                S.poolCalls = S.poolCalls + 1
                if S.throwPool then error('injected pool error') end
                deferred(function() if not S.dropPool then S.pool = value end end)
            end,
            inventory = function(obj)
                eq(obj, player)
                return { countOf = function(_, id) eq(id, 'gold_001'); return money() end,
                    findAll = function(_, id) eq(id, 'gold_001'); return S.stacks end }
            end } }
    -- A proxy must forward writes to the level's progress as well as nested counters.
    types.Actor.stats.level = function(obj)
        eq(obj, player)
        local level = context == 'player' and proxy(S.level) or S.level
        return setmetatable({}, { __index = function(_, k)
            if k == 'skillIncreasesForAttribute' then return context == 'player' and proxy(S.attr) or S.attr end
            if k == 'skillIncreasesForSpecialization' then return context == 'player' and proxy(S.spec) or S.spec end
            return level[k]
        end, __newindex = function(_, k, v) level[k] = v end })
    end
    for _, id in ipairs(ids) do
        local skillId = id
        types.NPC.stats.skills[id] = function(obj)
            if obj ~= player then return S.npc[skillId] end
            return context == 'player' and proxy(S.skills[skillId]) or S.skills[skillId]
        end
    end
    types.NPC.stats.skills.mercantile = function() return { modified = 40 } end
    for _, id in ipairs({ 'luck', 'personality' }) do types.Actor.stats.attributes[id] = function() return { modified = 40 } end end
    types.Actor.stats.attributes.strength = function() return { modified = S.attribute } end
    I = { UI = { version = 3, MODE = { Training = 'Training' }, WINDOW = { Training = 'Training' }, modes = S.modes,
        getMode = function() return S.modes[#S.modes] end,
        registerWindow = function(_, show, hide)
            S.registrations = (S.registrations or 0) + 1
            S.show, S.hide = show, hide
        end,
        removeMode = function()
            for i = #S.modes, 1, -1 do if S.modes[i] == 'Training' then table.remove(S.modes, i) end end
            S.hide()
        end }, MWUI = { templates = { textHeader = {}, textNormal = { props = { textSize = fontSize or 16 } },
            boxSolid = {} } },
        SkillProgression = { version = 2, SKILL_INCREASE_SOURCES = { Trainer = 'trainer' } } }
    I.SkillProgression.skillLevelUp = function(id, source)
        eq(context, 'player'); eq(source, 'trainer')
        S.calls, S.lastSkill, S.source = S.calls + 1, id, source
        if S.veto then return end
        if S.throwBefore then error('injected progression error') end
        local skill = types.NPC.stats.skills[id](player)
        local level = types.Actor.stats.level(player)
        skill.base = skill.base + (S.increase or 1)
        level.progress = level.progress + (S.role == 'misc' and 0 or (S.role == 'minor' and 2 or 1))
        level.skillIncreasesForAttribute.strength = level.skillIncreasesForAttribute.strength + 1
        level.skillIncreasesForSpecialization.combat = level.skillIncreasesForSpecialization.combat + 1
        if S.throwAfter then error('injected partial progression error') end
    end
    package.loaded['scripts.TrainerQoL.config'] = config
    package.loaded['openmw.core'], package.loaded['openmw.types'] = core, types
    package.loaded['openmw.interfaces'], package.loaded['openmw.self'] = I, player
    package.loaded['openmw.input'] = { KEY = key, isKeyPressed = function() return false end }
    package.loaded['openmw.async'] = { callback = function(_, fn) return fn end }
    package.loaded['openmw.util'] = { vector2 = function(x, y) return { x = x, y = y } end }
    package.loaded['openmw.ui'] = { TYPE = { Text = 'Text', Flex = 'Flex', Container = 'Container',
        Widget = 'Widget', Image = 'Image' },
        ALIGNMENT = { Start = 'Start', Center = 'Center', End = 'End' },
        layers = { indexOf = function() return 1 end, { size = { x = viewportWidth or 800 } } },
        texture = function(options) return options end,
        content = function(x) return x end, showMessage = function(msg) S.messages[#S.messages + 1] = msg end,
        create = function(layout)
            S.window = { layout = layout, update = function(self) assert(not self.destroyed) end,
                destroy = function(self) self.destroyed = true end }
            return S.window
        end }
    package.loaded['openmw.world'] = { players = { player },
        createObject = function(id, amount)
            eq(context, 'global'); eq(id, 'gold_001')
            if S.throwRefund then error('injected refund error') end
            return { moveInto = function(_, obj)
                eq(context, 'global'); eq(obj, player)
                deferred(function() if not S.dropRefund then S.stacks[#S.stacks + 1] = stack(amount) end end)
            end }
        end,
        advanceTime = function(hours)
            eq(context, 'global'); eq(hours, 2); S.timeCalls = S.timeCalls + 1
            if S.throwTime then error('injected time error') end
            deferred(function() if not S.dropTime then S.time = S.time + hours * 3600 end end)
        end }
    if beforeLoad then beforeLoad() end
    P = invoke('player', dofile, 'scripts/TrainerQoL/player.lua')
    G = invoke('global', dofile, 'scripts/TrainerQoL/global.lua')
    if config.enablePurchases then eq(S.show, nil) end
    addPlayer()
    if S.show then open() end
end
local function purchase(code) tap(code); drain() end
local function last() return S.results[#S.results] end
local function unchanged()
    eq(money(), 10000); eq(S.pool, 500); eq(S.skills.z.base, 21)
    eq(S.skills.z.progress, 0.75); eq(S.level.progress, 3); eq(S.attr.strength, 2); eq(S.time, 100000)
end

local function captureLog(run)
    local original, messages = print, {}
    print = function(message) messages[#messages + 1] = message end
    local ok, err = pcall(run)
    print = original
    assert(ok, err)
    return table.concat(messages, '\n')
end

local function startup(change, purchases)
    return captureLog(function() setup(purchases, nil, nil, change) end)
end

local function expectNative(change)
    local output = startup(change)
    assert(output:find('WARNING', 1, true), output)
    eq(S.registrations, nil); eq(S.window, nil); eq(#S.events, 0)
    eq(S.removes, 0); eq(S.poolCalls, 0); eq(S.calls, 0)
    unchanged()
end

test('verified revisions register once without warnings, including duplicate readiness', function()
    eq(startup(), '')
    addPlayer()
    eq(S.registrations, 1)
    purchase(key.NP_Enter); eq(last().success, true); eq(S.calls, 1)
end)

test('old, missing and malformed revisions disable both scripts', function()
    for _, value in ipairs({ 128, '167', 167.5, math.huge, false }) do
        expectNative(function() core.API_REVISION = value or nil end)
        eq(next(P), nil); eq(next(G), nil)
    end
end)

test('intermediate and future revisions accept compatible interfaces and warn above 167', function()
    for _, value in ipairs({ 166, 168, 999 }) do
        local output = startup(function()
            core.API_REVISION = value
            I.UI.version, I.SkillProgression.version = 4, 3
            config.advanceTrainingTime = true
        end)
        if value > 167 then
            for _, contextName in ipairs({ 'player', 'global' }) do
                assert(output:find('WARNING: ' .. contextName .. ': Lua API revision ' .. value, 1, true), output)
            end
            assert(output:find('167', 1, true), output)
        else eq(output, '') end
        purchase()
        eq(last().success, true); eq(S.calls, 1); eq(S.skills.z.progress, 0.75 * 22 / 23)
        eq(money(), 9790); eq(S.pool, 710); eq(S.time, 107200)
        S.veto = true
        purchase()
        eq(last().success, false); eq(money(), 9790); eq(S.pool, 710); eq(S.time, 107200)
    end
end)

test('missing common data or event APIs disable both scripts', function()
    for _, remove in ipairs({
        function() core.getGMST = nil end,
        function() core.stats.Skill = nil end,
        function() core.sendGlobalEvent = false end,
        function() types.Actor.inventory = nil end,
        function() types.Actor.stats.level = nil end,
        function() types.NPC.stats.skills.a = nil end,
        function() types.NPC.getDisposition = nil end,
    }) do
        expectNative(remove)
        eq(next(P), nil); eq(next(G), nil)
    end
end)

test('missing player capabilities retain native Training even on future revisions', function()
    for _, remove in ipairs({
        function() I.UI = nil end,
        function() I.UI.version = 2 end,
        function() I.UI.registerWindow = false end,
        function() I.UI.removeMode = nil end,
        function() I.UI.MODE = setmetatable({}, { __index = function() error('Unknown mode') end }) end,
        function() I.MWUI.templates.textNormal = nil end,
        function() package.loaded['openmw.ui'].create = nil end,
        function() package.loaded['openmw.async'] = nil end,
        function() package.loaded['openmw.input'].isKeyPressed = nil end,
        function() I.SkillProgression = nil end,
        function() I.SkillProgression.skillLevelUp = true end,
        function() I.SkillProgression.SKILL_INCREASE_SOURCES.Trainer = nil end,
    }) do
        expectNative(function() core.API_REVISION = 200; remove() end)
        eq(next(P), nil)
    end
end)

test('missing global-only payment or refund capabilities prevent window registration', function()
    for _, remove in ipairs({
        function() package.loaded['openmw.world'] = nil end,
        function() package.loaded['openmw.world'].players = nil end,
        function() package.loaded['openmw.world'].players = {} end,
        function() package.loaded['openmw.world'].createObject = nil end,
        function() types.Actor.getBarterGold = nil end,
        function() types.Actor.setBarterGold = false end,
        function() player.sendEvent = nil end,
        function() player.moveInto = nil end,
        function() types.Actor.inventory = function() return { countOf = money } end end,
    }) do
        expectNative(remove)
    end
end)

test('preview and instant training need only the capabilities they use', function()
    eq(startup(function()
        I.SkillProgression, core.sendGlobalEvent, types.Actor.stats.level = nil, nil, nil
        package.loaded['openmw.world'] = nil
    end, false), '')
    purchase(); text('Purchases are disabled'); unchanged()
    local function noClock()
        package.loaded['openmw.world'].advanceTime = nil
        core.getGameTime = nil
    end
    eq(startup(noClock), '')
    purchase(); eq(last().success, true); eq(S.timeCalls, 0)
    expectNative(function() config.advanceTrainingTime = true; noClock() end)
end)

test('a missing advisory clock reader cannot fault a completed purchase', function()
    startup(function()
        config.advanceTrainingTime = true
        core.getGameTime = nil
        setmetatable(core, { __index = function() error('Unknown API field') end })
    end)
    local output = captureLog(function() purchase() end)
    assert(output:find('could not sample the clock', 1, true))
    eq(last().success, true); eq(S.time, 107200); eq(S.timeCalls, 1)
end)

test('missing XP or counter data prevents payment before any mutation', function()
    for _, remove in ipairs({
        function() S.skills.z.progress = nil end,
        function() S.level.progress = nil end,
        function() S.attr.strength = nil end,
        function() S.spec.stealth = nil end,
    }) do
        setup(); remove(); purchase()
        eq(last().code, 'transaction_error')
        eq(S.removes, 0); eq(S.poolCalls, 0); eq(S.calls, 0); eq(S.timeCalls, 0)
    end
end)

test('loss of progression blocks requests or refunds a reservation without a grant', function()
    setup()
    local progression = I.SkillProgression
    I.SkillProgression = nil
    purchase(); unchanged(); eq(S.removes, 0); eq(S.calls, 0)
    I.SkillProgression = progression
    tap(); frame(); eq(money(), 9790)
    progression.SKILL_INCREASE_SOURCES = nil
    drain()
    unchanged(); eq(S.calls, 0); eq(last().success, false); eq(last().fault, false)
end)

test('retained XP on console-lowered and naturally near-threshold skills verifies after normalization', function()
    local fixtures = {
        { base = 10, cached = 0.68181824684143066, applied = 0.62500005960464478 }, -- Estirdalin request 46
        { base = 21, cached = 0.949999988079071, applied = 0.908695638179779 }, -- Naturally accumulated XP
    }
    for _, fixture in ipairs(fixtures) do
        setup(); config.debug = true
        S.skills.z.base, S.skills.z.progress, S.level.progress = fixture.base, fixture.cached, 9
        open()
        local output = captureLog(function()
            tap(); frame(); frame(); frame()
            eq(S.skills.z.base, fixture.base + 1)
            S.skills.z.progress = fixture.applied -- Include engine float rounding.
            drain()
        end)
        for _, stage in ipairs({ 'global.before_payment', 'global.payment_observed', 'player.pre_grant_cached',
            'player.post_grant_cached', 'global.verify_applied', 'global.result' }) do
            assert(output:find('TRACE ' .. stage, 1, true), stage)
        end
        for _, value in ipairs({ 'trainerRef="trainer"', 'skillId="z"', 'levelProgress=10',
            'attributes={strength=3}', 'specializations={combat=3' }) do
            assert(output:find(value, 1, true), value)
        end
        assert(not output:find('mismatch=', 1, true))
        assert(not output:find('global.refund_observed', 1, true))
        eq(S.calls, 1); eq(last().fault, false); eq(last().success, true)
        eq(money(), 10000 - fixture.base * 10); eq(S.pool, 500 + fixture.base * 10); eq(S.timeCalls, 0)
        purchase(key.E)
        eq(S.calls, 2); eq(last().success, true)
    end
end)

test('diagnostics are silent when disabled and identify a true counter mismatch when enabled', function()
    for _, debug in ipairs({ false, true }) do
        setup(); config.debug = debug
        local output = captureLog(function()
            tap(); frame(); frame(); frame()
            S.attr.strength = 2
            drain()
        end)
        eq(output:find('TRACE ', 1, true) ~= nil, debug)
        eq(output:find('mismatch="attributes.strength"', 1, true) ~= nil, debug)
        eq(S.calls, 1); eq(last().fault, true); eq(money(), 9790); eq(S.pool, 710)
    end
end)

test('unexplained applied XP faults without regranting or refunding acknowledged progression', function()
    setup(); config.debug = true
    local output = captureLog(function()
        tap(); frame(); frame(); frame()
        S.skills.z.progress = 0
        drain()
        purchase(key.E)
    end)
    assert(output:find('mismatch="skillProgress"', 1, true))
    eq(last().code, 'progression_unresolved')
    eq(last().fault, true); eq(S.calls, 1); eq(money(), 9790); eq(S.pool, 710); eq(S.timeCalls, 0)
end)

test('failed grant is not refunded when engine-side compensation cannot be verified', function()
    setup(); S.throwAfter = true
    tap(); frame(); frame(); frame()
    S.skills.z.base = 22 -- Simulate a partial write surviving the local restore.
    drain()
    eq(last().code, 'progression_unresolved')
    eq(last().fault, true); eq(S.calls, 1); eq(money(), 9790); eq(S.pool, 710)
end)

test('footer uses one padded, unwrapped line at 800 and 1024 with 18-pixel type', function()
    for _, width in ipairs({ 800, 1024 }) do
        setup(true, width, 18)
        local root = S.window.layout
        local controls = layout.named(root, 'controls')
        eq(controls.props.horizontal, true)
        assert(controls.props.size.y > 18)
        eq(controls.content[2].external.grow, 1)
        eq(controls.content[4].external.grow, 1)
        local direction = layout.named(controls, 'direction')
        assert(direction.content[1].props.resource.path:find('_up.dds', 1, true))
        assert(direction.content[2].props.resource.path:find('_down.dds', 1, true))
        for name, caption in pairs({ move = 'Select', train = 'Enter / E: Train', close = 'Esc: Close' }) do
            local hint = layout.named(controls, name)
            eq(hint.props.text, caption)
            eq(hint.props.autoSize, true)
            eq(hint.props.wordWrap, false)
        end
        local column = layout.named(root, 'training')
        eq(column.content[#column.content - 1], controls)
        assert(column.content[#column.content].props.size.y >= 8)
    end
end)

test('footer separates selection and action hints in a narrow logical layer', function()
    setup(true, 400, 18) -- 800 wide at 2x GUI scale
    local controls = layout.named(S.window.layout, 'controls')
    eq(controls.props.horizontal, false)
    eq(#controls.content, 2)
    eq(layout.named(controls.content[1], 'move').props.text, 'Select')
    eq(layout.named(controls.content[1], 'close').props.text, 'Esc: Close')
    eq(layout.named(controls.content[2], 'train').props.text, 'Enter / E: Train')
    invoke('player', text('Enter / E: Train').events.mouseClick)
    drain(); eq(S.calls, 1)
    invoke('player', text('Esc: Close').events.mouseClick)
    eq(table.concat(S.modes, ','), 'Dialogue')
end)

test('compact header and skill rows align separate native text cells', function()
    setup(true, 400)
    local longName = 'Connaissance approfondie des enchantements anciens'
    core.stats.Skill.records[1].name = longName
    open()
    local root = S.window.layout
    eq(root.template, I.MWUI.templates.boxSolid)
    eq(layout.named(root, 'title').props.text, 'Training')
    eq(layout.named(root, 'trainer').props.text, 'Test trainer')
    eq(layout.named(root, 'trainer').props.textAlignH, 'End')
    local skills = layout.named(root, 'skills')
    eq(#skills.content, 3)
    local first, second = row(longName), row('A skill')
    eq(first.props.horizontal, true)
    eq(layout.named(first, 'skill').props.wordWrap, true)
    eq(layout.named(first, 'skill').props.text, longName)
    local rowWidth = 0
    for i, cell in ipairs(first.content) do
        eq(cell.props.size.x, second.content[i].props.size.x)
        eq(cell.events, nil)
        rowWidth = rowWidth + cell.props.size.x
    end
    assert(rowWidth + 16 < 400)
    eq(layout.named(first, 'level').props.text, '21 > 22')
    eq(layout.named(first, 'price').props.text, '210 gp')
    eq(layout.named(first, 'price').props.textAlignH, 'End')
    eq(layout.named(root, 'status').props.text, '')
end)

test('navigation and purchase update the same layout after acknowledgment', function()
    setup()
    local window, root = S.window, S.window.layout
    local status = layout.named(root, 'status')
    local statusHeight = status.props.size.y
    assert(statusHeight > 0)
    local skillRow = row('A skill')
    tap(key.DownArrow)
    selected('A skill')
    eq(layout.named(row('Z skill'), 'marker').props.text, '')
    eq(layout.named(skillRow, 'skill').template, I.MWUI.templates.textHeader)
    tap(key.E)
    eq(status.props.text, 'Training...')
    eq(status.props.size.y, statusHeight)
    eq(layout.named(skillRow, 'price').props.text, '220 gp')
    eq(layout.named(root, 'gold').props.text, 'Gold: 10,000')
    drain()
    eq(S.window, window); eq(S.window.layout, root); eq(row('A skill'), skillRow)
    selected('A skill')
    eq(layout.named(skillRow, 'price').props.text, '230 gp')
    eq(layout.named(skillRow, 'level').props.text, '23 > 24')
    eq(status.props.text, 'Training completed.')
    eq(status.props.size.y, statusHeight)
    eq(layout.named(root, 'gold').props.text, 'Gold: 9,780')
    tap(key.DownArrow)
    eq(status.props.text, '')
    eq(status.props.size.y, statusHeight)
    assert(status.props.visible ~= false)
end)

test('clicking a blocked row selects it without charging or dispatching a request', function()
    setup()
    S.skills.b.base = 100
    open()
    local blocked = row('B skill')
    eq(layout.named(blocked, 'level').props.text, '100')
    eq(layout.named(blocked, 'price').props.text, 'Unavailable')
    assert(layout.named(blocked, 'skill').props.alpha < 1)
    invoke('player', blocked.events.mouseClick)
    selected('B skill')
    text('Maximum skill reached.')
    eq(#S.events, 0)
    unchanged()
    eq(S.calls, 0)
end)

test('a successful purchase refreshes eligibility when it reaches the trainer cap', function()
    setup()
    S.skills.z.base, S.stacks = 88, { stack(10000) }
    open(); purchase()
    local capped = row('Z skill')
    selected('Z skill')
    eq(layout.named(capped, 'price').props.text, 'Unavailable')
    eq(layout.named(capped, 'level').props.text, '89')
    text('Training completed.')
    text('This trainer cannot teach you further.')
    tap(key.E); drain()
    text('This trainer cannot teach you further.')
    eq(S.calls, 1)
end)

test('valid purchase verifies deferred payment and applied progression', function()
    setup(); tap(); eq(S.calls, 0); frame(); eq(money(), 9790); eq(S.pool, 710); eq(S.calls, 0)
    frame(); eq(S.calls, 0); frame(); eq(S.calls, 1); eq(S.skills.z.base, 22)
    drain(); eq(last().success, true); eq(S.level.progress, 4); eq(S.attr.strength, 3)
    eq(S.spec.combat, 3); eq(S.skills.z.progress, 0.75 * 22 / 23); eq(S.source, 'trainer')
    eq(S.timeCalls, 0); eq(S.fatigue, 75); eq(S.window.destroyed, nil)
    selected('Z skill'); text('22 > 23'); text('Gold: 9,790')
end)
test('consecutive Enter and E purchases retain selection and recalculate prices', function()
    setup(); tap(key.DownArrow); purchase(key.E); selected('A skill')
    eq(money(), 9780); eq(S.skills.a.base, 23)
    purchase(key.Enter); eq(money(), 9550); eq(S.skills.a.base, 24); eq(S.calls, 2); selected('A skill')
end)
test('mouse row and button share the same purchase path', function()
    setup(); invoke('player', row('B skill').events.mouseClick); drain()
    eq(S.skills.b.base, 24); eq(S.lastSkill, 'b'); selected('B skill')
    invoke('player', text('Enter / E: Train').events.mouseClick); drain(); eq(S.skills.b.base, 25)
end)
test('keyboard routes, hold and overlapping mouse requests cannot duplicate', function()
    setup(); press(key.E); press(key.E)
    invoke('player', S.window.layout.events.keyPress, { code = key.E })
    invoke('player', text('Enter / E: Train').events.mouseClick)
    press(key.Enter); drain(); eq(S.calls, 1)
    press(key.E); drain(); eq(S.calls, 1)
    release(key.E); release(key.Enter); purchase(key.E); eq(S.calls, 2)
end)
test('duplicate request, grant, step and result messages do not repeat mutations', function()
    setup(); tap()
    local request = S.events[1]; S.events[#S.events + 1] = request
    frame(); local step = S.events[1]; S.events[#S.events + 1] = step
    frame(); local grant = S.events[1]; S.events[#S.events + 1] = grant
    drain(); eq(S.calls, 1); eq(money(), 9790)
    enqueue(request[1], request[2], request[3]); enqueue(grant[1], grant[2], grant[3]); drain()
    eq(S.calls, 1); eq(money(), 9790)
end)
test('insufficient gold does not queue a purchase', function()
    setup(); S.stacks = { stack(209) }; open(); purchase()
    eq(money(), 209); eq(S.calls, 0); eq(S.pool, 500); text('Not enough gold')
end)
test('gold is revalidated globally immediately before payment', function()
    setup(); tap(); S.stacks = { stack(10) }; drain()
    eq(money(), 10); eq(S.calls, 0); eq(S.pool, 500); eq(last().code, 'insufficient_gold')
end)
test('trainer cap rejects without mutations', function()
    setup(); S.skills.z.base = 89; open(); purchase(); eq(S.calls, 0); eq(money(), 10000); text('cannot teach')
end)
test('modified governing attribute is enforced', function()
    setup(); S.attribute = 21; open(); purchase(); unchanged(); eq(S.calls, 0); text('Governing attribute')
end)
test('maximum skill and fractional overshoot are blocked', function()
    for _, value in ipairs({ 100, 99.5 }) do
        setup(); S.skills.z.base = value; open(); purchase(); eq(S.calls, 0); eq(money(), 10000); text('Maximum skill')
    end
end)
test('invalid, disabled, dead and non-service trainers are rejected globally', function()
    for _, field in ipairs({ 'valid', 'dead', 'service' }) do
        setup(); tap(); S[field] = field == 'dead'; drain(); eq(S.calls, 0); eq(money(), 10000)
        eq(last().code, 'trainer_unavailable')
    end
    setup(); tap(); trainer.enabled = false; drain()
    eq(S.calls, 0); eq(money(), 10000); eq(last().code, 'trainer_unavailable')
end)
test('a non-offered skill cannot be purchased through the coordinator', function()
    setup(); tap(); S.events[1][3].skillId = 'c'; drain(); unchanged(); eq(last().code, 'skill_unavailable')
end)
test('changed quotes require another deliberate request', function()
    setup(); S.skills.z.base = 22; purchase(); eq(S.calls, 0); text('Check the new offer')
    purchase(); eq(S.calls, 1); eq(money(), 9780)
    setup(); tap(); S.skills.z.base = 22; drain(); eq(S.calls, 0); eq(last().code, 'quote_changed')
end)
test('eligibility changes after reservation cause a refund', function()
    setup(); tap(); frame(); S.attribute = 21; drain(); unchanged(); eq(S.calls, 0); eq(last().success, false)
end)
test('zero-price training does not remove a zero-count stack or credit money', function()
    setup(); S.skills.z.base = 0; open(); purchase(); eq(S.skills.z.base, 1); eq(money(), 10000)
    eq(S.removes, 0); eq(S.poolCalls, 0)
end)
test('multiple gold stacks pay the exact total', function()
    setup(); S.stacks = { stack(100), stack(100), stack(9800) }; purchase()
    eq(money(), 9790); eq(S.removes, 3); eq(S.pool, 710)
end)
test('a partial multi-stack removal failure refunds earlier removals', function()
    setup(); S.stacks = { stack(100), stack(9900) }; S.failRemove = 2
    purchase(); unchanged(); eq(S.calls, 0); eq(last().success, false)
end)
test('a synchronous merchant credit error compensates payment', function()
    setup(); S.throwPool = true; purchase(); unchanged(); eq(S.calls, 0); eq(last().success, false)
end)
test('merchant pool overflow is rejected before charging', function()
    setup(); S.pool = 2147483647; purchase()
    eq(money(), 10000); eq(S.pool, 2147483647); eq(S.calls, 0); eq(last().code, 'transaction_error')
end)
test('a deferred merchant credit failure prevents progression', function()
    setup(); S.dropPool = true; purchase(); unchanged(); eq(S.calls, 0); eq(last().fault, true)
end)
test('trainer loss during payment still refunds player money', function()
    setup(); tap(); frame(); S.valid = false; drain(); eq(money(), 10000); eq(S.calls, 0); eq(last().fault, true)
end)
test('progression veto refunds payment without progression', function()
    setup(); S.veto = true; purchase(); unchanged(); eq(S.calls, 1); eq(last().success, false)
end)
test('progression errors before and after writes compensate known fields', function()
    for _, flag in ipairs({ 'throwBefore', 'throwAfter' }) do
        setup(); S[flag] = true; purchase(); unchanged(); eq(S.calls, 1); eq(S.spec.combat, 2)
        eq(last().success, false)
    end
end)
test('a custom two-level increase is compensated, never called again', function()
    setup(); S.increase = 2; purchase(); unchanged(); eq(S.calls, 1); eq(last().success, false)
end)
test('major, minor and miscellaneous progress comes from the progression interface', function()
    for role, expected in pairs({ major = 4, minor = 5, misc = 3 }) do
        setup(); S.role = role; purchase(); eq(S.level.progress, expected); eq(S.attr.strength, 3); eq(S.calls, 1)
    end
end)
test('instant training never advances time or regenerates fatigue', function()
    setup(); for _ = 1, 3 do purchase() end
    eq(S.time, 100000); eq(S.timeCalls, 0); eq(S.fatigue, 75)
end)
test('optional training advances two hours exactly once per session', function()
    setup(); config.advanceTrainingTime = true; purchase(); eq(S.time, 107200); eq(S.timeCalls, 1)
    purchase(key.E); eq(S.time, 114400); eq(S.timeCalls, 2); eq(S.calls, 2); eq(S.fatigue, 75)
end)
test('an inconclusive clock observation never fails or blocks a paid purchase', function()
    setup(); config.advanceTrainingTime = true; S.dropTime = true; purchase()
    eq(S.time, 100000); eq(S.skills.z.base, 22); eq(money(), 9790)
    eq(last().success, true); eq(last().fault, false); eq(S.timeCalls, 1)
    S.dropTime = false; purchase(); eq(S.calls, 2); eq(S.timeCalls, 2); eq(S.time, 107200)
end)
test('a full advance plus incidental clock movement is still successful', function()
    setup(); config.advanceTrainingTime = true; tap()
    for _ = 1, 4 do frame() end
    eq(S.time, 107200); eq(#S.results, 0) -- Advance is applied. Observation is queued.
    S.time = S.time + 3
    drain(); eq(last().success, true); eq(last().fault, false); eq(S.timeCalls, 1)
    purchase(key.E); eq(S.calls, 2); eq(S.timeCalls, 2); eq(S.time, 114403)
end)
test('failed clock reads still allow the two-hour advance and purchase result', function()
    setup(); config.advanceTrainingTime = true; S.throwClockRead = true; purchase()
    eq(last().success, true); eq(last().fault, false); eq(S.time, 107200); eq(S.timeCalls, 1)
end)
test('a synchronous optional time error preserves training and allows another purchase', function()
    setup(); config.advanceTrainingTime = true; S.throwTime = true; purchase()
    eq(S.calls, 1); eq(S.skills.z.base, 22); eq(money(), 9790)
    eq(last().success, true); eq(last().fault, false); text('Time advance failed')
    eq(S.timeCalls, 1); eq(S.time, 100000)
    S.throwTime = false; purchase(); eq(S.calls, 2); eq(S.timeCalls, 2); eq(S.time, 107200)
end)
test('loading clears only the legacy clock lockout and preserves request IDs', function()
    local oldFault = 'Training was paid and applied, but the two-hour clock advance could not be verified.'
        .. ' Purchases stopped; load a save from before this transaction.'
    setup()
    invoke('player', P.engineHandlers.onLoad, { sequence = 8, fault = oldFault })
    invoke('global', G.engineHandlers.onLoad, { lastId = 8, fault = oldFault,
        lastResult = { id = 8, code = 'time_failed', success = false, fault = true, reason = oldFault } })
    invoke('global', G.engineHandlers.onPlayerAdded, player)
    drain(); eq(S.calls, 0); eq(#S.results, 0)
    purchase(); eq(last().id, 9); eq(last().success, true); eq(S.calls, 1)
    local genuineFault = 'Compensation could not be verified.'
    setup()
    invoke('player', P.engineHandlers.onLoad, { fault = genuineFault })
    invoke('global', G.engineHandlers.onLoad, { fault = genuineFault })
    invoke('global', G.engineHandlers.onPlayerAdded, player)
    drain(); purchase(); eq(S.calls, 0); text('Training may be partial.')
end)
test('refund failure is visible and further purchases are stopped', function()
    setup()
    local status = layout.named(S.window.layout, 'status')
    local statusHeight = status.props.size.y
    S.veto, S.dropRefund = true, true; purchase(); eq(last().fault, true)
    local before = S.calls; purchase(); eq(S.calls, before); text('Load a pre-training save.')
    eq(status.props.size.y, statusHeight)
end)
test('foreign pool changes are not overwritten during compensation', function()
    setup(); S.veto = true; tap(); frame(); frame(); frame(); S.pool = 999; drain()
    eq(S.pool, 999); eq(money(), 10000); eq(last().fault, true)
end)
test('read-only mode causes no payment, progression, event or time mutations', function()
    setup(false); config.advanceTrainingTime = true
    for _ = 1, 3 do purchase(key.E) end
    unchanged(); eq(S.calls, 0); eq(S.removes, 0); eq(S.poolCalls, 0); eq(S.timeCalls, 0)
    eq(next(G), nil); text('Purchases are disabled')
end)
test('Escape before reservation cancels and returns to dialogue', function()
    setup(); tap(); tap(key.Escape); drain(); unchanged(); eq(S.calls, 0)
    eq(#S.modes, 1); eq(S.modes[1], 'Dialogue'); assert(S.window.destroyed)
end)
test('Escape while grant is queued refunds without invoking progression', function()
    setup(); tap(); frame(); frame(); tap(key.Escape); drain(); unchanged(); eq(S.calls, 0)
end)
test('Escape after progression allows completion once and reports the result', function()
    setup(); tap(); frame(); frame(); frame(); tap(key.Escape); drain()
    eq(S.calls, 1); eq(money(), 9790); eq(last().success, true); eq(#S.messages, 1)
end)
test('closing and reopening while pending cannot start an overlapping session', function()
    setup(); tap(); frame(); tap(key.Escape); S.modes[2] = 'Training'; open(); tap(key.E); drain()
    eq(S.calls, 0); unchanged(); purchase(); eq(S.calls, 1)
end)
test('stable save/load preserves request IDs and permits the next purchase', function()
    setup(); purchase()
    local pd = invoke('player', P.engineHandlers.onSave)
    local gd = invoke('global', G.engineHandlers.onSave)
    S.show, S.hide = nil, nil
    P = invoke('player', dofile, 'scripts/TrainerQoL/player.lua')
    G = invoke('global', dofile, 'scripts/TrainerQoL/global.lua')
    invoke('player', P.engineHandlers.onLoad, pd); invoke('global', G.engineHandlers.onLoad, gd)
    addPlayer()
    open(); purchase(); eq(S.calls, 2); eq(S.skills.z.base, 23); eq(last().id, 2)
end)
test('save/load during a pending transaction never replays a skill grant', function()
    setup(); tap(); frame()
    local pd = invoke('player', P.engineHandlers.onSave)
    local gd = invoke('global', G.engineHandlers.onSave)
    S.show, S.hide = nil, nil
    P = invoke('player', dofile, 'scripts/TrainerQoL/player.lua')
    G = invoke('global', dofile, 'scripts/TrainerQoL/global.lua')
    invoke('player', P.engineHandlers.onLoad, pd); invoke('global', G.engineHandlers.onLoad, gd)
    addPlayer()
    open(); purchase(); eq(S.calls, 0); text('Training was interrupted.')
end)
test('stale UI callbacks from before closing cannot purchase after reopening', function()
    setup(); local callback = row('A skill').events.mouseClick
    tap(key.Escape); S.modes[2] = 'Training'; open(); invoke('player', callback); drain(); unchanged(); eq(S.calls, 0)
end)
print(count .. ' purchase tests passed (deferred API doubles; not in-game validation).')
return count
