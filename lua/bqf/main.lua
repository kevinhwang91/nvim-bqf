---@class BqfMain
local M = {}
local api = vim.api
local cmd = vim.cmd
local bufOpts = require('bqf.compat').bufOpts

local qfs = require('bqf.qfwin.session')
local preview = require('bqf.preview.handler')
local layout = require('bqf.layout')
local magicwin = require('bqf.magicwin.handler')
local keymap = require('bqf.keymap')
local group = api.nvim_create_augroup('Bqf', {clear = true})

function M.toggle()
    if vim.w.bqf_enabled then
        M.disable()
    else
        M.enable()
    end
end

function M.enable()
    -- need after vim-patch:8.1.0877
    if not layout.validQfWin() then
        return false
    end

    local qwinid = api.nvim_get_current_win()
    local qs = qfs:new(qwinid)
    assert(qs, 'It is not a quickfix window')
    local qlist = qs:list()
    if qlist:changedtick() == 0 and vim.w.bqf_enabled then
        return
    end
    local wo = vim.wo[qwinid][0]
    wo.nu, wo.rnu = true, false
    wo.wrap = false
    wo.foldenable, wo.foldcolumn = false, '0'
    wo.signcolumn = 'number'

    local adjustHeightCallback = layout.initialize(qwinid)
    preview.initialize(qwinid)
    keymap.initialize()

    local pwinid = qs:previousWinid()
    local qbufnr = api.nvim_win_get_buf(qwinid)
    api.nvim_clear_autocmds(bufOpts({group = group, buf = qbufnr}))
    api.nvim_create_autocmd('WinEnter', bufOpts({
        group = group, buf = qbufnr, nested = true, callback = M.enterQf
    }))
    api.nvim_create_autocmd('WinClosed', bufOpts({
        group = group,
        buf = qbufnr,
        nested = true,
        callback = function(event) M.closeQf(tonumber(event.match)) end
    }))
    api.nvim_create_autocmd('WinLeave', bufOpts({
        group = group, buf = qbufnr, callback = M.saveWinView
    }))
    api.nvim_create_autocmd('BufEnter', bufOpts({
        group = group, buf = qbufnr, callback = M.validBuf
    }))
    -- Register main's WinClosed callback before magic-window's nested callback.
    magicwin.attach(qwinid, pwinid, nil, adjustHeightCallback)
    vim.w.bqf_enabled = true
    return true
end

function M.disable()
    if vim.bo.buftype ~= 'quickfix' then
        return false
    end
    vim.w.bqf_enabled = false
    local qwinid = api.nvim_get_current_win()
    local qbufnr = api.nvim_win_get_buf(qwinid)
    preview.close(qwinid)
    keymap.dispose()
    api.nvim_clear_autocmds(bufOpts({group = group, buf = qbufnr}))
    api.nvim_clear_autocmds(bufOpts({group = 'BqfPreview', buf = qbufnr}))
    -- The optional fzf group may not have been created yet.
    pcall(api.nvim_clear_autocmds, bufOpts({group = 'BqfFilterFzf', buf = qbufnr}))
    magicwin.detach(qbufnr)
    qfs:dispose()
    return true
end

local function close(winid)
    local ok, msg = pcall(api.nvim_win_close, winid, false)
    if not ok then
        -- Vim:E444: Cannot close last window
        if type(msg) == 'string' and msg:match('^Vim:E444') then
            local function closeLastWin()
                cmd.new()
                api.nvim_win_close(winid, true)
            end

            -- after nvim 0.7+ Vim:E242 Can't split a window while closing another
            if not pcall(closeLastWin) then
                -- less redraw
                cmd.enew({mods = {noautocmd = true}})
                local bufnr = api.nvim_get_current_buf()
                vim.schedule(function()
                    closeLastWin()
                    cmd.bwipeout({bufnr, mods = {noautocmd = true}})
                end)
            end
        end
    end
end

function M.saveWinView()
    local winid = api.nvim_get_current_win()
    qfs:saveWinView(winid)
end

function M.validBuf()
    if not vim.w.bqf_enabled and not qfs:get(api.nvim_get_current_win()) then
        M.disable()
    end
end

function M.enterQf()
    local winid = api.nvim_get_current_win()
    local qs = qfs:get(winid)
    if qs then
        if qs:previousWinid() < 0 then
            close(winid)
        else
            local qlist = qs:list()
            local qinfo = qlist:getQfList({id = 0})
            if qinfo.id ~= qlist.id then
                qfs:new(winid)
            end
        end
    end
end

function M.closeQf(winid)
    if winid and api.nvim_win_is_valid(winid) then
        qfs:dispose()
        preview.close(winid)
    end
end

return M
