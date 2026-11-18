-- Known vanilla progression fields. This is compensation, not arbitrary-mod rollback.
local core = require('openmw.core')
local types = require('openmw.types')
local log = require('scripts.TrainerQoL.log')
local M = {}

function M.capture(player, skillId)
    local skill = types.NPC.stats.skills[skillId](player)
    local level = types.Actor.stats.level(player)
    local state = { base = skill.base, skillProgress = skill.progress,
        levelProgress = level.progress, attributes = {}, specializations = {} }
    for _, attribute in ipairs(core.stats.Attribute.records) do
        state.attributes[attribute.id] = level.skillIncreasesForAttribute[attribute.id]
    end
    for _, id in ipairs({ 'combat', 'magic', 'stealth' }) do
        state.specializations[id] = level.skillIncreasesForSpecialization[id]
    end
    return state
end

function M.equal(a, b)
    if a.base ~= b.base or a.skillProgress ~= b.skillProgress or a.levelProgress ~= b.levelProgress then
        return false
    end
    for id, value in pairs(a.attributes) do if b.attributes[id] ~= value then return false end end
    for id, value in pairs(a.specializations) do if b.specializations[id] ~= value then return false end end
    return true
end

local function restore(player, skillId, state)
    local skill = types.NPC.stats.skills[skillId](player)
    local level = types.Actor.stats.level(player)
    skill.base, skill.progress, level.progress = state.base, state.skillProgress, state.levelProgress
    for id, value in pairs(state.attributes) do level.skillIncreasesForAttribute[id] = value end
    for id, value in pairs(state.specializations) do level.skillIncreasesForSpecialization[id] = value end
end

function M.grant(player, skillId, before)
    local I = require('openmw.interfaces')
    local ok, err = pcall(function()
        assert(M.equal(M.capture(player, skillId), before), 'Progression state changed while payment was pending')
        assert(I.SkillProgression and I.SkillProgression.version == 2, 'SkillProgression v2 is required')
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
    if ok then return { granted = true, attempted = true, after = err } end
    log.error(tostring(err))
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
