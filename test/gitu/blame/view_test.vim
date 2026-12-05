vim9script

import autoload 'gitu/blame/view.vim' as blame
import autoload 'gitu/gh/view.vim' as gh_view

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

def CreateMockBlameGh(temp_dir: string, hash_rebased: string, hash_direct: string): string
    var mock_path = temp_dir .. '/mock_gh.sh'
    var lines = [
        '#!/bin/sh',
        'cmd="$1"',
        'sub="$2"',
        'if [ "$cmd" = "api" ]; then',
        '  case "$sub" in',
        '    */commits/' .. hash_rebased .. '/pulls)',
        '      cat << ''EOF''',
        '[',
        '  {"number": 50, "state": "closed", "merged_at": null, "title": "Closed Unmerged PR", "user": {"login": "bob"}, "base": {"ref": "main"}, "head": {"ref": "old-feat"}, "html_url": "https://github.com/owner/repo/pull/50"},',
        '  {"number": 55, "state": "closed", "merged_at": "2026-11-01T10:00:00Z", "title": "Merged Feature PR", "user": {"login": "alice"}, "base": {"ref": "main"}, "head": {"ref": "feat-55"}, "html_url": "https://github.com/owner/repo/pull/55"}',
        ']',
        'EOF',
        '      exit 0',
        '      ;;',
        '    */commits/' .. hash_direct .. '/pulls)',
        '      echo "[]"',
        '      exit 0',
        '      ;;',
        '  esac',
        '  echo "[]"',
        '  exit 0',
        'fi',
        'if [ "$cmd" = "pr" ] && [ "$sub" = "list" ]; then',
        '  exit 1',
        'fi',
        'if [ "$cmd" = "pr" ] && [ "$sub" = "view" ]; then',
        '  num="$3"',
        '  cat << EOF',
        '{',
        '  "number": $num,',
        '  "state": "MERGED",',
        '  "isDraft": false,',
        '  "title": "PR #$num Title",',
        '  "author": {"login": "alice"},',
        '  "baseRefName": "main",',
        '  "headRefName": "feat-$num",',
        '  "reviewDecision": "APPROVED",',
        '  "additions": 1,',
        '  "deletions": 0,',
        '  "changedFiles": 1,',
        '  "createdAt": "2026-11-01T10:00:00Z",',
        '  "updatedAt": "2026-11-02T12:00:00Z",',
        '  "url": "https://github.com/owner/repo/pull/$num",',
        '  "body": "PR description for $num",',
        '  "comments": [],',
        '  "files": [{"path": "app.py", "additions": 1, "deletions": 0}]',
        '}',
        'EOF',
        '  exit 0',
        'fi',
        'if [ "$cmd" = "pr" ] && [ "$sub" = "diff" ]; then',
        '  num="$3"',
        '  cat << EOF',
        'diff --git a/app.py b/app.py',
        '--- a/app.py',
        '+++ b/app.py',
        '@@ -1 +1 @@',
        '-old',
        '+pr $num change',
        'EOF',
        '  exit 0',
        'fi',
        'exit 1',
    ]
    writefile(lines, mock_path)
    setfperm(mock_path, 'rwxr-xr-x')
    return mock_path
enddef

