vim9script

filetype plugin on

import autoload 'gitu/show/view.vim' as show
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

def FindLineByFile(line_map: dict<dict<any>>, file_name: string): number
    for [l_str, ent] in items(line_map)
        if get(ent, 'file', '') == file_name
            return str2nr(l_str)
        endif
    endfor
    return -1
enddef

def TestShowOpenAndDdDiff()
    syntax on
    var temp_dir = printf('/tmp/test_show_dd_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    systemlist(['git', '-C', temp_dir, 'init', '-b', 'main'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    var py_lines: list<string> = []
    for i in range(1, 30)
        add(py_lines, 'def fn_' .. i .. '(): return ' .. i)
    endfor
    writefile(py_lines, temp_dir .. '/mod.py')
    writefile(['to delete 1', 'to delete 2'], temp_dir .. '/del.txt')
    writefile(['rename 1', 'rename 2'], temp_dir .. '/old_name.txt')
    writefile(0z68656c6c6f00776f726c64, temp_dir .. '/img.bin')
    systemlist(['git', '-C', temp_dir, 'add', '.'])
    systemlist(['git', '-C', temp_dir, 'commit', '-m', 'root commit'])
    var root_hash = trim(systemlist(['git', '-C', temp_dir, 'rev-parse', 'HEAD'])[0])

    py_lines[0] = 'def fn_1(): return 999'
    writefile(py_lines, temp_dir .. '/mod.py')
    delete(temp_dir .. '/del.txt')
    writefile(['rename 1', 'rename 2'], temp_dir .. '/new_name.txt')
    delete(temp_dir .. '/old_name.txt')
    writefile(['added 1', 'added 2'], temp_dir .. '/add.txt')
    writefile(0z776f726c640068656c6c6f, temp_dir .. '/img.bin')
    systemlist(['git', '-C', temp_dir, 'add', '-A'])
    systemlist(['git', '-C', temp_dir, 'commit', '-m', 'second commit'])
    var second_hash = trim(systemlist(['git', '-C', temp_dir, 'rev-parse', 'HEAD'])[0])

    var orig_cwd = getcwd()
    g:gitu_test_show_fts = []
    augroup TestShowDiffFt
        autocmd!
        autocmd FileType * add(g:gitu_test_show_fts, expand('<amatch>'))
    augroup END

    try
        execute 'cd ' .. fnameescape(temp_dir)
        &lines = 50
        unlet! g:gitu_show_height

        # Second commit
        show.OpenForRepo(temp_dir, second_hash)
        var state = show.GetState()
        var ok = WaitFor((): bool => len(keys(state.line_map)) >= 5, 3000)
        assert_true(ok, 'Timed out waiting for show commit details')

        assert_equal('gitu-show', &filetype)
        assert_false(state.diff_enabled, 'diff_enabled should be false initially')
        assert_equal(-1, state.diff_left_winid, 'Diff should be closed initially')
        assert_true(has_key(state.line_map, string(line('.'))), 'Cursor should start on first file entry')

        var mod_l = FindLineByFile(state.line_map, 'mod.py')
        var add_l = FindLineByFile(state.line_map, 'add.txt')
        var del_l = FindLineByFile(state.line_map, 'del.txt')
        var ren_l = FindLineByFile(state.line_map, 'new_name.txt')
        var bin_l = FindLineByFile(state.line_map, 'img.bin')
        assert_true(mod_l > 0 && add_l > 0 && del_l > 0 && ren_l > 0 && bin_l > 0)

        # Open diff on modified file with default height 15
        cursor(mod_l, 1)
        show.ToggleOrOpenDiff()
        assert_true(state.diff_enabled)
        assert_true(state.diff_left_winid > 0)
        assert_true(state.diff_right_winid > 0)
        assert_equal(state.winid, win_getid(), 'Focus should stay on show window')
        assert_equal(15, winheight(state.winid), 'Default g:gitu_show_height should be 15')
        assert_true(getwinvar(state.diff_left_winid, '&diff'))
        assert_true(getwinvar(state.diff_right_winid, '&diff'))
        assert_match('^\[GitU:' .. root_hash[0 : 6] .. '\] mod\.py$', bufname(state.diff_left_bufnr))
        assert_match('^\[GitU:' .. second_hash[0 : 6] .. '\] mod\.py$', bufname(state.diff_right_bufnr))
        assert_equal('def fn_1(): return 1', getbufline(state.diff_left_bufnr, 1)[0])
        assert_equal('def fn_1(): return 999', getbufline(state.diff_right_bufnr, 1)[0])

        # Syntax highlight applied without firing FileType autocmds
        assert_equal('gitu-diff', getbufvar(state.diff_right_bufnr, '&filetype'))
        assert_equal('python', getbufvar(state.diff_right_bufnr, '&syntax'))
        assert_equal(-1, index(g:gitu_test_show_fts, 'python'), 'Should not fire FileType autocmd for diff syntax')

        # Moving cursor does not auto-switch diff
        cursor(add_l, 1)
        sleep 80m
        assert_equal('mod.py', state.current_diff_file)

        # dd on added file switches diff
        show.ToggleOrOpenDiff()
        assert_equal('add.txt', state.current_diff_file)
        assert_match('^\[GitU:BASE\] add\.txt$', bufname(state.diff_left_bufnr))
        assert_equal([''], getbufline(state.diff_left_bufnr, 1, '$'))
        assert_equal(['added 1', 'added 2'], getbufline(state.diff_right_bufnr, 1, '$'))

        # dd on deleted file
        cursor(del_l, 1)
        show.ToggleOrOpenDiff()
        assert_equal('del.txt', state.current_diff_file)
        assert_equal(['to delete 1', 'to delete 2'], getbufline(state.diff_left_bufnr, 1, '$'))
        assert_equal([''], getbufline(state.diff_right_bufnr, 1, '$'))

        # dd on renamed file
        cursor(ren_l, 1)
        show.ToggleOrOpenDiff()
        assert_equal('new_name.txt', state.current_diff_file)
        assert_equal('old_name.txt', state.current_diff_old_file)
        assert_match('^\[GitU:' .. root_hash[0 : 6] .. '\] old_name\.txt$', bufname(state.diff_left_bufnr))
        assert_match('^\[GitU:' .. second_hash[0 : 6] .. '\] new_name\.txt$', bufname(state.diff_right_bufnr))
        assert_equal(['rename 1', 'rename 2'], getbufline(state.diff_left_bufnr, 1, '$'))
        assert_equal(['rename 1', 'rename 2'], getbufline(state.diff_right_bufnr, 1, '$'))

        # dd on binary file
        cursor(bin_l, 1)
        show.ToggleOrOpenDiff()
        assert_equal(['(Binary file)'], getbufline(state.diff_left_bufnr, 1, '$'))
        assert_equal(['(Binary file)'], getbufline(state.diff_right_bufnr, 1, '$'))

        # MoveSubView scrolls without stealing focus or typeahead
        cursor(mod_l, 1)
        show.ToggleOrOpenDiff()
        var scroll_left = mapnew(range(1, 30), (_, n: number): string => string(n))
        var scroll_right = mapnew(range(31, 60), (_, n: number): string => string(n))
        buffer.SetLines(state.diff_left_bufnr, scroll_left)
        buffer.SetLines(state.diff_right_bufnr, scroll_right)
        win_execute(state.diff_left_winid, 'diffupdate')
        win_execute(state.diff_left_winid, 'normal! gg')
        win_execute(state.diff_right_winid, 'normal! gg')
        var init_top = getwininfo(state.diff_left_winid)[0].topline
        feedkeys('j', 'n')
        show.MoveSubView(1, 3)
        assert_equal(init_top + 3, getwininfo(state.diff_left_winid)[0].topline)
        assert_equal(state.winid, win_getid())
        feedkeys('', 'x')
        assert_equal(mod_l + 1, line('.'), 'MoveSubView should preserve typeahead')

        # CycleFocus across panes and q inside left diff closes only diff panes
        show.CycleFocus(1)
        assert_equal(state.diff_left_winid, win_getid())
        show.CycleFocus(1)
        assert_equal(state.diff_right_winid, win_getid())
        show.CycleFocus(1)
        assert_equal(state.winid, win_getid())

        show.CycleFocus(1)
        assert_equal(state.diff_left_winid, win_getid())
        feedkeys('q', 'xt')
        assert_equal(-1, state.diff_left_winid, 'q in diff pane should close diff panes')
        assert_equal(state.winid, win_getid(), 'Focus should return to show window')
        assert_equal('gitu-show', &filetype, 'Show buffer should remain open')

        # dd on same file closes diff; custom g:gitu_show_height
        g:gitu_show_height = 20
        cursor(mod_l, 1)
        show.ToggleOrOpenDiff()
        assert_equal(20, winheight(state.winid))
        show.ToggleOrOpenDiff()
        assert_false(state.diff_enabled)
        assert_equal(-1, state.diff_left_winid)

        show.Close()

        # Root commit uses [GitU:BASE] on left pane
        show.OpenForRepo(temp_dir, root_hash)
        var root_state = show.GetState()
        ok = WaitFor((): bool => len(keys(root_state.line_map)) >= 1, 3000)
        assert_true(ok, 'Timed out waiting for root commit show')
        var root_mod_l = FindLineByFile(root_state.line_map, 'mod.py')
        assert_true(root_mod_l > 0)
        cursor(root_mod_l, 1)
        show.ToggleOrOpenDiff()
        assert_match('^\[GitU:BASE\] mod\.py$', bufname(root_state.diff_left_bufnr))
        assert_equal([''], getbufline(root_state.diff_left_bufnr, 1, '$'))
        show.Close()
    finally
        augroup TestShowDiffFt
            autocmd!
        augroup END
        augroup! TestShowDiffFt
        unlet! g:gitu_test_show_fts
        unlet! g:gitu_show_height
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestShowDefaultHeadAndStash()
    var temp_dir = printf('/tmp/test_show_head_stash_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    systemlist(['git', '-C', temp_dir, 'init', '-b', 'main'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    writefile(['base 1'], temp_dir .. '/base.txt')
    systemlist(['git', '-C', temp_dir, 'add', 'base.txt'])
    systemlist(['git', '-C', temp_dir, 'commit', '-m', 'head commit message'])

    writefile(['base 1', 'stashed edit'], temp_dir .. '/base.txt')
    systemlist(['git', '-C', temp_dir, 'stash', 'push', '-m', 'my stash entry'])

    var orig_cwd = getcwd()
    try
        execute 'cd ' .. fnameescape(temp_dir)

        show.Open()
        var head_state = show.GetState()
        assert_equal('HEAD', head_state.rev)
        var ok = WaitFor((): bool => len(filter(getbufline(head_state.bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'head commit message') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for HEAD commit details')
        show.Close()

        show.OpenForRepo(temp_dir, 'stash@{0}')
        var stash_state = show.GetState()
        assert_true(stash_state.is_stash)
        ok = WaitFor((): bool => len(filter(getbufline(stash_state.bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'Stash: stash@{0}') >= 0)) > 0 && len(keys(stash_state.line_map)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for stash details')

        var base_l = FindLineByFile(stash_state.line_map, 'base.txt')
        assert_true(base_l > 0)
        cursor(base_l, 1)
        show.ToggleOrOpenDiff()
        assert_equal(['base 1'], getbufline(stash_state.diff_left_bufnr, 1, '$'))
        assert_equal(['base 1', 'stashed edit'], getbufline(stash_state.diff_right_bufnr, 1, '$'))
        show.Close()
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestShowGoToFileAndJumpBack()
    var temp_dir = printf('/tmp/test_show_gf_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    systemlist(['git', '-C', temp_dir, 'init', '-b', 'main'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    writefile(['keep 1'], temp_dir .. '/keep.txt')
    writefile(['gone 1'], temp_dir .. '/gone.txt')
    systemlist(['git', '-C', temp_dir, 'add', '.'])
    systemlist(['git', '-C', temp_dir, 'commit', '-m', 'add files'])

    delete(temp_dir .. '/gone.txt')
    systemlist(['git', '-C', temp_dir, 'add', '-A'])
    systemlist(['git', '-C', temp_dir, 'commit', '-m', 'delete gone'])
    var first_hash = trim(systemlist(['git', '-C', temp_dir, 'rev-parse', 'HEAD~1'])[0])

    var orig_cwd = getcwd()
    try
        execute 'cd ' .. fnameescape(temp_dir)
        show.OpenForRepo(temp_dir, first_hash)
        var state = show.GetState()
        var ok = WaitFor((): bool => len(keys(state.line_map)) >= 2, 3000)
        assert_true(ok, 'Timed out waiting for show files')

        var gone_l = FindLineByFile(state.line_map, 'gone.txt')
        var keep_l = FindLineByFile(state.line_map, 'keep.txt')
        assert_true(gone_l > 0 && keep_l > 0)

        # Missing file warns and stays in show view
        cursor(gone_l, 1)
        messages clear
        show.GoToFile()
        assert_equal('gitu-show', &filetype, 'Should remain in show view when file is missing')
        assert_match('not found', execute('messages'))

        # Existing file opens and C-o returns with diff closed
        cursor(keep_l, 1)
        show.ToggleOrOpenDiff()
        assert_true(state.diff_left_winid > 0)

        show.GoToFile()
        assert_equal('keep.txt', expand('%:t'))
        assert_equal(-1, state.diff_left_winid)

        feedkeys("\<C-o>", 'xt')
        ok = WaitFor((): bool => bufname('%') =~ '^\[GitU:Show', 3000)
        assert_true(ok, 'C-o should return to show view')
        assert_equal(keep_l, line('.'))
        assert_equal(-1, show.GetState().diff_left_winid)

        show.JumpForward(1)
        assert_equal('keep.txt', expand('%:t'))
        feedkeys("\<C-o>", 'xt')
        ok = WaitFor((): bool => bufname('%') =~ '^\[GitU:Show', 3000)
        assert_true(ok)

        # Stale diff buffer in jumplist is skipped
        var show_bufnr = bufnr('%')
        normal! m'
        enew
        buffer.InitCurrentScratch('gitu-diff', '[GitU:stale] keep.txt', 'hide')
        b:gitu_show_diff = 1
        normal! m'
        execute 'buffer ' .. show_bufnr
        cursor(keep_l, 1)

        show.JumpBack(1)
        assert_false(show.IsShowDiffBuffer(bufnr('%')))
        assert_match('^\[GitU:Show', bufname('%'))

        show.JumpForward(1)
        assert_false(show.IsShowDiffBuffer(bufnr('%')))

        show.Close()
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestShowYankCommitHash()
    var temp_dir = printf('/tmp/test_show_yank_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    systemlist(['git', '-C', temp_dir, 'init', '-b', 'main'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    systemlist(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])
    writefile(['x'], temp_dir .. '/x.txt')
    systemlist(['git', '-C', temp_dir, 'add', 'x.txt'])
    systemlist(['git', '-C', temp_dir, 'commit', '-m', 'init'])
    var full_hash = trim(systemlist(['git', '-C', temp_dir, 'rev-parse', 'HEAD'])[0])

    try
        show.OpenForRepo(temp_dir, 'HEAD')
        var state = show.GetState()
        var ok = WaitFor((): bool => state.commit_hash != '', 3000)
        assert_true(ok)

        setreg('"', 'initial')
        var yanked = show.YankCommitHash()
        assert_equal(full_hash[0 : 6], yanked)
        assert_equal(full_hash[0 : 6], getreg('"'))
        show.Close()
    finally
        delete(temp_dir, 'rf')
    endtry
enddef

def TestShowNotGitRepo()
    var temp_dir = printf('/tmp/test_show_nongit_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')
    var orig_cwd = getcwd()

    try
        enew!
        execute 'cd ' .. fnameescape(temp_dir)
        var tabs_before = tabpagenr('$')
        var orig_bufnr = bufnr('%')

        messages clear
        show.Open()

        assert_equal(tabs_before, tabpagenr('$'))
        assert_equal(orig_bufnr, bufnr('%'))
        assert_true(empty(show.GetState()))
        assert_match('git\|repository', execute('messages'))
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def RunAll()
    TestShowOpenAndDdDiff()
    TestShowDefaultHeadAndStash()
    TestShowGoToFileAndJumpBack()
    TestShowYankCommitHash()
    TestShowNotGitRepo()

    var errors = v:errors
    if len(errors) > 0
        for err in errors
            echomsg err
        endfor
        cquit!
    else
        echomsg 'All show view tests passed!'
        qall!
    endif
enddef

RunAll()
