local validate = require('bqf.compat').validate
---@class BqfUtils
local M = {}
local api = vim.api
local fn = vim.fn
local cmd = vim.cmd
local uv = vim.uv

---@return fun(): boolean
M.has08 = (function()
    local has08
    return function()
        if has08 == nil then
            has08 = fn.has('nvim-0.8') == 1
        end
        return has08
    end
end)()

---
---@return fun(): boolean
M.has09 = (function()
    local has09
    return function()
        if has09 == nil then
            has09 = fn.has('nvim-0.9') == 1
        end
        return has09
    end
end)()

---
---@return fun(): boolean
M.has10 = (function()
    local has10
    return function()
        if has10 == nil then
            has10 = fn.has('nvim-0.10') == 1
        end
        return has10
    end
end)()

---@return fun(): boolean
M.isWindows = (function()
    local isWin
    return function()
        if isWin == nil then
            isWin = uv.os_uname().sysname == 'Windows_NT'
        end
        return isWin
    end
end)()

---@param winid? number
---@return boolean
function M.hasWinBar(winid)
    return vim.wo[winid or 0].winbar ~= ''
end

local function colorToCSI24b(colorNum, fg)
    local r = math.floor(colorNum / 2 ^ 16)
    local g = math.floor(math.floor(colorNum / 2 ^ 8) % 2 ^ 8)
    local b = math.floor(colorNum % 2 ^ 8)
    return ('%d;2;%d;%d;%d'):format(fg and 38 or 48, r, g, b)
end

local function colorToCSI8b(colorNum, fg)
    return ('%d;5;%d'):format(fg and 38 or 48, colorNum)
end

---
---@param bufnr number
---@return string[]
function M.syntaxList(bufnr)
    local list = {}
    local synInfo = api.nvim_buf_call(bufnr, function()
        return api.nvim_cmd({cmd = 'syntax'}, {output = true})
    end)
    for line in vim.gsplit(synInfo, '\n') do
        local name = line:match('^(%S+)%s+xxx ')
        if name then
            table.insert(list, name)
        end
    end
    return list
end

local ansi = {
    black = 30,
    red = 31,
    green = 32,
    yellow = 33,
    blue = 34,
    magenta = 35,
    cyan = 36,
    white = 37
}

---
---@param str string
---@param groupName string
---@param defaultFg? string
---@param defaultBg? string
---@return string
function M.renderStr(str, groupName, defaultFg, defaultBg)
    validate('str', str, 'string')
    validate('groupName', groupName, 'string')
    validate('defaultFg', defaultFg, 'string', true)
    validate('defaultBg', defaultBg, 'string', true)
    local gui = vim.o.termguicolors
    local ok, hl = pcall(api.nvim_get_hl, 0, {name = groupName, link = false, create = false})
    if not ok then
        return str
    end
    local attrs = gui and hl or (hl.cterm or {})
    local fg, bg
    if gui then
        fg, bg = hl.fg, hl.bg
    else
        fg, bg = hl.ctermfg, hl.ctermbg
    end
    if not (fg or bg or attrs.reverse or attrs.bold or attrs.italic or attrs.underline) then
        return str
    end
    if attrs.reverse then
        fg, bg = bg, fg
    end
    local codes = {}
    if attrs.bold then
        table.insert(codes, '1')
    end
    if attrs.italic then
        table.insert(codes, '3')
    end
    if attrs.underline then
        table.insert(codes, '4')
    end
    local colorToCSI = gui and colorToCSI24b or colorToCSI8b
    if type(fg) == 'number' then
        table.insert(codes, colorToCSI(fg, true))
    elseif defaultFg and ansi[defaultFg] then
        table.insert(codes, tostring(ansi[defaultFg]))
    end
    if type(bg) == 'number' then
        table.insert(codes, colorToCSI(bg, false))
    elseif defaultBg and ansi[defaultBg] then
        table.insert(codes, tostring(ansi[defaultBg] + 10))
    end
    return ('\027[%sm%s\027[m'):format(table.concat(codes, ';'), str)
end

function M.zz()
    local lnum1, lcount = api.nvim_win_get_cursor(0)[1], api.nvim_buf_line_count(0)
    if lnum1 == lcount then
        cmd.normal({('%dzb'):format(lnum1), bang = true, mods = {keepjumps = true}})
        return
    end
    cmd.normal({'zvzz', bang = true})
    lnum1 = api.nvim_win_get_cursor(0)[1]
    cmd.normal({'L', bang = true})
    local lnum2 = api.nvim_win_get_cursor(0)[1]
    if lnum2 + M.scrolloff(0) >= lcount then
        cmd.normal({('%dzb'):format(lnum2), bang = true, mods = {keepjumps = true}})
    end
    if lnum1 ~= lnum2 then
        cmd.normal({'``', bang = true, mods = {keepjumps = true}})
    end
