local validate = require('bqf.compat').validate
local bufOpts = require('bqf.compat').bufOpts
---@class BqfPreviewHandler
local M = {}
local api = vim.api
local fn = vim.fn
local cmd = vim.cmd

local autoPreview
local clicked
local shouldPreviewCallback
local keepPreview, origPos
local bufLabel
local lastIdx

local config = require('bqf.config')
local qfs = require('bqf.qfwin.session')
local pvs = require('bqf.preview.session')
local ts = require('bqf.preview.treesitter')
local utils = require('bqf.utils')
local debounce = require('bqf.lib.debounce')
local keymap = require('bqf.keymap')
local group = api.nvim_create_augroup('BqfPreview', {clear = true})
local resizeEvent
local syntaxEnabled

local function execPreview(item, lspRangeHl, patternHl)
    local lnum, col, pattern = item.lnum, item.col, item.pattern

    if lnum < 1 then
        api.nvim_win_set_cursor(0, {1, 0})
        if pattern ~= '' then
            fn.search(pattern, 'c')
        end
    elseif not pcall(api.nvim_win_set_cursor, 0, {lnum, math.max(0, col - 1)}) then
        return
    end

    origPos = api.nvim_win_get_cursor(0)

    -- scrolling horizontally reset
    cmd.normal({'ze', bang = true})

    fn.clearmatches()

    local posList = {}
    if lspRangeHl and not vim.tbl_isempty(lspRangeHl) then
        posList = utils.lspRangeToPosList(lspRangeHl)
    elseif patternHl and patternHl ~= '' then
        posList = utils.patternToPosList(patternHl)
    else
        local endLnum, endCol = item.end_lnum, item.end_col
        posList = utils.qfRangeToPosList(lnum, col, endLnum, endCol)
    end

    if not vim.tbl_isempty(posList) then
        fn.matchaddpos('BqfPreviewRange', posList)
    else
        if lnum < 1 then
            fn.matchadd('BqfPreviewRange', pattern)
        elseif col < 1 then
            fn.matchaddpos('BqfPreviewRange', {{lnum}})
        end
    end

    if lnum > 0 then
        fn.matchaddpos('BqfPreviewCursor', {{lnum, math.max(1, col)}}, 11)
    end
end

---
---@param qwinid? number
---@param skipValid? boolean
---@return BqfPreviewSession?
local function previewSession(qwinid, skipValid)
    qwinid = qwinid or api.nvim_get_current_win()
    local ps = pvs:get(qwinid)
    if not skipValid then
        return ps and ps:validate() and ps or nil
    else
        return ps
    end
end

local function detectFileType(bufnr, fbufnr)
    return vim.filetype.match({filename = api.nvim_buf_get_name(bufnr), buf = fbufnr})
end

local function doSyntax(qwinid)
    local ps = previewSession(qwinid)
    if not ps or not ps.bufnr or ps.syntax then
        return
    end

    local ft
    local fbufnr = ps:floatBufnr()
    local loaded = utils.isBufLoaded(ps.bufnr)
    if loaded then
        ft = vim.bo[ps.bufnr].ft
    else
        -- https://github.com/nvim-treesitter/nvim-treesitter/issues/898
        -- fuxx min.js!
        local lcount = api.nvim_buf_line_count(fbufnr)
        local bytes = api.nvim_buf_get_offset(fbufnr, lcount)
        -- bytes / lcount < 500 LGTM :)
        if bytes / lcount < 500 then
            ft = detectFileType(ps.bufnr, fbufnr)
        end
    end
    if type(ft) == 'string' then
        ps.syntax = ts.attach(ps.bufnr, fbufnr, ft)
        if not ps.syntax then
            vim.bo[fbufnr].syntax = ft
            ps.syntax = true
        end
    end
end

local function showCountLabel(qlist, idx)
    local items = qlist:items()
    local curBufnr = items[idx].bufnr
    local lo, hi = idx, idx
    for i = idx - 1, 1, -1 do
        if items[i].bufnr == curBufnr then
            lo = i
        else
            break
        end
    end
    for i = idx + 1, #items do
        if items[i].bufnr == curBufnr then
            hi = i
        else
            break
        end
    end
    local cur = idx - lo + 1
    local cnt = hi - lo + 1
    pvs:showCountLabel(('[%d/%d]'):format(cur, cnt), 'BqfPreviewBufLabel')
