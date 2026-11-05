local api = vim.api
local runtime = vim.env.BQF_FZF_RTP
if not runtime or runtime == '' then
    T.note('SKIP fzf rendering integration: set FZF_RTP to the fzf Vim plugin directory')
    return
end
vim.opt.runtimepath:prepend(runtime)
vim.cmd('runtime plugin/fzf.vim')
vim.env.FZF_DEFAULT_OPTS_FILE = ''
require('bqf').setup({preview = {delay_syntax = 0}})

T.test('embedded fzf keeps one candidate per row under global layout options', function()
    local hasStyle = pcall(vim.fn['fzf#exec'], '0.58.0', 1)
    vim.env.FZF_DEFAULT_OPTS = '--wrap --gap=1 --margin=1 --padding=1'
        .. (hasStyle and ' --style=full' or '')
    local buf = T.buffer({'source'})
    api.nvim_set_current_buf(buf)
    local items = {}
    for i = 1, 6 do
        items[i] = {bufnr = buf, lnum = 1, text = 'frame_item_' .. i .. ' ' .. ('x'):rep(160)}
    end
    local qwin = T.list('qf', items)
    T.preview(qwin)
    require('bqf.filter.fzf').run()
    local term = api.nvim_get_current_buf()
    T.wait(function()
        return table.concat(api.nvim_buf_get_lines(term, 0, -1, false), '\n'):find('6/6', 1, true)
            ~= nil
    end)
    local rows = api.nvim_buf_get_lines(term, 0, -1, false)
    local ok, err = xpcall(function()
        for i = 1, #items do
            assert(rows[i]:find('frame_item_' .. i, 1, true), 'candidate moved from row ' .. i)
            if i > 1 then
                T.eq(' ', rows[i]:sub(1, 1))
            end
        end
        assert(rows[#rows]:find('Quickfix>', 1, true), 'prompt moved from the last row')
    end, debug.traceback)
    api.nvim_chan_send(vim.b[term].terminal_job_id, '\027')
    T.wait(function() return api.nvim_get_current_win() == qwin end)
    assert(ok, err)
end)

T.test('streamed fzf remains responsive before the input source finishes', function()
    vim.env.FZF_DEFAULT_OPTS = '--sync'
    local buf = T.buffer({'source'})
    api.nvim_set_current_buf(buf)
    local items = {}
    for i = 1, 1002 do
        items[i] = {bufnr = buf, lnum = 1, text = 'stream_item_' .. i}
    end
    local qwin = T.list('qf', items)
    T.preview(qwin)
    local script = T.file({
        "io.write('1| first_batch\\n2| second_batch\\n')",
        'io.flush()',
        'vim.wait(3000, function() return false end)',
        "io.write('3| last_batch\\n')",
    }, '.lua')
    local wrap = vim.fn['fzf#wrap']
    rawset(vim.fn, 'fzf#wrap', function(opts)
        opts.source = table.concat(vim.tbl_map(vim.fn.shellescape,
            {vim.v.progpath, '--headless', '-u', 'NONE', '-i', 'NONE', '-l', script}), ' ')
        return wrap(opts)
    end)
    local started, startError = pcall(require('bqf.filter.fzf').run)
    rawset(vim.fn, 'fzf#wrap', wrap)
    assert(started, startError)
    local term = api.nvim_get_current_buf()
    local ok, err = xpcall(function()
        T.wait(function()
            local text = table.concat(api.nvim_buf_get_lines(term, 0, -1, false), '\n')
            return text:find('first_batch', 1, true) ~= nil
        end)
        api.nvim_chan_send(vim.b[term].terminal_job_id, 'second_batch')
        T.wait(function()
            local text = table.concat(api.nvim_buf_get_lines(term, 0, -1, false), '\n')
            return text:find('1/2', 1, true) ~= nil
        end)
    end, debug.traceback)
    api.nvim_chan_send(vim.b[term].terminal_job_id, '\027')
    -- The shell waits for the deliberately slow producer after fzf exits.
    assert(vim.wait(4500, function() return api.nvim_get_current_win() == qwin end, 10))
    assert(ok, err)
end)

T.test('bqf extra options can override the embedded layout defaults', function()
    vim.env.FZF_DEFAULT_OPTS = ''
    local buf = T.buffer({'source'})
    api.nvim_set_current_buf(buf)
    local qwin = T.list('qf', {
        {bufnr = buf, lnum = 1, text = 'first_override'},
        {bufnr = buf, lnum = 1, text = 'second_override'}
    }, {bqf = {fzf_extra_opts = {'--gap', '1'}}})
    T.preview(qwin)
    require('bqf.filter.fzf').run()
    local term = api.nvim_get_current_buf()
    T.wait(function()
        return table.concat(api.nvim_buf_get_lines(term, 0, -1, false), '\n'):find('2/2', 1, true)
            ~= nil
    end)
    local rows = api.nvim_buf_get_lines(term, 0, -1, false)
    local ok = rows[1]:find('first_override', 1, true)
        and rows[3]:find('second_override', 1, true)
    api.nvim_chan_send(vim.b[term].terminal_job_id, '\027')
    T.wait(function() return api.nvim_get_current_win() == qwin end)
    assert(ok, 'bqf extra_opts did not override the default gap')
end)
