local api = vim.api
require('bqf').setup({preview = {delay_syntax = 0}})
api.nvim_set_hl(0, 'BqfSign', {fg = '#123456'})
api.nvim_set_hl(0, 'BqfPreviewRange', {fg = '#abcdef'})
local Sign = require('bqf.qfwin.sign')

local function signs(buf)
    return api.nvim_buf_get_extmarks(buf, -1, 0, -1, {details = true, type = 'sign'})
end

local function signLines(buf)
    return vim.tbl_map(function(mark) return mark[2] + 1 end, signs(buf))
end

local function flushScheduled()
    local done = false
    vim.schedule(function() done = true end)
    T.wait(function() return done end)
end

T.test('default highlight definitions preserve user overrides', function()
    require('bqf.preview.handler')
    T.eq(0x123456, api.nvim_get_hl(0, {name = 'BqfSign', link = false}).fg)
    T.eq(0xabcdef, api.nvim_get_hl(0, {name = 'BqfPreviewRange', link = false}).fg)
end)

T.test('placing the same selection twice leaves one removable sign', function()
    local buf = T.buffer({'one', 'two', 'three'})
    local sign = Sign:new()
    sign:place(2, buf)
    sign:place(2, buf)
    T.eq(1, #signs(buf))
    T.eq(' ^', signs(buf)[1][4].sign_text)
    sign:unplace(2, buf)
    T.eq(0, #signs(buf))
    T.eq({}, sign:list())
end)

T.test('bulk selection reset and clear preserve other plugins and buffers', function()
    local buf = T.buffer({'one', 'two', 'three'})
    local other = T.buffer({'other'})
    local ns = api.nvim_create_namespace('bqf-test-external-sign')
    api.nvim_buf_set_extmark(buf, ns, 0, 0, {sign_text = '!', sign_hl_group = 'ErrorMsg'})
    local sign, otherSign = Sign:new(), Sign:new()
    sign:place({1, 2, 3}, buf)
    otherSign:place(1, other)
    sign:toggle({1, 3}, buf)
    T.eq({2}, vim.tbl_keys(sign:list()))
    sign:reset(buf)
    T.eq(2, #signs(buf))
    sign:clear(buf)
    T.eq(1, #signs(buf))
    T.eq('! ', signs(buf)[1][4].sign_text)
    T.eq(1, #signs(other))
end)

T.test('reset restores a large sparse selection without mutating the previous selection table', function()
    local lines, selected = {}, {}
    for i = 1, 3000 do
        lines[i] = 'line ' .. i
        if i % 7 == 0 then
            selected[#selected + 1] = i
        end
    end
    local buf = T.buffer(lines)
    local sign = Sign:new()
    sign:place(selected, buf)
    local previous = sign:list()
    local snapshot = vim.deepcopy(previous)
    local ns = api.nvim_create_namespace('bqf-test-sparse-external-sign')
    local external = api.nvim_buf_set_extmark(buf, ns, 0, 0,
        {sign_text = '!', sign_hl_group = 'ErrorMsg'})
    api.nvim_buf_set_lines(buf, 0, 0, false, {'inserted line'})
    sign:reset(buf)
    T.eq(snapshot, previous)
    assert(previous ~= sign:list(), 'reset reused the old selection table')
    local own = api.nvim_buf_get_extmarks(buf, api.nvim_create_namespace('BqfSignGroup'),
        0, -1, {details = true})
    T.eq(#selected, #own)
    for i, mark in ipairs(own) do
        T.eq(selected[i], mark[2] + 1)
        T.eq(sign:list()[selected[i]], mark[1])
        T.eq('BqfSign', mark[4].sign_name)
        T.eq(20, mark[4].priority)
    end
    T.eq({1, 0}, api.nvim_buf_get_extmark_by_id(buf, ns, external, {}))
end)

for _, kind in ipairs({'qf', 'loc'}) do
    T.test(kind .. ' explicit sign rows toggle without using or moving the cursor', function()
        local buf = T.buffer({'one', 'two', 'three'})
        api.nvim_set_current_buf(buf)
        local qwin = T.list(kind, {{bufnr = buf, lnum = 1}, {bufnr = buf, lnum = 2},
            {bufnr = buf, lnum = 3}})
        local qbuf = api.nvim_win_get_buf(qwin)
        local handler = require('bqf.qfwin.handler')
        api.nvim_win_set_cursor(qwin, {1, 0})
        handler.signToggle(0, 3, qbuf)
        T.eq({3}, signLines(qbuf))
        T.eq({1, 0}, api.nvim_win_get_cursor(qwin))
        handler.signToggle(0, 3, qbuf)
        T.eq({}, signLines(qbuf))
        handler.signToggle(0)
        T.eq({1}, signLines(qbuf))
    end)

    T.test(('switching %s history restores selection on the original rows'):format(kind), function()
        local buf = T.buffer({'one', 'two', 'three'})
        api.nvim_set_current_buf(buf)
        local qwin, sourceWin = T.list(kind, {
            {bufnr = buf, lnum = 1, text = 'one'},
            {bufnr = buf, lnum = 2, text = 'two'},
            {bufnr = buf, lnum = 3, text = 'three'},
        })
        local qbuf = api.nvim_win_get_buf(qwin)
        local sessions = require('bqf.qfwin.session')
        local handler = require('bqf.qfwin.handler')
        local first = sessions:get(qwin):list()
        first:sign():place({1, 3})
        require('bqf.filter.base').run()
        flushScheduled()
        T.eq(0, #signs(qbuf))
        local second = sessions:get(qwin):list()
        second:sign():place(2)
        handler.navHistory(false)
        T.eq(first.id, first:getQfList({id = 0}).id)
        flushScheduled()
        T.eq({1, 3}, signLines(qbuf))
        T.eq(first:sign():list()[1], signs(qbuf)[1][1])
        first:sign():toggle(1)
        T.eq({3}, signLines(qbuf))
        handler.navHistory(true)
        flushScheduled()
        T.eq({2}, signLines(qbuf))
        T.eq(second:sign():list()[2], signs(qbuf)[1][1])

        -- Pending restores from earlier sessions must not overwrite the last one.
        handler.navHistory(false)
        handler.navHistory(true)
        handler.navHistory(false)
        api.nvim_set_current_win(sourceWin)
        flushScheduled()
        T.eq({3}, signLines(qbuf))
        T.eq(first.id, first:getQfList({id = 0}).id)
        T.eq(0, #signs(buf))
    end)
end
