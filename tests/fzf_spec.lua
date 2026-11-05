local api = vim.api
local runtime = vim.env.BQF_FZF_RTP
if not runtime or runtime == '' then
    T.note('SKIP fzf integration: set FZF_RTP to the fzf Vim plugin directory')
    return
end
vim.opt.runtimepath:prepend(runtime)
vim.cmd('runtime plugin/fzf.vim')
vim.env.FZF_DEFAULT_OPTS = ''
vim.env.FZF_DEFAULT_OPTS_FILE = ''
require('bqf').setup({preview = {delay_syntax = 0}})

local function start(query)
    local buf = T.buffer({'alpha', 'beta', 'gamma', 'delta'})
    api.nvim_set_current_buf(buf)
    local items = {}
    for i, text in ipairs({'alpha', 'beta', 'gamma', 'delta'}) do
        items[i] = {bufnr = buf, lnum = i, col = 1, text = text}
    end
    local qwin = T.list('qf', items, {
        bqf = {
            fzf_extra_opts = {
                '--sync', '--query', query, '--bind', 'ctrl-o:toggle-all'}
        }
    })
    T.preview(qwin)
    vim.wo[qwin].statusline = 'LOCAL STATUS %f'
    require('bqf.filter.fzf').run()
    local term = api.nvim_get_current_buf()
    T.eq('terminal', vim.bo[term].buftype)
    local chan = vim.b[term].terminal_job_id
    T.wait(function()
        local lines = api.nvim_buf_get_lines(term, 0, -1, false)
        return table.concat(lines, '\n'):find(query, 1, true) ~= nil
    end)
    vim.wait(100, function() return false end)
    T.assertNoStatusline(api.nvim_get_current_win(), 'LOCAL STATUS')
    return qwin, buf, chan
end

T.test('real fzf terminal accepts a selected item and closes quickfix', function()
    local qwin, buf, chan = start('beta')
    api.nvim_chan_send(chan, '\r')
    T.wait(function() return not api.nvim_win_is_valid(qwin) end)
    T.eq(buf, api.nvim_get_current_buf())
    T.eq(2, api.nvim_win_get_cursor(0)[1])
end)

T.test('real fzf multi-selection builds a new filtered list', function()
    local qwin, _, chan = start('ta')
    local oldId = vim.fn.getqflist({id = 0}).id
    api.nvim_chan_send(chan, '\015\r') -- Ctrl-O toggles all matching items.
    T.wait(function() return vim.fn.getqflist({id = 0}).id ~= oldId end)
    local items = vim.fn.getqflist()
    T.eq({2, 4}, {items[1].lnum, items[2].lnum})
    T.eq(qwin, api.nvim_get_current_win())
end)

T.test('real fzf cancellation restores the quickfix statusline and releases watchers', function()
    local qwin, _, chan = start('beta')
    api.nvim_chan_send(chan, '\027')
    T.wait(function() return require('bqf.filter.fzf').postHandle == nil end)
    T.eq(qwin, api.nvim_get_current_win())
    T.eq('LOCAL STATUS %f', vim.wo[qwin].statusline)
    T.preview(qwin)
end)

T.test('real fzf can exit after its watcher has already been released', function()
    local qwin, _, chan = start('beta')
    local filter = require('bqf.filter.fzf')
    local cleanup = assert(filter.postHandle)
    cleanup()
    T.eq(nil, filter.postHandle)
    api.nvim_chan_send(chan, '\027')
    T.wait(function() return api.nvim_get_current_win() == qwin end)
    T.eq('LOCAL STATUS %f', vim.wo[qwin].statusline)
    T.eq('', vim.v.errmsg)
end)

T.test('real fzf close-all accepts a statusline containing spaces and separators', function()
    local qwin, _, chan = start('beta')
    vim.wo[qwin].statusline = 'LOCAL STATUS %f | %l:%c'
    api.nvim_chan_send(chan, '\003')
    T.wait(function() return not api.nvim_win_is_valid(qwin) end)
    T.eq('', vim.v.errmsg)
end)

T.test('real fzf streams lists over 1000 items through headless Neovim', function()
    local lines, items = {}, {}
    for i = 1, 1002 do lines[i] = 'line ' .. i end
    local buf = T.buffer(lines)
    api.nvim_set_current_buf(buf)
    for i = 1, #lines do
        items[i] = {
            bufnr = buf,
            lnum = i,
            col = 1,
            text = i == #lines and 'stream_target_你好' or 'item ' .. i
        }
    end
    local qwin = T.list('qf', items, {
        bqf = {
            fzf_extra_opts = {
                '--sync', '--query', 'stream_target'}
        }
    })
    T.preview(qwin)
    -- API text is UTF-8 even if a buffer has a different write encoding.
    local qbuf = api.nvim_win_get_buf(qwin)
    vim.bo[qbuf].modifiable = true
    vim.bo[qbuf].fileencoding = 'utf-16le'
    vim.bo[qbuf].modifiable = false
    require('bqf.filter.fzf').run()
    local term = api.nvim_get_current_buf()
    T.wait(function()
        return table.concat(api.nvim_buf_get_lines(term, 0, -1, false), '\n')
            :find('stream_target_你好', 1, true) ~= nil
    end)
    api.nvim_chan_send(vim.b[term].terminal_job_id, '\r')
    T.wait(function() return not api.nvim_win_is_valid(qwin) end)
    T.eq(buf, api.nvim_get_current_buf())
    T.eq(1002, api.nvim_win_get_cursor(0)[1])
end)

T.test('streaming survives custom qf syntax requiring an attached UI', function()
    local original = vim.o.runtimepath
    local root = vim.fn.getcwd() .. '/tests/fixtures/'
    vim.opt.runtimepath:prepend(root .. 'fzf-syntax-ui')
    local ok, err = xpcall(function()
        local buf = T.buffer({'first', 'second', 'third'})
        api.nvim_set_current_buf(buf)
        local items = {}
        for i = 1, 1002 do
            items[i] = {
                bufnr = buf,
                lnum = i == 1002 and 3 or 1,
                text = i == 1002
                    and 'stream_target_你好_child_visible' or 'item ' .. i
            }
        end
        local qwin = T.list('qf', items, {
            bqf = {
                fzf_extra_opts = {
                    '--query', 'stream_target', '-d', '│'}
            }
        })
        T.eq('bqf_fzf_ui_fixture', vim.b.current_syntax)
        T.preview(qwin)
        require('bqf.filter.fzf').run()
        local term = api.nvim_get_current_buf()
        T.wait(function()
            if not api.nvim_buf_is_valid(term) then
                return false
            end
            local text = table.concat(api.nvim_buf_get_lines(term, 0, -1, false), '\n')
            return text:find('stream_target_你好_child_visible', 1, true) ~= nil
                and text:find('1/1002', 1, true) ~= nil
        end)
        api.nvim_chan_send(vim.b[term].terminal_job_id, '\r')
        T.wait(function() return not api.nvim_win_is_valid(qwin) end)
        T.eq(buf, api.nvim_get_current_buf())
        T.eq(3, api.nvim_win_get_cursor(0)[1])
    end, debug.traceback)
    vim.o.runtimepath = original
    assert(ok, err)
end)