end

---
---@param bufnr number
---@param name? string
---@param off? number
---@return boolean
function M.isUnNameBuf(bufnr, name, off)
    name = name or api.nvim_buf_get_name(bufnr)
    off = off or api.nvim_buf_get_offset(bufnr, 1)
    return name == '' and off <= 0
end

local function rangeToPosList(lnum, col, endLnum, endCol)
    if lnum > endLnum or (lnum == endLnum and col >= endCol) then
        return {}
    end
    if lnum == endLnum then
        return {{lnum, col, endCol - col}}
    end
    local posList = {{lnum, col, 999}}
    for i = 1, endLnum - lnum - 1 do
        table.insert(posList, {lnum + i})
    end
    local pos = {endLnum, 1, endCol - 1}
    table.insert(posList, pos)
    return posList
end

---
---@param lnum number
---@param col number
---@param endLnum number
---@param endCol number
---@return table[]
function M.qfRangeToPosList(lnum, col, endLnum, endCol)
    return rangeToPosList(lnum, col, endLnum, endCol)
end

---
---@param range table
---@return table[]
function M.lspRangeToPosList(range)
    local startLine, startChar, endLine, endChar
    if not pcall(function()
            startLine, startChar = range.start.line, range.start.character
            endLine, endChar = range['end'].line, range['end'].character
        end) then
        return {}
    end
    local lnum, endLnum = startLine + 1, endLine + 1
    local col, endCol = startChar + 1, endChar + 1
    return rangeToPosList(lnum, col, endLnum, endCol)
end

---
---@param pattern string
---@return table[]
function M.patternToPosList(pattern)
    local lnum, col, endLnum, endCol
    if not pcall(function()
            lnum, col = unpack(fn.searchpos(pattern, 'cn'))
            endLnum, endCol = unpack(fn.searchpos(pattern, 'cen'))
            endCol = endCol + 1
        end) then
        return {}
    end
    return rangeToPosList(lnum, col, endLnum, endCol)
end

---
---@param hl string
---@param plist table[]
---@param prior? number
---@return number[]
function M.matchAddPos(hl, plist, prior)
    validate('hl', hl, 'string')
    validate('plist', plist, 'table')
    validate('prior', prior, 'number', true)
    prior = prior or 10

    local ids = {}
    local l = {}
    for i, p in ipairs(plist) do
        table.insert(l, p)
        if i % 8 == 0 then
            table.insert(ids, fn.matchaddpos(hl, l, prior))
            l = {}
        end
    end
    if #l > 0 then
        table.insert(ids, fn.matchaddpos(hl, l, prior))
    end
    return ids
end

---
---@param winid number
---@return table
function M.getWinInfo(winid)
    local winfos = fn.getwininfo(winid)
    assert(type(winfos) == 'table' and #winfos == 1,
        '`getwininfo` expected 1 table with single element.')
    return winfos[1]
end

---
---@param winid number
---@return number
function M.textoff(winid)
    return M.getWinInfo(winid).textoff
end

---
---@param winid number
---@return boolean
function M.isWinValid(winid)
    return type(winid) == 'number' and winid > 0 and api.nvim_win_is_valid(winid)
end

---
---@param bufnr number
---@return boolean
function M.isBufLoaded(bufnr)
    return bufnr and type(bufnr) == 'number' and bufnr > 0 and api.nvim_buf_is_loaded(bufnr)
end

---
---@param winid number
---@param f fun(): any
---@return ...
function M.winCall(winid, f)
    if winid == 0 or winid == api.nvim_get_current_win() then
        return f()
    else
        return api.nvim_win_call(winid, f)
    end
end

local function synKeyword(bufnr)
    local synInfo = api.nvim_buf_call(bufnr, function()
        return api.nvim_cmd({cmd = 'syntax', args = {'iskeyword'}}, {output = true})
    end)
    local isKeyword = synInfo:match('^syntax iskeyword (.+)')
    if not isKeyword or isKeyword == '' or isKeyword == 'not set' then
        isKeyword = vim.bo[bufnr].iskeyword
    end
    return isKeyword
end