def TestBlameOpenPullRequest()
    &lines = 50
    var temp_dir = fnamemodify('./tmp/test_blame_pr_' .. getpid() .. '_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    system(['git', '-C', temp_dir, 'init', '-b', 'main'])
    system(['git', '-C', temp_dir, 'config', 'user.name', 'TestUser'])
    system(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    var file_path = temp_dir .. '/app.py'
    writefile(['line1_squash', 'line2_init', 'line3_init'], file_path)
    system(['git', '-C', temp_dir, 'add', 'app.py'])
    system(['git', '-C', temp_dir, 'commit', '-m', 'feat: squash change (#42)'])

    writefile(['line1_squash', 'line2_rebased', 'line3_init'], file_path)
    system(['git', '-C', temp_dir, 'add', 'app.py'])
    system(['git', '-C', temp_dir, 'commit', '-m', 'fix: rebased change'])
    var hash2 = trim(system(['git', '-C', temp_dir, 'rev-parse', 'HEAD']))

    writefile(['line1_squash', 'line2_rebased', 'line3_direct'], file_path)
    system(['git', '-C', temp_dir, 'add', 'app.py'])
    system(['git', '-C', temp_dir, 'commit', '-m', 'chore: direct push'])
    var hash3 = trim(system(['git', '-C', temp_dir, 'rev-parse', 'HEAD']))

    var mock_gh = CreateMockBlameGh(temp_dir, hash2, hash3)
    g:gitu_gh_executable = mock_gh

    try
        execute 'edit ' .. fnameescape(file_path)
        blame.Open()

        var blame_state = blame.GetState()
        var ok = WaitFor((): bool => get(blame.GetState(blame_state.id), 'loaded', false), 3000)
        assert_true(ok, 'Timed out waiting for blame load in PR test')

        # Verify gp mappings are registered on file and detail panes
        win_gotoid(blame_state.file_winid)
        var file_gp = maparg('gp', 'n', false, true)
        assert_false(empty(file_gp))
        assert_match('OpenPullRequest()', file_gp.rhs)

        win_gotoid(blame_state.detail_winid)
        var detail_gp = maparg('gp', 'n', false, true)
        assert_false(empty(detail_gp))
        assert_match('OpenPullRequest()', detail_gp.rhs)

        # Case 1: line 1 commit has (#42) locally -> opens 2-pane PR #42 without calling gh pr list
        win_gotoid(blame_state.blame_winid)
        normal! 1G
        blame.OnBlameCursorMoved(true)
        var tabs_before = tabpagenr('$')

        blame.OpenPullRequest()
        assert_equal(tabs_before + 1, tabpagenr('$'), 'Should open a new tab for PR #42')
        assert_equal(2, winnr('$'), 'Single PR view should open 2 panes (detail + diff)')
        var pr_state = gh_view.GetState()
        assert_equal(-1, pr_state.list_winid, 'Single PR view should not create list pane')
        assert_equal(pr_state.detail_winid, win_getid(), 'Focus should start on PR detail pane')

        ok = WaitFor((): bool => len(pr_state.pr_diff_lines) > 0 && getbufline(pr_state.detail_bufnr, 1)[0] =~ '^PR:\s\+#42', 3000)
        assert_true(ok, 'Timed out waiting for PR #42 detail and diff')
        assert_true(index(getbufline(pr_state.sub_bufnr, 1, '$'), '+pr 42 change') >= 0)

        gh_view.CycleFocus(1)
        assert_equal(pr_state.sub_winid, win_getid(), 'CycleFocus should jump to diff pane')
        gh_view.CycleFocus(1)
        assert_equal(pr_state.detail_winid, win_getid(), 'CycleFocus should wrap back to detail pane')

        gh_view.Refresh()
        ok = WaitFor((): bool => getbufline(pr_state.detail_bufnr, 1)[0] =~ '^PR:\s\+#42', 3000)
        assert_true(ok, 'Refresh in scoped PR view should reload PR #42')
        assert_equal(-1, pr_state.list_winid)

        gh_view.Close()
        assert_equal(tabs_before, tabpagenr('$'))

        # Case 1b: invoke OpenPullRequest from detail pane using current_hash
        win_gotoid(blame_state.detail_winid)
        blame.OpenPullRequest()
        assert_equal(tabs_before + 1, tabpagenr('$'), 'Should open PR #42 from detail pane')
        var pr_state_detail = gh_view.GetState()
        ok = WaitFor((): bool => getbufline(pr_state_detail.detail_bufnr, 1)[0] =~ '^PR:\s\+#42', 3000)
        assert_true(ok, 'Timed out waiting for PR #42 detail from detail pane')
        gh_view.Close()

        # Case 2: line 2 commit has no local PR -> async gh api lists ONLY matching PRs (#55 merged first, then #50)
        win_gotoid(blame_state.blame_winid)
        normal! 2G
        blame.OnBlameCursorMoved(true)
        blame.OpenPullRequest()

        ok = WaitFor((): bool => tabpagenr('$') == tabs_before + 1, 3000)
        assert_true(ok, 'Timed out waiting for async PR lookup tab')
        var pr_state2 = gh_view.GetState()
        assert_equal(3, winnr('$'), 'Multiple matching PRs should open 3 panes')
        assert_true(pr_state2.list_winid > 0, 'Multiple matching PRs should include list pane')

        ok = WaitFor((): bool => len(pr_state2.pr_diff_lines) > 0 && getbufline(pr_state2.detail_bufnr, 1)[0] =~ '^PR:\s\+#55', 3000)
        assert_true(ok, 'Timed out waiting for PR #55 detail and diff')

        var list_lines = getbufline(pr_state2.list_bufnr, 1, '$')
        assert_equal(2, len(list_lines), 'PR list should show only matching PRs')
        assert_match('^#55\s\+\[MERGED\]', list_lines[0])
        assert_match('^#50\s\+\[CLOSED\]', list_lines[1])
        assert_true(index(getbufline(pr_state2.sub_bufnr, 1, '$'), '+pr 55 change') >= 0)

        # Selecting #50 from the scoped list updates detail & diff to #50
        win_gotoid(pr_state2.list_winid)
        cursor(2, 1)
        gh_view.OnListCursorMoved(true)
        ok = WaitFor((): bool => getbufline(pr_state2.detail_bufnr, 1)[0] =~ '^PR:\s\+#50' && index(getbufline(pr_state2.sub_bufnr, 1, '$'), '+pr 50 change') >= 0, 3000)
        assert_true(ok, 'Selecting second matching PR #50 should update detail and diff')

        gh_view.Close()

        # Case 3: line 3 commit has no associated PR -> warns and stays in blame tab
        win_gotoid(blame_state.blame_winid)
        normal! 3G
        blame.OnBlameCursorMoved(true)
        messages clear
        blame.OpenPullRequest()

        ok = WaitFor((): bool => execute('messages') =~ 'No pull request found for commit', 3000)
        assert_true(ok, 'Expected warning message when no PR is found')
        assert_equal(tabs_before, tabpagenr('$'))

        # Case 4: missing gh executable -> warns and does not open tab
        g:gitu_gh_executable = 'nonexistent_gh_binary_xyz_999'
        normal! 1G
        blame.OpenPullRequest()
        assert_equal(tabs_before, tabpagenr('$'))

        blame.Close()
    finally
        while tabpagenr('$') > 1
            tabclose!
        endwhile
        unlet! g:gitu_gh_executable
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def TestBlameMoveDetailView()
    var temp_dir = fnamemodify('./tmp/test_blame_scroll_' .. getpid() .. '_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    system(['git', '-C', temp_dir, 'init', '-b', 'main'])
    system(['git', '-C', temp_dir, 'config', 'user.name', 'TestUser'])
    system(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

    var file_path = temp_dir .. '/long.txt'
    var lines: list<string> = map(range(1, 35), (_, i: number): string => 'line_' .. string(i))
    writefile(lines, file_path)
    system(['git', '-C', temp_dir, 'add', 'long.txt'])
    system(['git', '-C', temp_dir, 'commit', '-m', 'feat: long diff commit'])

    try
        execute 'edit ' .. fnameescape(file_path)
        &lines = 50
        blame.Open()

        var state = blame.GetState()
        var ok = WaitFor((): bool => get(blame.GetState(state.id), 'loaded', false) && len(getbufline(state.detail_bufnr, 1, '$')) > 30, 3000)
        assert_true(ok, 'Timed out waiting for blame detail lines')

        win_gotoid(state.file_winid)
        var file_cj = maparg('<C-j>', 'n', false, true)
        assert_false(empty(file_cj))
        assert_match('MoveDetailView(1', file_cj.rhs)
        var file_ck = maparg('<C-k>', 'n', false, true)
        assert_false(empty(file_ck))
        assert_match('MoveDetailView(-1', file_ck.rhs)

        win_gotoid(state.blame_winid)
        assert_equal(1, getwininfo(state.detail_winid)[0].topline)
        blame.MoveDetailView(1, 3)
        assert_equal(4, getwininfo(state.detail_winid)[0].topline)
        assert_equal(state.blame_winid, win_getid())

        blame.MoveDetailView(-1, 2)
        assert_equal(2, getwininfo(state.detail_winid)[0].topline)
        assert_equal(state.blame_winid, win_getid())

        win_execute(state.detail_winid, 'normal! gg0')
        win_gotoid(state.file_winid)
        assert_equal(1, getwininfo(state.detail_winid)[0].topline)
        blame.MoveDetailView(1, 4)
        assert_equal(5, getwininfo(state.detail_winid)[0].topline)
        assert_equal(state.file_winid, win_getid())

        blame.MoveDetailView(-1, 2)
        assert_equal(3, getwininfo(state.detail_winid)[0].topline)
        assert_equal(state.file_winid, win_getid())

        blame.Close()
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
        TestBlameOpenPullRequest()
        TestBlameMoveDetailView()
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