end

local function createWinResizeEvent()
    if not resizeEvent then
        resizeEvent = api.nvim_create_autocmd('WinResized', {group = group, callback = M.qfResized})
    end
end

local function destroyWinResizeEvent()
    if resizeEvent then
        api.nvim_del_autocmd(resizeEvent)
        resizeEvent = nil
    end
end

function M.qfResized()
    local wins = vim.v.event.windows
    local curWinid = api.nvim_get_current_win()
    for _, winid in ipairs(wins) do
        if curWinid == winid then
            local qs = qfs:get(winid)
            if qs then
                M.redrawWin(winid)
            end
        end
    end
end

function M.redrawWin(qwinid)
    if not qwinid then
        local bufnr = api.nvim_get_current_buf()
        qwinid = fn.bufwinid(bufnr)
    end
    if utils.isWinValid(qwinid) then
        local ps = previewSession(qwinid, true)
        M.close(qwinid)
        if ps then
            M.open(qwinid)
        end
    end
end

function M.autoEnabled()
    return autoPreview
end

function M.keepPreview()
    keepPreview = true
end

function M.toggleMode(qwinid)
    local ps = previewSession(qwinid)
    if not ps then
        return
    end

    ps.full = ps.full ~= true
    lastIdx = -1
    M.open(qwinid, nil, true)
end

---
---@param qwinid? number
function M.close(qwinid)
    if keepPreview then
        keepPreview = nil
        return
    end

    lastIdx = -1

    qwinid = qwinid or api.nvim_get_current_win()
    local ps = previewSession(qwinid, true)
    if ps then
        ps:close()
        ps.bufnr = nil
    end
    ts.shrinkCache()
    destroyWinResizeEvent()
end

---
---@param qwinid number
---@param qidx? number
---@param force? boolean
function M.open(qwinid, qidx, force)
    qwinid = qwinid or api.nvim_get_current_win()
    local ps = previewSession(qwinid, true)
    if not ps or #api.nvim_tabpage_list_wins(0) == 1 then
        return
    end
    local qs = qfs:get(qwinid)
    local pwinid = qs:previousWinid()
    qidx = qidx or api.nvim_win_get_cursor(qwinid)[1]
    if not force and qidx == lastIdx or fn.win_gettype(pwinid) ~= '' then
        return
    end

    lastIdx = qidx

    local qlist = qs:list()
    local item = qlist:item(qidx)
    if not item then
        M.close(qwinid)
        return
    end

    local pbufnr = item.bufnr

    if pbufnr == 0 or not api.nvim_buf_is_valid(pbufnr) then
        M.close(qwinid)
        return
    end

    if ps.bufnr ~= pbufnr and not force and shouldPreviewCallback and
        not shouldPreviewCallback(pbufnr, qwinid) then
        M.close(qwinid)
        return
    end

    local loaded = utils.isBufLoaded(pbufnr)
    local size = qlist:getQfList({size = 0}).size
    local fbufnr
    ps:display(pwinid, pbufnr, qidx, size, function()
        fbufnr = ps:floatBufnr()
        if force or ps.bufnr ~= pbufnr then
            ps:floatBufReset()
            ps:transferBuf(pbufnr)
            ps.syntax = syntaxEnabled and ts.tryAttach(pbufnr, fbufnr, loaded) or false
        end
    end)

    if not ps.bufnr or not fbufnr then
        return
    end

    if not ps.syntax then
        M.doSyntax(qwinid)
    end

    local ctx = qlist:context().bqf or {}
    local lspRangeHlList, patternHl = ctx.lsp_ranges_hl, ctx.pattern_hl
    local lspRangeHl
    if type(lspRangeHlList) == 'table' then
        lspRangeHl = lspRangeHlList[qidx]
    end

    ps:floatWinExec(function()
        execPreview(item, lspRangeHl, patternHl)
        utils.zz()
        ps:scroll(loaded)
    end)
    if bufLabel then
        if size < 1000 or qlist:itemsCached() then
            showCountLabel(qlist, qidx)
        else
            local changedtick = qlist:changedtick()
            vim.defer_fn(function()
                if not utils.isWinValid(qwinid) or not vim.w[qwinid].bqf_enabled
                    or qfs:get(qwinid) ~= qs or previewSession(qwinid) ~= ps
                    or ps.bufnr ~= pbufnr or qlist:changedtick() ~= changedtick
                    or qidx ~= api.nvim_win_get_cursor(qwinid)[1] then
                    return
                end
                -- Preview floats are shared by quickfix/location-list sessions.
                if api.nvim_win_get_config(ps:floatWinid()).win == qwinid then
                    showCountLabel(qlist, qidx)
                end
            end, 50)
        end
    end

    createWinResizeEvent()
