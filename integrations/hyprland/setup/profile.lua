-- Sonnet's desktop integration for native Lua Hyprland.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
hl.config({
    cursor = { enable_hyprcursor = false },
    misc = { allow_session_lock_restore = true },
})

sonnet_start = hl.on("hyprland.start", function()
    hl.exec_cmd(sonnet_desktop .. " session start")
end)
sonnet_stop = hl.on("hyprland.shutdown", function()
    hl.exec_cmd(sonnet_desktop .. " session stop-sonnet")
end)

local shortcuts = {
    ["SUPER + S"] = "launcher",
    ["SUPER + SHIFT + W"] = "wallpaper",
    ["SUPER + T"] = "control-center",
    ["SUPER + Q"] = "power-menu",
    ["SUPER + L"] = "lock",
    ["SUPER + P"] = "capture",
    ["SUPER + SHIFT + S"] = "capture-area",
    ["SUPER + V"] = "clipboard",
}
for key, name in pairs(shortcuts) do
    hl.bind(key, hl.dsp.global("sonnet:" .. name), { description = "Sonnet " .. name })
end
hl.bind("SUPER + W", hl.dsp.exec_cmd(sonnet_cli .. " ipc overview toggle"), { description = "Sonnet workspace overview" })
hl.bind("SUPER + X", hl.dsp.exec_cmd(sonnet_cli .. " ipc dock toggle"), { description = "Sonnet dock" })
hl.bind("SUPER + F", hl.dsp.window.float({ action = "toggle" }), { description = "Toggle floating" })
hl.bind("SUPER + SHIFT + F", hl.dsp.window.fullscreen({ action = "toggle", mode = "fullscreen" }), { description = "Toggle fullscreen" })
hl.bind("SUPER + BackSpace", hl.dsp.window.close(), { description = "Close active window" })
hl.bind("SUPER + Return", hl.dsp.exec_cmd(
    "for terminal in xdg-terminal-exec foot kitty alacritty wezterm; do command -v \"$terminal\" >/dev/null && exec \"$terminal\"; done"
), { description = "Open a terminal" })
hl.bind("SUPER + left", hl.dsp.focus({ monitor = "l" }), { description = "Focus monitor to the left" })
hl.bind("SUPER + right", hl.dsp.focus({ monitor = "r" }), { description = "Focus monitor to the right" })
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { description = "Drag active window" })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { description = "Resize active window" })
for workspace = 1, 10 do
    local key = workspace % 10
    hl.bind("SUPER + " .. key, hl.dsp.focus({ workspace = workspace }), { description = "Focus workspace " .. workspace })
    hl.bind("SUPER + SHIFT + " .. key, hl.dsp.window.move({ workspace = workspace }), { description = "Move window to workspace " .. workspace })
end
for key, command in pairs({
    XF86AudioRaiseVolume = "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+",
    XF86AudioLowerVolume = "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-",
    XF86AudioMute = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle",
}) do
    hl.bind(key, hl.dsp.exec_cmd(command), { locked = true, repeating = key ~= "XF86AudioMute" })
end
