vim9script

import autoload 'gitu/core/git.vim'

def TestResolveRepoRootSyncInGitRepo()
    var temp_dir = printf('/tmp/test_git_core_%d_%d', getpid(), localtime())
    var nested_dir = temp_dir .. '/sub/nested'
    mkdir(nested_dir, 'p')
    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')

    try
        var expected_root = resolve(temp_dir)
        var res_root = git.ResolveRepoRootSync(temp_dir)
        assert_equal(expected_root, resolve(res_root.root))
        assert_equal('', res_root.error)

        var res_nested = git.ResolveRepoRootSync(nested_dir)
        assert_equal(expected_root, resolve(res_nested.root))
        assert_equal('', res_nested.error)
    finally
        delete(temp_dir, 'rf')
    endtry
enddef

def TestResolveRepoRootSyncOutsideGitRepo()
    var non_git_dir = printf('/tmp/test_non_git_core_%d_%d', getpid(), localtime())
    mkdir(non_git_dir, 'p')

    try
        var res = git.ResolveRepoRootSync(non_git_dir)
        assert_equal('', res.root)
        assert_true(res.error != '', 'Expected non-empty error message outside git repo')
    finally
        delete(non_git_dir, 'rf')
    endtry

    var empty_res = git.ResolveRepoRootSync('')
    assert_equal('', empty_res.root)
    assert_equal('Not a git repository.', empty_res.error)

    var missing_res = git.ResolveRepoRootSync(non_git_dir .. '/does_not_exist')
    assert_equal('', missing_res.root)
    assert_equal('Not a git repository.', missing_res.error)
enddef

def TestEnsureRepoRootInGitRepo()
    var temp_dir = printf('/tmp/test_git_ensure_%d_%d', getpid(), localtime())
    var nested_dir = temp_dir .. '/sub/nested'
    mkdir(nested_dir, 'p')
    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    var orig_cwd = getcwd()

    try
        var expected_root = resolve(temp_dir)
        messages clear
        var baseline_msgs = execute('messages')
        var root_explicit = git.EnsureRepoRoot(nested_dir)
        assert_equal(expected_root, resolve(root_explicit))
        assert_equal(baseline_msgs, execute('messages'))

        enew!
        execute 'cd ' .. fnameescape(nested_dir)
        messages clear
        baseline_msgs = execute('messages')
        var root_default = git.EnsureRepoRoot()
        assert_equal(expected_root, resolve(root_default))
        assert_equal(baseline_msgs, execute('messages'))
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def TestEnsureRepoRootOutsideGitRepo()
    var non_git_dir = printf('/tmp/test_non_git_ensure_%d_%d', getpid(), localtime())
    mkdir(non_git_dir, 'p')
    var orig_cwd = getcwd()

    try
        messages clear
        var root_explicit = git.EnsureRepoRoot(non_git_dir)
        assert_equal('', root_explicit)
        assert_match('git\|repository', execute('messages'))

        enew!
        execute 'cd ' .. fnameescape(non_git_dir)
        messages clear
        var root_default = git.EnsureRepoRoot()
        assert_equal('', root_default)
        assert_match('git\|repository', execute('messages'))
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(non_git_dir, 'rf')
    endtry
enddef

def RunAll()
    TestResolveRepoRootSyncInGitRepo()
    TestResolveRepoRootSyncOutsideGitRepo()
    TestEnsureRepoRootInGitRepo()
    TestEnsureRepoRootOutsideGitRepo()

    if len(v:errors) > 0
        for err in v:errors
            echomsg err
        endfor
        cquit!
    endif
    qall!
enddef

RunAll()
