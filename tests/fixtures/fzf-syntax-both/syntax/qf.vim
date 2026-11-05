if exists('b:current_syntax')
    finish
endif
syntax clear
syntax match BqfFzfVimMarker /vim_marker/
let b:bqf_fzf_vim_loaded = 1
let b:current_syntax = 'bqf_fzf_both'
