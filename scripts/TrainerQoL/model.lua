-- Read-only game data and source-derived price inputs.
local core = require('openmw.core')
local types = require('openmw.types')
local config = require('scripts.TrainerQoL.config')
local pricing = require('scripts.TrainerQoL.pricing')
local log = require('scripts.TrainerQoL.log')

local function priceActor(actor)
    local fatigue = types.Actor.stats.dynamic.fatigue(actor)
    return {
        mercantile = types.NPC.stats.skills.mercantile(actor).modified,
        luck = types.Actor.stats.attributes.luck(actor).modified,
        personality = types.Actor.stats.attributes.personality(actor).modified,
        fatigueBase = fatigue.base, fatigueModifier = fatigue.modifier,
        fatigueCurrent = fatigue.current,
    }
end

local function prices(trainer, player)
    return {
        disposition = types.NPC.getDisposition(trainer, player),
        player = priceActor(player), trainer = priceActor(trainer),
        fatigueBase = core.getGMST('fFatigueBase'), fatigueMult = core.getGMST('fFatigueMult'),
    }, core.getGMST('iTrainingMod')
end

local function topThree(rows, field)
    local sorted = {}
    for i, row in ipairs(rows) do sorted[i] = row end
    table.sort(sorted, function(a, b)
        if a[field] == b[field] then return a.order < b.order end
        return a[field] > b[field]
    end)
    local result = {}
    for i = 1, math.min(3, #sorted) do result[i] = sorted[i] end
    return result
end

local function snapshot(trainer, player)
    if not trainer or not trainer:isValid() or not types.NPC.objectIsInstance(trainer)
        or trainer.enabled == false then
        return nil, 'The trainer is unavailable. Close this window and reopen Training.'
    end
    local record = types.NPC.record(trainer)
    if not record.servicesOffered.Training then
        return nil, 'This NPC does not offer the native Training service.'
    end
    if types.Actor.isDead(trainer) then return nil, 'This trainer is dead.' end
    local basis = config.trainerSkillBasis or 'auto'
    assert(basis == 'auto' or basis == 'base' or basis == 'modified', 'Invalid trainerSkillBasis configuration')
    local priceOk, context, trainingMod = pcall(prices, trainer, player)
    if not priceOk then log.error('Cannot read price inputs: ' .. tostring(context)) end

    local rows = {}
    -- Indexed records preserve native skill-store order, including ties.
    for index, skill in ipairs(core.stats.Skill.records) do
        local npcStat = types.NPC.stats.skills[skill.id](trainer)
        local playerStat = types.NPC.stats.skills[skill.id](player)
        local attribute = core.stats.Attribute.record(skill.attribute)
        rows[#rows + 1] = {
            id = skill.id,
            name = skill.name,
            order = index,
            current = playerStat.base,
            trainerBase = npcStat.base,
            trainerModified = npcStat.modified,
            attributeName = attribute.name,
            attributeValue = types.Actor.stats.attributes[skill.attribute](player).modified,
            trainerLimit = basis == 'base' and npcStat.base or
                (basis == 'modified' and npcStat.modified or nil),
        }
        local row = rows[#rows]
        if basis == 'auto' and npcStat.base == npcStat.modified then row.trainerLimit = npcStat.base end
        if priceOk then
            local ok, value = pcall(pricing.calculate, row.current, trainingMod, context)
            if ok then row.price = value else log.error('Cannot calculate price: ' .. tostring(value)) end
        end
    end

    local base = topThree(rows, 'trainerBase')
    local modified = topThree(rows, 'trainerModified')
    local result = {
        trainerName = record.name,
        gold = types.Actor.inventory(player):countOf('gold_001'),
        rows = basis == 'modified' and modified or base,
    }
    if basis ~= 'auto' then return result end
    for i, row in ipairs(base) do
        if row.id ~= modified[i].id then
            result.rows = {}
            result.notice = 'Skill offers are unavailable: base and modified trainer rankings differ.\n'
                .. 'Match trainerSkillBasis to the engine setting, or use native Training.'
            break
        end
    end
    return result
end

return { snapshot = snapshot }