end

---
---@param direction number
---@param qwinid? number
function M.scroll(direction, qwinid)
    qwinid = qwinid or api.nvim_get_current_win()
    local ps = previewSession(qwinid)
    if ps and direction then
        ps:floatWinExec(function()
            if direction == 0 then
                api.nvim_win_set_cursor(0, origPos)
            else
                -- ^D = 0x04, ^U = 0x15
                cmd.normal({string.char(direction > 0 and 0x04 or 0x15), bang = true})
            end
            utils.zz()
            ps:scroll()
        end)
    end
end

---
---@param qwinid? number
function M.toggle(qwinid)
    qwinid = qwinid or api.nvim_get_current_win()
    local ps = previewSession(qwinid, true)
    if not ps then
        return
    end
    autoPreview = autoPreview ~= true
    if autoPreview then
        utils.warn('Enable preview automatically')
        M.open(qwinid)
    else
        utils.warn('Disable preview automatically')
        M.close(qwinid)
    end
end

---
---@param qwinid? number
---@return boolean
function M.showWindow(qwinid)
    local res = false
    qwinid = qwinid or api.nvim_get_current_win()
    if not previewSession(qwinid) then
        M.open(qwinid, nil, true)
        res = true
    end
    return res
end

---
---@param qwinid? number
---@return boolean
function M.hideWindow(qwinid)
    local res = false
    qwinid = qwinid or api.nvim_get_current_win()
    if previewSession(qwinid) then
        M.close(qwinid)
        res = true
    end
    return res
end

function M.toggleWindow(qwinid)
    qwinid = qwinid or api.nvim_get_current_win()
    if previewSession(qwinid) then
        M.close(qwinid)
    else
        M.open(qwinid, nil, true)
    end
end

---@param qwinid? number
function M.moveCursor(qwinid)
    qwinid = qwinid or api.nvim_get_current_win()
    local ps = previewSession(qwinid, true)
    if not ps then
        return
    end

    if autoPreview then
        M.open(qwinid)
    else
        if api.nvim_win_get_cursor(qwinid)[1] ~= lastIdx then
            M.close(qwinid)
        end
    end
end

local function checkClicked()
    fn.getchar()
    local winid = vim.v.mouse_winid
    clicked = pvs:floatWinid() == winid
    return winid
end

function M.clicked()
    local res = clicked
    clicked = false
    return res
end

function M.mouseClick(mode)
    local clickedWinid = checkClicked()
    if not clicked then
        api.nvim_set_current_win(clickedWinid)
        cmd.normal({('%dgg%d|'):format(vim.v.mouse_lnum, vim.v.mouse_col), bang = true})
    else
        if mode == 't' then
            cmd.startinsert()
        end
    end
end

function M.mouseDoubleClick(mode)
    local clickedWinid = checkClicked()
    if api.nvim_get_current_win() == clickedWinid then
        -- ^M = 0x0d
        cmd.normal({string.char(0x0d), bang = true})
    elseif clicked then
        if mode == 't' then
            cmd.startinsert()
            api.nvim_feedkeys(('%c'):format(0x0d), 'it', false)
        else
            local lnum, vcol = vim.v.mouse_lnum, vim.v.mouse_col
            local col = math.max(0, fn.virtcol2col(clickedWinid, lnum, vcol) - 1)
            cmd.normal({string.char(0x0d)})
            api.nvim_win_set_cursor(0, {lnum, col})
            utils.zz()
        end
    end
