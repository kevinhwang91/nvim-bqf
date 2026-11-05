local api = vim.api
local runtime = vim.env.BQF_FZF_RTP
if not runtime or runtime == '' then
    T.note('SKIP fzf preview integration: set FZF_RTP to the fzf Vim plugin directory')
    return
end
vim.opt.runtimepath:prepend(runtime)
vim.cmd('runtime plugin/fzf.vim')
vim.env.FZF_DEFAULT_OPTS, vim.env.FZF_DEFAULT_OPTS_FILE = '', ''
vim.o.mouse = 'n'
require('bqf').setup({preview = {delay_syntax = 0}})

local function floatingWindows()
    local windows = {}
    for _, win in ipairs(api.nvim_list_wins()) do
        local config = api.nvim_win_get_config(win)
        if config.relative ~= '' then
            windows[win] = config
        end
    end
    return windows
end

for _, kind in ipairs({'qf', 'loc'}) do
    for _, lineCount in ipairs({4, 200}) do
        T.test(('%s: fzf cancellation preserves mouse-enabled preview with %d lines')
            :format(kind, lineCount), function()
                local lines = {}
                for i = 1, lineCount do lines[i] = 'line ' .. i end
                local buf = T.buffer(lines)
                api.nvim_set_current_buf(buf)
                local qwin = T.list(kind, {
                    {bufnr = buf, lnum = 1, text = 'alpha'},
                    {bufnr = buf, lnum = 2, text = 'beta'}
                }, {bqf = {fzf_extra_opts = {'--sync', '--query', 'alpha'}}})
                local ps = T.preview(qwin)
                local before = floatingWindows()
                T.eq(true, before[ps:floatWinid()].focusable)
                T.eq(lineCount > 15 and 2 or 1, vim.tbl_count(before))
                local filter = require('bqf.filter.fzf')
                filter.run()
                local term = api.nvim_get_current_buf()
                T.wait(function()
                    return table.concat(api.nvim_buf_get_lines(term, 0, -1, false), '\n')
                        :find('alpha', 1, true) ~= nil
                end)
                -- Mouse interaction remains available while fzf is active.
                T.eq(before[ps:floatWinid()], api.nvim_win_get_config(ps:floatWinid()))
                api.nvim_chan_send(vim.b[term].terminal_job_id, '\027')
                T.wait(function() return api.nvim_get_current_win() == qwin and filter.postHandle == nil end)
                vim.wait(100, function() return false end)
                T.eq(before, floatingWindows())
                T.eq('', vim.v.errmsg)
                vim.cmd(kind == 'qf' and 'cclose' or 'lclose')
                T.eq({}, floatingWindows())
            end)
    end
end
