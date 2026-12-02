vim9script

import autoload 'gitu/core/buffer.vim'
import autoload 'gitu/core/git.vim'
import autoload 'gitu/core/notify.vim'
import autoload 'gitu/core/view.vim'
import autoload 'gitu/commit/view.vim' as commit
import autoload 'gitu/status/parser.vim'
import autoload 'gitu/status/patch.vim'

var next_view_id: number = 0
var views: dict<dict<any>> = {}

const UNTRACKED_STAT_MAX_BYTES: number = 102400

def ResolveViewId(abuf: number = -1): number
    if abuf > 0 && bufexists(abuf)
        var buf_vid = getbufvar(abuf, 'gitu_view_id', -1)
        if type(buf_vid) == v:t_number && buf_vid > 0
            return buf_vid
        endif
    endif
    return view.GetCurrentId()
enddef

def StopStatusJobs(key: string)
    git.StopByKey('gitu_status_' .. key)
    git.StopByKey('gitu_status_stat_staged_' .. key)
    git.StopByKey('gitu_status_stat_unstaged_' .. key)
enddef

def IsStatusBufferVisible(state: dict<any>): bool
    return state.winid > 0
        && win_id2win(state.winid) > 0
        && winbufnr(state.winid) == state.bufnr
enddef

def IsDiffOpen(state: dict<any>): bool
    var left_winid = get(state, 'diff_left_winid', -1)
    var right_winid = get(state, 'diff_right_winid', -1)
    return left_winid > 0
        && win_id2win(left_winid) > 0
        && right_winid > 0
        && win_id2win(right_winid) > 0
enddef

def IsStatusActive(state: dict<any>): bool
    if !IsStatusBufferVisible(state)
        return false
    endif
    var cur_win = win_getid()
    if cur_win == state.winid
        return true
    endif
    if IsDiffOpen(state) && (cur_win == state.diff_left_winid || cur_win == state.diff_right_winid)
        return true
    endif
    return false
enddef

def FindFirstFileLnum(line_map: dict<dict<any>>): number
    var lnums = sort(map(keys(line_map), (_, k: string): number => str2nr(k)))
    return empty(lnums) ? -1 : lnums[0]
enddef

def GetBlobLines(cwd: string, rev_path: string): list<string>
    var lines: list<string> = systemlist(['git', '-C', cwd, 'show', rev_path])
    if v:shell_error != 0 || empty(lines)
        return ['']
    endif
    return lines
enddef

def ReadWorktreeLines(full_path: string): list<string>
    if !filereadable(full_path)
        return ['']
    endif
    var lines: list<string> = readfile(full_path)
    return empty(lines) ? [''] : lines
enddef

def DetectSyntaxForFile(rel_file: string): string
    if rel_file == ''
        return ''
    endif
    var saved_ei: string = &eventignore
    var detected_ft: string = ''
    try
        set eventignore=FileType,Syntax
        silent! execute 'doautocmd filetypedetect BufRead ' .. fnameescape(rel_file)
        detected_ft = &filetype
        setlocal filetype=gitu-diff
    finally
        &eventignore = saved_ei
    endtry
    return detected_ft != 'gitu-diff' ? detected_ft : ''
enddef

export def IsStatusDiffBuffer(bufnr: number): bool
    if bufnr <= 0 || !bufexists(bufnr)
        return false
    endif
    var ft = getbufvar(bufnr, '&filetype')
    if ft == 'gitu-diff' || ft == 'gitu-stage-head'
        return true
    endif
    var name = bufname(bufnr)
    if name =~ '\[GitU:\(Diff\|STAGE\|WORKTREE\|HEAD\|BASE\)'
        return true
    endif
    return false
enddef

export def CleanDiffJumpList(winid: number = 0)
    var target_win = winid > 0 && win_id2win(winid) > 0 ? winid : win_getid()
    var jl = getjumplist(target_win)
    var wiped: dict<bool> = {}
    if !empty(jl) && !empty(jl[0])
        for item in jl[0]
            var bnr = get(item, 'bufnr', -1)
            if bnr > 0 && !has_key(wiped, string(bnr)) && IsStatusDiffBuffer(bnr)
                if empty(win_findbuf(bnr))
                    silent! execute 'bwipeout! ' .. bnr
                    wiped[string(bnr)] = true
                endif
            endif
        endfor
    endif
    for bnr in range(1, bufnr('$'))
        if !has_key(wiped, string(bnr)) && IsStatusDiffBuffer(bnr) && empty(win_findbuf(bnr))
            silent! execute 'bwipeout! ' .. bnr
            wiped[string(bnr)] = true
        endif
    endfor
