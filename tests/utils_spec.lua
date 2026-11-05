local expandTab = require('bqf.utils').expandTab

T.test('Tab expansion preserves padding for empty, adjacent and Unicode segments', function()
    for _, case in ipairs({
        {'', ''},
        {'plain text', 'plain text'},
        {'\t', '    '},
        {'\t\t', '        '},
        {'a\tb', 'a   b'},
        {'ab\tcd\te', 'ab  cd  e'},
        {'abcdef\tghi', 'abcdef  ghi'},
        {'你\t好', '你  好'},
        {'é\tv', 'é   v'},
        {'😀\t😀', '😀  😀'},
    }) do
        T.eq(case[2], expandTab(case[1], 4))
    end
    T.eq('a b', expandTab('a\tb', 2))
    T.eq('a       b', expandTab('a\tb', 8))
end)

T.test('Tab expansion keeps the prefix and uses byte-based start boundaries', function()
    T.eq('ab    cd  e', expandTab('ab\tcd\te', 4, 3))
    T.eq('ab\tcd  e', expandTab('ab\tcd\te', 4, 4))
    T.eq('你    好', expandTab('你\t好', 4, 4))
    T.eq('\tfoo', expandTab('\tfoo', 4, 2))
    T.eq('plain text', expandTab('plain text', 4, 3))
    T.eq('end\t', expandTab('end\t', 4, 20))
end)

T.test('Tab expansion retains every segment of long tab-heavy lines', function()
    T.eq(('a   '):rep(4096) .. 'end', expandTab(('a\t'):rep(4096) .. 'end', 4))
end)
