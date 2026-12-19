vim9script

import autoload 'gitu/commit/view.vim' as commit
import autoload 'gitu/cmd/proxy.vim' as cmd
import autoload 'gitu/status/view.vim' as status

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

def TestCommitWriteAndQuit()
    var temp_dir = fnamemodify('./tmp/test_commit_wq_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.name "Test"')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.email "test@example.com"')

    writefile(['first line'], temp_dir .. '/file.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' add file.txt')

    try
        execute 'edit ' .. fnameescape(temp_dir .. '/file.txt')
        commit.Open()

        var ok = WaitFor((): bool => &filetype == 'gitcommit', 3000)
        assert_true(ok, 'Timed out waiting for gitcommit editor tab')

        setline(1, 'feat: add file.txt')
        wq

        ok = WaitFor((): bool => {
            var log_out = system('git -C ' .. fnameescape(temp_dir) .. ' log --oneline')
            return stridx(log_out, 'feat: add file.txt') >= 0
        }, 3000)
        assert_true(ok, 'Expected commit to be created after :wq')
        sleep 100m
    finally
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def TestGitUCommitProxy()
    var temp_dir = fnamemodify('./tmp/test_gitu_commit_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.name "Test"')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.email "test@example.com"')

    writefile(['hello proxy'], temp_dir .. '/hello.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' add hello.txt')

    try
        execute 'edit ' .. fnameescape(temp_dir .. '/hello.txt')
        cmd.Execute('commit')

        var ok = WaitFor((): bool => &filetype == 'gitcommit', 3000)
        assert_true(ok, 'Expected :GitU commit to open commit editor tab')

        setline(1, 'feat: via gitu commit')
        wq

        ok = WaitFor((): bool => {
            var log_out = system('git -C ' .. fnameescape(temp_dir) .. ' log --oneline')
            return stridx(log_out, 'feat: via gitu commit') >= 0
        }, 3000)
        assert_true(ok, 'Expected commit to be created from :GitU commit after :wq')
        sleep 100m
    finally
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def TestCommitWithTemplateConfig()
    var temp_dir = fnamemodify('./tmp/test_commit_tmpl_view_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.name "Test"')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.email "test@example.com"')

    var tmpl_file = temp_dir .. '/template.md'
    writefile(['', '# feat: new feature', '# fix: bug fix'], tmpl_file)
    system('git -C ' .. fnameescape(temp_dir) .. ' config commit.template ' .. fnameescape(tmpl_file))

    writefile(['sample code'], temp_dir .. '/code.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' add code.txt')

    try
        execute 'edit ' .. fnameescape(temp_dir .. '/code.txt')
        commit.Open()

        var ok = WaitFor((): bool => &filetype == 'gitcommit', 3000)
        assert_true(ok, 'Expected commit editor tab to open')

        assert_equal('', getline(1))
        assert_equal('# feat: new feature', getline(2))
        assert_equal(1, line('.'))

        setline(1, 'feat: implemented template feature')
        wq

        ok = WaitFor((): bool => {
            var log_out = system('git -C ' .. fnameescape(temp_dir) .. ' log --oneline')
            return stridx(log_out, 'feat: implemented template feature') >= 0
        }, 3000)
        assert_true(ok, 'Expected commit with template to be created after :wq')
        sleep 100m
    finally
        silent! bdelete!
        delete(temp_dir, 'rf')
    endtry
enddef

def TestCommitNotGitRepo()
    var temp_dir = printf('/tmp/test_commit_nongit_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')
    var orig_cwd = getcwd()

    try
        enew!
        execute 'cd ' .. fnameescape(temp_dir)
        var tabs_before = tabpagenr('$')
        var orig_bufnr = bufnr('%')

        messages clear
        commit.Open()

        assert_equal(tabs_before, tabpagenr('$'), 'Should not open tab outside git repository')
        assert_equal(orig_bufnr, bufnr('%'), 'Should stay in original buffer outside git repository')
        assert_notequal('gitcommit', &filetype)
        assert_match('git\|repository', execute('messages'))
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestStatusCcOpensCommitAndLoadsStatusAsync()
    var temp_dir = printf('/tmp/test_status_cc_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    system(['git', '-C', temp_dir, 'init', '-b', 'main'])
    system(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    system(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])
    system(['git', '-C', temp_dir, 'config', 'commit.template', ''])

    writefile(['staged content'], temp_dir .. '/staged.txt')
    system(['git', '-C', temp_dir, 'add', 'staged.txt'])

    var orig_cwd = getcwd()
    try
        execute 'cd ' .. fnameescape(temp_dir)
        status.Open()

        var st = status.GetState()
        var loaded_ok = WaitFor((): bool => len(keys(st.line_map)) > 0, 3000)
        assert_true(loaded_ok, 'Timed out waiting for status to load')

        status.OpenCommit()
        assert_equal('gitcommit', &filetype)
        assert_equal(1, line('.'))

        var async_ok = WaitFor((): bool => {
            var lines = getline(1, '$')
            return len(filter(copy(lines), (_, l: string): bool => stridx(l, 'Changes to be committed:') >= 0)) > 0
        }, 3000)
        assert_true(async_ok, 'Expected async git status lines to populate commit buffer')
        assert_false(&modified, 'Async status insertion should preserve nomodified when buffer is untouched')

        setline(1, 'feat: commit from status cc')
        wq

        var committed_ok = WaitFor((): bool => {
            var log_out = system('git -C ' .. fnameescape(temp_dir) .. ' log --oneline')
            return stridx(log_out, 'feat: commit from status cc') >= 0
        }, 3000)
        assert_true(committed_ok, 'Expected commit to succeed after :wq')
        status.Close()
    finally
        silent! bdelete!
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestCommitFixupReword()
    var temp_dir = printf('/tmp/test_commit_reword_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')

    system(['git', '-C', temp_dir, 'init', '-b', 'main'])
    system(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
    system(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])
    system(['git', '-C', temp_dir, 'config', 'commit.template', ''])

    writefile(['base'], temp_dir .. '/file.txt')
    system(['git', '-C', temp_dir, 'add', 'file.txt'])
    system(['git', '-C', temp_dir, 'commit', '-m', 'feat: original subject', '-m', 'original body'])
    var target_hash = trim(join(systemlist(['git', '-C', temp_dir, 'rev-parse', 'HEAD']), ''))

    writefile(['base', 'staged'], temp_dir .. '/file.txt')
    system(['git', '-C', temp_dir, 'add', 'file.txt'])

    var orig_cwd = getcwd()
    try
        execute 'cd ' .. fnameescape(temp_dir)

        var tabs_before = tabpagenr('$')
        commit.Open('--fixup=reword:nonexistent_rev')
        assert_equal(tabs_before, tabpagenr('$'), 'Invalid reword target should not open a tab')

        commit.Open('--fixup=reword:' .. target_hash)
        var ok = WaitFor((): bool => &filetype == 'gitcommit', 3000)
        assert_true(ok, 'Timed out waiting for reword commit editor tab')
        assert_equal('amend! feat: original subject', getline(1))
        assert_equal(3, line('.'))

        q!
        sleep 100m
        assert_equal(1, len(systemlist(['git', '-C', temp_dir, 'log', '--oneline'])))

        commit.Open('--fixup=reword:' .. target_hash)
        ok = WaitFor((): bool => &filetype == 'gitcommit', 3000)
        assert_true(ok, 'Timed out waiting for reword commit editor tab')

        setline(3, 'feat: reworded subject')
        setline(5, 'reworded body')
        wq

        ok = WaitFor((): bool => {
            var subjects = systemlist(['git', '-C', temp_dir, 'log', '-n', '1', '--pretty=format:%s'])
            return !empty(subjects) && subjects[0] == 'amend! feat: original subject'
        }, 3000)
        assert_true(ok, 'Expected amend! commit to be created after :wq')

        var body = trim(join(systemlist(['git', '-C', temp_dir, 'log', '-n', '1', '--format=%B']), "\n"))
        assert_equal("amend! feat: original subject\n\nfeat: reworded subject\n\nreworded body", body)
        assert_true(empty(systemlist(['git', '-C', temp_dir, 'diff-tree', '--no-commit-id', '--name-only', '-r', 'HEAD'])), 'Reword commit must not include file changes')
        assert_equal(['file.txt'], systemlist(['git', '-C', temp_dir, 'diff', '--cached', '--name-only']), 'Staged changes must remain staged')
    finally
        silent! bdelete!
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def RunAll()
    TestCommitWriteAndQuit()
    TestGitUCommitProxy()
    TestCommitWithTemplateConfig()
    TestCommitNotGitRepo()
    TestStatusCcOpensCommitAndLoadsStatusAsync()
    TestCommitFixupReword()

    var errors = v:errors
    if len(errors) > 0
        for err in errors
            echomsg err
        endfor
        cquit!
    else
        echomsg 'All commit view tests passed!'
        qall!
    endif
enddef

RunAll()
