local api = vim.api
require('bqf').setup({preview = {delay_syntax = 0}})
local lists = require('bqf.qfwin.list')

T.test('selecting the current item does not mutate the list', function()
    local buf = T.buffer({'one', 'two'})
    api.nvim_set_current_buf(buf)
    local qwin = T.list('qf', {
        {bufnr = buf, lnum = 1, text = 'one'},
        {bufnr = buf, lnum = 2, text = 'two'},
    })
    local list = assert(lists:get(qwin))
    local info = list:getQfList({idx = 0, changedtick = 0})
    list:changeIdx(info.idx)
    T.eq(info.changedtick, list:getQfList({changedtick = 0}).changedtick)
    list:changeIdx(2)
    T.eq(2, list:getQfList({idx = 0}).idx)
end)

for _, kind in ipairs({'qf', 'loc'}) do
    T.test(kind .. ' caches items without priming context or signs', function()
        local buf = T.buffer({'one', 'two'})
        api.nvim_set_current_buf(buf)
        local qwin = T.list(kind, {{bufnr = buf, lnum = 1}, {bufnr = buf, lnum = 2}})
        local list = assert(lists:get(qwin))
        local native, reads = list.getqflist, 0
        list.getqflist = function(what)
            if what.items == 0 then
                reads = reads + 1
            end
            return native(what)
        end
        local items = list:items()
        assert(items == list:items())
        assert(items == list:items())
        T.eq(1, reads)
        assert(list:itemsCached())
    end)

    T.test(kind .. ' opens replaced items after changing the index', function()
        local old = T.buffer({'old-one', 'old-two'})
        local new = T.buffer({'new-one', 'new-two'})
        api.nvim_set_current_buf(old)
        local qwin = T.list(kind, {{bufnr = old, lnum = 1}, {bufnr = old, lnum = 2}})
        local list = assert(lists:get(qwin))
        list:context()
        list:items()
        local signs = list:sign()
        local what = {
            id = list.id,
            idx = 1,
            context = {updated = true},
            items = {{bufnr = new, lnum = 1}, {bufnr = new, lnum = 2}}
        }
        list.setqflist({}, 'r', what)
        require('bqf.qfwin.handler').open(false, nil, qwin, 2)
        T.eq(new, api.nvim_get_current_buf())
        T.eq({updated = true}, list:context())
        assert(signs ~= list:sign())
        T.eq(new, list:items()[2].bufnr)
    end)

    T.test(kind .. ' index changes preserve valid caches and signs', function()
        local buf = T.buffer({'one', 'two'})
        api.nvim_set_current_buf(buf)
        local qwin = T.list(kind, {{bufnr = buf, lnum = 1}, {bufnr = buf, lnum = 2}})
        local list = assert(lists:get(qwin))
        local context, items, signs = list:context(), list:items(), list:sign()
        signs:place(1)
        list:changeIdx(2)
        assert(context == list:context())
        assert(items == list:items())
        assert(signs == list:sign())
        assert(signs:list()[1])
    end)

    T.test(kind .. ' retained list changes only its own index', function()
        local buf = T.buffer({'one', 'two'})
        api.nvim_set_current_buf(buf)
        local qwin = T.list(kind, {{bufnr = buf, lnum = 1}, {bufnr = buf, lnum = 2}})
        local list = assert(lists:get(qwin))
        list:newQfList({items = list:items(), idx = 1})
        local current = list:getQfList({id = 0, idx = 0})
        assert(current.id ~= list.id)
        list:changeIdx(2)
        T.eq(2, list:getQfList({id = list.id, idx = 0}).idx)
        T.eq(1, list:getQfList({id = current.id, idx = 0}).idx)
    end)
end

T.test('location-list lookup uses the requested window rather than the current one', function()
    local buf = T.buffer({'one', 'two'})
    api.nvim_set_current_buf(buf)
    local qwin = T.list('loc', {{bufnr = buf, lnum = 1, text = 'first'}})
    local first = assert(lists:get(qwin))
    api.nvim_open_win(buf, true, {split = 'right'})
    vim.fn.setloclist(0, {}, ' ', {items = {{bufnr = buf, lnum = 2, text = 'second'}}})
    local requested = assert(lists:get(qwin))
    T.eq(first.id, requested.id)
    T.eq(first.filewinid, requested.filewinid)
end)

T.test('Vimscript text callbacks are read from their owning location list', function()
    local buf = T.buffer({'one', 'two'})
    api.nvim_set_current_buf(buf)
    local qwin = T.list('loc', {{bufnr = buf, lnum = 1, text = 'callback'}})
    api.nvim_exec2([[
function! BqfAuditFormat(info) abort
    return repeat(['format-A'], a:info.end_idx - a:info.start_idx + 1)
endfunction
function! BqfAuditOther(info) abort
    return repeat(['format-B'], a:info.end_idx - a:info.start_idx + 1)
endfunction
call setloclist(0, [], 'a', {'quickfixtextfunc': function('BqfAuditFormat')})
]], {})
    local list = assert(lists:get(qwin))
    api.nvim_open_win(buf, true, {split = 'right'})
    vim.fn.setloclist(0, {}, ' ', {
        items = {{bufnr = buf, lnum = 2, text = 'other'}},
        quickfixtextfunc = 'BqfAuditOther'
    })
    local callback = list:getQfList({quickfixtextfunc = 0}).quickfixtextfunc
    assert(type(callback) == 'function', 'missing Vimscript callback adapter')
    T.eq({'format-A'}, callback({
        quickfix = 0,
        winid = list.filewinid,
        id = list.id,
        start_idx = 1,
        end_idx = 1
    }))
end)