enddef

def SetupDiffPaneBuffer(winid: number, view_id: number, name: string, rel_file: string, lines: list<string>): number
    var cur_win = win_getid()
    var bufnr = -1
    noautocmd win_gotoid(winid)
    try
        diffoff

        var existing = bufnr('^' .. escape(name, '[]\.*^$~') .. '$')
        if existing > 0 && existing != bufnr('%') && bufexists(existing) && empty(win_findbuf(existing))
            silent! execute 'bwipeout! ' .. existing
        endif

        if bufname('%') != ''
            keepjumps keepalt noautocmd enew!
        endif

        bufnr = buffer.InitCurrentScratch('gitu-diff', name, 'wipe')
        b:gitu_view_id = view_id
        nnoremap <buffer> <silent> q <ScriptCmd>status.CloseDiff()<CR>
        nnoremap <buffer> <silent> <expr> <C-j> v:count1 .. "\<C-e>"
        nnoremap <buffer> <silent> <expr> <C-k> v:count1 .. "\<C-y>"
        nnoremap <buffer> <silent> <Tab> <ScriptCmd>status.CycleFocus(1)<CR>
        nnoremap <buffer> <silent> <S-Tab> <ScriptCmd>status.CycleFocus(-1)<CR>

        buffer.SetLines(bufnr, lines)
        var detected_syntax: string = DetectSyntaxForFile(rel_file)
        if detected_syntax != ''
            silent! &l:syntax = detected_syntax
        endif
        clearjumps
    finally
        if cur_win > 0 && win_id2win(cur_win) > 0
            noautocmd win_gotoid(cur_win)
        endif
    endtry
    return bufnr
enddef

def ApplyDiffStatToState(
    state: dict<any>,
    section: string,
    file: string,
    added: number,
    deleted: number,
    is_binary: bool,
    file_bytes: number,
    loaded: bool = true
)
    var total_lines = added + deleted

    var stat_key = section .. ':' .. file
    state.diff_stats[stat_key] = {
        added: added,
        deleted: deleted,
        total: total_lines,
        is_binary: is_binary,
        bytes: file_bytes,
        loaded: loaded,
    }

    for [_, entry] in items(state.line_map)
        if get(entry, 'section', '') == section && get(entry, 'file', '') == file
            entry.added = added
            entry.deleted = deleted
            entry.diff_lines = total_lines
            entry.bytes = file_bytes
            entry.is_binary = is_binary
        endif
    endfor
enddef

def RefreshStatusLinesWithStats(state: dict<any>)
    if empty(get(state, 'parsed_status', {})) || !bufexists(state.bufnr)
        return
    endif
    var rendered = parser.RenderStatus(state.parsed_status, state.diff_stats)
    for [_, entry] in items(rendered.line_map)
        var stat_key = entry.section .. ':' .. entry.file
        if has_key(state.diff_stats, stat_key)
            var st = state.diff_stats[stat_key]
            entry.added = get(st, 'added', 0)
            entry.deleted = get(st, 'deleted', 0)
            entry.diff_lines = get(st, 'total', 0)
            entry.bytes = get(st, 'bytes', 0)
            entry.is_binary = get(st, 'is_binary', false)
        endif
    endfor
    state.line_map = rendered.line_map
    buffer.SetLines(state.bufnr, rendered.lines)
enddef

