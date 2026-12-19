vim9script

var completion_candidates: list<string> = [
    '--amend',
    '--fixup=reword:',
    '-a',
    '--all',
    '-v',
    '--verbose',
    '-t',
    '--template',
    '--no-verify',
    '-s',
    '--signoff',
    '--allow-empty',
]

export def FilterCommitMessage(lines: list<string>, comment_char: string = '#'): list<string>
    var cleaned: list<string> = []
    var active_char: string = comment_char != '' ? escape(comment_char, '\*^$.~[]') : '#'
    var comment_pattern: string = '^\s*' .. active_char
    var scissors_pattern: string = '^\s*' .. active_char .. '\s*-\+\s*>8\s*-\+'

    for line in lines
        if line =~ scissors_pattern
            break
        endif
        if line !~ comment_pattern
            add(cleaned, line)
        endif
    endfor

    while len(cleaned) > 0 && cleaned[0] =~ '^\s*$'
        remove(cleaned, 0)
    endwhile

    while len(cleaned) > 0 && cleaned[-1] =~ '^\s*$'
        remove(cleaned, -1)
    endwhile

    return cleaned
enddef

export def ExtractFixupRewordTarget(extra_args: list<string>): string
    for idx in range(len(extra_args))
        var arg: string = extra_args[idx]
        if arg =~# '^--fixup=reword:'
            return arg[len('--fixup=reword:') :]
        elseif arg == '--fixup' && idx + 1 < len(extra_args) && extra_args[idx + 1] =~# '^reword:'
            return extra_args[idx + 1][len('reword:') :]
        endif
    endfor
    return ''
enddef

export def RequiresStagedChanges(extra_args: list<string>): bool
    var is_amend: bool = index(extra_args, '--amend') >= 0
    var is_all: bool = index(extra_args, '-a') >= 0 || index(extra_args, '--all') >= 0
    var is_empty_ok: bool = index(extra_args, '--allow-empty') >= 0
    var is_reword: bool = ExtractFixupRewordTarget(extra_args) != ''
    return !is_amend && !is_all && !is_empty_ok && !is_reword
enddef

export def ExtractTemplatePath(extra_args: list<string>): string
    for idx in range(len(extra_args))
        var arg = extra_args[idx]
        if arg =~# '^--template='
            return split(arg, '=')[1]
        elseif (arg == '-t' || arg == '--template') && idx + 1 < len(extra_args)
            return extra_args[idx + 1]
        endif
    endfor
    return ''
enddef

def ResolveTemplateFromValue(repo_root: string, raw_path: string): string
    if raw_path == ''
        return ''
    endif
    var expanded: string = expand(raw_path)
    if filereadable(expanded)
        return expanded
    elseif filereadable(repo_root .. '/' .. raw_path)
        return repo_root .. '/' .. raw_path
    endif
    return expanded
enddef

def NormalizeCommentChar(raw_char: string): string
    if raw_char != '' && raw_char != 'auto'
        return raw_char
    endif
    return '#'
enddef

def IsTruthyGitBool(raw_val: string): bool
    var lowered: string = tolower(trim(raw_val))
    return lowered == 'true' || lowered == '1' || lowered == 'yes' || lowered == 'on'
enddef

def ResolveGitPath(repo_root: string, path: string): string
    var trimmed: string = trim(path)
    if trimmed != '' && !filereadable(trimmed)
        return repo_root .. '/' .. trimmed
    endif
    return trimmed
enddef

def ReadCommitConfig(repo_root: string): dict<string>
    var cfg: dict<string> = {
        comment_char: '#',
        template: '',
        verbose: '',
    }
    var lines: list<string> = systemlist([
        'git', '-C', repo_root, 'config', '--get-regexp',
        '^(core\.commentchar|commit\.template|commit\.verbose)$',
    ])
    if v:shell_error != 0
        return cfg
    endif
    for line in lines
        var space_idx: number = stridx(line, ' ')
        var key: string = space_idx >= 0 ? line[0 : space_idx - 1] : line
        var val: string = space_idx >= 0 ? line[space_idx + 1 :] : ''
        if key ==# 'core.commentchar'
            cfg.comment_char = NormalizeCommentChar(trim(val))
        elseif key ==# 'commit.template'
            cfg.template = trim(val)
        elseif key ==# 'commit.verbose'
            cfg.verbose = space_idx < 0 ? 'true' : trim(val)
        endif
    endfor
    return cfg
enddef

