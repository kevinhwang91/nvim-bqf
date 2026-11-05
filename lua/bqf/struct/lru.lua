---@class BqfLRUNode
---@field prev BqfLRUNode
---@field next BqfLRUNode
---@field id number|string
---@field obj any
local Node = {}
Node.__index = Node

function Node:_new(o)
    local obj = {}
    setmetatable(obj, self)
    obj.prev = o.prev
    obj.next = o.next
    obj.id = o.id
    obj.obj = o.obj
    return obj
end

---@class BqfLRU
---@field size number
---@field limit number
---@field head BqfLRUNode
---@field tail BqfLRUNode
---@field entries table<number|string, BqfLRUNode>
local LRU = {Node = Node}

---@param self BqfLRU
---@param node BqfLRUNode
local function unlink(self, node)
    local prev, next = node.prev, node.next
    if prev then
        prev.next = next
    else
        self.head = next
    end
    if next then
        next.prev = prev
    else
        self.tail = prev
    end
end

---@param self BqfLRU
---@param node BqfLRUNode
local function prepend(self, node)
    node.prev, node.next = nil, self.head
    if self.head then
        self.head.prev = node
    else
        self.tail = node
    end
    self.head = node
end

function LRU:_afterAccess(node)
    if node ~= self.head then
        unlink(self, node)
        prepend(self, node)
    end
end

function LRU:new(limit)
    local obj = {}
    setmetatable(obj, self)
    self.__index = self
    obj.size = 0
    obj.limit = limit or 15
    obj.head = nil
    obj.tail = nil
    obj.entries = {}
    return obj
end

function LRU:first()
    local firstId, firstObj
    if self.head then
        firstId, firstObj = self.head.id, self.head.obj
    end
    return firstId, firstObj
end

function LRU:last()
    local lastId, lastObj
    if self.tail then
        lastId, lastObj = self.tail.id, self.tail.obj
        self:_afterAccess(self.tail)
    end
    return lastId, lastObj
end

function LRU:get(id)
    local obj
    local node = self.entries[id]
    if node then
        obj = node.obj
        self:_afterAccess(node)
    end
    return obj
end

function LRU:_del(id)
    local old
    local node = self.entries[id]
    if node then
        self.entries[id] = nil
        old = node.obj
        unlink(self, node)
        self.size = self.size - 1
    end
    return old
end

function LRU:set(id, obj)
    local old
    local node = self.entries[id]
    if node then
        if obj then
            old = node.obj
            node.obj = obj
            self:_afterAccess(node)
        else
            old = self:_del(id)
        end
    elseif obj then
        local newNode = LRU.Node:_new({prev = nil, next = nil, id = id, obj = obj})
        prepend(self, newNode)
        self.entries[id] = newNode
        self.size = self.size + 1
        if self.size > self.limit then
            self:_del(self.tail.id)
        end
    end
    return old
end

function LRU:pairs(reverse)
    local node = reverse and self.tail or self.head
    return function()
        local id, obj
        if node then
            id, obj = node.id, node.obj
            if reverse then
                node = node.prev
            else
                node = node.next
            end
        end
        return id, obj
    end
end

return LRU
