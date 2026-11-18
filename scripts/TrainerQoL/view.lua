-- Presentation only. Actions are supplied by the player controller.
local async = require('openmw.async')
local I = require('openmw.interfaces')
local ui = require('openmw.ui')
local util = require('openmw.util')

local width = 580

local function text(value, height, header)
    return {
        type = ui.TYPE.Text,
        template = header and I.MWUI.templates.textHeader or I.MWUI.templates.textNormal,
        props = {
            text = value, autoSize = false, multiline = true, wordWrap = true,
            size = util.vector2(width, height),
        },
    }
end

local function number(value)
    return value == nil and 'Unavailable' or string.format('%.2f', value):gsub('0+$', ''):gsub('%.$', '')
end

local function integer(value)
    return value == nil and 'Unavailable' or string.format('%.0f', value)
end

local function layout(snapshot, selected, status, actions)
    local children = {
        text(snapshot.purchasesEnabled and 'Training - experimental' or 'Training - read-only preview', 30, true),
        text(snapshot.trainerName .. '    |    Gold: ' .. integer(snapshot.gold), 44),
        text('Skill    |    Base level > Next    |    Cost (source-derived)', 28),
    }
    for index, row in ipairs(snapshot.rows) do
        local item = text((index == selected and '> ' or '   ') .. row.name
            .. '    |    ' .. number(row.current) .. (row.next and ' > ' .. number(row.next) or ' (blocked)')
            .. '    |    ' .. integer(row.price), 42, index == selected)
        item.events = { mouseClick = async:callback(function() actions.select(index) end) }
        children[#children + 1] = item
    end
    if snapshot.notice then children[#children + 1] = text(snapshot.notice, 76) end

    local row = snapshot.rows[selected]
    if row then
        children[#children + 1] = text('Trainer skill: ' .. number(row.trainerBase) .. ' base / '
            .. number(row.trainerModified) .. ' modified. Your ' .. row.attributeName
            .. ': ' .. number(row.attributeValue) .. '.\n' .. row.reason, 100)
    end
    children[#children + 1] = text(status or '', 56)
    children[#children + 1] = text('Up/Down: select    |    Enter/E or click: try training    |    Esc: close', 48)
    local train = text(snapshot.purchasesEnabled and '[ Train selected skill ]'
        or '[ Training unavailable - check / refresh ]', 32, true)
    train.events = { mouseClick = async:callback(actions.train) }
    children[#children + 1] = train
    local close = text('[ Close ]', 32, true)
    close.events = { mouseClick = async:callback(actions.close) }
    children[#children + 1] = close

    return {
        name = 'TrainerQoL',
        layer = 'Windows',
        type = ui.TYPE.Container,
        template = I.MWUI.templates.boxSolid,
        props = { anchor = util.vector2(0.5, 0.5), relativePosition = util.vector2(0.5, 0.5) },
        events = {
            keyPress = async:callback(actions.keyPress),
            keyRelease = async:callback(actions.keyRelease),
        },
        content = ui.content {
            { type = ui.TYPE.Flex, content = ui.content(children) },
        },
    }
end

return { layout = layout }
