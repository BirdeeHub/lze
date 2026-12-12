---@diagnostic disable: invisible
vim.g.lze = {
    load = function() end,
}
local lze = require("lze")
local loader = require("lze.c.loader")
local test = ...

test("Event handler parses event string correctly", function()
    local f = function(inspec, evstr)
        local res = lze.h.event.parse(evstr)
        ok(eq(res.event, inspec.event), "parsed event matches expected event")
        ok(eq(res.pattern, inspec.pattern), "parsed pattern matches expected pattern")
        ok(eq(res.id, inspec.id), "parsed id matches expected id")
    end
    f({
        event = "VimEnter",
        id = "VimEnter",
    }, "VimEnter")
end)
test("Event handler parses event table correctly", function()
    local f = function(inspec)
        local res = lze.h.event.parse({
            event = inspec.event,
            pattern = inspec.pattern,
        })
        ok(eq(res.event, inspec.event), "parsed event matches expected event")
        ok(eq(res.pattern, inspec.pattern), "parsed pattern matches expected pattern")
        ok(eq(res.id, inspec.id), "parsed id matches expected id")
    end
    f({
        event = "VimEnter",
        id = "VimEnter",
    })
    f({
        event = { "VimEnter", "BufEnter" },
        id = "VimEnter|BufEnter",
    })
    f({
        event = "BufEnter",
        id = "BufEnter *.lua",
        pattern = "*.lua",
    })
end)
test("Event handler only loads plugin once", function()
    ---@type lze.Plugin
    local plugin = {
        name = "foo",
        event = { lze.h.event.parse("BufEnter") },
    }
    local spy_load = spy.on(loader, "load")
    lze.load(plugin)
    vim.api.nvim_exec_autocmds("BufEnter", {})
    vim.api.nvim_exec_autocmds("BufEnter", {})
    ok(#spy_load.called == 1, "plugin loaded exactly once")
    ok(lze.state(plugin.name) == false, "plugin is marked as removed from lze state")
    spy_load.off()
end)
test("Multiple events only load plugin once", function()
    ---@type table<string, number>
    local called_number = {}
    ---@param events lze.Event[]
    local function itt(events, name)
        ---@type lze.Plugin
        local plugin = {
            name = name,
            event = events,
            after = function(plugin)
                called_number[plugin.name] = (called_number[plugin.name] or 0) + 1
            end,
        }
        local spy_load = spy.on(loader, "load")
        lze.load(plugin)
        vim.api.nvim_exec_autocmds(events[1].event, {
            pattern = ".lua",
        })
        vim.api.nvim_exec_autocmds(events[2].event, {
            pattern = ".lua",
        })
        ok(spy_load.called_with({ plugin.name }), "loader called with correct plugin name")
        ok(called_number[plugin.name] == 1, "after hook called exactly once")
        ok(lze.state(plugin.name) == false, "plugin remains unloaded after events")
    end
    itt({ lze.h.event.parse("BufEnter"), lze.h.event.parse("WinEnter") }, "foo2")
    itt({ lze.h.event.parse("WinEnter"), lze.h.event.parse("BufEnter") }, "foo3")
end)
test("Event handlers are triggered when event fires", function()
    local triggered = false
    ---@type lze.Plugin
    local plugin = {
        name = "foo6",
        event = { lze.h.event.parse("BufEnter") },
        after = function()
            triggered = true
        end,
    }
    ---@diagnostic disable-next-line: duplicate-set-field
    lze.load(plugin)
    vim.api.nvim_exec_autocmds("BufEnter", {})
    ok(triggered == true, "after hook was triggered by event")
    ok(lze.state(plugin.name) == false, "plugin remains unloaded after event")
end)
test("DeferredUIEnter event triggers plugin load", function()
    ---@type lze.Plugin
    local plugin = {
        name = "bla",
        event = { lze.h.event.parse("DeferredUIEnter") },
    }
    local spy_load = spy.on(loader, "load")
    lze.load(plugin)
    vim.api.nvim_exec_autocmds("User", { pattern = "DeferredUIEnter", modeline = false })
    ok(#spy_load.called == 1, "plugin loaded exactly once")
    ok(lze.state(plugin.name) == false, "plugin remains unloaded after event")
end)
test("replayed event gets pattern if it was originally called with a pattern", function()
    local received_match, received_match2
    local grp = vim.api.nvim_create_augroup("lze_test_replay_pattern", { clear = true })
    local grp2 = vim.api.nvim_create_augroup("lze_test_replay_pattern2", { clear = true })
    ---@type lze.Plugin[]
    local plugins = {
        {
            name = "bla-event-replay-test-pattern",
            event = { "User TestReplayPattern" },
            load = function()
                vim.api.nvim_create_autocmd("User", {
                    group = grp,
                    pattern = "TestReplayPattern",
                    callback = function(ev)
                        received_match = ev.match
                    end,
                })
            end,
        },
        {
            name = "bla-event-replay-test-pattern2",
            event = { "User" },
            load = function()
                vim.api.nvim_create_autocmd("User", {
                    group = grp2,
                    pattern = "TestReplayPattern",
                    callback = function(ev)
                        received_match2 = ev.match
                    end,
                })
            end,
        },
    }
    lze.load(plugins)
    vim.api.nvim_exec_autocmds("User", { pattern = "TestReplayPattern", modeline = false })
    ok(received_match == "TestReplayPattern", "replayed event preserved pattern match")
    ok(received_match2 == "TestReplayPattern", "replayed event preserved pattern match")
    ok(lze.state(plugins[1].name) == false, "plugin 1 was loaded by event")
    ok(lze.state(plugins[2].name) == false, "plugin 2 was loaded by event")
end)
test("replayed event preserves buffer when triggered with buffer", function()
    local received_buf, received_pat_buf
    local buf = vim.api.nvim_create_buf(false, true)
    local path = "/path/to/your_file.txt"
    vim.api.nvim_buf_set_name(buf, path)
    local grp = vim.api.nvim_create_augroup("lze_test_replay_buf", { clear = true })
    ---@type lze.Plugin
    local plugin = {
        name = "bla-event-replay-test-buf",
        event = { "BufEnter" },
        load = function()
            vim.api.nvim_create_autocmd("BufEnter", {
                group = grp,
                buf = buf,
                callback = function(ev)
                    received_buf = ev.buf
                end,
            })
            vim.api.nvim_create_autocmd("BufEnter", {
                group = grp,
                pattern = "*.txt",
                callback = function(ev)
                    received_pat_buf = ev.buf
                end,
            })
        end,
    }
    lze.load(plugin)
    vim.api.nvim_exec_autocmds("BufEnter", { buf = buf, modeline = false })
    ok(received_buf == buf, "replayed event preserved buffer")
    ok(received_pat_buf == buf, "replayed event preserved buffer")
    ok(lze.state(plugin.name) == false, "plugin was loaded")
end)

test("replayed buflocal inside pattern", function()
    local received_buf
    local buf = vim.api.nvim_create_buf(false, true)
    local path = "/path/to/your_file2.txt"
    vim.api.nvim_buf_set_name(buf, path)
    local grp = vim.api.nvim_create_augroup("lze_test_replay_buf", { clear = true })
    ---@type lze.Plugin
    local plugin = {
        name = "bla-event-replay-test-buf-in-pat",
        event = { { event = "BufEnter", pattern = "*.txt" } },
        load = function()
            vim.api.nvim_create_autocmd("BufEnter", {
                group = grp,
                buf = buf,
                callback = function(ev)
                    received_buf = ev.buf
                end,
            })
        end,
    }
    lze.load(plugin)
    vim.api.nvim_exec_autocmds("BufEnter", { buf = buf, modeline = false })
    ok(received_buf == buf, "replayed event preserved buffer")
    ok(lze.state(plugin.name) == false, "plugin was loaded")
end)

test("replayed buflocal inside pattern 2", function()
    local received_buf
    local buf = vim.api.nvim_create_buf(false, true)
    local path = "/path/to/your_file3.txt"
    vim.api.nvim_buf_set_name(buf, path)
    local grp = vim.api.nvim_create_augroup("lze_test_replay_buf", { clear = true })
    ---@type lze.Plugin
    local plugin = {
        name = "bla-event-replay-test-buf-in-pat2",
        event = { { event = "BufEnter", pattern = "*.txt" } },
        load = function()
            vim.api.nvim_create_autocmd("BufEnter", {
                group = grp,
                buf = buf,
                callback = function(ev)
                    received_buf = ev.buf
                end,
            })
        end,
    }
    lze.load(plugin)
    vim.api.nvim_exec_autocmds("BufEnter", { pattern = path, modeline = false })
    ok(received_buf ~= buf, "should not run internal autocommand")
    ok(lze.state(plugin.name) == false, "plugin was loaded")
    vim.api.nvim_exec_autocmds("BufEnter", { buf = buf, modeline = false })
    ok(received_buf == buf, "replayed event preserved buffer")
end)

test("replayed event preserves data", function()
    local received_data
    local grp = vim.api.nvim_create_augroup("lze_test_replay_data", { clear = true })
    ---@type lze.Plugin
    local plugin = {
        name = "bla-event-replay-test-data",
        event = { "User TestReplayData" },
        load = function()
            vim.api.nvim_create_autocmd("User", {
                group = grp,
                pattern = "TestReplayData",
                callback = function(ev)
                    received_data = ev.data
                end,
            })
        end,
    }
    lze.load(plugin)
    vim.api.nvim_exec_autocmds("User", { pattern = "TestReplayData", data = { foo = "bar" }, modeline = false })
    ok(type(received_data) == "table" and received_data.foo == "bar", "replayed event preserved data")
    ok(lze.state(plugin.name) == false, "plugin remains unloaded after event")
end)
