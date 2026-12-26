vim9script

syntax enable

def TestSyntaxDiff()
    enew
    setlocal filetype=gitu-diff
    runtime syntax/gitu-diff.vim
    assert_equal('gitu-diff', &filetype)
    assert_equal('gitu-diff', b:current_syntax)
    assert_true(hlID('GitUDiffAdded') > 0)
    assert_true(hlID('GitUDiffRemoved') > 0)
    bwipeout!
enddef

def AssertTokenSyn(lnum: number, line: string, token: string, expected: string)
    var col = stridx(line, token) + 1
    assert_true(col > 0, 'Token not found: ' .. token)
    assert_equal(expected, synIDattr(synID(lnum, col, 1), 'name'), printf('line %d token %s', lnum, token))
enddef

def TestSyntaxLog()
    enew
    setlocal buftype=nofile bufhidden=wipe noswapfile
    setlocal filetype=gitu-log
    runtime syntax/gitu-log.vim
    assert_equal('gitu-log', &filetype)
    assert_equal('gitu-log', b:current_syntax)
    assert_true(hlID('GitULogGraph') > 0)
    assert_true(hlID('GitULogHash') > 0)
    assert_true(hlID('GitULogRefOrigin') > 0)
    assert_true(hlID('GitULogPrefixFeat') > 0)

    var lines = [
        '* bc1975b (HEAD -> main, origin/main, origin/HEAD) feat(blame): scroll detail <Alice> (2026-12-06 07:54)',
        '| * a1b2c3d fix(status): handle (edge) case <Bob> (2026-12-05 12:34)',
        '* 1234567 docs: update README <Carol> (2026-12-04 22:54)',
        '* 2345678 refactor(github): extract helper <Carol> (2026-12-04 22:54)',
        '* 3456789 perf(commit,status)!: speed up <Carol> (2026-12-04 22:54)',
        '* 4567890 test(blame): add test <Carol> (2026-12-04 22:54)',
        '* 5678901 chore: bump deps <Carol> (2026-12-04 22:54)',
        '* 6789012 wip(ui): draft change <Carol> (2026-12-04 22:54)',
        '* [stash@{0}] abc1234 WIP on main <Carol> (2026-12-04 22:54)',
    ]
    setline(1, lines)
    redraw!

    AssertTokenSyn(1, lines[0], '*', 'GitULogGraph')
    AssertTokenSyn(1, lines[0], 'bc1975b', 'GitULogHash')
    AssertTokenSyn(1, lines[0], 'main', 'GitULogRefs')
    AssertTokenSyn(1, lines[0], 'origin/main', 'GitULogRefOrigin')
    AssertTokenSyn(1, lines[0], 'origin/HEAD', 'GitULogRefOrigin')
    AssertTokenSyn(1, lines[0], 'feat(blame):', 'GitULogPrefixFeat')
    assert_equal('GitULogPrefixFeat', synIDattr(synID(1, stridx(lines[0], '(blame)') + 1, 1), 'name'))
    assert_equal('GitULogPrefixFeat', synIDattr(synID(1, stridx(lines[0], '):') + 2, 1), 'name'))
    AssertTokenSyn(1, lines[0], '<Alice>', 'GitULogAuthor')
    AssertTokenSyn(1, lines[0], '(2026-12-06 07:54)', 'GitULogDate')

    AssertTokenSyn(2, lines[1], 'a1b2c3d', 'GitULogHash')
    AssertTokenSyn(2, lines[1], 'fix(status):', 'GitULogPrefixFix')
    AssertTokenSyn(2, lines[1], '(edge)', '')

    AssertTokenSyn(3, lines[2], 'docs:', 'GitULogPrefixDocs')
    AssertTokenSyn(4, lines[3], 'refactor(github):', 'GitULogPrefixRefactor')
    AssertTokenSyn(5, lines[4], 'perf(commit,status)!:', 'GitULogPrefixPerf')
    AssertTokenSyn(6, lines[5], 'test(blame):', 'GitULogPrefixTest')
    AssertTokenSyn(7, lines[6], 'chore:', 'GitULogPrefixChore')
    AssertTokenSyn(8, lines[7], 'wip(ui):', 'GitULogPrefix')
    AssertTokenSyn(9, lines[8], 'stash@{0}', 'GitULogStash')
    AssertTokenSyn(9, lines[8], 'abc1234', 'GitULogHash')

    bwipeout!
enddef

def TestSyntaxCommit()
    enew
    setlocal filetype=gitu-commit
    runtime syntax/gitu-commit.vim
    assert_equal('gitu-commit', &filetype)
    assert_equal('gitu-commit', b:current_syntax)
    assert_true(hlID('GitUCommitHeader') > 0)
    assert_true(hlID('GitUCommitStatusAdded') > 0)
    bwipeout!
enddef

def TestSyntaxShow()
    enew
    setlocal filetype=gitu-show
    runtime syntax/gitu-show.vim
    assert_equal('gitu-show', &filetype)
    assert_equal('gitu-show', b:current_syntax)
    assert_true(hlID('GitUCommitHeader') > 0)
    assert_true(hlID('GitUCommitStatusAdded') > 0)
    bwipeout!
enddef

def TestSyntaxStatus()
    enew
    setlocal filetype=gitu-status
    runtime syntax/gitu-status.vim
    assert_equal('gitu-status', &filetype)
    assert_equal('gitu-status', b:current_syntax)
    assert_true(hlID('GitUStatusHeaderStaged') > 0)
    assert_true(hlID('GitUStatusSymbolAdded') > 0)
    bwipeout!
enddef

def TestSyntaxBlame()
    enew
    setlocal filetype=gitu-blame
    runtime syntax/gitu-blame.vim
    assert_equal('gitu-blame', &filetype)
    assert_equal('gitu-blame', b:current_syntax)
    assert_true(hlID('GitUBlameHash') > 0)
    assert_true(hlID('GitUBlameAuthor') > 0)
    assert_true(hlID('GitUBlameDate') > 0)
    bwipeout!
enddef

def TestSyntaxGh()
    enew
    setlocal filetype=gitu-gh-list
    runtime syntax/gitu-gh-list.vim
    assert_equal('gitu-gh-list', &filetype)
    assert_equal('gitu-gh-list', b:current_syntax)
    assert_true(hlID('GitUGhNumber') > 0)
    assert_true(hlID('GitUGhStateOpen') > 0)
    bwipeout!

    enew
    setlocal filetype=gitu-gh-detail
    runtime syntax/gitu-gh-detail.vim
    assert_equal('gitu-gh-detail', &filetype)
    assert_equal('gitu-gh-detail', b:current_syntax)
    assert_true(hlID('GitUGhHeader') > 0)
    assert_true(hlID('GitUGhDivider') > 0)
    bwipeout!
enddef

def RunAll()
    TestSyntaxDiff()
    TestSyntaxLog()
    TestSyntaxCommit()
    TestSyntaxShow()
    TestSyntaxStatus()
    TestSyntaxBlame()
    TestSyntaxGh()

    var errors = v:errors
    if len(errors) > 0
        for err in errors
            echomsg err
        endfor
        cquit!
    else
        qall!
    endif
enddef

RunAll()