api.nvim_exec2([[
function! BqfBoundFormat(prefix, info) abort
    return repeat([a:prefix], a:info.end_idx - a:info.start_idx + 1)
endfunction
function! BqfDictFormat(info) dict abort
    let self.calls += 1
    return repeat([self.prefix], a:info.end_idx - a:info.start_idx + 1)
endfunction
]], {})

for _, kind in ipairs({'qf', 'loc'}) do
    T.test(kind .. ' filtering retains its callback when source history expires', function()
        local buf = T.buffer({'one', 'two'})
        api.nvim_set_current_buf(buf)
        local qwin = T.list(kind, {{bufnr = buf, lnum = 1}, {bufnr = buf, lnum = 2}})
        local list = assert(lists:get(qwin))
        local setter = kind == 'loc' and ('setloclist(%d, '):format(list.filewinid) or 'setqflist('
        api.nvim_exec2(('call %s[], "a", {"quickfixtextfunc": function("BqfBoundFormat", ["filtered"])})')
            :format(setter), {})
        list:sign():place(1)
        require('bqf.filter.base').run(false)
        local filtered = list:getQfList({id = 0}).id
        assert(filtered ~= list.id)
        T.eq({'filtered'}, api.nvim_buf_get_lines(api.nvim_win_get_buf(qwin), 0, -1, false))
        for _ = 1, 9 do
            list:newQfList({items = {{bufnr = buf, lnum = 1}}})
        end
        assert(list:getQfList({id = list.id}).id ~= list.id)
        local info = {
            quickfix = kind == 'qf' and 1 or 0,
            winid = list.filewinid,
            id = filtered,
            start_idx = 1,
            end_idx = 1
        }
        local getter = kind == 'loc' and ('getloclist(%d, '):format(list.filewinid) or 'getqflist('
        local expression = ('call(%s{"id": %d, "quickfixtextfunc": 0}).quickfixtextfunc, [%s])')
            :format(getter, filtered, vim.fn.string(info))
        T.eq({'filtered'}, api.nvim_eval(expression))
    end)
end

for _, kind in ipairs({'qf', 'loc'}) do
    for _, variant in ipairs({'partial', 'dictionary', 'lambda'}) do
        T.test(kind .. ' retains ' .. variant .. ' text callbacks after list removal', function()
            local buf = T.buffer({'one'})
            api.nvim_set_current_buf(buf)
            local qwin = T.list(kind, {{bufnr = buf, lnum = 1}})
            local list = assert(lists:get(qwin))
            api.nvim_exec2([[let g:BqfCallbackDict = {'prefix': 'before', 'calls': 0}]], {})
            local expressions = {
                partial = [[function('BqfBoundFormat', ['bound'])]],
                dictionary = [[function('BqfDictFormat', g:BqfCallbackDict)]],
                lambda = [[{info -> repeat(['lambda'], info.end_idx - info.start_idx + 1)}]],
            }
            local setter = kind == 'loc' and ('setloclist(%d, '):format(list.filewinid) or 'setqflist('
            api.nvim_exec2(('call %s[], "a", {"quickfixtextfunc": %s})'):format(setter, expressions[variant]), {})
            local callback = list:getQfList({id = list.id, quickfixtextfunc = 0}).quickfixtextfunc
            assert(type(callback) == 'function')
            -- The captured callable must retain its bound arguments and dictionary,
            -- even after the owning list and its native Funcref have been removed.
            list.setqflist({}, 'f')
            api.nvim_exec2([[let g:BqfCallbackDict.prefix = 'after']], {})
            local expected = variant == 'partial' and 'bound' or variant == 'dictionary' and 'after' or 'lambda'
            T.eq({expected, expected}, callback({
                quickfix = kind == 'qf' and 1 or 0,
                winid = list.filewinid,
                id = list.id,
                start_idx = 1,
                end_idx = 2
            }))
            if variant == 'dictionary' then
                T.eq(1, vim.g.BqfCallbackDict.calls)
            end
        end)
    end
end

T.test('discarded Lua text callbacks release their native references', function()
    local buf = T.buffer({'one'})
    api.nvim_set_current_buf(buf)
    local qwin = T.list('qf', {{bufnr = buf, lnum = 1}})
    api.nvim_exec2([[call setqflist([], 'a', {'quickfixtextfunc': {info -> ['gc']}})]], {})
    local nativeCapture, nativeRelease = vim.fn['bqf#qftf#capture'], vim.fn['bqf#qftf#release']
    local captured, released
    rawset(vim.fn, 'bqf#qftf#capture', function(...)
        captured = nativeCapture(...)
        return captured
    end)
    rawset(vim.fn, 'bqf#qftf#release', function(id)
        if id == captured then
            released = (released or 0) + 1
        end
        return nativeRelease(id)
    end)
    local ok, err = xpcall(function()
        local callback = lists:get(qwin):getQfList({quickfixtextfunc = 0}).quickfixtextfunc
        assert(type(callback) == 'function')
        vim.fn.setqflist({}, 'f')
        collectgarbage('collect')
        T.eq({'gc'}, callback({}))
        T.eq(nil, released)
        callback = nil
        T.wait(function()
            collectgarbage('collect')
            return released == 1
        end)
    end, debug.traceback)
    rawset(vim.fn, 'bqf#qftf#capture', nativeCapture)
    rawset(vim.fn, 'bqf#qftf#release', nativeRelease)
    assert(ok, err)
end)
