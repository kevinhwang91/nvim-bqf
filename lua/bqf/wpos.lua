---@class BqfWinPos
local M = {}
local fn = vim.fn

local POS = {
    UNKNOWN = 0,
    ABOVE = 1,
    BELOW = 2,
    TOP = 3,
    BOTTOM = 4,
    LEFT = 5,
    RIGHT = 6,
    LEFT_FAR = 7,
    RIGHT_FAR = 8
}

M.POS = POS

---
---@param winlayout table
---@param parent? table
---@param winid number
---@param level? number
---@param index? number
local function nodeInfo(winlayout, parent, winid, level, index)
    level = level or 0
    index = index or 1
    local indicator = winlayout[1]
    if indicator == 'leaf' then
        if winlayout[2] == winid then
            return parent, level, index
        end
    else
        for i = 1, #winlayout[2] do
            local p, d, idx = nodeInfo(winlayout[2][i], winlayout, winid, level + 1, i)
            if p then
                return p, d, idx
            end
        end
    end
end

local function adjacentWins(winlayout, isBottom, wins)
    wins = wins or {}
    local ind, tbl = winlayout[1], winlayout[2]
    if ind == 'leaf' then
        wins[#wins + 1] = tbl
    elseif ind == 'col' then
        adjacentWins(tbl[isBottom and #tbl or 1], isBottom, wins)
    else
        for i = 1, #tbl do
            adjacentWins(tbl[i], isBottom, wins)
        end
    end
    return wins
end

---@param layout table
---@param winid number
---@param owinid number
---@return number, number
local function getPos(layout, winid, owinid)
    local nested = layout[2]
    local relPos, absPos = POS.UNKNOWN, POS.UNKNOWN
    if type(nested) ~= 'table' or #nested < 2 then
        return relPos, absPos
    end
    local parentLayout, childLevel, childIndex = nodeInfo(layout, nil, winid)

    -- winid doesn't exist in current tabpage
    if not parentLayout or type(parentLayout) ~= 'table' then
        return relPos, absPos
    end
    local parentIndicator, childLayout = unpack(parentLayout)
    if childLevel == 1 then
        if childIndex == 1 then
            if parentIndicator == 'col' then
                absPos = POS.TOP
            else
                absPos = POS.LEFT_FAR
            end
        elseif childIndex == #nested then
            if parentIndicator == 'col' then
                absPos = POS.BOTTOM
            else
                absPos = POS.RIGHT_FAR
            end
        end
    end
    local after, before = childLayout[childIndex + 1], childLayout[childIndex - 1]
    local offset
    if after and after[1] == 'leaf' and after[2] == owinid then
        offset = 1
    elseif before and before[1] == 'leaf' and before[2] == owinid then
        offset = -1
    end
    if offset then
        if parentIndicator == 'col' then
            relPos = offset == 1 and POS.ABOVE or POS.BELOW
        elseif parentIndicator == 'row' then
            relPos = offset == 1 and POS.LEFT or POS.RIGHT
        end
    end
    return relPos, absPos
end

---@return number[]
function M.findBottomWins()
    return adjacentWins(fn.winlayout(), true)
end

---@param winid number
---@param owinid number
---@return number[]
function M.getPos(winid, owinid)
    return {getPos(fn.winlayout(), winid, owinid)}
end

---@param winid number
---@param owinid number
---@return number[]
function M.findAdjacentWins(winid, owinid)
    local layout = fn.winlayout()
    local relPos, absPos = getPos(layout, winid, owinid)
    if relPos == POS.ABOVE or relPos == POS.BELOW then
        return {owinid}
    elseif absPos == POS.TOP or absPos == POS.BOTTOM then
        local nested = layout[2]
        local bottom = absPos == POS.BOTTOM
        return adjacentWins(nested[bottom and #nested - 1 or 2], bottom)
    end
    return {}
end

return M
