vim9script

export def UnquoteGitPath(raw: string): string
    if len(raw) < 2 || raw[0] != '"' || raw[-1] != '"'
        return raw
    endif
    var inner: string = raw[1 : -2]
    if stridx(inner, '\') < 0
        return inner
    endif

    var bytes: blob = 0z
    var i: number = 0
    var n: number = len(inner)
    while i < n
        var bs: number = stridx(inner, '\', i)
        if bs < 0
            bytes += str2blob([inner[i :]])
            break
        endif
        if bs > i
            bytes += str2blob([inner[i : bs - 1]])
        endif
        if bs + 1 >= n
            add(bytes, char2nr('\'))
            break
        endif
        if bs + 3 < n && inner[bs + 1 : bs + 3] =~# '^[0-7]\{3\}$'
            add(bytes, str2nr(inner[bs + 1 : bs + 3], 8))
            i = bs + 4
        else
            var esc: string = inner[bs + 1]
            if esc == 't'
                add(bytes, 9)
            elseif esc == 'n'
                add(bytes, 10)
            elseif esc == 'r'
                add(bytes, 13)
            elseif esc == '"'
                add(bytes, 34)
            elseif esc == '\'
                add(bytes, 92)
            else
                bytes += str2blob([inner[bs : bs + 1]])
            endif
            i = bs + 2
        endif
    endwhile

    return join(blob2str(bytes), "\n")
enddef

export def ParsePorcelain(lines: list<string>): dict<any>
    var result: dict<any> = {
        branch: '',
        staged: [],
        unstaged: [],
        untracked: [],
    }

    for line in lines
        if line =~ '^## '
            result.branch = line[3 :]
            continue
        endif

        if len(line) < 4
            continue
        endif

        var index_status: string = line[0]
        var worktree_status: string = line[1]
        var filepath: string = line[3 :]

        if index_status == '?' && worktree_status == '?'
            add(result.untracked, { status: '?', file: UnquoteGitPath(filepath) })
            continue
        endif

        if index_status != ' ' && index_status != '?'
            var staged_file: string = UnquoteGitPath(filepath)
            var raw_display: string = staged_file
            if (index_status == 'R' || index_status == 'C') && filepath =~ ' -> '
                var sep_idx: number = stridx(filepath, ' -> ')
                if sep_idx >= 0
                    var old_path: string = UnquoteGitPath(filepath[0 : sep_idx - 1])
                    var new_path: string = UnquoteGitPath(filepath[sep_idx + 4 :])
                    staged_file = new_path
                    raw_display = old_path .. ' -> ' .. new_path
                endif
            endif
            add(result.staged, { status: index_status, file: staged_file, raw_file: raw_display })
        endif

        if worktree_status != ' ' && worktree_status != '?'
            add(result.unstaged, { status: worktree_status, file: UnquoteGitPath(filepath) })
        endif
    endfor

    return result
enddef

def FormatFileStatSuffix(diff_stats: dict<dict<any>>, section: string, file: string): string
    var stat_key = section .. ':' .. file
    if !has_key(diff_stats, stat_key)
        return ''
    endif
    var st = diff_stats[stat_key]
    if !get(st, 'loaded', true)
        return ''
    endif
    if get(st, 'is_binary', false)
        return ' (binary)'
    endif
    var added = get(st, 'added', 0)
    var deleted = get(st, 'deleted', 0)
    return printf(' (+%d/-%d)', added, deleted)
enddef

export def RenderStatus(parsed: dict<any>, diff_stats: dict<dict<any>> = {}): dict<any>
    var lines: list<string> = []
    var line_map: dict<dict<any>> = {}

    if parsed.branch != ''
        add(lines, 'Branch: ' .. parsed.branch)
        add(lines, '')
    endif

    var has_changes: bool = false

    if len(parsed.staged) > 0
        has_changes = true
        add(lines, 'Changes to be committed:')
        for item in parsed.staged
            var disp_file: string = get(item, 'raw_file', item.file)
            var stat_str: string = FormatFileStatSuffix(diff_stats, 'staged', item.file)
            add(lines, printf('  %s  %s%s', item.status, disp_file, stat_str))
            line_map[string(len(lines))] = {
                section: 'staged',
                status: item.status,
                file: item.file,
            }
        endfor
        add(lines, '')
    endif

    if len(parsed.unstaged) > 0
        has_changes = true
        add(lines, 'Changes not staged for commit:')
        for item in parsed.unstaged
            var stat_str: string = FormatFileStatSuffix(diff_stats, 'unstaged', item.file)
            add(lines, printf('  %s  %s%s', item.status, item.file, stat_str))
            line_map[string(len(lines))] = {
                section: 'unstaged',
                status: item.status,
                file: item.file,
            }
        endfor
        add(lines, '')
    endif

    if len(parsed.untracked) > 0
        has_changes = true
        add(lines, 'Untracked files:')
        for item in parsed.untracked
            var stat_str: string = FormatFileStatSuffix(diff_stats, 'untracked', item.file)
            add(lines, printf('  ?  %s%s', item.file, stat_str))
            line_map[string(len(lines))] = {
                section: 'untracked',
                status: '?',
                file: item.file,
            }
        endfor
        add(lines, '')
    endif

    if !has_changes
        add(lines, 'nothing to commit, working tree clean')
    endif

    return { lines: lines, line_map: line_map }
enddef

export def BuildDiffArgs(section: string, file_path: string): list<string>
    if section == 'staged'
        return ['diff', '--cached', '--', file_path]
    elseif section == 'untracked'
        return ['diff', '--no-index', '--', '/dev/null', file_path]
    endif
    return ['diff', '--', file_path]
enddef

export def ParseNumstat(lines: list<string>): dict<dict<any>>
    var stats: dict<dict<any>> = {}
    for line in lines
        if line == ''
            continue
        endif
        var parts = split(line, "\t")
        if len(parts) < 3
            continue
        endif
        var is_binary = (parts[0] == '-' || parts[1] == '-')
        var added = is_binary ? 0 : str2nr(parts[0])
        var deleted = is_binary ? 0 : str2nr(parts[1])
        var raw_path = parts[2]
        var file_path = UnquoteGitPath(raw_path)
        if file_path =~ ' => '
            var rename_matches = matchlist(file_path, '\v^(.*)\{[^{}]* \=\> ([^{}]*)\}(.*)$')
            if len(rename_matches) >= 4
                file_path = UnquoteGitPath(rename_matches[1] .. rename_matches[2] .. rename_matches[3])
            else
                var arrow_parts = split(file_path, ' => ')
                if len(arrow_parts) >= 2
                    file_path = UnquoteGitPath(arrow_parts[-1])
                endif
            endif
        endif
        stats[file_path] = {
            added: added,
            deleted: deleted,
            total: added + deleted,
            is_binary: is_binary,
        }
    endfor
    return stats
enddef

export def GetSelectedFiles(state: dict<any>, start_lnum: number, end_lnum: number, action: string): list<string>
    if start_lnum <= 0 || end_lnum <= 0
        return []
    endif
    var first_line: number = min([start_lnum, end_lnum])
    var last_line: number = max([start_lnum, end_lnum])
    var files: list<string> = []

    for lnum in range(first_line, last_line)
        var entry: dict<any> = get(state.line_map, string(lnum), {})
        if empty(entry) || get(entry, 'file', '') == ''
            continue
        endif
        var is_match: bool = (action == 'stage' && entry.section != 'staged')
            || (action == 'unstage' && entry.section == 'staged')
        if is_match && index(files, entry.file) < 0
            add(files, entry.file)
        endif
    endfor

    return files
enddef
