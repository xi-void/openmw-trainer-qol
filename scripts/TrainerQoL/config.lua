return {
    -- Set true, then fully restart OpenMW to enable the replacement.
    -- Set false and restart to restore native Training (no public unregister API).
    enabled = false,
    debug = false,
    -- 'auto' accepts only offers/caps that do not depend on the engine setting.
    -- Or explicitly match [Game] trainers training skills based on base skill:
    -- true -> 'base', false -> 'modified'. This does not change that setting.
    trainerSkillBasis = 'auto',
}