export def ResolveTemplatePath(repo_root: string, extra_args: list<string> = []): string
    var cli_path: string = ExtractTemplatePath(extra_args)
    if cli_path != ''
        return ResolveTemplateFromValue(repo_root, cli_path)
    endif

    var config_lines: list<string> = systemlist(['git', '-C', repo_root, 'config', '--path', '--get', 'commit.template'])
    if v:shell_error == 0 && !empty(config_lines)
        return ResolveTemplateFromValue(repo_root, trim(config_lines[-1]))
    endif

    return ''
enddef

export def ResolveCommentChar(repo_root: string): string
    var lines: list<string> = systemlist(['git', '-C', repo_root, 'config', '--get', 'core.commentChar'])
    if v:shell_error == 0 && !empty(lines)
        return NormalizeCommentChar(trim(lines[-1]))
    endif
    return '#'
enddef

export def FormatStatusComments(status_lines: list<string>, comment_char: string): list<string>
    var result: list<string> = []
    for line in status_lines
        add(result, line == '' ? comment_char : comment_char .. ' ' .. line)
    endfor
    return result
enddef

export def FormatVerboseDiffSection(diff_lines: list<string>, comment_char: string): list<string>
    var section: list<string> = [
        comment_char .. ' ------------------------ >8 ------------------------',
        comment_char .. ' Do not modify or remove the line above.',
        comment_char .. ' Everything below it will be ignored.',
    ]
    if !empty(diff_lines)
        extend(section, diff_lines)
    endif
    return section
enddef

export def BuildCommitInitialState(repo_root: string, extra_args: list<string> = []): dict<any>
    var cfg: dict<string> = ReadCommitConfig(repo_root)
    var c: string = cfg.comment_char
    var lines: list<string> = []
    var is_amend: bool = index(extra_args, '--amend') >= 0
    var reword_target: string = ExtractFixupRewordTarget(extra_args)
    var cursor_line: number = 1
    var source: string = ''
    var sha: string = ''
    var hook_path: string = ''

    if reword_target != ''
        var reword_lines: list<string> = systemlist(['git', '-C', repo_root, 'log', '-n', '1', '--format=%H%n%s%n%B', reword_target])
        if v:shell_error != 0 || empty(reword_lines)
            return {
                lines: [],
                comment_char: c,
                is_amend: false,
                reword_target: reword_target,
                is_verbose: false,
                cursor_line: 1,
                status_placeholder: '',
                error: 'Failed to resolve commit for reword: ' .. reword_target,
            }
        endif
        source = 'commit'
        sha = trim(reword_lines[0])
        var subject: string = len(reword_lines) > 1 ? reword_lines[1] : ''
        var msg_lines: list<string> = len(reword_lines) > 2 ? reword_lines[2 :] : []
        while len(msg_lines) > 0 && msg_lines[0] =~ '^\s*$'
            remove(msg_lines, 0)
        endwhile
        while len(msg_lines) > 0 && msg_lines[-1] =~ '^\s*$'
            remove(msg_lines, -1)
        endwhile
        if len(msg_lines) > 0 && stridx(msg_lines[0], 'amend! ') == 0
            remove(msg_lines, 0)
            while len(msg_lines) > 0 && msg_lines[0] =~ '^\s*$'
                remove(msg_lines, 0)
            endwhile
        endif
        lines = ['amend! ' .. subject, ''] + msg_lines
        add(lines, '')
        cursor_line = len(lines) >= 3 ? 3 : 1
        var hook_lines: list<string> = systemlist(['git', '-C', repo_root, 'rev-parse', '--git-path', 'hooks/prepare-commit-msg'])
        if v:shell_error == 0 && !empty(hook_lines)
            hook_path = ResolveGitPath(repo_root, hook_lines[0])
        endif
    elseif is_amend
        source = 'commit'
        var amend_lines: list<string> = systemlist(['git', '-C', repo_root, 'log', '-n', '1', '--format=%H%n%B', 'HEAD'])
        if v:shell_error == 0 && !empty(amend_lines)
            sha = trim(amend_lines[0])
            var msg_lines: list<string> = len(amend_lines) > 1 ? amend_lines[1 :] : []
            while len(msg_lines) > 0 && msg_lines[0] =~ '^\s*$'
                remove(msg_lines, 0)
            endwhile
            while len(msg_lines) > 0 && msg_lines[-1] =~ '^\s*$'
                remove(msg_lines, -1)
            endwhile
            lines = msg_lines
        endif
        add(lines, '')
        var hook_lines: list<string> = systemlist(['git', '-C', repo_root, 'rev-parse', '--git-path', 'hooks/prepare-commit-msg'])
        if v:shell_error == 0 && !empty(hook_lines)
            hook_path = ResolveGitPath(repo_root, hook_lines[0])
        endif
    else
        var git_paths: list<string> = systemlist([
            'git', '-C', repo_root, 'rev-parse',
            '--git-path', 'MERGE_MSG',
            '--git-path', 'SQUASH_MSG',
            '--git-path', 'hooks/prepare-commit-msg',
        ])
        var merge_msg_path: string = v:shell_error == 0 && len(git_paths) >= 1 ? ResolveGitPath(repo_root, git_paths[0]) : ''
        var squash_msg_path: string = v:shell_error == 0 && len(git_paths) >= 2 ? ResolveGitPath(repo_root, git_paths[1]) : ''
        if v:shell_error == 0 && len(git_paths) >= 3
            hook_path = ResolveGitPath(repo_root, git_paths[2])
        endif

        if merge_msg_path != '' && filereadable(merge_msg_path)
            source = 'merge'
            lines = readfile(merge_msg_path)
            add(lines, '')
        elseif squash_msg_path != '' && filereadable(squash_msg_path)
            source = 'squash'
            lines = readfile(squash_msg_path)
            add(lines, '')
        else
            var cli_tmpl: string = ExtractTemplatePath(extra_args)
            var tmpl_path: string = cli_tmpl != ''
                ? ResolveTemplateFromValue(repo_root, cli_tmpl)
                : ResolveTemplateFromValue(repo_root, cfg.template)
            if tmpl_path != '' && filereadable(tmpl_path)
                source = 'template'
                lines = readfile(tmpl_path)
            else
                lines = ['', '']
            endif
        endif
    endif

    if hook_path != '' && filereadable(hook_path) && getfperm(hook_path) =~# 'x'
        var tmp_hook_file = tempname()
        writefile(lines, tmp_hook_file)
        var hook_cmd: list<string> = [hook_path, tmp_hook_file]
        if source != ''
            add(hook_cmd, source)
            if sha != ''
                add(hook_cmd, sha)
            endif
        endif
        system(hook_cmd)
        if filereadable(tmp_hook_file)
            lines = readfile(tmp_hook_file)
        endif
        delete(tmp_hook_file)
    endif

    add(lines, printf('%s Please enter the commit message for your changes. Lines starting', c))
    add(lines, printf('%s with ''%s'' will be ignored, and an empty message aborts the commit.', c, c))
    add(lines, c)

    var is_verbose: bool = reword_target == '' && (
        index(extra_args, '-v') >= 0
        || index(extra_args, '--verbose') >= 0
        || IsTruthyGitBool(cfg.verbose)
    )

    return {
        lines: lines,
        comment_char: c,
        is_amend: is_amend,
        reword_target: reword_target,
        is_verbose: is_verbose,
        cursor_line: cursor_line,
        status_placeholder: c .. ' Loading git status...',
        error: '',
    }
