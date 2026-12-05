vim9script

import autoload 'gitu/blame/view.vim' as blame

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

def TestBlameOpenAndHistoryNavigation()
    unlet! g:gitu_blame_detail_height

    var temp_dir = fnamemodify('./tmp/test_blame_view_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.name "TestUser"')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.email "test@example.com"')

    var file_path = temp_dir .. '/app.py'
    writefile(['line1_v1', 'line2_v1'], file_path)
    system('git -C ' .. fnameescape(temp_dir) .. ' add app.py')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "commit 1"')
    var hash1 = trim(system('git -C ' .. fnameescape(temp_dir) .. ' rev-parse HEAD'))

    writefile(['line1_v1', 'line2_v2'], file_path)
    system('git -C ' .. fnameescape(temp_dir) .. ' add app.py')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "commit 2"')
    var hash2 = trim(system('git -C ' .. fnameescape(temp_dir) .. ' rev-parse HEAD'))

    writefile(['line1_v3', 'line2_v2'], file_path)
    system('git -C ' .. fnameescape(temp_dir) .. ' add app.py')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "commit 3"')
    var hash3 = trim(system('git -C ' .. fnameescape(temp_dir) .. ' rev-parse HEAD'))

    try
        execute 'edit ' .. fnameescape(file_path)
        setlocal filetype=python
        normal! 1G

        &lines = 50
        blame.Open()

        # Verify 3-pane layout: top is gitu-diff (detail/diff), bottom-left is gitu-blame, bottom-right is python file buffer
        assert_equal(3, winnr('$'))
        var state = blame.GetState()
        assert_false(empty(state))
        assert_equal(state.blame_winid, win_getid())
        assert_equal('gitu-diff', getbufvar(state.detail_bufnr, '&filetype'))
        assert_equal('gitu-blame', getbufvar(state.blame_bufnr, '&filetype'))
        assert_equal('python', getbufvar(state.file_bufnr, '&filetype'))
        assert_equal(15, winheight(state.detail_winid))

        var ok = WaitFor((): bool => get(blame.GetState(state.id), 'loaded', false), 3000)
        assert_true(ok, 'Timed out waiting for initial blame load')

        var blame_lines = getbufline(state.blame_bufnr, 1, '$')
        var file_lines = getbufline(state.file_bufnr, 1, '$')
        assert_equal(['line1_v3', 'line2_v2'], file_lines)
        assert_match('^\d\{4\}-\d\{2\}-\d\{2\} \d\{2\}:\d\{2\} commit 3 <TestUser>$', blame_lines[0])
        assert_match('^\d\{4\}-\d\{2\}-\d\{2\} \d\{2\}:\d\{2\} commit 2 <TestUser>$', blame_lines[1])

        # Verify date age text properties: commit 3 is newer -> GitUBlameDate0, commit 2 is older -> GitUBlameDate9
        var props1 = prop_list(1, {'bufnr': state.blame_bufnr})
        assert_equal(1, len(props1))
        assert_equal('GitUBlameDate0', props1[0].type)
        assert_equal(16, props1[0].length)
        var props2 = prop_list(2, {'bufnr': state.blame_bufnr})
        assert_equal(1, len(props2))
        assert_equal('GitUBlameDate9', props2[0].type)
        assert_equal(16, props2[0].length)

        # Verify detail window loaded commit 3 and diff
        ok = WaitFor((): bool => len(filter(getbufline(state.detail_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'commit 3') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for detail of commit 3')
        assert_true(len(filter(getbufline(state.detail_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'diff --git') >= 0)) > 0)

        # Move to line 2 (commit 2) and verify detail updates
        normal! 2G
        blame.OnBlameCursorMoved(false)
        ok = WaitFor((): bool => len(filter(getbufline(state.detail_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'commit 2') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for detail of commit 2 on line 2')

        # Press Enter on line 1 (which is at commit 3) -> steps back to commit 2
        normal! 1G
        blame.BlameParent()

        ok = WaitFor((): bool => get(blame.GetState(state.id), 'loaded', false), 3000)
        assert_true(ok, 'Timed out waiting for parent blame load (commit 2)')

        blame_lines = getbufline(state.blame_bufnr, 1, '$')
        file_lines = getbufline(state.file_bufnr, 1, '$')
        assert_equal(['line1_v1', 'line2_v2'], file_lines)
        assert_match('^\d\{4\}-\d\{2\}-\d\{2\} \d\{2\}:\d\{2\} commit 1 <TestUser>$', blame_lines[0])
        assert_match('^\d\{4\}-\d\{2\}-\d\{2\} \d\{2\}:\d\{2\} commit 2 <TestUser>$', blame_lines[1])

        # Detail should reflect commit 1 on line 1
        ok = WaitFor((): bool => len(filter(getbufline(state.detail_bufnr, 1, '$'), (_, l: string): bool => stridx(l, 'commit 1') >= 0)) > 0, 3000)
        assert_true(ok, 'Timed out waiting for detail of commit 1')

        # Press Enter on line 2 (which is at commit 2) -> steps back to commit 1
        normal! 2G
        blame.BlameParent()

        ok = WaitFor((): bool => get(blame.GetState(state.id), 'loaded', false), 3000)
        assert_true(ok, 'Timed out waiting for parent blame load (commit 1)')

        blame_lines = getbufline(state.blame_bufnr, 1, '$')
        file_lines = getbufline(state.file_bufnr, 1, '$')
        assert_equal(['line1_v1', 'line2_v1'], file_lines)
        assert_match('^\d\{4\}-\d\{2\}-\d\{2\} \d\{2\}:\d\{2\} commit 1 <TestUser>$', blame_lines[0])
        assert_match('^\d\{4\}-\d\{2\}-\d\{2\} \d\{2\}:\d\{2\} commit 1 <TestUser>$', blame_lines[1])

        # C-o (HistoryBack) -> back to commit 2
        blame.HistoryBack()
        ok = WaitFor((): bool => get(blame.GetState(state.id), 'loaded', false), 3000)
        assert_true(ok, 'Timed out waiting for HistoryBack to commit 2')
        assert_equal(['line1_v1', 'line2_v2'], getbufline(state.file_bufnr, 1, '$'))

        # C-o (HistoryBack) -> back to initial view (commit 3)
        blame.HistoryBack()
        ok = WaitFor((): bool => get(blame.GetState(state.id), 'loaded', false), 3000)
        assert_true(ok, 'Timed out waiting for HistoryBack to initial commit 3')
        assert_equal(['line1_v3', 'line2_v2'], getbufline(state.file_bufnr, 1, '$'))

        # C-i (HistoryForward) -> forward to commit 2
        blame.HistoryForward()
        ok = WaitFor((): bool => get(blame.GetState(state.id), 'loaded', false), 3000)
        assert_true(ok, 'Timed out waiting for HistoryForward to commit 2')
        assert_equal(['line1_v1', 'line2_v2'], getbufline(state.file_bufnr, 1, '$'))

        # Yank commit hash on line 2 (commit 2)
        normal! 2G
        var yanked = blame.YankCommitHash()
        assert_equal(hash2[0 : 6], yanked)
        assert_equal(hash2[0 : 6], getreg('"'))

        blame.Close()
    finally
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def TestBlameCustomDetailHeight()
    g:gitu_blame_detail_height = 20

    var temp_dir = fnamemodify('./tmp/test_blame_height_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.name "TestUser"')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.email "test@example.com"')

    var file_path = temp_dir .. '/sample.txt'
    writefile(['hello'], file_path)
    system('git -C ' .. fnameescape(temp_dir) .. ' add sample.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "init"')

    try
        execute 'edit ' .. fnameescape(file_path)
        &lines = 50
        blame.Open()
        var state = blame.GetState()
        assert_equal(20, winheight(state.detail_winid))
        blame.Close()
    finally
        silent! bdelete!
        unlet! g:gitu_blame_detail_height
        delete(temp_dir, 'rf')
    endtry
enddef

def TestCalculateAgeIndices()
    # Empty
    assert_equal([], blame.CalculateAgeIndices([]))

    # Single entry
    var entries1 = [{author_time: 1000}]
    assert_equal([0], blame.CalculateAgeIndices(entries1))

    # All identical times
    var entries_same = [{author_time: 1000}, {author_time: 1000}]
    assert_equal([0, 0], blame.CalculateAgeIndices(entries_same))

    # Two entries (oldest -> 9, newest -> 0)
    var entries2 = [
        {author_time: 2000}, # newest -> 0 (peach)
        {author_time: 1000}, # oldest -> 9 (brown)
    ]
    assert_equal([0, 9], blame.CalculateAgeIndices(entries2))

    # Multiple entries
    var entries_multi = [
        {author_time: 1000}, # oldest -> 9
        {author_time: 1500}, # middle -> 5
        {author_time: 2000}, # newest -> 0
        {author_time: 0},    # uncommitted -> 0
    ]
    assert_equal([9, 5, 0, 0], blame.CalculateAgeIndices(entries_multi))
enddef

def TestApplyDateAgeHighlights()
    new
    var bufnr = bufnr('%')
    setline(1, [
        '2026-11-20 14:00 Commit 1 <Alice>',
        '2026-11-10 10:00 Commit 2 <Bob>',
    ])
    var entries = [
        {author_time: 2000},
        {author_time: 1000},
    ]

    blame.ApplyDateAgeHighlights(bufnr, entries)

    var props_line1 = prop_list(1, {'bufnr': bufnr})
    assert_equal(1, len(props_line1))
    assert_equal('GitUBlameDate0', props_line1[0].type)
    assert_equal(1, props_line1[0].col)
    assert_equal(16, props_line1[0].length)

    var props_line2 = prop_list(2, {'bufnr': bufnr})
    assert_equal(1, len(props_line2))
    assert_equal('GitUBlameDate9', props_line2[0].type)
    assert_equal(1, props_line2[0].col)
    assert_equal(16, props_line2[0].length)

    bwipeout!
enddef

def TestBlameNotGitRepo()
    var temp_dir = printf('/tmp/test_blame_nongit_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')
    var file_path = temp_dir .. '/outside.txt'
    writefile(['hello'], file_path)

    try
        execute 'edit ' .. fnameescape(file_path)
        var tabs_before = tabpagenr('$')
        var orig_bufnr = bufnr('%')

        messages clear
        blame.Open()

        assert_equal(tabs_before, tabpagenr('$'), 'Should not open tab outside git repository')
        assert_equal(orig_bufnr, bufnr('%'), 'Should stay in original buffer outside git repository')
        assert_true(empty(blame.GetState()), 'Should not register blame view outside git repository')
        assert_match('git\|repository', execute('messages'))
    finally
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def RunAll()
    try
        TestCalculateAgeIndices()
        TestApplyDateAgeHighlights()
        TestBlameOpenAndHistoryNavigation()
        TestBlameCustomDetailHeight()
        TestBlameNotGitRepo()
    catch
        echomsg 'EXCEPTION: ' .. v:exception .. ' at ' .. v:throwpoint
        cquit!
    endtry

    var errors = v:errors
    if len(errors) > 0
        for err in errors
            echomsg err
        endfor
        cquit!
    else
        echomsg 'All blame view tests passed!'
        qall!
    endif
enddef

RunAll()