---
---@param bufnr number
---@return fun(b: number): boolean
function M.genIsKeyword(bufnr)
    local str = synKeyword(bufnr)
    -- :h isfname get the edge cases
    -- ^a-z,#,^
    -- _,-,128-140,#-43
    -- @,^a-z
    -- a-z,A-Z,@-@
    -- 48-57,,,_
    -- -~,^,,9
    local len = #str
    local tbl = {}
    local exclusive = false

    ---
    ---@param bs number
    ---@param be? number
    local function insertTbl(bs, be)
        if be then
            for i = bs, be do
                tbl[i] = not exclusive
            end
        else
            tbl[bs] = not exclusive
        end
    end

    local function process(s)
        local function toByte(char)
            local b
            if char then
                b = tonumber(char)
                if not b then
                    b = char:byte()
                end
            end
            return b
        end

        local ok = false
        if s == '@' then
            insertTbl(('a'):byte(), ('z'):byte())
            insertTbl(('A'):byte(), ('Z'):byte())
            ok = true
        elseif #s == 1 or s:match('^%d+$') then
            insertTbl(toByte(s))
            ok = true
        else
            local rangeStart, rangeEnd = s:match('([^-]+)%-([^-]+)')
            rangeStart, rangeEnd = toByte(rangeStart), toByte(rangeEnd)
            if rangeStart and rangeEnd then
                if rangeEnd == rangeStart and rangeStart == ('@'):byte() then
                    insertTbl(rangeStart)
                    ok = true
                elseif rangeEnd > rangeStart then
                    insertTbl(rangeStart, rangeEnd)
                    ok = true
                end
            end
        end
        return ok
    end

    for i = 0, 255 do
        tbl[i] = false
    end

    local start = 1
    local i = 1
    while i <= len do
        local c = str:sub(i, i)
        if c == '^' then
            if i == len then
                insertTbl(('^'):byte())
                start = start + 1
            elseif i == start then
                start = start + 1
                exclusive = true
            end
        elseif c == ',' then
            if process(str:sub(start, i - 1)) then
                start = i + 1
                exclusive = false
            end
        end
        i = i + 1
    end
    process(str:sub(start))
    return function(b)
        return tbl[b]
    end
end

---@param winid number
---@return number
function M.scrolloff(winid)
    return api.nvim_get_option_value('scrolloff', {win = winid})
end

--- 1. use uv read file will cause much cpu usage and memory usage
--- 2. type of result returned by read is string, it must convert to table first
--- 3. nvim_buf_set_lines is expensive for flushing all buffers
---@param from number
---@param to number
function M.transferBuf(from, to)
    local function transferFile(rb, wb)
        local path = api.nvim_buf_get_name(rb)
        local ok, msg = pcall(api.nvim_buf_call, wb, function()
            -- Preserve the original noautocmd scope for all three mutations.
            -- Direct buffer setters have no noautocmd option.
            vim.cmd.call({('deletebufline(%d, 1, "$")'):format(wb), mods = {noautocmd = true}})
            api.nvim_cmd({
                cmd = 'read',
                args = {path},
                range = {0},
                magic = {file = false, bar = false},
                mods = {noautocmd = true, silent = true}
            }, {})
            vim.cmd.call({('deletebufline(%d, "$")'):format(wb), mods = {noautocmd = true}})
        end)
        return ok, msg
    end

    local fromLoaded = api.nvim_buf_is_loaded(from)
    if fromLoaded then
        if vim.bo[from].modified then
            local lines = api.nvim_buf_get_lines(from, 0, -1, false)
            api.nvim_buf_set_lines(to, 0, -1, false, lines)
        else
            if not transferFile(from, to) then
                local lines = api.nvim_buf_get_lines(from, 0, -1, false)
                api.nvim_buf_set_lines(to, 0, -1, false, lines)
            end
        end
    else
        local ok, msg = transferFile(from, to)
        if not ok then
            if msg:match([[:E484: Can't open file]]) then
                cmd.call({('bufload(%d)'):format(from), mods = {noautocmd = true}})
                local lines = api.nvim_buf_get_lines(from, 0, -1, false)
                cmd.bunload({from, mods = {noautocmd = true}})
                api.nvim_buf_set_lines(to, 0, -1, false, lines)
            end
        end
    end
    vim.bo[to].modified = false
end

---
---@param str string
---@param ts number
---@param start? number
---@return string
function M.expandTab(str, ts, start)
    start = start or 1
    local i = str:find('\t', start, true)
    if not i then
        return str:sub(1, start - 1) .. str:sub(start)
    end
    local parts = {str:sub(1, start - 1)}
    local pad = ' '
    local ti = start - 1
    while i do
        if ti + 1 == i then
            parts[#parts + 1] = pad:rep(ts)
        else
            local append = str:sub(ti + 1, i - 1)
            parts[#parts + 1] = append
            parts[#parts + 1] = pad:rep(ts - api.nvim_strwidth(append) % ts)
        end
        ti = i
        i = str:find('\t', i + 1, true)
    end
    parts[#parts + 1] = str:sub(ti + 1)
    return table.concat(parts)
end

function M.warn(msg)
    if vim.o.cmdheight > 0 then
        api.nvim_echo({{msg, 'WarningMsg'}}, true, {})
    else
        vim.notify(msg, vim.log.levels.WARN)
    end
end

return M
