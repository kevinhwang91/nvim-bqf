" Vimscript Funcrefs cannot cross the Lua API without losing partial/dict state.
let s:callbacks = {}
let s:next_id = 0

function! bqf#qftf#capture(filewinid, what) abort
    let list = a:filewinid > 0 ? getloclist(a:filewinid, a:what) : getqflist(a:what)
    let s:next_id += 1
    let s:callbacks[s:next_id] = list.quickfixtextfunc
    return s:next_id
endfunction

function! bqf#qftf#call(id, args) abort
    return call(s:callbacks[a:id], a:args)
endfunction

function! bqf#qftf#release(id) abort
    unlet! s:callbacks[a:id]
endfunction
