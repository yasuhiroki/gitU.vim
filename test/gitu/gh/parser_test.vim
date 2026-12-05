vim9script

import autoload 'gitu/gh/parser.vim'

def TestNormalizeArgs()
    var r1 = parser.NormalizeArgs([])
    assert_equal('list', r1.mode)
    assert_equal('', r1.target)
    assert_equal([], r1.extra_args)

    var r2 = parser.NormalizeArgs(['list', '--state', 'all'])
    assert_equal('list', r2.mode)
    assert_equal('', r2.target)
    assert_equal(['--state', 'all'], r2.extra_args)

    var r3 = parser.NormalizeArgs(['show', '#42', '-R', 'owner/repo'])
    assert_equal('show', r3.mode)
    assert_equal('42', r3.target)
    assert_equal('owner/repo', r3.repo)

    var r4 = parser.NormalizeArgs(['105', '--owner', 'myorg'])
    assert_equal('show', r4.mode)
    assert_equal('105', r4.target)
    assert_equal('myorg', r4.owner)
enddef

def TestIssueParsingAndRendering()
    var json_lines = [
        '[',
        '  {"number": 12, "state": "OPEN", "title": "Fix crash on startup", "author": {"login": "alice"}, "labels": [{"name": "bug"}, {"name": "high"}]},',
        '  {"number": 9, "state": "CLOSED", "title": "Add docs", "author": {"login": "bob"}, "labels": []}',
        ']',
    ]
    var issues = parser.ParseIssueList(json_lines)
    assert_equal(2, len(issues))

    var rendered = parser.RenderIssueList(issues)
    assert_equal(2, len(rendered.lines))
    assert_match('^#12\s\+\[OPEN\]\s\+Fix crash on startup \[bug, high\] (@alice)$', rendered.lines[0])
    assert_match('^#9\s\+\[CLOSED\]\s\+Add docs (@bob)$', rendered.lines[1])
    assert_equal(12, rendered.line_map['1'].number)
    assert_equal(9, rendered.line_map['2'].number)

    var detail_json = [
        '{',
        '  "number": 12,',
        '  "state": "OPEN",',
        '  "title": "Fix crash on startup",',
        '  "author": {"login": "alice"},',
        '  "assignees": [{"login": "charlie"}],',
        '  "labels": [{"name": "bug"}],',
        '  "milestone": {"title": "v1.0"},',
        '  "createdAt": "2026-11-01T09:15:00Z",',
        '  "updatedAt": "2026-11-02T14:20:00Z",',
        '  "url": "https://github.com/owner/repo/issues/12",',
        '  "body": "Steps to reproduce:\n1. Run command\n2. Observe crash",',
        '  "comments": [',
        '    {"author": {"login": "dave"}, "createdAt": "2026-11-02T10:00:00Z", "body": "Working on a fix."}',
        '  ]',
        '}',
    ]
    var detail = parser.ParseIssueDetail(detail_json)
    var detail_lines = parser.RenderIssueDetail(detail)
    assert_true(index(detail_lines, 'Issue:     #12 [OPEN]') >= 0)
    assert_true(index(detail_lines, 'Title:     Fix crash on startup') >= 0)
    assert_true(index(detail_lines, 'Author:    @alice') >= 0)
    assert_true(index(detail_lines, 'Assignees: @charlie') >= 0)
    assert_true(index(detail_lines, 'Milestone: v1.0') >= 0)
    assert_true(index(detail_lines, 'Created:   2026-11-01 09:15Z') >= 0)
    assert_true(index(detail_lines, 'Updated:   2026-11-02 14:20Z') >= 0)
    assert_true(index(detail_lines, '--- Description ---') >= 0)
    assert_true(index(detail_lines, '--- Comments (1) ---') >= 0)
    assert_true(index(detail_lines, '@dave (2026-11-02 10:00Z):') >= 0)
    assert_true(index(detail_lines, '  Working on a fix.') >= 0)
enddef

