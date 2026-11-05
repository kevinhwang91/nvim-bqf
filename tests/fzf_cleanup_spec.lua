local api, fn = vim.api, vim.fn
local runtime = vim.env.BQF_FZF_RTP
if not runtime or runtime == '' then
    T.note('SKIP fzf cleanup integration: set FZF_RTP to the fzf Vim plugin directory')
    return
end
vim.opt.runtimepath:prepend(runtime)
vim.cmd('runtime plugin/fzf.vim')
vim.env.FZF_DEFAULT_OPTS, vim.env.FZF_DEFAULT_OPTS_FILE = '', ''
require('bqf').setup({preview = {delay_syntax = 0}})

T.test('captured fzf cleanup callbacks tolerate repeated invocation', function()
    local buf = T.buffer({'one', 'two'})
    api.nvim_set_current_buf(buf)
    T.list('qf', {{bufnr = buf, lnum = 1, text = 'one'}, {bufnr = buf, lnum = 2, text = 'two'}})
    local filter = require('bqf.filter.fzf')
    local run = fn['fzf#run']
    rawset(fn, 'fzf#run', function() end)
    local started, startError = pcall(filter.run)
    rawset(fn, 'fzf#run', run)
    assert(started, startError)
    local cleanup = assert(filter.postHandle)
    cleanup()
    T.eq(nil, filter.postHandle)
    local ok, err = pcall(cleanup)
    api.nvim_clear_autocmds({group = 'BqfFilterFzf', event = 'FileType', pattern = 'fzf'})
    assert(ok, err)
    vim.wait(20, function() return false end)
    cleanup()
    T.eq(nil, filter.postHandle)
end)

for _, phase in ipairs({'read', 'scheduled', 'closed', 'replaced'}) do
    T.test('fzf focus callbacks ignore ended sessions at ' .. phase, function()
        local buf = T.buffer({'one', 'two'})
        api.nvim_set_current_buf(buf)
        local qwin = T.list('qf', {{bufnr = buf, lnum = 1}, {bufnr = buf, lnum = 2}})
        T.preview(qwin)
        local uv = vim.uv
        local filter = require('bqf.filter.fzf')
        local event, read
        local fsEvent, fsRead, run, schedule = uv.new_fs_event, uv.fs_read, fn['fzf#run'], vim.schedule
        rawset(uv, 'new_fs_event', function()
            return {
                start = function(_, _, _, callback) event = callback end,
                close = function() end,
            }
        end)
        rawset(uv, 'fs_read', function(_, _, _, callback) read = callback end)
        rawset(fn, 'fzf#run', function() end)
        local ok, err = xpcall(function()
            filter.run()
            event(nil, 'focus', {change = true})
            assert(read)
            if phase == 'read' then
                filter.postHandle()
            end
            local queued = {}
            rawset(vim, 'schedule', function(callback) queued[#queued + 1] = callback end)
            read(nil, '2')
            rawset(vim, 'schedule', schedule)
            if phase == 'read' then
                T.eq(0, #queued)
                return
            end
            T.eq(1, #queued)
            if phase == 'scheduled' then
                filter.postHandle()
            elseif phase == 'closed' then
                api.nvim_win_close(qwin, true)
            else
                fn.setqflist({}, 'r', {items = {{bufnr = buf, lnum = 1}, {bufnr = buf, lnum = 2}}})
            end
            queued[1]()
            if api.nvim_win_is_valid(qwin) then
                T.eq(1, api.nvim_win_get_cursor(qwin)[1])
            end
        end, debug.traceback)
        rawset(uv, 'new_fs_event', fsEvent)
        rawset(uv, 'fs_read', fsRead)
        rawset(fn, 'fzf#run', run)
        rawset(vim, 'schedule', schedule)
        if filter.postHandle then
            filter.postHandle()
        end
        require('bqf.preview.handler').close(qwin)
        api.nvim_clear_autocmds({group = 'BqfFilterFzf', event = 'FileType', pattern = 'fzf'})
        assert(ok, err)
    end)
end
