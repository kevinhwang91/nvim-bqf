local api = vim.api
local fn = vim.fn

local utils = require('bqf.utils')

---@alias BqfQfItem vim.fn.getqflist.ret.item
---@alias BqfQfDict vim.fn.getqflist.ret

---@class BqfQfList
---@field private itemsCache BqfQfItemCache
---@field private pool table<string, BqfQfList>
---@field id number
---@field filewinid number
---@field type string
---@field getqflist fun(what?: table): BqfQfDict
---@field setqflist fun(list:BqfQfItem[], action?: string, what?: table): number
---@field winView? table
---@field private _changedtick number
---@field private _sign QfWinSign
---@field private _context table
local QfList = {
    ---@class BqfQfItemCache
    ---@field id number
    ---@field items BqfQfItem[]
    itemsCache = {id = 0, items = {}}
}

QfList.pool = setmetatable({}, {
    __index = function(tbl, id0)
        rawset(tbl, id0, QfList:new(id0))
        return tbl[id0]
    end
})

local function splitId(id0)
    local id, filewinid = unpack(vim.split(id0, ':'))
    return tonumber(id), tonumber(filewinid)
end

local function buildId(qid, filewinid)
    return ('%d:%d'):format(qid, filewinid or 0)
end

---
---@param filewinid number
---@return fun(param:table):BqfQfDict
local function getQfList(filewinid)
    return function(what)
        local list = filewinid > 0 and fn.getloclist(filewinid, what) or fn.getqflist(what)
        -- Keep the native callable, including partial arguments and dictionary
        -- identity, alive for as long as the returned Lua callback is retained.
        local qftf = list.quickfixtextfunc
        if type(qftf) == 'userdata' and qftf == vim.NIL then
            local id = fn['bqf#qftf#capture'](filewinid,
                {quickfixtextfunc = 0, id = what.id or list.id or 0, nr = what.nr})
            local reference = newproxy(true)
            local mt = getmetatable(reference)
            mt.__call = function(_, ...)
                return fn['bqf#qftf#call'](id, {...})
            end
            mt.__gc = vim.schedule_wrap(function() fn['bqf#qftf#release'](id) end)
            list.quickfixtextfunc = function(...) return reference(...) end
        end
        return list
    end
end

local function setQfList(filewinid)
    return filewinid > 0 and function(...)
        return fn.setloclist(filewinid, ...)
    end or fn.setqflist
end

---
---@param id0 string
---@return BqfQfList
function QfList:new(id0)
    local obj = {}
    setmetatable(obj, self)
    self.__index = self
    local id, filewinid = splitId(id0)
    obj.id = id
    obj.filewinid = filewinid
    obj.type = filewinid == 0 and 'qf' or 'loc'
    obj.getqflist = getQfList(filewinid)
    obj.setqflist = setQfList(filewinid)
    obj._changedtick = 0
    return obj
end

---
---@param what table
---@return boolean
function QfList:newQfList(what)
    return self.setqflist({}, ' ', what) ~= -1
end

---
---@param what table
---@return boolean
function QfList:setQfList(what)
    return self.setqflist({}, 'r', what) ~= -1
end

---
---@param what table
---@return BqfQfDict
function QfList:getQfList(what)
    return self.getqflist(what)
end

function QfList:itemsCached()
    self:changedtick()
    return self.itemsCache.id == self.id
end

---
---@return number
function QfList:changedtick()
    local changedtick = self.getqflist({id = self.id, changedtick = 0}).changedtick
    if changedtick ~= self._changedtick then
        self._context = nil
        self._sign = nil
        self.itemsCache = {id = 0, items = {}}
        self._changedtick = changedtick
    end
    return changedtick
end

---
---@return table
function QfList:context()
    local ctx
    self:changedtick()
    if not self._context then
        local qdict = self.getqflist({id = self.id, context = 0})
        local c = qdict.context
        self._context = type(c) == 'table' and c or {}
    end
    ctx = self._context
    return ctx
end

---
---@return QfWinSign
function QfList:sign()
    local sg
    self:changedtick()
    if not self._sign then
        self._sign = require('bqf.qfwin.sign'):new()
    end
    sg = self._sign
    return sg
end

---
---@return BqfQfItem[]
function QfList:items()
    self:changedtick()
    local c = self.itemsCache
    if c.id ~= self.id then
        local qdict = self.getqflist({id = self.id, items = 0})
        c = {id = self.id, items = qdict.items}
        self.itemsCache = c
    end
    return c.items
end

---
---@param idx number
---@return BqfQfItem
function QfList:item(idx)
    self:changedtick()

    local e
    local c = self.itemsCache
    if c.id == self.id then
        e = c.items[idx]
    else
        ---@type BqfQfItem[]
        local items = self.getqflist({id = self.id, idx = idx, items = 0}).items
        if #items == 1 then
            e = items[1]
        end
    end
    return e
end

function QfList:changeIdx(idx)
    -- Observe external edits before acknowledging our own index-only update.
    self:changedtick()
    local oldIdx = self:getQfList({id = self.id, idx = 0}).idx
    if idx ~= oldIdx and self:setQfList({id = self.id, idx = idx}) then
        self._changedtick = self.getqflist({id = self.id, changedtick = 0}).changedtick
    end
end

---
---@return table
function QfList:getWinView()
    return self.winView
end

---
---@param winView table
function QfList:setWinView(winView)
    self.winView = winView
end

local function verify(pool)
    for id0, o in pairs(pool) do
        if o.getqflist({id = o.id}).id ~= o.id then
            pool[id0] = nil
        end
    end
end

---
---@param qwinid? number
---@param id? [number, number]
---@return BqfQfList?
function QfList:get(qwinid, id)
    local qid, filewinid
    if not id then
        qwinid = qwinid or api.nvim_get_current_win()
        local what = {id = 0, filewinid = 0}
        local winfo = utils.getWinInfo(qwinid)
        if winfo.quickfix == 1 then
            local qdict = winfo.loclist == 1 and fn.getloclist(qwinid, what) or fn.getqflist(what)
            qid, filewinid = qdict.id, qdict.filewinid
        else
            return nil
        end
    else
        qid, filewinid = unpack(id)
    end
    verify(self.pool)
    return self.pool[buildId(qid, filewinid or 0)]
end

return QfList
