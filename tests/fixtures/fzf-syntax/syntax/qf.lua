-- The dependency's runtime directory has no syntax file of its own.
require('bqf_test_syntax_dependency')
vim.cmd('syntax match BqfFzfFixtureTarget /stream_target/')
vim.cmd('syntax match Bqf_Fzf_Fixture123 /color_marker/')
vim.b.current_syntax = 'bqf_fzf_fixture'
