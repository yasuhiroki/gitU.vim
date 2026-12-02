vim9script

filetype plugin on

import autoload 'gitu/status/view.vim' as status
import autoload 'gitu/core/buffer.vim'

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

def TestStatusDiffOnDdAndCursorMove()
    var temp_dir = '/tmp/test_status_diff_' .. localtime()
    mkdir(temp_dir, 'p')

    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.name "Test"')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.email "test@example.com"')

    var file_path = temp_dir .. '/sample.txt'
    var second_path = temp_dir .. '/second.txt'
    writefile(['line 1', 'line 2'], file_path)
    writefile(['second 1', 'second 2'], second_path)
    system('git -C ' .. fnameescape(temp_dir) .. ' add sample.txt second.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "initial"')

    writefile(['line 1 modified', 'line 2', 'line 3'], file_path)
    writefile(['second 1 modified', 'second 2'], second_path)

    var orig_cwd = getcwd()
    try
        execute 'cd ' .. fnameescape(temp_dir)
        status.Open()

        var state = status.GetState()
        # Wait for status lines to load
        var ok = WaitFor((): bool => len(keys(state.line_map)) >= 2, 3000)
        assert_true(ok, 'Timed out waiting for status to load')

        # Diff should NOT be open initially on status.Open()
        assert_false(state.diff_enabled, 'diff_enabled should be false on Open()')
        assert_equal(-1, state.diff_left_winid, 'Diff should not open automatically on status.Open()')
        assert_equal(state.winid, win_getid(), 'Focus should be on status window')

        # Press dd (ToggleOrOpenDiff) to open diff
        status.ToggleOrOpenDiff()
        assert_true(state.diff_enabled, 'diff_enabled should be true after dd')
        assert_true(state.diff_left_winid > 0, 'Left diff window should be open after dd')
        assert_true(state.diff_right_winid > 0, 'Right diff window should be open after dd')
        assert_equal(state.winid, win_getid(), 'Focus should remain on status window')
        assert_true(getwinvar(state.diff_left_winid, '&diff'), 'Left window should be in diff mode')
        assert_true(getwinvar(state.diff_right_winid, '&diff'), 'Right window should be in diff mode')

        # Verify buffer names reflect side-by-side diff for sample.txt
        assert_match('^\[GitU:STAGE\] sample\.txt', bufname(state.diff_left_bufnr))
        assert_match('^\[GitU:WORKTREE\] sample\.txt', bufname(state.diff_right_bufnr))

        # Move cursor to second.txt while diff is open -> diff must NOT auto-update
        var second_lnum = -1
        for [l_str, ent] in items(state.line_map)
            if ent.file == 'second.txt'
                second_lnum = str2nr(l_str)
                break
            endif
        endfor
        assert_true(second_lnum > 0, 'second.txt line should exist')
        cursor(second_lnum, 1)
        sleep 80m
        assert_equal('sample.txt', state.current_diff_file, 'Moving cursor must not auto-switch diff')
        assert_match('^\[GitU:WORKTREE\] sample\.txt', bufname(state.diff_right_bufnr))

        # Press dd on second.txt -> diff switches to second.txt
        status.ToggleOrOpenDiff()
        assert_equal('second.txt', state.current_diff_file, 'dd on another file should switch diff')
        assert_match('^\[GitU:WORKTREE\] second\.txt', bufname(state.diff_right_bufnr))

        # Test scrolling with MoveSubView with different content so diff fold does not collapse lines
        setbufvar(state.diff_left_bufnr, '&modifiable', 1)
        setbufline(state.diff_left_bufnr, 1, range(1, 30))
        setbufvar(state.diff_left_bufnr, '&modifiable', 0)

        setbufvar(state.diff_right_bufnr, '&modifiable', 1)
        setbufline(state.diff_right_bufnr, 1, range(31, 60))
        setbufvar(state.diff_right_bufnr, '&modifiable', 0)

        win_execute(state.diff_left_winid, 'diffupdate')
        win_execute(state.diff_left_winid, 'normal! 1G')
        win_execute(state.diff_right_winid, 'normal! 1G')

        var init_top = getwininfo(state.diff_left_winid)[0].topline
        status.MoveSubView(1, 5)
        assert_equal(init_top + 5, getwininfo(state.diff_left_winid)[0].topline)
        assert_equal(state.winid, win_getid(), 'Focus should remain on status window after MoveSubView')

        status.MoveSubView(-1, 2)
        assert_equal(init_top + 3, getwininfo(state.diff_left_winid)[0].topline)

        # Test diff alignment across filler lines when scrolling 1 line at a time with MoveSubView
        var left_hunk_lines: list<string> = []
        for i in range(1, 30)
            add(left_hunk_lines, 'line ' .. i)
        endfor
        var right_hunk_lines: list<string> = ['line 1', 'line 2', 'line 3', 'add 1', 'add 2', 'add 3', 'add 4', 'add 5']
        for i in range(4, 30)
            add(right_hunk_lines, 'line ' .. i)
        endfor
        buffer.SetLines(state.diff_left_bufnr, left_hunk_lines)
        buffer.SetLines(state.diff_right_bufnr, right_hunk_lines)
        win_execute(state.diff_left_winid, 'diffupdate')
        win_execute(state.diff_left_winid, 'normal! ggzt')
        win_execute(state.diff_right_winid, 'normal! ggzt')
        redraw

        for _ in range(1, 8)
            status.MoveSubView(1, 1)
        endfor
        var left_top = getwininfo(state.diff_left_winid)[0].topline
        var right_top = getwininfo(state.diff_right_winid)[0].topline
        assert_true(left_top >= 4, 'Left diff should have scrolled past the hunk')
        assert_equal(left_top + 5, right_top, 'Right diff topline should be offset by the 5 added lines to stay aligned with left diff')
        assert_equal(
            getbufline(state.diff_left_bufnr, left_top)[0],
            getbufline(state.diff_right_bufnr, right_top)[0],
            'Top visible line content of left and right diff must match after scrolling past hunk'
        )

        # Test CycleFocus
        status.CycleFocus(1)
        assert_equal(state.diff_left_winid, win_getid(), 'CycleFocus should move to left diff')
        status.CycleFocus(1)
        assert_equal(state.diff_right_winid, win_getid(), 'CycleFocus should move to right diff')
        status.CycleFocus(1)
        assert_equal(state.winid, win_getid(), 'CycleFocus should return to status window')

        # Test ToggleOrOpenDiff closes diff and disables auto-diff
        status.ToggleOrOpenDiff()
        assert_false(state.diff_enabled, 'diff_enabled should be false after closing diff with dd')
        assert_equal(-1, state.diff_left_winid, 'Diff should be closed after ToggleOrOpenDiff')

        status.ToggleOrOpenDiff()
        assert_true(state.diff_enabled, 'diff_enabled should be true after reopening diff with dd')
        assert_true(state.diff_left_winid > 0, 'Diff should reopen after ToggleOrOpenDiff')

        status.Close()
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestStatusGoToFileAndJumpBack()
    var temp_dir = '/tmp/test_status_gf_' .. localtime()
    mkdir(temp_dir, 'p')

    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.name "Test"')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.email "test@example.com"')

    var file_path = temp_dir .. '/target.txt'
    writefile(['target line 1', 'target line 2'], file_path)
    system('git -C ' .. fnameescape(temp_dir) .. ' add target.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "initial"')

    writefile(['target line 1 modified'], file_path)

    var orig_cwd = getcwd()
    try
        execute 'cd ' .. fnameescape(temp_dir)
        status.Open()

        var state = status.GetState()
        var ok = WaitFor((): bool => len(keys(state.line_map)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for status to load')

        var target_l = -1
        for [l_str, ent] in items(state.line_map)
            if ent.file == 'target.txt'
                target_l = str2nr(l_str)
                break
            endif
        endfor
        assert_true(target_l > 0, 'target.txt line not found')

        cursor(target_l, 1)
        status.ToggleOrOpenDiff()
        assert_true(state.diff_left_winid > 0, 'Diff should be open after dd')

        status.Refresh()
        status.GoToFile()
        assert_equal('target.txt', expand('%:t'), 'GoToFile should open target.txt')

        # Wait past async status refresh to ensure diff NEVER opens on top of opened file
        sleep 150m
        var cur_state = status.GetState()
        assert_equal(-1, cur_state.diff_left_winid, 'Diff windows must stay closed while viewing opened file')
        assert_equal(1, winnr('$'), 'Only the opened file window should be visible in tab')
        assert_equal('target.txt', expand('%:t'), 'Current buffer should still be target.txt')

        feedkeys("\<C-o>", 'xt')

        var back_ok = WaitFor((): bool => expand('%:t') =~ '^\[GitU:Status', 3000)
        assert_true(back_ok, 'C-o should return to status screen')
        assert_equal(target_l, line('.'), 'Cursor should return to target.txt line')

        sleep 100m
        assert_equal(-1, status.GetState().diff_left_winid, 'Diff windows should remain closed when returning to status via C-o')

        # Test C-i jumps forward back to target.txt, and C-o returns to status ignoring any diff buffers
        status.JumpForward(1)
        assert_equal('target.txt', expand('%:t'), 'C-i should jump forward to target.txt')

        feedkeys("\<C-o>", 'xt')
        back_ok = WaitFor((): bool => expand('%:t') =~ '^\[GitU:Status', 3000)
        assert_true(back_ok, 'C-o should return to status screen again')

        # Even if a diff buffer was opened or in jumplist, C-o and C-i must ignore diff buffers
        status.ToggleOrOpenDiff()
        assert_true(status.GetState().diff_left_winid > 0)
        status.ToggleOrOpenDiff()
        assert_equal(-1, status.GetState().diff_left_winid)

        # Simulate a stale diff buffer in jumplist before jumping forward to target.txt and back
        var status_bufnr = bufnr('%')
        normal! m'
        enew
        buffer.InitCurrentScratch('gitu-diff', '[GitU:Diff: stale.txt (unstaged)]', 'hide')
        normal! m'
        execute 'buffer ' .. status_bufnr
        cursor(target_l, 1)

        status.JumpBack(1)
        assert_false(status.IsStatusDiffBuffer(bufnr('%')), 'C-o must skip stale diff buffers in jumplist')
        assert_match('^\[GitU:Status', bufname('%'), 'C-o should remain on status buffer after skipping diff buffer')

        status.JumpForward(1)
        assert_false(status.IsStatusDiffBuffer(bufnr('%')), 'C-i must skip stale diff buffers in jumplist')

        status.Close()
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestStatusNotGitRepo()
    var temp_dir = printf('/tmp/test_status_nongit_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')
    var orig_cwd = getcwd()

    try
        enew!
        execute 'cd ' .. fnameescape(temp_dir)
        var tabs_before = tabpagenr('$')
        var orig_bufnr = bufnr('%')

        messages clear
        status.Open()

        assert_equal(tabs_before, tabpagenr('$'), 'Should not open tab outside git repository')
        assert_equal(orig_bufnr, bufnr('%'), 'Should stay in original buffer outside git repository')
        assert_true(empty(status.GetState()), 'Should not register status view outside git repository')
        assert_match('git\|repository', execute('messages'))
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestStatusDiffPreservesFocusAndTypeahead()
    syntax on
    var temp_dir = printf('/tmp/test_status_focus_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    system(['git', '-C', temp_dir, 'init', '-b', 'main'])
    system(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    system(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    var first_lines: list<string> = []
    for i in range(1, 40)
        add(first_lines, 'def fn_' .. i .. '(): return ' .. i)
    endfor
    var first_path = temp_dir .. '/a_first.py'
    var second_path = temp_dir .. '/b_second.py'
    writefile(first_lines, first_path)
    writefile(['x = 1', 'y = 2'], second_path)
    system(['git', '-C', temp_dir, 'add', 'a_first.py', 'b_second.py'])
    system(['git', '-C', temp_dir, 'commit', '-m', 'initial'])

    first_lines[0] = 'def fn_1(): return 999'
    writefile(first_lines, first_path)
    writefile(['x = 10', 'y = 2'], second_path)

    var orig_cwd = getcwd()
    g:gitu_test_fired_fts = []
    augroup TestStatusDiffFt
        autocmd!
        autocmd FileType * add(g:gitu_test_fired_fts, expand('<amatch>'))
    augroup END

    try
        execute 'cd ' .. fnameescape(temp_dir)
        status.Open()

        var state = status.GetState()
        var ok = WaitFor((): bool => len(keys(state.line_map)) >= 2, 3000)
        assert_true(ok, 'Timed out waiting for status to load')

        var first_lnum = -1
        var second_lnum = -1
        for [l_str, ent] in items(state.line_map)
            if ent.file == 'a_first.py'
                first_lnum = str2nr(l_str)
            elseif ent.file == 'b_second.py'
                second_lnum = str2nr(l_str)
            endif
        endfor
        assert_true(first_lnum > 0 && second_lnum > 0)

        # 1. Syntax highlighting applied without firing FileType autocmds for python
        cursor(first_lnum, 1)
        status.ToggleOrOpenDiff()
        assert_equal('gitu-diff', getbufvar(state.diff_right_bufnr, '&filetype'))
        assert_equal('python', getbufvar(state.diff_right_bufnr, '&syntax'))
        assert_equal(-1, index(g:gitu_test_fired_fts, 'python'), 'Should not fire FileType autocmds for diff pane')

        # 2. Moving cursor does not steal focus or alter diff, and OpenDiff preserves focus in diff pane
        cursor(second_lnum, 1)
        status.CycleFocus(1)
        assert_equal(state.diff_left_winid, win_getid())
        assert_equal('a_first.py', state.current_diff_file)
        status.OpenDiff()
        assert_equal(state.diff_left_winid, win_getid(), 'OpenDiff should preserve focus when called from diff pane')

        # 3. MoveSubView must not drain typeahead keys queued for status window
        win_gotoid(state.winid)
        cursor(first_lnum, 1)
        win_execute(state.diff_left_winid, 'normal! gg')
        feedkeys('j', 'n')
        status.MoveSubView(1, 2)
        assert_true(getwininfo(state.diff_left_winid)[0].topline > 1, 'Diff pane should scroll down')
        feedkeys('', 'x')
        assert_equal(first_lnum + 1, line('.'), 'Queued typeahead key should move status cursor, not be consumed by diff pane')

        status.Close()
    finally
        augroup TestStatusDiffFt
            autocmd!
        augroup END
        augroup! TestStatusDiffFt
        unlet! g:gitu_test_fired_fts
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestStatusDiffNewFiles()
    var temp_dir = printf('/tmp/test_status_newfiles_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    system(['git', '-C', temp_dir, 'init', '-b', 'main'])
    system(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    system(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    writefile(['base 1', 'base 2'], temp_dir .. '/base.txt')
    system(['git', '-C', temp_dir, 'add', 'base.txt'])
    system(['git', '-C', temp_dir, 'commit', '-m', 'initial'])

    writefile(['base 1 mod', 'base 2'], temp_dir .. '/base.txt')
    writefile(['staged 1', 'staged 2'], temp_dir .. '/new_staged.txt')
    system(['git', '-C', temp_dir, 'add', 'new_staged.txt'])
    writefile(['untracked 1', 'untracked 2', 'untracked 3'], temp_dir .. '/new_untracked.txt')
    writefile(['space 1', 'space 2'], temp_dir .. '/new space.txt')
    writefile(['jp 1', 'jp 2'], temp_dir .. '/新規.txt')
    writefile(0z68656c6c6f00776f726c64, temp_dir .. '/bin_file.bin')

    var orig_cwd = getcwd()
    try
        execute 'cd ' .. fnameescape(temp_dir)
        status.Open()

        var state = status.GetState()
        var ok = WaitFor((): bool => get(state, 'diff_stats_loaded', false) && len(keys(state.line_map)) >= 6, 3000)
        assert_true(ok, 'Timed out waiting for status and diff stats')

        var lnums: dict<number> = {}
        for [l_str, ent] in items(state.line_map)
            lnums[ent.file] = str2nr(l_str)
        endfor
        assert_true(has_key(lnums, 'base.txt'))
        assert_true(has_key(lnums, 'new_staged.txt'))
        assert_true(has_key(lnums, 'new_untracked.txt'))
        assert_true(has_key(lnums, 'new space.txt'))
        assert_true(has_key(lnums, '新規.txt'))
        assert_true(has_key(lnums, 'bin_file.bin'))

        assert_false(state.diff_stats['untracked:new_untracked.txt'].is_binary)
        assert_match('new_untracked\.txt (+3/-0)$', getbufline(state.bufnr, lnums['new_untracked.txt'])[0])
        assert_match('new space\.txt (+2/-0)$', getbufline(state.bufnr, lnums['new space.txt'])[0])
        assert_match('新規\.txt (+2/-0)$', getbufline(state.bufnr, lnums['新規.txt'])[0])
        assert_true(state.diff_stats['untracked:bin_file.bin'].is_binary)
        assert_match('bin_file\.bin (binary)$', getbufline(state.bufnr, lnums['bin_file.bin'])[0])

        cursor(lnums['base.txt'], 1)
        status.ToggleOrOpenDiff()
        assert_equal('base.txt', state.current_diff_file)

        cursor(lnums['new_untracked.txt'], 1)
        status.ToggleOrOpenDiff()
        assert_equal('new_untracked.txt', state.current_diff_file, 'dd on untracked text file should render diff')
        assert_equal([''], getbufline(state.diff_left_bufnr, 1, '$'))
        assert_equal(['untracked 1', 'untracked 2', 'untracked 3'], getbufline(state.diff_right_bufnr, 1, '$'))

        cursor(lnums['new space.txt'], 1)
        status.ToggleOrOpenDiff()
        assert_equal('new space.txt', state.current_diff_file, 'dd on untracked file with spaces should render diff')
        assert_equal(['space 1', 'space 2'], getbufline(state.diff_right_bufnr, 1, '$'))

        cursor(lnums['新規.txt'], 1)
        status.ToggleOrOpenDiff()
        assert_equal('新規.txt', state.current_diff_file, 'dd on untracked file with non-ASCII name should render diff')
        assert_equal(['jp 1', 'jp 2'], getbufline(state.diff_right_bufnr, 1, '$'))

        cursor(lnums['new_staged.txt'], 1)
        status.ToggleOrOpenDiff()
        assert_equal('new_staged.txt', state.current_diff_file, 'dd on staged new file should render diff')
        assert_equal([''], getbufline(state.diff_left_bufnr, 1, '$'))
        assert_equal(['staged 1', 'staged 2'], getbufline(state.diff_right_bufnr, 1, '$'))

        status.Close()
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def RunAll()
    TestStatusDiffOnDdAndCursorMove()
    TestStatusGoToFileAndJumpBack()
    TestStatusNotGitRepo()
    TestStatusDiffPreservesFocusAndTypeahead()
    TestStatusDiffNewFiles()

    var errors = v:errors
    if len(errors) > 0
        for err in errors
            echomsg err
        endfor
        cquit!
    else
        echomsg 'All status view tests passed!'
        qall!
    endif
enddef

RunAll()
