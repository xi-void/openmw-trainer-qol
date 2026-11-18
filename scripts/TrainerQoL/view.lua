-- Native Morrowind templates, with layout and feedback kept separate from gameplay.
local async = require('openmw.async')
local I = require('openmw.interfaces')
local ui = require('openmw.ui')
local util = require('openmw.util')

local v = util.vector2
local align = ui.ALIGNMENT
local templates = I.MWUI.templates
local inset = 8

local function label(name, w, h, horizontal)
    return {
        name = name,
        type = ui.TYPE.Text,
        template = templates.textNormal,
        props = {
            text = '', autoSize = false, multiline = true, wordWrap = true,
            size = v(w, h), textAlignH = horizontal or align.Start, textAlignV = align.Center,
        },
    }
end

local function flex(name, horizontal, items)
    return { name = name, type = ui.TYPE.Flex, props = { horizontal = horizontal },
        content = ui.content(items) }
end

local function space(w, h)
    return { type = ui.TYPE.Widget, props = { size = v(w, h) } }
end

local function number(value)
    return string.format('%.2f', value):gsub('0+$', ''):gsub('%.$', '')
end

local function gold(value)
    if value == nil then return 'Unavailable' end
    local digits = string.format('%.0f', value)
    return digits:reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')
end

local reasons = {
    maximum = 'Maximum skill reached.',
    trainer_limit = 'This trainer cannot teach you further.',
    attribute_limit = 'Governing attribute too low.',
    insufficient_gold = 'Not enough gold.',
    price_unavailable = 'Training price unavailable.',
    skill_unavailable = 'This skill is unavailable.',
    trainer_setting_unknown = 'Training is unavailable for this skill.',
    read_only = 'Purchases are disabled.',
    quote_changed = 'Price or skill changed. Check the new offer.',
    transaction_error = 'Training could not be started.',
    transaction_failed = 'Training failed. Payment restored.',
}

local function faultMessage(reason)
    if reason:find('Save loaded during pending training.', 1, true) then
        return 'Training was interrupted in this save. Load a save from before the purchase to continue.'
    end
    return 'Training may be incomplete. Purchases are stopped. Check your skill and gold, then load a save from before the purchase.'
end

local function rowMessage(row)
    if not row or row.trainable then return nil end
    return reasons[row.blockCode] or 'Training unavailable.'
end

local function resultMessage(result)
    if result.fault then return faultMessage(result.reason) end
    if result.success then
        local timeError = 'The optional time advance reported an error.'
        if result.reason and result.reason:sub(-#timeError) == timeError then
            return 'Training completed. Time advance failed.'
        end
        return 'Training completed.'
    end
    return reasons[result.code] or result.reason or 'Training unavailable.'
end

local function build(actions)
    local layerIndex = ui.layers.indexOf('Windows')
    local layer = layerIndex and ui.layers[layerIndex]
    local width = layer and math.min(390, math.max(280, math.floor(layer.size.x) - 2 * inset - 16)) or 390
    local font = templates.textNormal.props and templates.textNormal.props.textSize or 16
    local line = font + 4
    local rowHeight = line * 2
    local title = label('title', 108, rowHeight)
    title.template, title.props.text = templates.textHeader, 'Training'
    local trainer = label('trainer', width - 108, rowHeight, align.End)
    local header = flex('header', true, { title, trainer })

    local rows, rowNodes = {}, {}
    local markerWidth = 16
    local levelWidth = math.floor(width * 0.27)
    local priceWidth = math.floor(width * 0.29)
    for index = 1, 3 do
        local marker = label('marker', markerWidth, rowHeight)
        local name = label('skill', width - markerWidth - levelWidth - priceWidth, rowHeight)
        local level = label('level', levelWidth, rowHeight, align.End)
        local price = label('price', priceWidth, rowHeight, align.End)
        local node = flex('skill' .. index, true, { marker, name, level, price })
        -- Child text events bubble to this one row handler. No separate click handlers per cell.
        node.events = { mouseClick = async:callback(function() actions.select(index) end) }
        rows[index], rowNodes[index] = { marker, name, level, price }, node
    end
    local body = flex('skills', false, {})

    local purse = label('gold', width, line)
    purse.template = templates.textHeader
    local status = label('status', width, 0)
    local controlHeight = width < 350 and rowHeight or line
    local moveWidth, closeWidth = math.floor(width * 0.28), math.floor(width * 0.23)
    local move = label('move', moveWidth, controlHeight)
    move.props.text = 'Up/Down: Select'
    local train = label('train', width - moveWidth - closeWidth, controlHeight, align.Center)
    train.events = { mouseClick = async:callback(actions.train) }
    local close = label('close', closeWidth, controlHeight, align.End)
    close.props.text = 'Esc: Close'
    close.events = { mouseClick = async:callback(actions.close) }
    local footer = flex('controls', true, { move, train, close })

    local column = flex('training', false, {
        space(width, inset), header, space(width, 3), body, space(width, 5),
        purse, status, footer, space(width, inset),
    })
    local layout = {
        name = 'TrainerQoL', layer = 'Windows', type = ui.TYPE.Container,
        template = templates.boxSolid,
        props = { anchor = v(0.5, 0.5), relativePosition = v(0.5, 0.5) },
        events = {
            keyPress = async:callback(actions.keyPress),
            keyRelease = async:callback(actions.keyRelease),
        },
        content = ui.content { flex('inset', true, { space(inset, 0), column, space(inset, 0) }) },
    }

    local visibleCount = 0
    local function update(snapshot, selected, message, fault)
        trainer.props.text = snapshot.gold ~= nil and snapshot.trainerName or ''
        purse.props.text = 'Gold: ' .. gold(snapshot.gold)
        train.props.text = snapshot.purchasesEnabled and 'Enter / E: Train' or 'Enter / E: Check'
        if visibleCount ~= #snapshot.rows then
            visibleCount = #snapshot.rows
            local visible = {}
            for i = 1, visibleCount do visible[i] = rowNodes[i] end
            body.content = ui.content(visible)
        end
        for i, row in ipairs(snapshot.rows) do
            local cells = rows[i]
            local chosen = i == selected
            local available = row.trainable and not fault
            cells[1].props.text = chosen and '>' or ''
            cells[2].props.text = row.name
            cells[3].props.text = number(row.current) .. (available and row.next and (' > ' .. number(row.next)) or '')
            cells[4].props.text = available and (gold(row.price) .. ' gp') or 'Unavailable'
            for _, cell in ipairs(cells) do
                cell.template = chosen and templates.textHeader or templates.textNormal
                cell.props.alpha = (available or cell == cells[1]) and 1 or 0.62
            end
        end
        local notice = snapshot.gold ~= nil and snapshot.notice and 'Trainer offers are unavailable.' or snapshot.notice
        local blocked = rowMessage(snapshot.rows[selected])
        if message == 'Training completed.' and blocked then message = message .. ' ' .. blocked end
        status.props.text = (fault and faultMessage(fault)) or message or notice or blocked or ''
        -- Critical messages need room for recovery instructions.
        local lines = status.props.text == '' and 0 or (fault and (width < 350 and 5 or 4) or 2)
        status.props.size = v(width, lines * line)
        status.props.visible = lines > 0
    end
    return layout, update
end

return { build = build, resultMessage = resultMessage }