def TestPrParsingAndRendering()
    var json_lines = [
        '[',
        '  {"number": 45, "state": "OPEN", "isDraft": true, "title": "WIP feature", "baseRefName": "main", "headRefName": "feat-x", "author": {"login": "alice"}, "labels": []},',
        '  {"number": 40, "state": "MERGED", "isDraft": false, "title": "Refactor core", "baseRefName": "main", "headRefName": "refactor", "author": {"login": "bob"}, "labels": [{"name": "clean"}]}',
        ']',
    ]
    var prs = parser.ParsePrList(json_lines)
    var rendered = parser.RenderPrList(prs)
    assert_equal(2, len(rendered.lines))
    assert_match('^#45\s\+\[DRAFT\]\s\+WIP feature (main <- feat-x) (@alice)$', rendered.lines[0])
    assert_match('^#40\s\+\[MERGED\]\s\+Refactor core (main <- refactor) \[clean\] (@bob)$', rendered.lines[1])

    var pr_detail_json = [
        '{',
        '  "number": 40,',
        '  "state": "MERGED",',
        '  "isDraft": false,',
        '  "title": "Refactor core",',
        '  "author": {"login": "bob"},',
        '  "baseRefName": "main",',
        '  "headRefName": "refactor",',
        '  "reviewDecision": "APPROVED",',
        '  "additions": 25,',
        '  "deletions": 10,',
        '  "changedFiles": 2,',
        '  "createdAt": "2026-11-01T08:00:00Z",',
        '  "updatedAt": "2026-11-01T12:00:00Z",',
        '  "url": "https://github.com/owner/repo/pull/40",',
        '  "body": "Refactored core modules.",',
        '  "comments": [],',
        '  "files": [',
        '    {"path": "autoload/a.vim", "additions": 15, "deletions": 5},',
        '    {"path": "autoload/b.vim", "additions": 10, "deletions": 5}',
        '  ]',
        '}',
    ]
    var pr_detail = parser.ParsePrDetail(pr_detail_json)
    var pr_rendered = parser.RenderPrDetail(pr_detail)
    assert_true(index(pr_rendered.lines, 'PR:        #40 [MERGED] (+25 / -10 in 2 files)') >= 0)
    assert_true(index(pr_rendered.lines, 'Branch:    main <- refactor') >= 0)
    assert_true(index(pr_rendered.lines, 'Review:    APPROVED') >= 0)
    assert_true(index(pr_rendered.lines, 'Created:   2026-11-01 08:00Z') >= 0)
    assert_true(index(pr_rendered.lines, 'Updated:   2026-11-01 12:00Z') >= 0)
    assert_true(index(pr_rendered.lines, '--- Files ---') >= 0)
    assert_equal(2, len(keys(pr_rendered.file_map)))

    var diff_lines = [
        'diff --git a/autoload/a.vim b/autoload/a.vim',
        '--- a/autoload/a.vim',
        '+++ b/autoload/a.vim',
        '@@ -1 +1 @@',
        '-old a',
        '+new a',
        'diff --git a/autoload/b.vim b/autoload/b.vim',
        '--- a/autoload/b.vim',
        '+++ b/autoload/b.vim',
        '@@ -1 +1 @@',
        '-old b',
        '+new b',
    ]
    var filtered = parser.FilterDiffByFile(diff_lines, 'autoload/b.vim')
    assert_equal(6, len(filtered))
    assert_equal('+new b', filtered[5])
enddef

def TestProjectParsingAndRendering()
    var proj_list_json = [
        '{',
        '  "projects": [',
        '    {"number": 1, "title": "Q4 Roadmap", "closed": false, "items": {"totalCount": 3}, "owner": {"login": "yasuhiroki"}, "url": "https://github.com/users/yasuhiroki/projects/1"}',
        '  ]',
        '}',
    ]
    var projects = parser.ParseProjectList(proj_list_json)
    assert_equal(1, len(projects))
    var rendered_list = parser.RenderProjectList(projects)
    assert_match('^#1\s\+\[OPEN\]\s\+Q4 Roadmap (3 items) (@yasuhiroki)$', rendered_list.lines[0])

    var proj_detail_json = [
        '{',
        '  "number": 1,',
        '  "title": "Q4 Roadmap",',
        '  "closed": false,',
        '  "shortDescription": "Main milestones",',
        '  "readme": "Project overview text",',
        '  "owner": {"login": "yasuhiroki"},',
        '  "items": {"totalCount": 1},',
        '  "url": "https://github.com/users/yasuhiroki/projects/1"',
        '}',
    ]
    var items_json = [
        '{',
        '  "items": [',
        '    {',
        '      "status": "In Progress",',
        '      "title": "Add gh integration",',
        '      "assignees": ["yasuhiroki"],',
        '      "labels": ["feature"],',
        '      "content": {',
        '        "type": "Issue",',
        '        "number": 55,',
        '        "title": "Add gh integration",',
        '        "repository": "yasuhiroki/gitU.vim",',
        '        "url": "https://github.com/yasuhiroki/gitU.vim/issues/55",',
        '        "body": "Support issue, pr, project in GitU."',
        '      }',
        '    }',
        '  ]',
        '}',
    ]
    var proj_detail = parser.ParseProjectDetail(proj_detail_json)
    var proj_items = parser.ParseProjectItems(items_json)
    var rendered_detail = parser.RenderProjectDetail(proj_detail, proj_items)
    assert_true(index(rendered_detail.lines, 'Project:     #1 [OPEN]') >= 0)
    assert_true(index(rendered_detail.lines, '--- Readme ---') >= 0)
    assert_true(index(rendered_detail.lines, '--- Items (1) ---') >= 0)
    assert_equal(1, len(keys(rendered_detail.item_map)))

    var item_lines = parser.RenderProjectItemDetail(proj_items[0])
    assert_true(index(item_lines, 'Item:       #55 Add gh integration') >= 0)
    assert_true(index(item_lines, 'Type:       Issue') >= 0)
    assert_true(index(item_lines, 'Status:     In Progress') >= 0)
    assert_true(index(item_lines, 'Support issue, pr, project in GitU.') >= 0)
