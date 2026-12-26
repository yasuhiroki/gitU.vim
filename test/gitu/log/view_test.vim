vim9script

import autoload 'gitu/log/action.vim' as action
import autoload 'gitu/log/view.vim' as log
import autoload 'gitu/show/view.vim' as show

def TestCommitPanelHeight()
    &lines = 50
    unlet! g:gitu_commit_height

    log.Open()
    var tab_nr: number = tabpagenr()
    var commit_winid: number = -1
    for winnr in range(1, tabpagewinnr(tab_nr, '$'))
        var wid: number = win_getid(winnr, tab_nr)
        if getwinvar(wid, '&filetype') == 'gitu-commit'
            commit_winid = wid
            break
        endif
    endfor
    assert_true(commit_winid > 0)
    assert_equal(15, winheight(commit_winid))
    log.Close()

    g:gitu_commit_height = 20
    log.Open()
    tab_nr = tabpagenr()
    commit_winid = -1
    for winnr in range(1, tabpagewinnr(tab_nr, '$'))
        var wid: number = win_getid(winnr, tab_nr)
        if getwinvar(wid, '&filetype') == 'gitu-commit'
            commit_winid = wid
            break
        endif
    endfor
    assert_true(commit_winid > 0)
    assert_equal(20, winheight(commit_winid))
    log.Close()
    unlet! g:gitu_commit_height
enddef

def TestYankCommitHash()
    setreg('"', 'initial')
    var res = log.YankCommitHash('* 0d3ed9f docs: update README')
    assert_equal('0d3ed9f', res)
    assert_equal('0d3ed9f', getreg('"'))

    setreg('"', 'preserved')
    var empty_res = log.YankCommitHash('| /')
    assert_equal('', empty_res)
    assert_equal('preserved', getreg('"'))

    var orig_cb = &clipboard
    &clipboard = 'unnamed,unnamedplus'
    log.YankCommitHash('* a1b2c3d feat: something')
    assert_equal('a1b2c3d', getreg('"'))
    assert_equal('a1b2c3d', getreg('*'))
    assert_equal('a1b2c3d', getreg('+'))
    &clipboard = orig_cb

    enew
    setline(1, '* 9876543 fix: bug')
    assert_equal('9876543', log.YankCommitHash())
    assert_equal('9876543', getreg('"'))
    bwipeout!
enddef

def WaitFor(Condition: func(): bool, timeout: number = 3000): bool
    var start = reltime()
    while !Condition()
        if reltimefloat(reltime(start)) * 1000.0 > timeout
            return false
        endif
        sleep 20m
    endwhile
    return true
enddef

