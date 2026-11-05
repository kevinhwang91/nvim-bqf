-- Use an attached UI for window geometry, redraw and cursor-position tests.
local chan = vim.fn.jobstart({vim.v.progpath, '--embed', '--headless',
    '-u', 'tests/minimal_init.lua', '-i', 'NONE'}, {rpc = true})
assert(chan > 0, 'could not start embedded Neovim')
local ok, result = pcall(function()
    vim.rpcrequest(chan, 'nvim_ui_attach', 120, 50, {rgb = true})
    return vim.rpcrequest(chan, 'nvim_exec_lua',
        'return assert(loadfile("tests/harness.lua"))(...)', {arg[1]})
end)
if ok then
    ---@cast result {count: integer, failures: string[], notes: string[]}
    print(('%s: %d tests, %d failures'):format(arg[1], result.count, #result.failures))
    for _, failure in ipairs(result.failures) do print(failure) end
    for _, note in ipairs(result.notes) do print(note) end
    ok = #result.failures == 0
else
    print(result)
end
vim.fn.jobstop(chan)
if not ok then
    vim.cmd('cquit 1')
else
    vim.cmd('qa!')
end
