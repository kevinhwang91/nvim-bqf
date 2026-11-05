-- Each case starts without bqf on runtimepath, as a FileType-based package loader does.
local packageRoot = vim.fn.tempname()
local opt = packageRoot .. '/pack/bqf-test/opt'
vim.fn.mkdir(opt, 'p')
assert(vim.uv.fs_symlink(vim.fn.getcwd(), opt .. '/nvim-bqf', {dir = true}))

local cases = {
    {name = 'quickfix: first lazy load',                  kind = 'qf'},
    {name = 'location list: first lazy load',             kind = 'loc'},
    {name = 'quickfix: automatic enable disabled',        kind = 'qf',  disabled = true},
    {name = 'location list: automatic enable disabled',   kind = 'loc', disabled = true},
    {name = 'loader replays the ftplugin',                kind = 'qf',  replay = true},
    {name = 'manual disable before scheduled attachment', kind = 'qf',  replay = true,  disable = true},
    {name = 'list closed before scheduled attachment',    kind = 'qf',  close = true},
    {name = 'focus changes before scheduled attachment',  kind = 'qf',  leave = true},
}
local failures = {}
for _, case in ipairs(cases) do
    local chan = vim.fn.jobstart({vim.v.progpath, '--embed', '--headless',
        '-u', 'NONE', '-i', 'NONE'}, {rpc = true})
    assert(chan > 0, 'could not start embedded Neovim')
    local ok, err = pcall(function()
        vim.rpcrequest(chan, 'nvim_ui_attach', 120, 50, {rgb = true})
        vim.rpcrequest(chan, 'nvim_exec_lua', [[
            local case, packageRoot = ...
            dofile('tests/minimal_init.lua')
            vim.opt.runtimepath:remove(vim.fn.getcwd())
            vim.opt.runtimepath:remove(vim.fn.getcwd() .. '/after')
            vim.o.packpath = packageRoot
            assert(not package.loaded.bqf and vim.g.loaded_bqf == nil)
            vim.api.nvim_create_autocmd('FileType', {
                pattern = 'qf', nested = true, once = true,
                callback = function()
                    vim.cmd('packadd nvim-bqf')
                    require('bqf').setup({
                        auto_enable = not case.disabled,
                        preview = {delay_syntax = 0},
                        func_map = {stoggledown = 'X'},
                    })
                    if case.replay then
                        vim.cmd('runtime! ftplugin/qf/bqf.lua')
                    end
                end,
            })
            local api = vim.api
            local source, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
            api.nvim_buf_set_lines(buf, 0, -1, false, {'one', 'two', 'three'})
            local opts = {items = {{bufnr = buf, lnum = 2, text = 'lazy load'}}}
            if case.kind == 'loc' then
                vim.fn.setloclist(0, {}, ' ', opts)
                vim.cmd('lopen')
            else
                vim.fn.setqflist({}, ' ', opts)
                vim.cmd('copen')
            end
            local qwin, qbuf = api.nvim_get_current_win(), api.nvim_get_current_buf()
            local events = case.replay and api.nvim_get_autocmds({group = 'Bqf'}) or nil
            if case.disable then
                vim.cmd('BqfDisable')
            end
            if case.close then
                vim.cmd('cclose')
                vim.wait(100, function() return false end)
                assert(not api.nvim_win_is_valid(qwin), 'closed list window was recreated')
                assert(api.nvim_get_current_win() == source)
                assert(vim.w.bqf_enabled == nil, 'source window was initialized')
                assert(vim.fn.exists(':BqfEnable') == 0, 'commands leaked into source buffer')
                vim.cmd('copen')
                qwin, qbuf = api.nvim_get_current_win(), api.nvim_get_current_buf()
            elseif case.leave then
                api.nvim_set_current_win(source)
            end
            assert(vim.wait(1500, function()
                return vim.w[qwin].bqf_enabled ~= nil
            end, 10), 'bqf did not initialize the first list window')
            for _, name in ipairs({'BqfEnable', 'BqfDisable', 'BqfToggle'}) do
                assert(api.nvim_buf_get_commands(qbuf, {})[name], 'missing command: ' .. name)
            end
            if case.disabled or case.disable then
                assert(vim.w[qwin].bqf_enabled == false, 'automatic enable ignored configuration')
                vim.wait(100, function() return false end)
                assert(vim.w[qwin].bqf_enabled == false, 'pending attachment re-enabled bqf')
                assert(vim.fn.maparg('X', 'n') == '', 'disabled list was mapped')
                vim.cmd('BqfEnable')
            end
            if case.leave then
                assert(api.nvim_get_current_win() == source, 'attachment changed focus')
                api.nvim_set_current_win(qwin)
            end
            assert(vim.wait(1500, function()
                local ps = require('bqf.preview.session'):get(qwin)
                return ps and ps:validate() and ps.bufnr ~= nil
            end, 10), 'preview did not open on the first list window')
            assert(vim.fn.maparg('X', 'n') ~= '', 'lazy-loader configuration was ignored')
            assert(vim.fn.maparg('<Tab>', 'n') == '', 'default mapping replaced configuration')
            if events and not case.disable then
                assert(vim.deep_equal(events, api.nvim_get_autocmds({group = 'Bqf'})),
                    'scheduled attachment initialized the same window twice')
            end
            vim.cmd('BqfDisable')
            assert(vim.w.bqf_enabled == false)
            vim.cmd('BqfToggle')
            assert(vim.w.bqf_enabled == true)
            assert(vim.v.errmsg == '', vim.v.errmsg)
        ]], {case, packageRoot})
    end)
    vim.fn.jobstop(chan)
    if not ok then
        table.insert(failures, case.name .. ': ' .. tostring(err))
    end
end
vim.fn.delete(packageRoot, 'rf')
print(('loading: %d tests, %d failures'):format(#cases, #failures))
for _, failure in ipairs(failures) do print(failure) end
vim.cmd(#failures == 0 and 'qa!' or 'cquit 1')