def TestLogStreamingLoad()
    var temp_dir = fnamemodify('./tmp/test_log_stream_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.name "Test"')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.email "test@example.com"')

    writefile(['first'], temp_dir .. '/file.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' add file.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "commit 1"')

    writefile(['first', 'second'], temp_dir .. '/file.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' add file.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "commit 2"')

    try
        execute 'edit ' .. fnameescape(temp_dir .. '/file.txt')
        log.Open()

        var state = log.GetState()
        assert_false(empty(state))

        var ok = WaitFor((): bool => len(filter(getbufline(state.log_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'commit 2') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for streaming log load of commit 2')

        ok = WaitFor((): bool => len(filter(getbufline(state.commit_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'commit 2') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for commit 2 detail')

        ok = WaitFor((): bool => len(filter(getbufline(state.diff_bufnr, 1, '$'), (_, l: string): bool => stridx(l, '+second') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for diff of commit 2')

        log.Close()
    finally
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def TestLogUnstagedStagedStash()
    var temp_dir = fnamemodify('./tmp/test_log_special_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.name "Test"')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.email "test@example.com"')

    writefile(['base content'], temp_dir .. '/file1.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' add file1.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "commit 1"')

    # Stash
    writefile(['stash content'], temp_dir .. '/stash.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' add stash.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' stash push -m "my test stash"')

    # Staged change
    writefile(['staged content'], temp_dir .. '/staged.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' add staged.txt')

    # Unstaged change
    writefile(['base content', 'unstaged edit'], temp_dir .. '/file1.txt')

    try
        execute 'edit ' .. fnameescape(temp_dir .. '/file1.txt')
        log.Open()

        var state = log.GetState()
        assert_false(empty(state))

        var ok = WaitFor((): bool => len(filter(getbufline(state.log_bufnr, 1, '$'), (_, l: string): bool => stridx(l, '[Unstaged changes]') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for [Unstaged changes]')

        ok = WaitFor((): bool => len(filter(getbufline(state.log_bufnr, 1, '$'), (_, l: string): bool => stridx(l, '[Staged changes]') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for [Staged changes]')

        ok = WaitFor((): bool => len(filter(getbufline(state.log_bufnr, 1, '$'), (_, l: string): bool => stridx(l, '[stash@{0}]') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for [stash@{0}]')

        ok = WaitFor((): bool => len(filter(getbufline(state.log_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'commit 1') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for commit 1')

        ok = WaitFor((): bool => len(filter(getbufline(state.commit_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'Unstaged changes') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for unstaged detail')

        ok = WaitFor((): bool => len(filter(getbufline(state.diff_bufnr, 1, '$'), (_, l: string): bool => stridx(l, '+unstaged edit') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for unstaged diff')

        win_execute(state.log_winid, 'normal! 2G0')
        win_execute(state.log_winid, 'call gitu#log#view#OnLogCursorMoved(v:true)')

        ok = WaitFor((): bool => len(filter(getbufline(state.commit_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'Staged changes') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for staged detail')

        ok = WaitFor((): bool => len(filter(getbufline(state.diff_bufnr, 1, '$'), (_, l: string): bool => stridx(l, '+staged content') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for staged diff')

        win_execute(state.log_winid, 'normal! 3G0')
        win_execute(state.log_winid, 'call gitu#log#view#OnLogCursorMoved(v:true)')

        ok = WaitFor((): bool => len(filter(getbufline(state.commit_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'Stash: stash@{0}') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for stash detail')

        ok = WaitFor((): bool => len(filter(getbufline(state.diff_bufnr, 1, '$'), (_, l: string): bool => stridx(l, '+stash content') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for stash diff')

        var stash_line = getbufline(state.log_bufnr, 3)[0]
        var yanked = log.YankCommitHash(stash_line)
        assert_true(len(yanked) >= 7, 'Expected stash hash to be yanked, got: ' .. yanked)

        win_execute(state.log_winid, 'normal! 4G0')
        win_execute(state.log_winid, 'call gitu#log#view#OnLogCursorMoved(v:true)')

        ok = WaitFor((): bool => len(filter(getbufline(state.commit_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'commit 1') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for commit 1 detail')

        ok = WaitFor((): bool => len(filter(getbufline(state.diff_bufnr, 1, '$'), (_, l: string): bool => stridx(l, '+base content') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for commit 1 diff')

        log.Close()
    finally
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def TestRebaseInteractiveNoCommit()
    log.Open()
    setbufvar(bufnr('%'), '&modifiable', 1)
    setline('.', '* [Unstaged changes]')
    setbufvar(bufnr('%'), '&modifiable', 0)
    log.RebaseInteractive()
    log.Close()
enddef

def TestMoveDiffView()
    log.Open()
    var state = log.GetState()
    assert_true(state.diff_winid > 0)
    setbufvar(state.diff_bufnr, '&modifiable', 1)
    setbufline(state.diff_bufnr, 1, range(1, 20))
    setbufvar(state.diff_bufnr, '&modifiable', 0)

    assert_equal(1, getwininfo(state.diff_winid)[0].topline)

    log.MoveDiffView(1, 5)
    assert_equal(6, getwininfo(state.diff_winid)[0].topline)

    log.MoveDiffView(-1, 3)
    assert_equal(3, getwininfo(state.diff_winid)[0].topline)
    assert_equal(6, getcurpos(state.diff_winid)[1])

    log.Close()
enddef

def TestLogNotGitRepo()
    var temp_dir = printf('/tmp/test_log_nongit_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')
    var orig_cwd = getcwd()

    try
        enew!
        execute 'cd ' .. fnameescape(temp_dir)
        var tabs_before = tabpagenr('$')
        var orig_bufnr = bufnr('%')

        messages clear
        log.Open()

        assert_equal(tabs_before, tabpagenr('$'), 'Should not open tab outside git repository')
        assert_equal(orig_bufnr, bufnr('%'), 'Should stay in original buffer outside git repository')
        assert_true(empty(log.GetState()), 'Should not register log view outside git repository')
        assert_match('git\|repository', execute('messages'))
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestDropStash()
    var temp_dir = printf('/tmp/test_log_drop_stash_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    systemlist(['git', '-C', temp_dir, 'init', '-b', 'main'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    writefile(['base'], temp_dir .. '/file1.txt')
    systemlist(['git', '-C', temp_dir, 'add', 'file1.txt'])
    systemlist(['git', '-C', temp_dir, 'commit', '-m', 'commit 1'])

    writefile(['base', 's1'], temp_dir .. '/file1.txt')
    systemlist(['git', '-C', temp_dir, 'stash', 'push', '-m', 'stash 1'])

    writefile(['base', 's2'], temp_dir .. '/file1.txt')
    systemlist(['git', '-C', temp_dir, 'stash', 'push', '-m', 'stash 2'])

    try
        execute 'edit ' .. fnameescape(temp_dir .. '/file1.txt')
        log.Open()

        var state = log.GetState()
        assert_false(empty(state))

        var ok = WaitFor((): bool => {
            var lines = getbufline(state.log_bufnr, 1, '$')
            return len(filter(copy(lines), (_, l: string): bool => stridx(l, '[stash@{0}]') >= 0)) > 0
                && len(filter(copy(lines), (_, l: string): bool => stridx(l, '[stash@{1}]') >= 0)) > 0
                && len(filter(copy(lines), (_, l: string): bool => stridx(l, 'commit 1') >= 0)) > 0
        }, 3000)
        assert_true(ok, 'Timed out waiting for stashes and commit 1')

        var confirm_calls: list<dict<string>> = []
        var ConfirmAllow = (ref: string, prompt: string): bool => {
            add(confirm_calls, { ref: ref, prompt: prompt })
            return true
        }
        var ConfirmCancel = (ref: string, prompt: string): bool => {
            add(confirm_calls, { ref: ref, prompt: prompt })
            return false
        }

        win_execute(state.log_winid, 'normal! 3G0')
        log.DropStash(ConfirmAllow)
        assert_equal(0, len(confirm_calls), 'Should not prompt when cursor is not on a stash line')
        assert_equal(2, len(systemlist(['git', '-C', temp_dir, 'stash', 'list'])))

        win_execute(state.log_winid, 'normal! 1G0')
        log.DropStash(ConfirmCancel)
        assert_equal(1, len(confirm_calls))
        assert_equal('stash@{0}', confirm_calls[0].ref)
        assert_match('stash@{0}', confirm_calls[0].prompt)
        assert_match('stash 2', confirm_calls[0].prompt)
        assert_equal(2, len(systemlist(['git', '-C', temp_dir, 'stash', 'list'])))

        confirm_calls = []
        log.DropStash(ConfirmAllow)
        assert_equal(1, len(confirm_calls))
        assert_equal('stash@{0}', confirm_calls[0].ref)

        ok = WaitFor((): bool => len(systemlist(['git', '-C', temp_dir, 'stash', 'list'])) == 1, 3000)
        assert_true(ok, 'Timed out waiting for git stash drop of stash@{0}')

        ok = WaitFor((): bool => {
            var lines = getbufline(state.log_bufnr, 1, '$')
            return len(filter(copy(lines), (_, l: string): bool => stridx(l, 'stash 2') >= 0)) == 0
                && len(filter(copy(lines), (_, l: string): bool => stridx(l, '[stash@{0}]') >= 0 && stridx(l, 'stash 1') >= 0)) > 0
        }, 3000)
        assert_true(ok, 'Timed out waiting for log buffer refresh after dropping stash@{0}')

        confirm_calls = []
        assert_equal(1, line('.', state.log_winid))
        log.DropStash(ConfirmAllow)
        assert_equal(1, len(confirm_calls))
        assert_equal('stash@{0}', confirm_calls[0].ref)

        ok = WaitFor((): bool => empty(systemlist(['git', '-C', temp_dir, 'stash', 'list'])), 3000)
        assert_true(ok, 'Timed out waiting for git stash drop of remaining stash')

        ok = WaitFor((): bool => {
            var lines = getbufline(state.log_bufnr, 1, '$')
            return len(filter(copy(lines), (_, l: string): bool => stridx(l, '[stash@{0}]') >= 0)) == 0
        }, 3000)
        assert_true(ok, 'Timed out waiting for stashes to clear from log buffer')

        ok = WaitFor((): bool => len(filter(getbufline(state.commit_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'commit 1') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for commit detail to refresh to commit 1')

        log.Close()
    finally
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def TestFixup()
    var temp_dir = printf('/tmp/test_log_fixup_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    systemlist(['git', '-C', temp_dir, 'init', '-b', 'main'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    writefile(['first'], temp_dir .. '/file1.txt')
    systemlist(['git', '-C', temp_dir, 'add', 'file1.txt'])
    systemlist(['git', '-C', temp_dir, 'commit', '-m', 'feat: initial commit'])

    writefile(['first', 'staged fix'], temp_dir .. '/file1.txt')
    systemlist(['git', '-C', temp_dir, 'add', 'file1.txt'])

    try
        execute 'edit ' .. fnameescape(temp_dir .. '/file1.txt')
        log.Open()

        var state = log.GetState()
        assert_false(empty(state))

        var ok = WaitFor((): bool => {
            var lines = getbufline(state.log_bufnr, 1, '$')
            return len(filter(copy(lines), (_, l: string): bool => stridx(l, '[Staged changes]') >= 0)) > 0
                && len(filter(copy(lines), (_, l: string): bool => stridx(l, 'feat: initial commit') >= 0)) > 0
        }, 3000)
        assert_true(ok, 'Timed out waiting for staged entry and initial commit')

        win_execute(state.log_winid, 'normal! 1G0')
        action.ClearLastActionResult()
        log.Fixup()
        assert_true(empty(action.last_action_result), 'Should not run fixup when cursor is not on a commit line')

        win_execute(state.log_winid, 'normal! 2G0')
        action.ClearLastActionResult()
        log.Fixup()

        ok = WaitFor((): bool => !empty(action.last_action_result), 3000)
        assert_true(ok, 'Timed out waiting for fixup result')
        assert_equal(0, action.last_action_result.status)
        assert_equal('fixup', action.last_action_result.action)

        var subject = trim(join(systemlist(['git', '-C', temp_dir, 'log', '-n', '1', '--pretty=format:%s']), ''))
        assert_equal('fixup! feat: initial commit', subject)

        ok = WaitFor((): bool => len(filter(getbufline(state.log_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'fixup! feat: initial commit') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for log refresh with fixup commit')

        log.Close()
    finally
        action.ClearLastActionResult()
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def TestReword()
    var temp_dir = printf('/tmp/test_log_reword_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    systemlist(['git', '-C', temp_dir, 'init', '-b', 'main'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    writefile(['first'], temp_dir .. '/file1.txt')
    systemlist(['git', '-C', temp_dir, 'add', 'file1.txt'])
    systemlist(['git', '-C', temp_dir, 'commit', '-m', 'feat: initial commit'])

    writefile(['first', 'staged edit'], temp_dir .. '/file1.txt')
    systemlist(['git', '-C', temp_dir, 'add', 'file1.txt'])

    try
        execute 'edit ' .. fnameescape(temp_dir .. '/file1.txt')
        log.Open()

        var state = log.GetState()
        assert_false(empty(state))

        var ok = WaitFor((): bool => {
            var lines = getbufline(state.log_bufnr, 1, '$')
            return len(filter(copy(lines), (_, l: string): bool => stridx(l, '[Staged changes]') >= 0)) > 0
                && len(filter(copy(lines), (_, l: string): bool => stridx(l, 'feat: initial commit') >= 0)) > 0
        }, 3000)
        assert_true(ok, 'Timed out waiting for staged entry and initial commit')

        win_execute(state.log_winid, 'normal! 1G0')
        action.ClearLastActionResult()
        log.Reword()
        assert_true(empty(action.last_action_result), 'Should not run reword when cursor is not on a commit line')

        win_execute(state.log_winid, 'normal! 2G0')
        action.ClearLastActionResult()
        log.Reword()

        ok = WaitFor((): bool => &filetype == 'gitcommit', 3000)
        assert_true(ok, 'Timed out waiting for reword commit editor tab')
        assert_equal('amend! feat: initial commit', getline(1))
        assert_equal('feat: initial commit', getline(3))

        setline(3, 'feat: renamed commit')
        wq

        ok = WaitFor((): bool => !empty(action.last_action_result), 5000)
        assert_true(ok, 'Timed out waiting for reword result')
        assert_equal(0, action.last_action_result.status)
        assert_equal('reword', action.last_action_result.action)

        var msg = trim(join(systemlist(['git', '-C', temp_dir, 'log', '-n', '1', '--format=%B']), "\n"))
        assert_equal("amend! feat: initial commit\n\nfeat: renamed commit", msg)
        assert_equal(['file1.txt'], systemlist(['git', '-C', temp_dir, 'diff', '--cached', '--name-only']))

        ok = WaitFor((): bool => len(filter(getbufline(state.log_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'amend! feat: initial commit') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for log refresh with amend! commit')

        log.Close()
    finally
        action.ClearLastActionResult()
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def TestLogOpenShowOnEnter()
    var temp_dir = printf('/tmp/test_log_open_show_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    systemlist(['git', '-C', temp_dir, 'init', '-b', 'main'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    writefile(['base'], temp_dir .. '/file1.txt')
    systemlist(['git', '-C', temp_dir, 'add', 'file1.txt'])
    systemlist(['git', '-C', temp_dir, 'commit', '-m', 'commit 1'])

    writefile(['stash data'], temp_dir .. '/stash.txt')
    systemlist(['git', '-C', temp_dir, 'add', 'stash.txt'])
    systemlist(['git', '-C', temp_dir, 'stash', 'push', '-m', 'my stash'])

    writefile(['staged'], temp_dir .. '/staged.txt')
    systemlist(['git', '-C', temp_dir, 'add', 'staged.txt'])
    writefile(['base', 'unstaged'], temp_dir .. '/file1.txt')

    try
        execute 'edit ' .. fnameescape(temp_dir .. '/file1.txt')
        log.Open()
        var log_state = log.GetState()
        var log_tab = tabpagenr()

        var ok = WaitFor((): bool => {
            var lines = getbufline(log_state.log_bufnr, 1, '$')
            return len(filter(copy(lines), (_, l: string): bool => stridx(l, '[Unstaged changes]') >= 0)) > 0
                && len(filter(copy(lines), (_, l: string): bool => stridx(l, '[Staged changes]') >= 0)) > 0
                && len(filter(copy(lines), (_, l: string): bool => stridx(l, '[stash@{0}]') >= 0)) > 0
                && len(filter(copy(lines), (_, l: string): bool => stridx(l, 'commit 1') >= 0)) > 0
        }, 3000)
        assert_true(ok, 'Timed out waiting for log entries')

        # Unstaged line stays in log tab
        win_execute(log_state.log_winid, 'normal! 1G0')
        log.OpenShow()
        assert_equal(log_tab, tabpagenr())
        assert_equal('gitu-log', &filetype)

        # Staged line stays in log tab
        win_execute(log_state.log_winid, 'normal! 2G0')
        log.OpenShow()
        assert_equal(log_tab, tabpagenr())
        assert_equal('gitu-log', &filetype)

        # Stash line opens GitUShow
        win_execute(log_state.log_winid, 'normal! 3G0')
        log.OpenShow()
        assert_equal('gitu-show', &filetype)
        assert_equal('stash@{0}', show.GetState().rev)
        show.Close()

        # Commit line opens GitUShow
        execute 'tabnext ' .. log_tab
        win_execute(log_state.log_winid, 'normal! 4G0')
        log.OpenShow()
        assert_equal('gitu-show', &filetype)
        assert_false(show.GetState().is_stash)
        show.Close()

        execute 'tabnext ' .. log_tab
        log.Close()
    finally
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def RunAll()
    TestCommitPanelHeight()
    TestYankCommitHash()
    TestLogStreamingLoad()
    TestLogUnstagedStagedStash()
    TestRebaseInteractiveNoCommit()
    TestMoveDiffView()
    TestLogNotGitRepo()
    TestDropStash()
    TestFixup()
    TestReword()
    TestLogOpenShowOnEnter()

    var errors = v:errors
    if len(errors) > 0
        for err in errors
            echomsg err
        endfor
        cquit!
    else
        echomsg 'All log view tests passed!'
        qall!
    endif
enddef

RunAll()
