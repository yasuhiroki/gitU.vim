vim9script

import autoload 'gitu/log/github.vim'

def TestParseGitHubRepoUrl()
    assert_equal('https://github.com/yasuhiroki/gitU.vim', github.ParseGitHubRepoUrl('git@github.com:yasuhiroki/gitU.vim.git'))
    assert_equal('https://github.com/yasuhiroki/gitU.vim', github.ParseGitHubRepoUrl('git@github.com:yasuhiroki/gitU.vim'))
    assert_equal('https://github.com/yasuhiroki/gitU.vim', github.ParseGitHubRepoUrl('https://github.com/yasuhiroki/gitU.vim.git'))
    assert_equal('https://github.com/yasuhiroki/gitU.vim', github.ParseGitHubRepoUrl('https://github.com/yasuhiroki/gitU.vim'))
    assert_equal('https://github.com/yasuhiroki/gitU.vim', github.ParseGitHubRepoUrl('ssh://git@github.com/yasuhiroki/gitU.vim.git'))
    assert_equal('https://github.com/yasuhiroki/gitU.vim', github.ParseGitHubRepoUrl('git://github.com/yasuhiroki/gitU.vim.git'))

    assert_equal('', github.ParseGitHubRepoUrl('git@gitlab.com:user/repo.git'))
    assert_equal('', github.ParseGitHubRepoUrl('https://example.com/repo.git'))
    assert_equal('', github.ParseGitHubRepoUrl(''))
enddef

def TestExtractPrNumber()
    assert_equal('123', github.ExtractPrNumber('Merge pull request #123 from user/branch'))
    assert_equal('456', github.ExtractPrNumber('feat(log): copy hash (#456)'))
    assert_equal('789', github.ExtractPrNumber("Title line (#789)\n\nDetailed commit message body"))
    assert_equal('12', github.ExtractPrNumber("Merge pull request #12\n\nBranch merge"))
    assert_equal('', github.ExtractPrNumber('regular commit without PR reference'))
enddef

def TestResolvePrUrl()
    var temp_dir = fnamemodify('./tmp/test_github_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    system('git -C ' .. fnameescape(temp_dir) .. ' init -b main')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.name "Test"')
    system('git -C ' .. fnameescape(temp_dir) .. ' config user.email "test@example.com"')

    var file_path = temp_dir .. '/test.txt'
    writefile(['hello'], file_path)
    system('git -C ' .. fnameescape(temp_dir) .. ' add test.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "feat: new feature (#42)"')

    var hash = trim(system('git -C ' .. fnameescape(temp_dir) .. ' rev-parse HEAD'))
    var url = github.ResolvePrUrl(temp_dir, 'https://github.com/owner/repo', hash)
    assert_equal('https://github.com/owner/repo/pull/42', url)

    writefile(['world'], file_path)
    system('git -C ' .. fnameescape(temp_dir) .. ' add test.txt')
    system('git -C ' .. fnameescape(temp_dir) .. ' commit -m "chore: no pr"')
    var hash2 = trim(system('git -C ' .. fnameescape(temp_dir) .. ' rev-parse HEAD'))
    var fallback_url = github.ResolvePrUrl(temp_dir, 'https://github.com/owner/repo', hash2)
    assert_true(stridx(fallback_url, 'https://github.com/owner/repo/pulls?q=is%3Apr+') == 0)

    delete(temp_dir, 'rf')
enddef

def TestResolvePrNumber()
    var temp_dir = fnamemodify('./tmp/test_github_prnum_' .. getpid() .. '_' .. localtime(), ':p')
    mkdir(temp_dir, 'p')

    try
        system(['git', '-C', temp_dir, 'init', '-b', 'main'])
        system(['git', '-C', temp_dir, 'config', 'user.name', 'Test'])
        system(['git', '-C', temp_dir, 'config', 'user.email', 'test@example.com'])

        var file_path = temp_dir .. '/test.txt'
        writefile(['base'], file_path)
        system(['git', '-C', temp_dir, 'add', 'test.txt'])
        system(['git', '-C', temp_dir, 'commit', '-m', 'feat: new feature (#42)'])
        var squash_hash = trim(system(['git', '-C', temp_dir, 'rev-parse', 'HEAD']))
        assert_equal('42', github.ResolvePrNumber(temp_dir, squash_hash))

        system(['git', '-C', temp_dir, 'checkout', '-b', 'feat'])
        writefile(['feat'], temp_dir .. '/feat.txt')
        system(['git', '-C', temp_dir, 'add', 'feat.txt'])
        system(['git', '-C', temp_dir, 'commit', '-m', 'feat: branch commit'])
        var branch_hash = trim(system(['git', '-C', temp_dir, 'rev-parse', 'HEAD']))

        system(['git', '-C', temp_dir, 'checkout', 'main'])
        system(['git', '-C', temp_dir, 'merge', '--no-ff', 'feat', '-m', 'Merge pull request #77 from user/feat'])
        assert_equal('77', github.ResolvePrNumber(temp_dir, branch_hash))

        writefile(['direct'], file_path)
        system(['git', '-C', temp_dir, 'add', 'test.txt'])
        system(['git', '-C', temp_dir, 'commit', '-m', 'chore: no pr'])
        var regular_hash = trim(system(['git', '-C', temp_dir, 'rev-parse', 'HEAD']))
        assert_equal('', github.ResolvePrNumber(temp_dir, regular_hash))
    finally
        delete(temp_dir, 'rf')
    endtry
enddef

def RunAll()
    TestParseGitHubRepoUrl()
    TestExtractPrNumber()
    TestResolvePrUrl()
    TestResolvePrNumber()

    var errors = v:errors
    if len(errors) > 0
        for err in errors
            echomsg err
        endfor
        cquit!
    else
        echomsg 'All github tests passed!'
        qall!
    endif
enddef

RunAll()