def PrefetchDiffStats(view_id: number)
    var key = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]

    var has_staged = false
    var has_unstaged = false

    for [_, entry] in items(state.line_map)
        var sec = get(entry, 'section', '')
        var file = get(entry, 'file', '')
        if file == ''
            continue
        endif
        if sec == 'staged'
            has_staged = true
        elseif sec == 'unstaged'
            has_unstaged = true
        endif

        var full_path = state.cwd .. '/' .. file
        var fsize = getfsize(full_path)
        var clean_bytes = fsize > 0 ? fsize : 0
        var prev_stat = get(state.diff_stats, sec .. ':' .. file, {})
        var added = get(prev_stat, 'added', 0)
        var deleted = get(prev_stat, 'deleted', 0)
        var is_binary = get(prev_stat, 'is_binary', false)
        var loaded = get(prev_stat, 'loaded', false)

        if sec == 'untracked'
            deleted = 0
            if fsize == 0
                is_binary = false
                added = 0
                loaded = true
            elseif fsize > 0 && fsize < UNTRACKED_STAT_MAX_BYTES && filereadable(full_path)
                var sample_blob: blob = readblob(full_path, 0, 8192)
                is_binary = index(sample_blob, 0) >= 0
                added = is_binary ? 0 : len(readfile(full_path))
                loaded = true
            else
                loaded = false
            endif
        endif

        ApplyDiffStatToState(
            state,
            sec,
            file,
            added,
            deleted,
            is_binary,
            clean_bytes,
            loaded
        )
    endfor

    var pending_jobs = (has_staged ? 1 : 0) + (has_unstaged ? 1 : 0)
    state.diff_stats_loaded = pending_jobs == 0
    if pending_jobs == 0
        RefreshStatusLinesWithStats(state)
    endif

    if has_staged
        git.Run(['-c', 'core.quotepath=false', 'diff', '--cached', '--numstat'], {
            cwd: state.cwd,
            task_key: 'gitu_status_stat_staged_' .. key,
            on_exit: (res: dict<any>) => {
                if !has_key(views, key)
                    return
                endif
                var cur_state = views[key]
                if res.status == 0
                    var stats = parser.ParseNumstat(res.stdout)
                    for [fpath, st] in items(stats)
                        var prev = get(cur_state.diff_stats, 'staged:' .. fpath, {})
                        ApplyDiffStatToState(
                            cur_state,
                            'staged',
                            fpath,
                            st.added,
                            st.deleted,
                            st.is_binary,
                            get(prev, 'bytes', 0),
                            true
                        )
                    endfor
                    for [l_key, ent] in items(cur_state.line_map)
                        if get(ent, 'section', '') == 'staged' && !has_key(stats, get(ent, 'file', ''))
                            var prev = get(cur_state.diff_stats, 'staged:' .. ent.file, {})
                            ApplyDiffStatToState(cur_state, 'staged', ent.file, 0, 0, false, get(prev, 'bytes', 0), true)
                        endif
                    endfor
                endif
                pending_jobs -= 1
                if pending_jobs <= 0
                    cur_state.diff_stats_loaded = true
                    RefreshStatusLinesWithStats(cur_state)
                endif
            },
        })
    endif

    if has_unstaged
        git.Run(['-c', 'core.quotepath=false', 'diff', '--numstat'], {
            cwd: state.cwd,
            task_key: 'gitu_status_stat_unstaged_' .. key,
            on_exit: (res: dict<any>) => {
                if !has_key(views, key)
                    return
                endif
                var cur_state = views[key]
                if res.status == 0
                    var stats = parser.ParseNumstat(res.stdout)
                    for [fpath, st] in items(stats)
                        var prev = get(cur_state.diff_stats, 'unstaged:' .. fpath, {})
                        ApplyDiffStatToState(
                            cur_state,
                            'unstaged',
                            fpath,
                            st.added,
                            st.deleted,
                            st.is_binary,
                            get(prev, 'bytes', 0),
                            true
                        )
                    endfor
                    for [l_key, ent] in items(cur_state.line_map)
                        if get(ent, 'section', '') == 'unstaged' && !has_key(stats, get(ent, 'file', ''))
                            var prev = get(cur_state.diff_stats, 'unstaged:' .. ent.file, {})
                            ApplyDiffStatToState(cur_state, 'unstaged', ent.file, 0, 0, false, get(prev, 'bytes', 0), true)
                        endif
                    endfor
                endif
                pending_jobs -= 1
                if pending_jobs <= 0
                    cur_state.diff_stats_loaded = true
                    RefreshStatusLinesWithStats(cur_state)
                endif
            },
        })
    endif
enddef

