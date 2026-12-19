for _, mode in ipairs({ "focus", "default", "glass", "gaming", "battery" }) do
    local render
    package.loaded["kuwai.core"] = {
        home = "/fake", data_home = "/fake/data", hyde_lib = "/fake/lib",
        state = { mode = mode },
        config = function(spec) render = spec.render or render end,
    }
    _G.hl = { get_monitors = function() return { {} } end, permission = function() end }
    dofile("hypr/kuwai/system.lua")
    assert(render.send_content_type == (mode == "gaming"), mode)
    assert(render.cm_enabled and render.cm_auto_hdr == 0 and render.direct_scanout == 2, mode)
end
print("ok test_display_content")
