local layers = {}
_G.hl = {
    window_rule = function() return {} end,
    layer_rule = function(spec) layers[spec.name] = spec end,
    workspace_rule = function() end,
}
package.loaded['kuwai.core'] = { err = function(m) error(m) end }
dofile('hypr/kuwai/rules.lua')

local all = assert(layers['xray-default'], 'the rule for other programs is still there')
assert(all.xray == true)
local kept = assert(all.match.namespace:match('^negative:%^%((.*)%)%$$'), all.match.namespace)
local out = {}
for name in kept:gmatch('[^|]+') do out[name] = true end
for _, name in ipairs({ 'awww-daemon', 'mpvpaper', 'kuwai[-.].*' }) do
    assert(out[name], name .. ' under a live wallpaper would blur the whole screen on every frame')
end

print('ok wallpaper layers')