def CloseDiffWindows(state: dict<any>)
    var left_winid = get(state, 'diff_left_winid', -1)
    var right_winid = get(state, 'diff_right_winid', -1)

    for wid in [left_winid, right_winid]
        if wid > 0 && win_id2win(wid) > 0
            win_execute(wid, 'diffoff')
            win_execute(wid, 'close!')
        endif
    endfor

    state.diff_left_winid = -1
    state.diff_right_winid = -1
    state.diff_left_bufnr = -1
    state.diff_right_bufnr = -1
    state.diff_winid = -1
    state.diff_bufnr = -1
    state.current_diff_file = ''
    state.current_diff_section = ''

    if state.winid > 0 && win_id2win(state.winid) > 0
        setwinvar(state.winid, '&winfixheight', 0)
        if IsStatusBufferVisible(state)
            noautocmd win_gotoid(state.winid)
        endif
    endif
    CleanDiffJumpList(state.winid)
enddef

def LoadStatus(view_id: number)
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]

    git.Run(['-c', 'core.quotepath=false', 'status', '--porcelain=v1', '-u', '--branch'], {
        cwd: state.cwd,
        task_key: 'gitu_status_' .. key,
        on_exit: (res: dict<any>) => {
            if !has_key(views, key)
                return
            endif
            var cur_state = views[key]
            if res.status != 0
                var err_lines: list<string> = empty(res.stderr) ? ['Failed to run git status.'] : res.stderr
                buffer.SetLines(cur_state.bufnr, err_lines)
                return
            endif

            var parsed = parser.ParsePorcelain(res.stdout)
            cur_state.parsed_status = parsed
            var rendered = parser.RenderStatus(parsed, cur_state.diff_stats)
            cur_state.line_map = rendered.line_map

            var cur_lnum: number = IsStatusBufferVisible(cur_state)
                ? getcurpos(cur_state.winid)[1]
                : 1

            buffer.SetLines(cur_state.bufnr, rendered.lines)
            PrefetchDiffStats(view_id)

            var first_file_lnum = FindFirstFileLnum(rendered.line_map)
            var target_lnum = cur_lnum
            if (target_lnum <= 1 || !has_key(rendered.line_map, string(target_lnum))) && first_file_lnum > 0
                target_lnum = first_file_lnum
            endif

            if IsStatusBufferVisible(cur_state)
                win_execute(cur_state.winid, 'keepjumps normal! ' .. string(target_lnum) .. 'G0')
            endif

            if cur_state.diff_enabled && IsDiffOpen(cur_state)
                var matched_lnum: number = -1
                for [l_str, ent] in items(rendered.line_map)
                    if get(ent, 'file', '') == cur_state.current_diff_file
                        && get(ent, 'section', '') == cur_state.current_diff_section
                        matched_lnum = str2nr(l_str)
                        break
                    endif
                endfor
                if matched_lnum > 0
                    OpenDiff(matched_lnum, view_id)
                else
                    CloseDiff(key)
                endif
            endif
        },
    })
enddef

export def Open()
    var repo_root: string = git.EnsureRepoRoot()
    if repo_root == ''
        return
    endif

    next_view_id += 1
    var view_id: number = next_view_id
    var key: string = view.GetKey(view_id)

    tabnew
    t:gitu_view_id = view_id

    var winid: number = win_getid()
    var bufnr: number = buffer.InitCurrentScratch('gitu-status', '[GitU:Status #' .. key .. ']', 'hide')
    b:gitu_view_id = view_id
    CleanDiffJumpList(winid)

    views[key] = {
        id: view_id,
        cwd: repo_root,
        bufnr: bufnr,
        winid: winid,
        line_map: {},
        parsed_status: {},
        diff_stats: {},
        diff_stats_loaded: false,
        diff_enabled: false,
        diff_left_winid: -1,
        diff_right_winid: -1,
        diff_left_bufnr: -1,
        diff_right_bufnr: -1,
        diff_winid: -1,
        diff_bufnr: -1,
        current_diff_file: '',
        current_diff_section: '',
        is_hidden: false,
    }

    buffer.SetLines(bufnr, ['Loading git status...'])
    LoadStatus(view_id)
enddef

export def Refresh()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    LoadStatus(view_id)
enddef

export def RefreshAll()
    for view_id in keys(views)
        LoadStatus(str2nr(view_id))
    endfor
enddef

