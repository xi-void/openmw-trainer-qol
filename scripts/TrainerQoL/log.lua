local config = require('scripts.TrainerQoL.config')
return {
    debug = function(message)
        if config.debug then print('[TrainerQoL] ' .. message) end
    end,
    error = function(message)
        print('[TrainerQoL] ERROR: ' .. message)
    end,
    warn = function(message)
        print('[TrainerQoL] WARNING: ' .. message)
    end,
}
