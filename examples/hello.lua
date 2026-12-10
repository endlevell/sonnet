local args = ...
sonnet.log.info("Hello from Sonnet")
sonnet.island.set("control-center")
sonnet.on("theme.changed", function(palette)
    sonnet.log.info("New accent: " .. palette.accent)
end)
sonnet.timer(100, function()
    sonnet.notify { title = "Sonnet", body = "Foundation event only" }
end)
return { greeting = "hello", args = args, theme = sonnet.theme.get() }
