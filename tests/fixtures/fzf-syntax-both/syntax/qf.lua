assert(vim.b.bqf_fzf_vim_loaded == 1, 'Vim syntax must load before its Lua extension')
vim.cmd('syntax match BqfFzfLuaMarker /lua_marker/')