def StageFiles(key: string, state: dict<any>, files: list<string>)
    if empty(files)
        return
    endif
    git.Run(['add', '--'] + files, {
        cwd: state.cwd,
        task_key: 'gitu_status_action_' .. key,
        on_exit: (res: dict<any>) => {
            if !has_key(views, key)
                return
            endif
            if res.status != 0
                notify.Error('Failed to stage: ' .. join(res.stderr, ' '))
                return
            endif
            Refresh()
        },
    })
enddef

def FallbackReset(key: string, cwd: string, files: list<string>)
    git.Run(['reset', 'HEAD', '--'] + files, {
        cwd: cwd,
        task_key: 'gitu_status_action_' .. key,
        on_exit: (res: dict<any>) => {
            if !has_key(views, key)
                return
            endif
            if res.status != 0
                notify.Error('Failed to unstage: ' .. join(res.stderr, ' '))
                return
            endif
            Refresh()
        },
    })
enddef

def UnstageFiles(key: string, state: dict<any>, files: list<string>)
    if empty(files)
        return
    endif
    # Constraint: git restore --staged fails on initial commit (unborn HEAD);
    # fall back to git reset HEAD.
    git.Run(['restore', '--staged', '--'] + files, {
        cwd: state.cwd,
        task_key: 'gitu_status_action_' .. key,
        on_exit: (res: dict<any>) => {
            if !has_key(views, key)
                return
            endif
            if res.status != 0
                FallbackReset(key, state.cwd, files)
                return
            endif
            Refresh()
        },
    })
enddef

def ApplyFileAction(start_lnum: number, end_lnum: number, action: string)
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var files: list<string> = parser.GetSelectedFiles(state, start_lnum, end_lnum, action)
    if action == 'stage'
        StageFiles(key, state, files)
    else
        UnstageFiles(key, state, files)
    endif
enddef

export def StageCurrent()
    var cur_lnum: number = line('.')
    ApplyFileAction(cur_lnum, cur_lnum, 'stage')
enddef

export def UnstageCurrent()
    var cur_lnum: number = line('.')
    ApplyFileAction(cur_lnum, cur_lnum, 'unstage')
enddef

export def StageVisual()
    ApplyFileAction(line("'<"), line("'>"), 'stage')
enddef

export def UnstageVisual()
    ApplyFileAction(line("'<"), line("'>"), 'unstage')
enddef

export def CloseDiff(key: string = '')
    var lookup_key = key != '' ? key : view.GetKey(view.GetCurrentId())
    if !has_key(views, lookup_key)
        return
    endif
    var state = views[lookup_key]
    state.diff_enabled = false
    CloseDiffWindows(state)
enddef

export def OpenCommit()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        commit.Open()
        return
    endif
    var state = views[key]
    var has_staged: bool = !empty(get(get(state, 'parsed_status', {}), 'staged', []))
    commit.OpenForRepo(state.cwd, has_staged)
enddef

export def OpenPatchEdit()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var entry: dict<any> = get(state.line_map, string(line('.')), {})
    if empty(entry) || get(entry, 'file', '') == ''
        return
    endif

    CloseDiff(key)

    patch.Open3Way(state.cwd, entry.file, state.winid, () => {
        Refresh()
    }, () => {
        Refresh()
    })
enddef

def DiffPaneNames(entry: dict<any>): dict<string>
    if entry.section == 'staged'
        return {
            left: printf('[GitU:HEAD] %s', entry.file),
            right: printf('[GitU:STAGE] %s', entry.file),
        }
    elseif entry.section == 'unstaged'
        return {
            left: printf('[GitU:STAGE] %s', entry.file),
            right: printf('[GitU:WORKTREE] %s', entry.file),
        }
    endif
    return {
        left: printf('[GitU:BASE] %s', entry.file),
        right: printf('[GitU:WORKTREE] %s', entry.file),
    }
enddef

