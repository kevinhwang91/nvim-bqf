local api = vim.api
local fn = vim.fn
local group = 'BqfSignGroup'
local name = 'BqfSign'
local namespace = api.nvim_create_namespace(group)

---@class QfWinSign
---@field items table<number, number>
local Sign = {}

---
---@return QfWinSign
function Sign:new()
    local obj = {}
    setmetatable(obj, self)
    self.__index = self
    obj.items = {}
    return obj
end

---
---@param lnum number|table<number, number>
---@param bufnr? number
function Sign:place(lnum, bufnr)
    bufnr = bufnr or api.nvim_get_current_buf()
    if type(lnum) == 'table' then
        for _, l in ipairs(lnum) do
            self:place(l, bufnr)
        end
    else
        -- Named signs are native extmarks whose decorations follow sign_define(),
        -- including redefinitions of signs that are already placed.
        self.items[lnum] = fn.sign_place(self.items[lnum] or 0, group, name, bufnr,
            {lnum = lnum, priority = 20})
    end
end

---
---@param lnum number|table<number, number>
---@param bufnr? number
function Sign:unplace(lnum, bufnr)
    bufnr = bufnr or api.nvim_get_current_buf()
    if type(lnum) == 'table' then
        for _, l in ipairs(lnum) do
            self:unplace(l, bufnr)
        end
    else
        local id = self.items[lnum]
        if id then
            api.nvim_buf_del_extmark(bufnr, namespace, id)
            self.items[lnum] = nil
        end
    end
end

function Sign:list()
    return self.items
end

---
---@param lnum number|number[]
---@param bufnr? number
function Sign:toggle(lnum, bufnr)
    bufnr = bufnr or api.nvim_get_current_buf()
    if type(lnum) == 'table' then
        local placeLnumList, uplaceLnumList = {}, {}
        for _, l in pairs(lnum) do
            if self.items[l] then
                table.insert(uplaceLnumList, l)
            else
                table.insert(placeLnumList, l)
            end
        end
        self:place(placeLnumList, bufnr)
        self:unplace(uplaceLnumList, bufnr)
    else
        if self.items[lnum] then
            self:unplace(lnum, bufnr)
        else
            self:place(lnum, bufnr)
        end
    end
end

---
---@param bufnr? number
function Sign:reset(bufnr)
    bufnr = bufnr or api.nvim_get_current_buf()
    local signs = self.items
    self:clear(bufnr)
    for lnum in pairs(signs) do
        self:place(lnum, bufnr)
    end
end

---
---@param bufnr? number
function Sign:clear(bufnr)
    self.items = {}
    bufnr = bufnr or api.nvim_get_current_buf()
    api.nvim_buf_clear_namespace(bufnr, namespace, 0, -1)
end

api.nvim_set_hl(0, 'BqfSign', {default = true, ctermfg = 14, fg = 'Cyan'})
if #fn.sign_getdefined(name) == 0 then
    fn.sign_define(name, {text = ' ^', texthl = 'BqfSign'})
end

return Sign
