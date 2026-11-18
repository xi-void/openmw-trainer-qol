-- Inspect layout tables independently of OpenMW rendering.
local function find(node, predicate)
    if predicate(node) then return node end
    for _, child in ipairs(node.content or {}) do
        local match = find(child, predicate)
        if match then return match end
    end
end

local M = {}
function M.text(layout, fragment)
    return assert(find(layout, function(node)
        local value = node.props and node.props.text
        return value and value:find(fragment, 1, true)
    end), 'Missing UI text: ' .. fragment)
end
function M.named(layout, name)
    return assert(find(layout, function(node) return node.name == name end), 'Missing UI node: ' .. name)
end
function M.row(layout, name)
    local skills = M.named(layout, 'skills')
    for _, row in ipairs(skills.content) do
        if M.named(row, 'skill').props.text == name then return row end
    end
    error('Missing skill row: ' .. name)
end
return M
