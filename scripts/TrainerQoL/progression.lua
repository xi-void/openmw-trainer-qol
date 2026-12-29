-- Known vanilla progression fields. This is compensation, not arbitrary-mod rollback.
local core = require('openmw.core')
local types = require('openmw.types')
local compat = require('scripts.TrainerQoL.compat')
local log = require('scripts.TrainerQoL.log')
local M = {}

function M.capture(player, skillId)
    local skill = types.NPC.stats.skills[skillId](player)
    local level = types.Actor.stats.level(player)
    local state = { base = skill.base, skillProgress = skill.progress,
        levelProgress = level.progress, attributes = {}, specializations = {} }
    -- Never reserve payment with an incomplete snapshot for compensation.
    assert(type(state.skillProgress) == 'number' and type(state.levelProgress) == 'number',
        'Missing skill XP or level progress')
    for _, attribute in ipairs(core.stats.Attribute.records) do
        state.attributes[attribute.id] = level.skillIncreasesForAttribute[attribute.id]
        assert(type(state.attributes[attribute.id]) == 'number', 'Missing attribute progress: ' .. attribute.id)
    end
    for _, id in ipairs({ 'combat', 'magic', 'stealth' }) do
        state.specializations[id] = level.skillIncreasesForSpecialization[id]
        assert(type(state.specializations[id]) == 'number', 'Missing specialization progress: ' .. id)
    end
    return state
end

local function equivalentXP(observed, expected)
    if type(observed) ~= 'number' or type(expected) ~= 'number'
        or math.abs(observed) == math.huge or math.abs(expected) == math.huge then
        return false
    end
    if observed == expected then return true end
    if observed == 0 or expected == 0 then return false end
    -- The engine uses single-precision requirements, XP and fractions.
    return math.abs(observed - expected) <= math.abs(expected) * 1e-6
end

local function compare(observed, expected, appliedXP)
    for _, field in ipairs({ 'base', 'skillProgress', 'levelProgress' }) do
        if field == 'skillProgress' and appliedXP ~= nil then
            if not equivalentXP(observed[field], appliedXP) then
                return false, field, observed[field], appliedXP
            end
        elseif observed[field] ~= expected[field] then
            return false, field, observed[field], expected[field]
        end
    end
    for _, group in ipairs({ 'attributes', 'specializations' }) do
        for id, value in pairs(observed[group]) do
            if expected[group][id] ~= value then
                return false, group .. '.' .. id, value, expected[group][id]
            end
        end
    end
    return true
end

function M.equal(observed, expected)
    return compare(observed, expected)
end

function M.equalApplied(observed, acknowledged, before)
    local expectedXP = acknowledged.skillProgress
    if expectedXP == before.skillProgress then
        -- An unchanged cached fraction is still based on the old skill
        -- requirement. Compare it using the new denominator after the write.
        expectedXP = expectedXP * (before.base + 1) / (acknowledged.base + 1)
    end
    return compare(observed, acknowledged, expectedXP)
end

local function restore(player, skillId, state)
    local skill = types.NPC.stats.skills[skillId](player)
    local level = types.Actor.stats.level(player)
    skill.base, skill.progress, level.progress = state.base, state.skillProgress, state.levelProgress
    for id, value in pairs(state.attributes) do level.skillIncreasesForAttribute[id] = value end
    for id, value in pairs(state.specializations) do level.skillIncreasesForSpecialization[id] = value end
end

function M.grant(player, skillId, before, request)
    local I = require('openmw.interfaces')
    local ok, err = pcall(function()
        local cached = M.capture(player, skillId)
        local matched, field, observed, expected = M.equal(cached, before)
        log.trace('player.pre_grant_cached', request, function()
            return { progression = cached, mismatch = field, observed = observed, expected = expected }
        end)
        assert(matched, 'Progression state changed while payment was pending')
        assert(compat.canProgress(I))
    end)
    if not ok then
        log.error(tostring(err))
        return { granted = false, reason = 'Progression state or interface changed while payment was pending.' }
    end
    ok, err = pcall(function()
        I.SkillProgression.skillLevelUp(skillId, I.SkillProgression.SKILL_INCREASE_SOURCES.Trainer)
        assert(types.NPC.stats.skills[skillId](player).base == before.base + 1,
            'Progression was vetoed or did not increase the skill by exactly one')
        return M.capture(player, skillId)
    end)
    if ok then
        log.trace('player.post_grant_cached', request, function() return { progression = err } end)
        return { granted = true, attempted = true, after = err }
    end
    log.error(tostring(err))
    log.trace('player.failed_grant_cached', request, function()
        return { progression = M.capture(player, skillId), error = tostring(err) }
    end)
    local restored, restoreError = pcall(function()
        restore(player, skillId, before)
        assert(M.equal(M.capture(player, skillId), before), 'Progression compensation did not match')
    end)
    if not restored then log.error('Progression compensation failed: ' .. tostring(restoreError)) end
    return { granted = false, attempted = true, fault = not restored,
        reason = restored and 'Progression was declined or failed; known progression fields restored.'
            or 'Progression failed and its known fields could not be restored.' }
end

return M
