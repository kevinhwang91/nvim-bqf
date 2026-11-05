local root = vim.fn.getcwd()
local runtime = {root, vim.env.VIMRUNTIME, root .. '/after'}
-- Official archives keep bundled parsers in lib/nvim, outside VIMRUNTIME.
local parserRuntime = vim.fn.fnamemodify(vim.v.progpath, ':h:h') .. '/lib/nvim'
if vim.fn.isdirectory(parserRuntime) == 1 then
    table.insert(runtime, parserRuntime)
end
vim.opt.runtimepath = runtime
vim.o.packpath = vim.env.VIMRUNTIME
vim.o.swapfile = false
vim.o.lines = 50
vim.o.columns = 120
vim.o.mouse = ''
vim.o.termguicolors = true
vim.o.splitkeep = 'cursor'
vim.cmd('filetype plugin on')
vim.cmd('syntax enable')
