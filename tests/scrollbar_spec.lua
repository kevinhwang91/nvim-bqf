local api = vim.api
local ScrollBar = require('bqf.preview.scrollbar')

local function scrollbar(height, count)
    local lines = {}
    for i = 1, height do lines[i] = ' ' end
    return setmetatable({
        bufnr = T.buffer(lines),
        ns = api.nvim_create_namespace('bqf-test-scrollbar'),
        height = height,
        lineCount = count,
        showScrollBar = true,
        border = {'', '', '', '', '', '', '', ''},
    }, {__index = ScrollBar})
end

local function rows(bar)
    local result = {}
    for _, mark in ipairs(api.nvim_buf_get_extmarks(bar.bufnr, bar.ns, 0, -1, {details = true})) do
        T.eq(0, mark[3])
        T.eq(1, mark[4].end_col)
        T.eq('BqfPreviewThumb', mark[4].hl_group)
        for row = mark[2], mark[4].end_row do result[#result + 1] = row end
    end
    return result
end

T.test('borderless scrollbar preserves top, bottom, clamped and one-row thumb positions', function()
    for _, case in ipairs({
        {10, 100, 1,  {0}},
        {10, 100, 2,  {1}},
        {10, 100, 51, {5}},
        {10, 100, 91, {9}},
        {4,  5,   1,  {0, 1, 2}},
        {4,  5,   2,  {1, 2, 3}},
        {4,  5,   3,  {1, 2, 3}},
        {1,  2,   1,  {}},
        {1,  2,   2,  {}},
    }) do
        local bar = scrollbar(case[1], case[2])
        bar.topline = case[3]
        bar:update()
        T.eq(case[4], rows(bar))
    end
end)

T.test('borderless scrollbar scrolling replaces its thumb and preserves buffer and window state', function()
    local bar = scrollbar(8, 64)
    local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
    local ns = api.nvim_create_namespace('bqf-test-other-scrollbar-decoration')
    local mark = api.nvim_buf_set_extmark(bar.bufnr, ns, 4, 0, {end_col = 1, hl_group = 'Search'})
    for _, case in ipairs({{1, 0}, {2, 1}, {18, 2}, {57, 7}, {1, 0}}) do
        bar.topline = case[1]
        bar:update()
        T.eq({case[2]}, rows(bar))
        T.eq({4, 0}, api.nvim_buf_get_extmark_by_id(bar.bufnr, ns, mark, {}))
    end
    T.eq(buf, api.nvim_get_current_buf())
    T.eq(win, api.nvim_get_current_win())
    T.eq({' ', ' ', ' ', ' ', ' ', ' ', ' ', ' '},
        api.nvim_buf_get_lines(bar.bufnr, 0, -1, false))
end)

T.test('borderless scrollbar renders only its thumb cells across scrolling and resizing', function()
    api.nvim_set_hl(0, 'BqfPreviewSbar', {fg = '#eeeeee', bg = '#111111'})
    api.nvim_set_hl(0, 'BqfPreviewThumb', {fg = '#ffffff', bg = '#880000'})
    local bar = scrollbar(10, 100)
    local win = api.nvim_open_win(bar.bufnr, false, {
        relative = 'editor',
        row = 1,
        col = 1,
        width = 6,
        height = 10,
        style = 'minimal'
    })
    vim.wo[win].winhl = 'Normal:BqfPreviewSbar'
    vim.wo[win].cursorline = false
    for _, case in ipairs({
        {10, 100, 1, {1}}, {10, 100, 51, {6}}, {10, 100, 91, {10}},
        {4,  5,   1, {1, 2, 3}}, {4, 5, 3, {2, 3, 4}}, {4, 5, 1, {1, 2, 3}},
        {1, 2, 1, {}}, {1, 2, 2, {}}, {4, 5, 2, {2, 3, 4}},
    }) do
        bar.height, bar.lineCount, bar.topline = case[1], case[2], case[3]
        local lines, highlighted = {}, {}
        for row = 1, bar.height do lines[row] = ' ' end
        for _, row in ipairs(case[4]) do highlighted[row] = true end
        api.nvim_buf_set_lines(bar.bufnr, 0, -1, false, lines)
        api.nvim_win_set_config(win, {height = bar.height})
        bar:update()
        vim.cmd.redraw()
        local top, left = unpack(api.nvim_win_get_position(win))
        local plain = vim.fn.screenattr(top + 1, left + 6)
        for row = 1, bar.height do
            local attr = vim.fn.screenattr(top + row, left + 1)
            if highlighted[row] then
                assert(attr ~= plain, 'thumb cell was not highlighted')
            else
                T.eq(plain, attr)
            end
            for col = 2, 6 do T.eq(plain, vim.fn.screenattr(top + row, left + col)) end
        end
    end
end)
