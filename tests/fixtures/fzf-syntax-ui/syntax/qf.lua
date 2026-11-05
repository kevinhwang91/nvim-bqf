assert(#vim.api.nvim_list_uis() > 0, 'fixture requires an attached UI')
vim.cmd('syntax match BqfFzfFixtureTarget /stream_target/')
vim.b.current_syntax = 'bqf_fzf_ui_fixture'
