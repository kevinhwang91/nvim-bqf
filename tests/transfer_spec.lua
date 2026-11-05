local api = vim.api
local utils = require('bqf.utils')

local function transfer(source, target)
    local scopes, events = {}, {}
    api.nvim_buf_attach(target, false, {
        on_lines = function()
            scopes[#scopes + 1] = vim.o.eventignore
            api.nvim_exec_autocmds('User', {pattern = 'BqfTransferMutation', modeline = false})
        end
    })
    local group = api.nvim_create_augroup('BqfTransferTest', {clear = true})
    api.nvim_create_autocmd({'FileReadPre', 'FileReadPost', 'User'}, {
        group = group, callback = function(event) events[#events + 1] = event.event end
    })
    local original = vim.o.eventignore
    vim.o.eventignore = 'CursorHold'
    local ok, err = pcall(utils.transferBuf, source, target)
    local restored = vim.o.eventignore
    vim.o.eventignore = original
    api.nvim_del_augroup_by_id(group)
    assert(ok, err)
    T.eq('CursorHold', restored)
    return scopes, events
end

for _, loaded in ipairs({false, true}) do
    T.test('file transfer preserves noautocmd for every mutation (loaded=' .. tostring(loaded) .. ')', function()
        local file = T.file({'one', 'two'}, " literal ' # %.txt")
        local source = T.buffer({'one', 'two'})
        api.nvim_buf_set_name(source, file)
        vim.bo[source].modified = false
        if not loaded then
            api.nvim_buf_delete(source, {unload = true})
        end
        local target = T.buffer({'old', 'target'})
        vim.bo[target].modified = false
        local scopes, events = transfer(source, target)
        assert(#scopes > 0, 'buffer update subscriptions should still receive changes')
        for _, scope in ipairs(scopes) do T.eq('all', scope) end
        T.eq({}, events)
        T.eq({'one', 'two'}, api.nvim_buf_get_lines(target, 0, -1, false))
        T.eq(false, vim.bo[target].modified)
        T.eq(loaded, api.nvim_buf_is_loaded(source))
    end)
end

T.test('modified source uses the original unsuppressed memory-copy scope', function()
    local source = T.buffer({'edited', 'in memory'})
    local target = T.buffer({'old', 'target'})
    assert(vim.bo[source].modified)
    local scopes, events = transfer(source, target)
    assert(#scopes > 0)
    for _, scope in ipairs(scopes) do T.eq('CursorHold', scope) end
    T.eq(#scopes, #events)
    T.eq({'edited', 'in memory'}, api.nvim_buf_get_lines(target, 0, -1, false))
    T.eq(false, vim.bo[target].modified)
end)

T.test('failed file read restores noautocmd before falling back to loaded text', function()
    local file = T.file({'disk'}, '.txt')
    local source = T.buffer({'fallback', 'buffer'})
    api.nvim_buf_set_name(source, file)
    vim.bo[source].modified = false
    vim.fn.delete(file)
    local target = T.buffer({'old', 'target'})
    local scopes, events = transfer(source, target)
    T.eq('all', scopes[1])
    T.eq('CursorHold', scopes[#scopes])
    T.eq({'User'}, events)
    T.eq({'fallback', 'buffer'}, api.nvim_buf_get_lines(target, 0, -1, false))
    T.eq(false, vim.bo[target].modified)
end)
