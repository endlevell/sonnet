sonnet.ipc.register("example", {
    hello = function(name)
        return { message = "Hello, " .. (name or "world") }
    end,
    add = function(a, b)
        return a + b
    end,
    state = function()
        return sonnet.island.get()
    end
})
return "Registered example: hello, add, state"
