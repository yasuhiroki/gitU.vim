vim9script

import autoload 'gitu/show/parser.vim'

def TestParseFileEntry()
    assert_equal({
        status: 'M',
        old_file: 'README.md',
        file: 'README.md',
        is_binary: false,
    }, parser.ParseFileEntry("M\tREADME.md"))

    assert_equal({
        status: 'M',
        old_file: 'README.md',
        file: 'README.md',
        is_binary: false,
    }, parser.ParseFileEntry("M\tREADME.md (+10/-2)"))

    assert_equal({
        status: 'A',
        old_file: '',
        file: 'autoload/gitu/show/view.vim',
        is_binary: false,
    }, parser.ParseFileEntry("A\tautoload/gitu/show/view.vim (+42/-0)"))

    assert_equal({
        status: 'D',
        old_file: 'old.txt',
        file: 'old.txt',
        is_binary: false,
    }, parser.ParseFileEntry("D\told.txt (+0/-5)"))

    assert_equal({
        status: 'R',
        old_file: 'old_name.txt',
        file: 'new_name.txt',
        is_binary: false,
    }, parser.ParseFileEntry("R100\told_name.txt\tnew_name.txt (+5/-1)"))

    assert_equal({
        status: 'C',
        old_file: 'src.txt',
        file: 'dst.txt',
        is_binary: false,
    }, parser.ParseFileEntry("C090\tsrc.txt\tdst.txt"))

    assert_equal({
        status: 'M',
        old_file: 'assets/logo.png',
        file: 'assets/logo.png',
        is_binary: true,
    }, parser.ParseFileEntry("M\tassets/logo.png (binary)"))

    assert_equal({
        status: 'M',
        old_file: 'dir/space name 新規.txt',
        file: 'dir/space name 新規.txt',
        is_binary: false,
    }, parser.ParseFileEntry("M\tdir/space name 新規.txt (+1/-1)"))

    assert_equal({}, parser.ParseFileEntry('Author: test <test@example.com>'))
    assert_equal({}, parser.ParseFileEntry('--- Files (2 files, +1/-1) ---'))
    assert_equal({}, parser.ParseFileEntry(''))
enddef

def TestBuildFileLineMap()
    var lines = [
        'Commit: abcdef1234567890',
        'Author: Alice <alice@example.com>',
        'Parent: 1111111222222222',
        '',
        "M\tnot_a_file_in_message.txt",
        '',
        '--- Files (2 files, +3/-1) ---',
        "M\talpha.txt (+2/-1)",
        "A\tbeta.txt (+1/-0)",
    ]
    var line_map = parser.BuildFileLineMap(lines)
    assert_equal(2, len(line_map))
    assert_false(has_key(line_map, '5'))
    assert_equal('alpha.txt', line_map['8'].file)
    assert_equal('M', line_map['8'].status)
    assert_equal('beta.txt', line_map['9'].file)
    assert_equal('A', line_map['9'].status)
    assert_equal('', line_map['9'].old_file)
enddef

def TestExtractCommitMeta()
    var normal = [
        'Commit: abcdef1234567890abcdef1234567890abcdef12 (HEAD -> main)',
        'Author: Alice <alice@example.com>',
        'Date:   2026-12-26 03:00:00 +0900',
        'Parent: 1111111222222222333333344444444555555556',
        '',
        'Commit: deadbeef should be ignored in body',
    ]
    assert_equal({
        hash: 'abcdef1234567890abcdef1234567890abcdef12',
        parent_hash: '1111111222222222333333344444444555555556',
        stash_ref: '',
    }, parser.ExtractCommitMeta(normal))

    var merge_commit = [
        'Commit: aaaaaaa1111111',
        'Parent: bbbbbbb2222222 ccccccc3333333',
        '',
        'Merge branch feature',
    ]
    assert_equal({
        hash: 'aaaaaaa1111111',
        parent_hash: 'bbbbbbb2222222',
        stash_ref: '',
    }, parser.ExtractCommitMeta(merge_commit))

    var root_commit = [
        'Commit: 1234567',
        'Parent: ',
        '',
        'Initial commit',
    ]
    assert_equal({
        hash: '1234567',
        parent_hash: '',
        stash_ref: '',
    }, parser.ExtractCommitMeta(root_commit))

    var stash_commit = [
        'Stash: stash@{0}',
        'Commit: 9c69077abcdef',
        'Author: Alice <alice@example.com>',
        '',
        'On main: my stash',
    ]
    assert_equal({
        hash: '9c69077abcdef',
        parent_hash: '',
        stash_ref: 'stash@{0}',
    }, parser.ExtractCommitMeta(stash_commit))
enddef

def TestComplete()
    var temp_dir = printf('/tmp/test_show_complete_%d_%d', getpid(), localtime())
    mkdir(temp_dir, 'p')
    var orig_cwd = getcwd()

    try
        systemlist(['git', '-C', temp_dir, 'init', '-b', 'main'])
        systemlist(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
        systemlist(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])
        writefile(['hello'], temp_dir .. '/a.txt')
        systemlist(['git', '-C', temp_dir, 'add', 'a.txt'])
        systemlist(['git', '-C', temp_dir, 'commit', '-m', 'init'])
        systemlist(['git', '-C', temp_dir, 'branch', 'feat-show'])
        systemlist(['git', '-C', temp_dir, 'tag', 'v1.0'])

        execute 'cd ' .. fnameescape(temp_dir)
        var all = parser.Complete('', 'GitUShow ', 9)
        assert_equal('HEAD', all[0])
        assert_true(index(all, 'main') >= 0)
        assert_true(index(all, 'feat-show') >= 0)
        assert_true(index(all, 'v1.0') >= 0)

        var filtered = parser.Complete('feat-', 'GitUShow feat-', 14)
        assert_equal(['feat-show'], filtered)
    finally
        execute 'cd ' .. fnameescape(orig_cwd)
        delete(temp_dir, 'rf')
    endtry
enddef

def RunAll()
    TestParseFileEntry()
    TestBuildFileLineMap()
    TestExtractCommitMeta()
    TestComplete()

    var errors = v:errors
    if len(errors) > 0
        for err in errors
            echomsg err
        endfor
        cquit!
    else
        echomsg 'All show parser tests passed!'
        qall!
    endif
enddef

RunAll()
