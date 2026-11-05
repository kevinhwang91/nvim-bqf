local api = vim.api
local wpos = require('bqf.wpos')
local POS = wpos.POS

local function split(win, direction)
    return api.nvim_open_win(api.nvim_win_get_buf(win), false, {win = win, split = direction})
end

local function grid()
    api.nvim_set_current_buf(T.buffer({'window layout'}))
    local left = api.nvim_get_current_win()
    local right = split(left, 'right')
    local lowerLeft = split(left, 'below')
    local lowerRight = split(right, 'below')
    local lowerMiddle = split(lowerLeft, 'right')
    return left, {left, right}, {lowerLeft, lowerMiddle, lowerRight}
end

T.test('single, horizontal and vertical layouts retain adjacent-window selection', function()
    local source = api.nvim_get_current_win()
    T.eq({source}, wpos.findBottomWins())
    T.eq({}, wpos.findAdjacentWins(source, source))
    local right = split(source, 'right')
    T.eq({}, wpos.findAdjacentWins(source, right))
    api.nvim_win_close(right, true)
    local below = split(source, 'below')
    T.eq({below}, wpos.findBottomWins())
    T.eq({below}, wpos.findAdjacentWins(source, below))
    T.eq({source}, wpos.findAdjacentWins(below, source))
end)

T.test('nested bottom windows keep their left-to-right traversal order', function()
    local _, _, bottom = grid()
    T.eq(bottom, wpos.findBottomWins())
    local topRight = split(bottom[3], 'right')
    local lowerRight = split(topRight, 'below')
    bottom[#bottom + 1] = lowerRight
    T.eq(bottom, wpos.findBottomWins())
end)

T.test('window positions distinguish direct siblings from nested and absolute edges', function()
    local left = api.nvim_get_current_win()
    T.eq({POS.UNKNOWN, POS.UNKNOWN}, wpos.getPos(left, left))
    local right = split(left, 'right')
    T.eq({POS.LEFT, POS.LEFT_FAR}, wpos.getPos(left, right))
    T.eq({POS.RIGHT, POS.RIGHT_FAR}, wpos.getPos(right, left))
    local below = split(left, 'below')
    T.eq({POS.ABOVE, POS.UNKNOWN}, wpos.getPos(left, below))
    T.eq({POS.BELOW, POS.UNKNOWN}, wpos.getPos(below, left))
    T.eq({POS.UNKNOWN, POS.UNKNOWN}, wpos.getPos(left, right))
    T.eq({POS.UNKNOWN, POS.RIGHT_FAR}, wpos.getPos(right, left))
    T.eq({POS.UNKNOWN, POS.RIGHT_FAR}, wpos.getPos(right, -1))
end)

T.test('floating, missing and other-tab windows have no position in the current split layout', function()
    local source = api.nvim_get_current_win()
    split(source, 'right')
    local float = api.nvim_open_win(T.buffer({'float'}), false,
        {relative = 'editor', row = 0, col = 0, width = 5, height = 1, style = 'minimal'})
    local tab = api.nvim_get_current_tabpage()
    vim.cmd.tabnew()
    local foreign = api.nvim_get_current_win()
    api.nvim_set_current_tabpage(tab)
    for _, win in ipairs({float, foreign, -1}) do
        T.eq({POS.UNKNOWN, POS.UNKNOWN}, wpos.getPos(win, source))
        T.eq({}, wpos.findAdjacentWins(win, source))
    end
    api.nvim_win_close(float, true)
end)

for _, position in ipairs({'top', 'bottom'}) do
    T.test(position .. ' full-width window finds the adjoining edge of a nested layout', function()
        local source, top, bottom = grid()
        local win = split(source, 'below')
        api.nvim_set_current_win(win)
        vim.cmd.wincmd({position == 'top' and 'K' or 'J'})
        T.eq({POS.UNKNOWN, position == 'top' and POS.TOP or POS.BOTTOM}, wpos.getPos(win, source))
        T.eq(position == 'top' and top or bottom, wpos.findAdjacentWins(win, source))
        T.eq(position == 'top' and top or bottom, wpos.findAdjacentWins(win, -1))
    end)
end
