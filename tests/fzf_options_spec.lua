local api, fn = vim.api, vim.fn
local runtime = vim.env.BQF_FZF_RTP
if not runtime or runtime == '' then
    T.note('SKIP fzf options integration: set FZF_RTP to the fzf Vim plugin directory')
    return
end
vim.opt.runtimepath:prepend(runtime)
vim.cmd('runtime plugin/fzf.vim')
vim.env.FZF_DEFAULT_OPTS, vim.env.FZF_DEFAULT_OPTS_FILE = '', ''
require('bqf').setup({preview = {delay_syntax = 0}})

local function option(options, name)
    for i = #options, 1, -1 do
        if options[i] == name then
            return options[i + 1]
        end
    end
end

for _, case in ipairs({
    {version = '0.56.3', style = false, gutter = false},
    {version = '0.58.0', style = true,  gutter = false},
    {version = '0.65.2', style = true,  gutter = false},
    {version = '0.66.0', style = true,  gutter = true},
}) do
    T.test('fzf ' .. case.version .. ' receives only supported rendering options', function()
        local original = package.loaded['bqf.filter.fzf']
        package.loaded['bqf.filter.fzf'] = nil
        local exec, wrap, run = fn['fzf#exec'], fn['fzf#wrap'], fn['fzf#run']
        local calls, options, filter = {}, nil, nil
        rawset(fn, 'fzf#exec', function(minimum, noInstall)
            calls[#calls + 1] = {minimum, noInstall}
            if minimum == '0.58.0' and not case.style
                or minimum == '0.66.0' and not case.gutter then
                error('unsupported optional feature')
            end
            return 'fzf'
        end)
        rawset(fn, 'fzf#wrap', function(opts) return opts end)
        rawset(fn, 'fzf#run', function(opts) options = opts.options end)
        local ok, err = xpcall(function()
            filter = require('bqf.filter.fzf')
            local buf = T.buffer({'alpha', 'beta'})
            api.nvim_set_current_buf(buf)
            T.list('qf', {{bufnr = buf, lnum = 1}, {bufnr = buf, lnum = 2}})
            filter.run()
            T.eq({{'0.56.3'}, {'0.58.0', 1}, {'0.66.0', 1}}, calls)
            T.eq(case.style and 'default' or nil, option(options, '--style'))
            T.eq(case.style and '|' or [[\|]], option(options, '--delimiter'))
            T.eq(case.gutter and ' ' or nil, option(options, '--gutter'))
        end, debug.traceback)
        rawset(fn, 'fzf#exec', exec)
        rawset(fn, 'fzf#wrap', wrap)
        rawset(fn, 'fzf#run', run)
        if filter and filter.postHandle then
            filter.postHandle()
            api.nvim_clear_autocmds({group = 'BqfFilterFzf', event = 'FileType', pattern = 'fzf'})
        end
        package.loaded['bqf.filter.fzf'] = original
        assert(ok, err)
    end)
end

T.test('fzf initialization enforces the minimum version before enabling optional features', function()
    local original, exec = package.loaded['bqf.filter.fzf'], fn['fzf#exec']
    package.loaded['bqf.filter.fzf'] = nil
    local minimum
    rawset(fn, 'fzf#exec', function(required)
        minimum = required
        error('fzf version too old')
    end)
    local ok, err = pcall(require, 'bqf.filter.fzf')
    rawset(fn, 'fzf#exec', exec)
    package.loaded['bqf.filter.fzf'] = original
    T.eq('0.56.3', minimum)
    T.eq(false, ok)
    assert(tostring(err):find('fzf version too old', 1, true), tostring(err))
end)
