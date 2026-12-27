local shortcut = "SUPER + C"
hl.unbind(shortcut)
hl.bind(shortcut, hl.dsp.global("sonnet:settings"), { description = "Open Sonnet settings" })

local recorder = sonnet_cli or "sonnet"
if not sonnet_cli then
    local ok, autostart = pcall(require, "config.autostart")
    if ok and type(autostart) == "table" and type(autostart.sonnet_root) == "string"
        and autostart.sonnet_root ~= "" then
        recorder = "'" .. (autostart.sonnet_root .. "/target/release/sonnet"):gsub("'", "'\\''") .. "'"
    end
end

local recorder_shortcut = "SUPER + Z"
hl.unbind(recorder_shortcut)
hl.bind(recorder_shortcut, hl.dsp.exec_cmd(recorder .. " ipc recorder toggle"), {
    description = "Toggle the Sonnet recorder island",
})
hl.layer_rule({ match = { namespace = "^sonnet-recorder$" }, no_anim = true, blur = false })

local desktop_tools_shortcut = "SUPER + SHIFT + M"
hl.unbind(desktop_tools_shortcut)
hl.bind(desktop_tools_shortcut, hl.dsp.global("sonnet:desktop-tools"), { description = "Open Sonnet desktop tools" })

local tray_shortcut = "SUPER + K"
hl.unbind(tray_shortcut)
hl.bind(tray_shortcut, hl.dsp.global("sonnet:tray"), { description = "Open Sonnet system tray" })

hl.bind("Caps_Lock", hl.dsp.global("sonnet:caps-lock-feedback"), {
    description = "Show Caps Lock state",
    ignore_mods = true,
    non_consuming = true,
    submap_universal = true,
})

for key, step in pairs({ XF86MonBrightnessUp = 5, XF86MonBrightnessDown = -5 }) do
    hl.unbind(key)
    hl.bind(key, hl.dsp.exec_cmd(recorder .. " ipc control brightness-step " .. step), {
        description = "Adjust the internal display brightness",
        locked = true,
        repeating = true,
    })
end
hl.layer_rule({ match = { namespace = "^sonnet-osd$" }, no_anim = true, blur = false })

hl.bind("SUPER + N", hl.dsp.global("sonnet:widget-editor"), {
    description = "Toggle the Sonnet widget editor",
})
hl.layer_rule({ match = { namespace = "^sonnet-widgets$" }, no_anim = true, blur = false })

hl.layer_rule({ match = { namespace = "^sonnet-desktop-visualizer$" }, order = -1, no_anim = true, blur = false })

hl.layer_rule({ match = { namespace = "^sonnet-onboarding$" }, no_anim = true, blur = false })

hl.window_rule({
    name = "sonnet-modal-dialogs",
    match = { modal = true },
    float = true,
    center = true,
})

hl.window_rule({
    name = "sonnet-portal-dialogs",
    match = { initial_class = "^(xdg-desktop-portal-(gtk|kde|lxqt)|org[.]kde[.]xdg-desktop-portal-kde)$" },
    float = true,
    center = true,
})