end

function M.initialize(qwinid)
    local qbufnr = api.nvim_win_get_buf(qwinid)
    api.nvim_clear_autocmds(bufOpts({group = group, buf = qbufnr}))
    api.nvim_create_autocmd({'CursorMoved', 'WinEnter'}, bufOpts({
        group = group,
        buf = qbufnr,
        callback = function() M.moveCursor(qwinid) end
    }))
    api.nvim_create_autocmd({'WinLeave', 'BufWipeout', 'BufHidden'}, bufOpts({
        group = group,
        buf = qbufnr,
        callback = function() M.close(qwinid) end
    }))

    local mouseEnabled = vim.o.mouse:match('[na]') ~= nil

    pvs:new(qwinid, mouseEnabled)
    -- some plugins will change the quickfix window, preview window should init later
    vim.defer_fn(function()
        lastIdx = -1
        -- delayed called, qwinid maybe invalid
        if not utils.isWinValid(qwinid) or not vim.w[qwinid].bqf_enabled then
            return
        end

        if mouseEnabled then
            keymap.set('', '<LeftMouse>', M.mouseClick,
                {buf = qbufnr, desc = 'Preview the item under the cursor'})
            keymap.set('n', '<2-LeftMouse>', M.mouseDoubleClick,
                {buf = qbufnr, desc = 'Open the item under the cursor'})
        end

        if autoPreview and api.nvim_get_current_win() == qwinid then
            M.open(qwinid)
        end
    end, 50)
end

local function init()
    local pconf = config.preview
    validate('preview', pconf, 'table')
    ---@cast pconf BqfConfigPreview
    local delaySyntax = tonumber(pconf.delay_syntax)
    autoPreview = pconf.auto_preview
    shouldPreviewCallback = pconf.should_preview_cb
    local wrap, winblend = pconf.wrap, pconf.winblend
    local showTitle, showScrollBar = pconf.show_title, pconf.show_scroll_bar
    local winHeight = tonumber(pconf.win_height)
    local winVHeight = tonumber(pconf.win_vheight or winHeight)
    bufLabel = pconf.buf_label
    validate('auto_preview', autoPreview, 'boolean')
    validate('delay_syntax', delaySyntax, 'number')
    validate('should_preview_cb', shouldPreviewCallback, 'function', true)
    validate('wrap', wrap, 'boolean')
    validate('show_title', showTitle, 'boolean')
    validate('show_scroll_bar', showScrollBar, 'boolean')
    validate('win_height', winHeight, 'number')
    validate('win_vheight', winVHeight, 'number')
    validate('winblend', winblend, 'number')
    validate('buf_label', bufLabel, 'boolean')
    pvs:initialize({
        border = pconf.border,
        wrap = wrap,
        showTitle = showTitle,
        showScrollBar = showScrollBar,
        winHeight = winHeight,
        winVHeight = winVHeight,
        winblend = winblend
    })
    for name, link in pairs({
        BqfPreviewFloat = 'Normal',
        BqfPreviewBorder = 'FloatBorder',
        BqfPreviewTitle = 'Title',
        BqfPreviewThumb = 'PmenuThumb',
        BqfPreviewSbar = 'PmenuSbar',
        BqfPreviewCursor = 'Cursor',
        BqfPreviewCursorLine = 'CursorLine',
        BqfPreviewRange = 'IncSearch',
        BqfPreviewBufLabel = 'BqfPreviewRange',
    }) do
        api.nvim_set_hl(0, name, {default = true, link = link})
    end
    clicked = false

    -- Damn it! someone wants to disable syntax :(
    -- https://github.com/kevinhwang91/nvim-bqf/issues/89
    syntaxEnabled = delaySyntax >= 0
    M.doSyntax = syntaxEnabled and debounce(doSyntax, delaySyntax) or function(_) end
end

init()

return M
