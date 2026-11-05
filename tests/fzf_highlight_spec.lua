local api = vim.api
local runtime = vim.env.BQF_FZF_RTP
if not runtime or runtime == '' then
    T.note('SKIP fzf highlight integration: set FZF_RTP to the fzf Vim plugin directory')
    return
end
vim.opt.runtimepath:prepend(runtime)
vim.cmd('runtime plugin/fzf.vim')
vim.env.FZF_DEFAULT_OPTS = ''
vim.env.FZF_DEFAULT_OPTS_FILE = ''
require('bqf').setup({preview = {delay_syntax = 0}})

local function captureSource()
    local filter = require('bqf.filter.fzf')
    local run = vim.fn['fzf#run']
    local source
    vim.fn['fzf#run'] = function(opts) source = opts.source end
    local ok, result = xpcall(function()
        filter.run()
        assert(source, 'fzf source was not generated')
        if type(source) == 'string' then
            local process = vim.system({vim.o.shell, vim.o.shellcmdflag, source},
                {text = true}):wait(5000)
            T.eq(0, process.code)
            T.eq('', process.stderr)
            return process.stdout
        end
        return table.concat(source, '\n')
    end, debug.traceback)
    vim.fn['fzf#run'] = run
    if filter.postHandle then
        filter.postHandle()
    end
    api.nvim_clear_autocmds({group = 'BqfFilterFzf', event = 'FileType', pattern = 'fzf'})
    assert(ok, result)
    return result
end

for _, count in ipairs({4, 1002}) do
    T.test(('fzf loads both Vim and Lua syntax from one runtime with %d items'):format(count), function()
        local original = vim.o.runtimepath
        vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/tests/fixtures/fzf-syntax-both')
        local ok, err = xpcall(function()
            api.nvim_set_hl(0, 'BqfFzfVimMarker', {fg = '#112233'})
            api.nvim_set_hl(0, 'BqfFzfLuaMarker', {fg = '#445566'})
            local buf = T.buffer({'source'})
            api.nvim_set_current_buf(buf)
            local items = {}
            for i = 1, count do
                items[i] = {bufnr = buf, lnum = 1, text = 'vim_marker lua_marker'}
            end
            T.list('qf', items)
            T.eq('bqf_fzf_both', vim.b.current_syntax)
            local source = captureSource()
            assert(source:find('\027[38;2;17;34;51mvim_marker', 1, true), 'missing Vim syntax color')
            assert(source:find('\027[38;2;68;85;102mlua_marker', 1, true), 'missing Lua syntax color')
        end, debug.traceback)
        vim.o.runtimepath = original
        assert(ok, err)
    end)
end

for _, count in ipairs({4, 1002}) do
    T.test(('fzf keeps parent RGB colors and attributes for %d items'):format(count), function()
        local original = vim.o.runtimepath
        local root = vim.fn.getcwd() .. '/tests/fixtures/'
        vim.opt.runtimepath:prepend(root .. 'fzf-syntax-dependency')
        vim.opt.runtimepath:prepend(root .. 'fzf-syntax')
        local ok, err = xpcall(function()
            api.nvim_set_hl(0, 'BqfFzfFixtureTarget', {fg = '#12ab34', bg = '#261144', bold = true})
            api.nvim_set_hl(0, 'Bqf_Fzf_Fixture123', {fg = '#cd1234', bg = '#153647', italic = true})
            local buf = T.buffer({'first', 'second', 'third'})
            api.nvim_set_current_buf(buf)
            local items = {}
            for i = 1, count do
                items[i] = {bufnr = buf, lnum = 2, text = 'stream_target color_marker'}
            end
            T.list('qf', items)
            T.eq('bqf_fzf_fixture', vim.b.current_syntax)
            local source = captureSource()
            local target = '\027[1;38;2;18;171;52;48;2;38;17;68mstream_target \027[m'
            local marker = '\027[3;38;2;205;18;52;48;2;21;54;71mcolor_marker\027[m'
            assert(source:find(target, 1, true), 'parent foreground/background/bold were lost')
            assert(source:find(marker, 1, true), 'highlight group with digits/underscores was lost')
        end, debug.traceback)
        vim.o.runtimepath = original
        assert(ok, err)
    end)
end

for _, count in ipairs({8, 1002}) do
    T.test(('fzf preserves candidate text and selection flags for %d items'):format(count), function()
        local buf = T.buffer({'source'})
        api.nvim_set_current_buf(buf)
        local items, lines = {}, {}
        local samples = {'', '100% %s %d\t你好\0世界', '\0\0marker\0',
            '\t\0\tend', '界\tcomb é\0tail'}
        for i = 1, count do
            items[i] = {bufnr = buf, lnum = 1, text = 'candidate ' .. i}
            lines[i] = samples[(i - 1) % #samples + 1]
        end
        local qwin = T.list('qf', items)
        T.preview(qwin)
        local qbuf = api.nvim_win_get_buf(qwin)
        vim.bo[qbuf].modifiable = true
        api.nvim_buf_set_lines(qbuf, 0, -1, false, lines)
        vim.bo[qbuf].modifiable = false
        require('bqf.qfwin.session'):get(qwin):list():sign():place({1, count}, qbuf)
        local padding = (' '):rep(require('bqf.utils').textoff(qwin) - 4)
        local source = captureSource():gsub('\027%[[%d;]*m', ''):gsub('\n$', '')
        local candidates = vim.split(source, '\n', {plain = true})
        T.eq(count, #candidates)
        for i, line in ipairs(lines) do
            local text = require('bqf.utils').expandTab(line, vim.bo[qbuf].tabstop):gsub('%z', ' ')
            local signed = (i == 1 or i == count) and '^' or ' '
            T.eq(('%d|%s%s %s'):format(i, padding, signed, text),
                candidates[i])
        end
    end)
end