def ApplyDiffContent(
    state: dict<any>,
    view_id: number,
    entry: dict<any>,
    left_name: string,
    left_lines: list<string>,
    right_name: string,
    right_lines: list<string>
)
    var orig_winid: number = win_getid()
    var status_height: number = get(g:, 'gitu_status_height', 15)

    var left_winid: number = get(state, 'diff_left_winid', -1)
    var right_winid: number = get(state, 'diff_right_winid', -1)

    if !IsDiffOpen(state)
        CloseDiffWindows(state)

        noautocmd keepjumps botright new
        left_winid = win_getid()

        noautocmd keepjumps rightbelow vnew
        right_winid = win_getid()

        state.diff_left_winid = left_winid
        state.diff_right_winid = right_winid
        state.diff_winid = left_winid
    endif

    var left_bufnr: number = SetupDiffPaneBuffer(left_winid, view_id, left_name, entry.file, left_lines)
    var right_bufnr: number = SetupDiffPaneBuffer(right_winid, view_id, right_name, entry.file, right_lines)

    state.diff_left_bufnr = left_bufnr
    state.diff_right_bufnr = right_bufnr
    state.diff_bufnr = left_bufnr

    win_execute(left_winid, 'diffthis')
    win_execute(right_winid, 'diffthis')
    win_execute(left_winid, 'diffupdate')

    state.current_diff_file = entry.file
    state.current_diff_section = entry.section

    if status_height > 0 && IsStatusBufferVisible(state)
        setwinvar(state.winid, '&winfixheight', 1)
        win_execute(state.winid, 'resize ' .. string(status_height))
    endif

    var focus_winid: number = orig_winid
    if focus_winid <= 0
        || win_id2win(focus_winid) <= 0
        || (focus_winid != state.winid && focus_winid != left_winid && focus_winid != right_winid)
        focus_winid = state.winid
    endif
    if focus_winid > 0 && win_id2win(focus_winid) > 0
        noautocmd win_gotoid(focus_winid)
    endif
    CleanDiffJumpList(state.winid)
enddef

export def OpenDiff(target_lnum: number = -1, explicit_view_id: number = -1)
    var view_id: number = explicit_view_id > 0 ? explicit_view_id : view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]

    if !IsStatusActive(state)
        return
    endif

    var lnum = target_lnum > 0 ? target_lnum : getcurpos(state.winid)[1]
    var entry: dict<any> = get(state.line_map, string(lnum), {})
    if empty(entry) || get(entry, 'file', '') == ''
        return
    endif

    state.diff_enabled = true
    patch.Close3Way()

    var names: dict<string> = DiffPaneNames(entry)
    var left_lines: list<string> = []
    var right_lines: list<string> = []

    if entry.section == 'staged'
        left_lines = GetBlobLines(state.cwd, 'HEAD:' .. entry.file)
        right_lines = GetBlobLines(state.cwd, ':' .. entry.file)
    elseif entry.section == 'unstaged'
        left_lines = GetBlobLines(state.cwd, ':' .. entry.file)
        if left_lines == ['']
            left_lines = GetBlobLines(state.cwd, 'HEAD:' .. entry.file)
        endif
        right_lines = ReadWorktreeLines(state.cwd .. '/' .. entry.file)
    else # untracked
        left_lines = ['']
        right_lines = ReadWorktreeLines(state.cwd .. '/' .. entry.file)
    endif

    ApplyDiffContent(state, view_id, entry, names.left, left_lines, names.right, right_lines)
enddef

export def ToggleOrOpenDiff()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    if IsDiffOpen(state)
        var entry: dict<any> = get(state.line_map, string(line('.')), {})
        var is_same_file: bool = !empty(entry)
            && get(entry, 'file', '') == get(state, 'current_diff_file', '')
            && get(entry, 'section', '') == get(state, 'current_diff_section', '')
        if empty(entry) || get(entry, 'file', '') == '' || is_same_file
            CloseDiff(key)
        else
            OpenDiff()
        endif
    else
        state.diff_enabled = true
        OpenDiff()
    endif
enddef

export def MoveSubView(direction: number, count: number = 1)
    if patch.IsActive()
        patch.MoveView(direction, count)
        return
    endif

    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var left_winid: number = get(state, 'diff_left_winid', -1)
    var right_winid: number = get(state, 'diff_right_winid', -1)

    var target_winid = -1
    if left_winid > 0 && win_id2win(left_winid) > 0
        target_winid = left_winid
        if right_winid > 0 && win_id2win(right_winid) > 0
            if (line('$', left_winid) <= 1 && line('$', right_winid) > 1)
                || (direction > 0 && line('w0', left_winid) >= line('$', left_winid) && line('w0', right_winid) < line('$', right_winid))
                target_winid = right_winid
            endif
        endif
    elseif right_winid > 0 && win_id2win(right_winid) > 0
        target_winid = right_winid
    endif

    if target_winid > 0
        buffer.ScrollWindowLines(target_winid, direction, count)
        redraw
    endif