enddef

export def BuildCommitEditorState(repo_root: string, extra_args: list<string> = []): dict<any>
    var initial: dict<any> = BuildCommitInitialState(repo_root, extra_args)
    if get(initial, 'error', '') != ''
        return { lines: [], comment_char: initial.comment_char, error: initial.error }
    endif
    var lines: list<string> = copy(initial.lines)
    var c: string = initial.comment_char

    var status_lines: list<string> = systemlist(['git', '-C', repo_root, 'status'])
    if v:shell_error == 0 && !empty(status_lines)
        extend(lines, FormatStatusComments(status_lines, c))
    endif

    if initial.is_verbose
        var diff_cmd: list<string> = initial.is_amend
            ? ['git', '-C', repo_root, 'diff', 'HEAD^', 'HEAD']
            : ['git', '-C', repo_root, 'diff', '--cached']
        var diff_lines: list<string> = systemlist(diff_cmd)
        var valid_diff: list<string> = (v:shell_error == 0 && !empty(diff_lines)) ? diff_lines : []
        extend(lines, FormatVerboseDiffSection(valid_diff, c))
    endif

    return { lines: lines, comment_char: c }
enddef

export def BuildCommitTemplate(repo_root: string, extra_args: list<string> = []): list<string>
    return BuildCommitEditorState(repo_root, extra_args).lines
enddef

export def Complete(arg_lead: string, cmd_line: string, cursor_pos: number): list<string>
    if arg_lead == ''
        return copy(completion_candidates)
    endif
    return filter(copy(completion_candidates), (_, val: string): bool => stridx(val, arg_lead) == 0)
enddef
