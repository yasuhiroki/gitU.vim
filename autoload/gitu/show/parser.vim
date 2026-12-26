vim9script

import autoload 'gitu/core/git.vim'

export def ParseFileEntry(line: string): dict<any>
    var is_binary: bool = line =~# '\s\+(binary)$'
    var cleaned: string = substitute(line, '\s\+\%((+\d\+\/-\d\+)\|(binary)\)$', '', '')

    var rc_match = matchlist(cleaned, '^\([RC]\)\d*\t\([^\t]\+\)\t\(.\+\)$')
    if len(rc_match) >= 4
        return {
            status: rc_match[1],
            old_file: rc_match[2],
            file: rc_match[3],
            is_binary: is_binary,
        }
    endif

    var normal_match = matchlist(cleaned, '^\([MADTU]\)\t\(.\+\)$')
    if len(normal_match) >= 3
        var status: string = normal_match[1]
        var file: string = normal_match[2]
        return {
            status: status,
            old_file: status == 'A' ? '' : file,
            file: file,
            is_binary: is_binary,
        }
    endif

    return {}
enddef

export def BuildFileLineMap(lines: list<string>): dict<dict<any>>
    var line_map: dict<dict<any>> = {}
    var in_files: bool = false

    for idx in range(len(lines))
        var line: string = lines[idx]
        if !in_files
            if line =~# '^--- Files\%( (.*)\)\? ---$'
                in_files = true
            endif
            continue
        endif

        var entry = ParseFileEntry(line)
        if !empty(entry)
            line_map[string(idx + 1)] = entry
        endif
    endfor

    return line_map
enddef

export def ExtractCommitMeta(lines: list<string>): dict<string>
    var hash: string = ''
    var parent_hash: string = ''
    var stash_ref: string = ''

    for line in lines
        if line =~# '^\s*$'
            break
        endif
        if hash == ''
            var m_hash = matchstr(line, '^Commit:\s\+\zs\x\{7,40\}\ze')
            if m_hash != ''
                hash = m_hash
            endif
        endif
        if parent_hash == ''
            var m_parent = matchstr(line, '^Parent:\s\+\zs\x\{7,40\}\ze')
            if m_parent != ''
                parent_hash = m_parent
            endif
        endif
        if stash_ref == ''
            var m_stash = matchstr(line, '^Stash:\s\+\zs\S\+\ze')
            if m_stash != ''
                stash_ref = m_stash
            endif
        endif
    endfor

    return {
        hash: hash,
        parent_hash: parent_hash,
        stash_ref: stash_ref,
    }
enddef

export def Complete(arg_lead: string, cmd_line: string, cursor_pos: number): list<string>
    var cwd: string = git.ResolveInitialCwd()
    var refs: list<string> = systemlist([
        'git', '-C', cwd, 'for-each-ref',
        '--format=%(refname:short)',
        'refs/heads', 'refs/remotes', 'refs/tags',
    ])
    var candidates: list<string> = ['HEAD']
    if v:shell_error == 0
        for ref in refs
            if ref != '' && ref != 'HEAD' && index(candidates, ref) < 0
                add(candidates, ref)
            endif
        endfor
    endif
    if arg_lead == ''
        return candidates
    endif
    return filter(candidates, (_, val: string): bool => stridx(val, arg_lead) == 0)
enddef
