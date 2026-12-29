-- Probe each sandbox before replacing Training. Some OpenMW tables throw on
-- unknown keys, and lists such as UI.modes and world.players are userdata.
local config = require('scripts.TrainerQoL.config')
local log = require('scripts.TrainerQoL.log')
local M = {}
local minimum, verified = 129, 167

local function functions(object, name, ...)
    for _, key in ipairs({ ... }) do
        assert(object and type(object[key]) == 'function', 'Missing ' .. name .. '.' .. key)
    end
end

local function checkProgression(I)
    local progression = I.SkillProgression
    functions(progression, 'SkillProgression', 'skillLevelUp')
    assert(progression.version >= 2 and progression.SKILL_INCREASE_SOURCES.Trainer == 'trainer',
        'Missing SkillProgression trainer source (v2+)')
end

-- Interfaces can be overridden after startup, even between reservation and grant.
function M.canProgress(I)
    return pcall(checkProgression, I)
end

local function checkPlayer(actor)
    local I = require('openmw.interfaces')
    local input = require('openmw.input')
    local ui = require('openmw.ui')
    local self = require('openmw.self')
    functions(actor.inventory(self), 'Inventory', 'countOf')
    functions(I.UI, 'UI', 'registerWindow', 'getMode', 'removeMode')
    assert(I.UI.version >= 3 and I.UI.modes and I.UI.MODE.Training and I.UI.WINDOW.Training,
        'Missing Training window or modes (UI v3+)')
    local templates = I.MWUI.templates
    assert(templates.textNormal and templates.textHeader and templates.boxSolid, 'Missing MWUI templates')
    functions(ui, 'ui', 'create', 'content', 'texture')
    functions(ui.layers, 'ui.layers', 'indexOf')
    local widget, align = ui.TYPE, ui.ALIGNMENT
    assert(widget.Container and widget.Text and widget.Image and widget.Flex and widget.Widget
        and align.Start and align.Center and align.End, 'Missing UI widget types or alignments')
    functions(require('openmw.async'), 'async', 'callback')
    functions(require('openmw.util'), 'util', 'vector2')
    functions(input, 'input', 'isKeyPressed')
    local key = input.KEY
    assert(key.UpArrow and key.DownArrow and key.Enter and key.NP_Enter and key.E and key.Escape,
        'Missing Training keys')
    if config.enablePurchases then
        assert(self.object, 'Missing player object')
        functions(ui, 'ui', 'showMessage')
        checkProgression(I)
    end
end

local function checkGlobal(actor)
    local world = require('openmw.world')
    assert(world.players, 'Missing world.players')
    functions(world, 'world', 'createObject')
    functions(actor, 'Actor', 'getBarterGold', 'setBarterGold')
    if config.advanceTrainingTime then functions(world, 'world', 'advanceTime') end
end

local function check(context)
    local core = require('openmw.core')
    local revision = core.API_REVISION
    assert(type(revision) == 'number' and revision % 1 == 0 and revision >= minimum,
        'Requires Lua API revision ' .. minimum .. ' or later, found ' .. tostring(revision))
    local types = require('openmw.types')
    local actor, npc = types.Actor, types.NPC
    functions(core, 'core', 'getGMST')
    functions(core.stats.Attribute, 'Attribute', 'record')
    functions(actor, 'Actor', 'inventory', 'isDead')
    functions(npc, 'NPC', 'objectIsInstance', 'record', 'getDisposition')
    functions(actor.stats.dynamic, 'dynamic', 'fatigue')
    functions(actor.stats.attributes, 'attributes', 'luck', 'personality')
    functions(npc.stats.skills, 'skills', 'mercantile')
    for _, skill in ipairs(core.stats.Skill.records) do
        functions(npc.stats.skills, 'skills', skill.id)
        functions(actor.stats.attributes, 'attributes', skill.attribute)
    end
    if config.enablePurchases then
        functions(core, 'core', 'sendGlobalEvent')
        functions(actor.stats, 'Actor.stats', 'level')
        assert(core.stats.Attribute.records, 'Missing attribute records')
    end
    if context == 'player' then checkPlayer(actor) else checkGlobal(actor) end
    if revision > verified then
        log.warn(context .. ': Lua API revision ' .. revision .. ' is newer than the latest verified revision '
            .. verified .. '. Proceeding with unverified compatibility.')
    end
end

function M.supported(context)
    local ok, err = pcall(check, context)
    if not ok then log.warn(context .. ': keeping native Training. ' .. tostring(err)) end
    return ok
end

-- Check the shared GameObject methods without creating or moving any gold.
function M.checkPayment(player, inventory)
    functions(player, 'GameObject', 'sendEvent', 'remove', 'moveInto')
    functions(inventory, 'Inventory', 'countOf', 'findAll')
end

return M
