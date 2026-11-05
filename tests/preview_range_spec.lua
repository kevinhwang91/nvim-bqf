local api, fn = vim.api, vim.fn
require('bqf').setup({preview = {delay_syntax = 0, buf_label = false}})

local function matches(win)
    return api.nvim_win_call(win, fn.getmatches)
end

local function rangePositions(win)
    local positions = {}
    for _, match in ipairs(matches(win)) do
        if match.group == 'BqfPreviewRange' then
            T.eq(10, match.priority)
            local i = 1
            while match['pos' .. i] do
                positions[#positions + 1] = match['pos' .. i]
                i = i + 1
            end
        elseif match.group == 'BqfPreviewCursor' then
            T.eq(11, match.priority)
        end
    end
    return positions
end

local function attribute(win, line, column)
    local position = fn.screenpos(win, line, column)
    assert(position.row > 0 and position.col > 0, 'highlight position is outside the viewport')
    return fn.screenattr(position.row, position.col)
end

local function colors(win)
    api.nvim_set_hl(0, 'BqfPreviewFloat', {fg = '#eeeeee', bg = '#111111'})
    api.nvim_set_hl(0, 'BqfPreviewRange', {fg = '#ffffff', bg = '#880000'})
    api.nvim_set_hl(0, 'BqfPreviewCursor', {fg = '#ffffff', bg = '#000088'})
    vim.wo[win].cursorline, vim.wo[win].winblend = false, 0
end

for _, kind in ipairs({'quickfix', 'lsp', 'pattern'}) do
    T.test(kind .. ': long preview ranges remain highlighted at both ends after scrolling', function()
        local lines = {}
        for i = 1, 280 do lines[i] = 'body text' end
        lines[1], lines[257] = 'start text', 'end tail'
        local source = T.buffer(lines)
        api.nvim_set_current_buf(source)
        fn.matchadd('ErrorMsg', 'body', 7)
        local original = fn.getmatches()
        local item = {bufnr = source, lnum = 1, col = 1, text = kind}
        local context = {bqf = {}}
        if kind == 'quickfix' then
            item.end_lnum, item.end_col = 257, 4
        elseif kind == 'lsp' then
            context.bqf.lsp_ranges_hl = {{
                start = {line = 0, character = 0},
                ['end'] = {line = 256, character = 3}
            }}
        else
            context.bqf.pattern_hl = [[start\_.\{-}end]]
        end
        local qwin, sourceWin = T.list('qf', {item}, context)
        local ps = T.preview(qwin)
        local win = ps:floatWinid()
        colors(win)
        local positions = rangePositions(win)
        T.eq(257, #positions)
        for i, position in ipairs(positions) do T.eq(i, position[1]) end
        T.eq({1, 1, 999}, positions[1])
        T.eq({257, 1, 3}, positions[#positions])
        T.eq(original, matches(sourceWin))
        vim.cmd.redraw()
        assert(attribute(win, 1, 1) ~= attribute(win, 1, 2), 'cursor priority was lost')
        T.eq(attribute(win, 1, 2), attribute(win, 2, 1))
        api.nvim_win_call(win, function()
            api.nvim_win_set_cursor(win, {257, 0})
            vim.cmd.normal({'zt', bang = true})
        end)
        vim.cmd.redraw()
        assert(attribute(win, 257, 3) ~= attribute(win, 257, 4), 'range end was not preserved')
        T.eq(attribute(win, 257, 4), attribute(win, 258, 1))
    end)
end

T.test('whole-line preview fallback keeps cursor priority and clears on the next item', function()
    local source = T.buffer({'first text', 'second text', 'third text'})
    api.nvim_set_current_buf(source)
    local qwin = T.list('qf', {{bufnr = source, lnum = 2, col = 0, text = 'whole line'},
        {bufnr = source, lnum = 3, col = 2, text = 'cursor only'}})
    local ps = T.preview(qwin)
    local win = ps:floatWinid()
    colors(win)
    T.eq({{2}}, rangePositions(win))
    vim.cmd.redraw()
    assert(attribute(win, 2, 1) ~= attribute(win, 2, 2), 'cursor priority was lost')
    assert(attribute(win, 2, 2) ~= attribute(win, 1, 2), 'whole-line range was lost')
    api.nvim_win_set_cursor(qwin, {2, 0})
    require('bqf.preview.handler').open(qwin, 2, true)
    T.eq({}, rangePositions(win))
end)