enddef

def TestDetailMarkdownSyntax()
    filetype plugin on
    syntax on
    enew!
    setlocal buftype=nofile bufhidden=wipe noswapfile
    setlocal filetype=markdown.gitu-gh-detail

    var lines = [
        'Issue:     #12 [OPEN]',
        'Created:   2026-11-01 09:15Z',
        '',
        '--- Description ---',
        '# Heading 1',
        'Text with **bold** and `inline_code` and #34',
        '> blockquote',
        '```vim',
        'echo 1',
        '```',
        '',
        '--- Comments (1) ---',
        '@dave (2026-11-02 10:00Z):',
        '  ## Subheading',
        '  - list item with **bold**',
        '',
        '--- Files ---',
        'M	autoload/a.vim (+15/-5)',
    ]
    setline(1, lines)
    redraw!

    assert_equal(1, get(b:, 'did_gitu_gh_detail_ftplugin', 0))
    assert_equal('gitu-gh-detail', get(b:, 'current_syntax', ''))
    assert_equal('GitUGhHeader', synIDattr(synID(1, 1, 1), 'name'))
    assert_equal('GitUGhDivider', synIDattr(synID(4, 1, 1), 'name'))
    assert_equal('markdownH1', synIDattr(synID(5, 3, 1), 'name'))
    assert_equal('markdownBold', synIDattr(synID(6, 13, 1), 'name'))
    assert_equal('markdownCode', synIDattr(synID(6, 25, 1), 'name'))
    assert_equal('GitUGhNumber', synIDattr(synID(6, 42, 1), 'name'))
    assert_equal('markdownBlockquote', synIDattr(synID(7, 1, 1), 'name'))
    assert_equal('markdownCodeBlock', synIDattr(synID(9, 1, 1), 'name'))
    assert_equal('GitUGhAuthor', synIDattr(synID(13, 1, 1), 'name'))
    assert_equal('GitUGhCommentDate', synIDattr(synID(13, 7, 1), 'name'))
    assert_equal('markdownH2', synIDattr(synID(14, 6, 1), 'name'))
    assert_equal('markdownListMarker', synIDattr(synID(15, 3, 1), 'name'))
    assert_equal('markdownBold', synIDattr(synID(15, 22, 1), 'name'))
    assert_equal('GitUGhStatusModified', synIDattr(synID(18, 1, 1), 'name'))
    bwipeout!
enddef

def TestCommitPullsParsing()
    assert_equal([], parser.NormalizeCommitPulls(parser.ParseCommitPulls([])))
    assert_equal([], parser.NormalizeCommitPulls(parser.ParseCommitPulls(['invalid json'])))

    var single_open = parser.ParseCommitPulls([
        '[{"number": 12, "state": "open", "merged_at": null}]',
    ])
    assert_equal(1, len(single_open))
    var norm_single = parser.NormalizeCommitPulls(single_open)
    assert_equal(1, len(norm_single))
    assert_equal(12, norm_single[0].number)
    assert_equal('OPEN', norm_single[0].state)

    var multi = parser.ParseCommitPulls([
        '[',
        '  {"number": 50, "state": "closed", "merged_at": null, "title": "Closed PR", "user": {"login": "bob"}, "base": {"ref": "main"}, "head": {"ref": "old-feat"}, "html_url": "https://github.com/owner/repo/pull/50"},',
        '  {"number": 55, "state": "closed", "merged_at": "2026-11-01T10:00:00Z", "title": "Merged PR", "user": {"login": "alice"}, "base": {"ref": "main"}, "head": {"ref": "feat-55"}, "html_url": "https://github.com/owner/repo/pull/55"}',
        ']',
    ])
    assert_equal(2, len(multi))

    var normalized = parser.NormalizeCommitPulls(multi)
    assert_equal(2, len(normalized))
    assert_equal(55, normalized[0].number)
    assert_equal('MERGED', normalized[0].state)
    assert_equal('alice', normalized[0].author.login)
    assert_equal('main', normalized[0].baseRefName)
    assert_equal('feat-55', normalized[0].headRefName)
    assert_equal('https://github.com/owner/repo/pull/55', normalized[0].url)

    assert_equal(50, normalized[1].number)
    assert_equal('CLOSED', normalized[1].state)
    assert_equal('bob', normalized[1].author.login)
    assert_equal('main', normalized[1].baseRefName)
    assert_equal('old-feat', normalized[1].headRefName)
    assert_equal('https://github.com/owner/repo/pull/50', normalized[1].url)
enddef

def RunAll()
    TestNormalizeArgs()
    TestIssueParsingAndRendering()
    TestPrParsingAndRendering()
    TestProjectParsingAndRendering()
    TestDetailMarkdownSyntax()
    TestCommitPullsParsing()

    if len(v:errors) > 0
        for err in v:errors
            echomsg err
        endfor
        cquit!
    endif
    qall!
enddef

RunAll()
