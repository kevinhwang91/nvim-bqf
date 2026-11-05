local api = vim.api
local fn = vim.fn
local utils = require('bqf.utils')

---@class BqfLSize
---@field winid number
---@field foldenable boolean
---@field foldClosePairs table<number, number[]>
---@field private heights table<number, vim.api.keyset.win_text_height_ret>
local LSize = {}
LSize.__index = LSize

---@param winid number
---@return BqfLSize
function LSize:new(winid)
    local o = setmetatable({}, self)
    o.winid = winid
    o.foldenable = vim.wo[winid].foldenable
    o.foldClosePairs = {}
    o.heights = setmetatable({}, {
        __index = function(t, lnum)
            local height = api.nvim_win_text_height(winid, {start_row = lnum - 1, end_row = lnum - 1})
            rawset(t, lnum, height)
            return height
        end
    })
    return o
end

---@param lnum number
---@return number
function LSize:size(lnum)
    return self:nofillSize(lnum) + self:fillSize(lnum)
end

---@param lnum number
---@param winheight? boolean Limit text height to the current window height (default true).
---@return number
function LSize:nofillSize(lnum, winheight)
    local height = self.heights[lnum]
    local text = height.all - height.fill
    -- Cache uncapped heights: magic-window temporarily resizes windows while measuring.
    return winheight == false and text or math.min(text, api.nvim_win_get_height(self.winid))
end

---@param lnum number
---@return number
function LSize:fillSize(lnum)
    return self.heights[lnum].fill
end

---@param lnum number
---@param col number One-based byte column.
---@return number
function LSize:posSize(lnum, col)
    local vcol = math.max(1, fn.virtcol({lnum, col}, false, self.winid))
    return api.nvim_win_text_height(self.winid, {
        start_row = lnum - 1, end_row = lnum - 1, end_vcol = vcol
    }).all
end

---@param lnum number
---@return number[]
function LSize:foldPair(lnum)
    if not self.foldenable then
        return {-1, -1}
    end
    local pair = self.foldClosePairs[lnum]
    if not pair then
        pair = utils.winCall(self.winid, function()
            return {fn.foldclosed(lnum), fn.foldclosedend(lnum)}
        end)
        self.foldClosePairs[lnum] = pair
    end
    return pair
end

---@param lnum number
---@return number
function LSize:foldclosed(lnum)
    return self:foldPair(lnum)[1]
end

---@param lnum number
---@return number
function LSize:foldclosedEnd(lnum)
    return self:foldPair(lnum)[2]
end

return LSize