enddef

export def CycleFocus(direction: number = 1)
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var wins: list<number> = [state.winid]
    var left_winid = get(state, 'diff_left_winid', -1)
    if left_winid > 0 && win_id2win(left_winid) > 0
        add(wins, left_winid)
    endif
    var right_winid = get(state, 'diff_right_winid', -1)
    if right_winid > 0 && win_id2win(right_winid) > 0
        add(wins, right_winid)
    endif
    if len(wins) <= 1
        return
    endif

    var cur_winid = win_getid()
    var idx = index(wins, cur_winid)
    if idx < 0
        win_gotoid(wins[0])
        return
    endif

    var next_idx = (idx + direction + len(wins)) % len(wins)
    win_gotoid(wins[next_idx])
enddef

export def GetState(view_id: number = -1): dict<any>
    var id = view_id > 0 ? view_id : view.GetCurrentId()
    return get(views, view.GetKey(id), {})
enddef

export def GoToFile()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        try
            normal! gf
        catch
        endtry
        return
    endif
    var state = views[key]
    var entry: dict<any> = get(state.line_map, string(line('.')), {})
    if empty(entry) || get(entry, 'file', '') == ''
        try
            normal! gf
        catch
        endtry
        return
    endif

    var target_path = state.cwd .. '/' .. entry.file
    state.is_hidden = true
    StopStatusJobs(key)
    CloseDiff(key)
    CleanDiffJumpList(state.winid)
    normal! m'
    execute 'edit ' .. fnameescape(target_path)
enddef

def JumpHistory(direction: number, count: number = 1)
    CleanDiffJumpList(win_getid())
    var orig_bufnr = bufnr('%')
    var orig_pos = getcurpos()
    var key = direction < 0 ? "\<C-o>" : "\<C-i>"
    silent! execute 'normal! ' .. string(count) .. key

    var steps = 0
    while IsStatusDiffBuffer(bufnr('%')) && steps < 100
        var prev_buf = bufnr('%')
        var prev_lnum = line('.')
        silent! execute 'normal! 1' .. key
        if bufnr('%') == prev_buf && line('.') == prev_lnum
            break
        endif
        steps += 1
    endwhile

    if IsStatusDiffBuffer(bufnr('%')) && orig_bufnr > 0 && bufexists(orig_bufnr)
        execute 'keepjumps buffer ' .. orig_bufnr
        setpos('.', orig_pos)
    endif
    CleanDiffJumpList(win_getid())
enddef

export def JumpBack(count: number = 1)
    JumpHistory(-1, count)
enddef

export def JumpForward(count: number = 1)
    JumpHistory(1, count)
enddef

export def OnBufHidden(abuf: number = -1)
    var view_id: number = ResolveViewId(abuf)
    var key: string = view.GetKey(view_id)
    if has_key(views, key)
        var state = views[key]
        state.is_hidden = true
        StopStatusJobs(key)
        CloseDiff(key)
    endif
enddef

export def OnBufEnter(abuf: number = -1)
    var view_id: number = ResolveViewId(abuf)
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    CleanDiffJumpList(win_getid())
    if !get(state, 'is_hidden', false)
        return
    endif
    state.is_hidden = false
    state.winid = win_getid()
    LoadStatus(view_id)
enddef

export def OnBufWipeout(abuf: number = -1)
    var view_id: number = ResolveViewId(abuf)
    var key: string = view.GetKey(view_id)
    if has_key(views, key)
        var state = views[key]
        StopStatusJobs(key)
        CloseDiff(key)
        patch.Close3Way()
        git.StopByKey('gitu_status_action_' .. key)
        remove(views, key)
    endif
enddef

export def Close()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    var bufnr: number = -1
    if has_key(views, key)
        bufnr = views[key].bufnr
    endif
    OnBufWipeout(bufnr)
    if bufnr > 0 && bufexists(bufnr)
        silent! execute 'bwipeout! ' .. bufnr
    endif
    buffer.CloseTabOrReset()
enddef

view.RegisterRefresher('status', RefreshAll)
