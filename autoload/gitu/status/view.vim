vim9script

import autoload 'gitu/core/buffer.vim'
import autoload 'gitu/core/git.vim'
import autoload 'gitu/core/notify.vim'
import autoload 'gitu/core/view.vim'
import autoload 'gitu/status/parser.vim'
import autoload 'gitu/status/patch.vim'

var next_view_id: number = 0
var views: dict<dict<any>> = {}

def ResolveViewId(abuf: number = -1): number
    if abuf > 0 && bufexists(abuf)
        var buf_vid = getbufvar(abuf, 'gitu_view_id', -1)
        if type(buf_vid) == v:t_number && buf_vid > 0
            return buf_vid
        endif
    endif
    return view.GetCurrentId()
enddef

def StopCursorTimer(state: dict<any>)
    if get(state, 'cursor_timer', -1) > 0
        timer_stop(state.cursor_timer)
        state.cursor_timer = -1
    endif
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

def LargeDiffLinesThreshold(): number
    return get(g:, 'gitu_large_diff_lines', 500)
enddef

def LargeDiffBytesThreshold(): number
    return get(g:, 'gitu_large_diff_bytes', 102400)
enddef

def LargeDiffDelayMs(): number
    return get(g:, 'gitu_large_diff_delay', 3000)
enddef

def NormalDiffDelayMs(): number
    return get(g:, 'gitu_diff_delay', 50)
enddef

def FindFirstFileLnum(line_map: dict<dict<any>>): number
    var lnums = sort(map(keys(line_map), (_, k: string): number => str2nr(k)))
    return empty(lnums) ? -1 : lnums[0]
enddef

def GetBlobLines(cwd: string, rev_path: string): list<string>
    var out = system('git -C ' .. fnameescape(cwd) .. ' show ' .. fnameescape(rev_path))
    if v:shell_error != 0
        return ['']
    endif
    var lines = split(out, "\n")
    return empty(lines) ? [''] : lines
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

def SetupDiffPaneBuffer(winid: number, view_id: number, name: string, lines: list<string>): number
    var cur_win = win_getid()
    noautocmd win_gotoid(winid)
    diffoff

    var existing = bufnr('^' .. escape(name, '[]\.*^$~') .. '$')
    if existing > 0 && existing != bufnr('%') && bufexists(existing) && empty(win_findbuf(existing))
        silent! execute 'bwipeout! ' .. existing
    endif

    if bufname('%') != ''
        keepjumps keepalt noautocmd enew!
    endif

    var bufnr = buffer.InitCurrentScratch('gitu-diff', name, 'wipe')
    b:gitu_view_id = view_id
    nnoremap <buffer> <silent> q <ScriptCmd>status.CloseDiff()<CR>
    nnoremap <buffer> <silent> <expr> <C-j> v:count1 .. "\<C-e>"
    nnoremap <buffer> <silent> <expr> <C-k> v:count1 .. "\<C-y>"
    nnoremap <buffer> <silent> <Tab> <ScriptCmd>status.CycleFocus(1)<CR>
    nnoremap <buffer> <silent> <S-Tab> <ScriptCmd>status.CycleFocus(-1)<CR>

    buffer.SetLines(bufnr, lines)
    filetype detect
    clearjumps

    if cur_win > 0 && win_id2win(cur_win) > 0
        noautocmd win_gotoid(cur_win)
    endif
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
    var is_large = is_binary
        || total_lines >= LargeDiffLinesThreshold()
        || file_bytes >= LargeDiffBytesThreshold()

    var stat_key = section .. ':' .. file
    state.diff_stats[stat_key] = {
        added: added,
        deleted: deleted,
        total: total_lines,
        is_binary: is_binary,
        bytes: file_bytes,
        is_large: is_large,
        loaded: loaded,
    }

    for [_, entry] in items(state.line_map)
        if get(entry, 'section', '') == section && get(entry, 'file', '') == file
            entry.added = added
            entry.deleted = deleted
            entry.diff_lines = total_lines
            entry.bytes = file_bytes
            entry.is_binary = is_binary
            entry.is_large = is_large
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
            entry.is_large = get(st, 'is_large', false)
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
            if fsize >= 0 && fsize < LargeDiffBytesThreshold() && filereadable(full_path)
                var raw_lines = readfile(full_path)
                is_binary = false
                for sample_line in raw_lines[0 : 31]
                    if stridx(sample_line, "\x00") >= 0
                        is_binary = true
                        break
                    endif
                endfor
                added = is_binary ? 0 : len(raw_lines)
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
        git.Run(['diff', '--cached', '--numstat'], {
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
        git.Run(['diff', '--numstat'], {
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

export def IsLargeDiffEntry(state: dict<any>, entry: dict<any>): bool
    if get(entry, 'is_large', false)
        return true
    endif
    var stat_key = get(entry, 'section', '') .. ':' .. get(entry, 'file', '')
    var stat = get(get(state, 'diff_stats', {}), stat_key, {})
    return get(stat, 'is_large', false)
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

    git.Run(['status', '--porcelain=v1', '-u', '--branch'], {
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

            if cur_state.diff_enabled && IsStatusActive(cur_state)
                if first_file_lnum > 0
                    OpenDiff(target_lnum, view_id)
                else
                    CloseDiff(key)
                endif
            endif
        },
    })
enddef

export def Open()
    var initial_cwd: string = git.ResolveInitialCwd()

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
        cwd: initial_cwd,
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
        cursor_timer: -1,
        is_hidden: false,
        initialized: false,
    }

    buffer.SetLines(bufnr, ['Loading git status...'])

    git.ResolveRepoRoot(initial_cwd, (root: string, stderr: list<string>) => {
        if !has_key(views, key)
            return
        endif
        if root == ''
            var msg: list<string> = empty(stderr) ? ['Not a git repository.'] : stderr
            buffer.SetLines(views[key].bufnr, msg)
            return
        endif
        views[key].cwd = root
        views[key].initialized = true
        LoadStatus(view_id)
    })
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
    StopCursorTimer(state)
    CloseDiffWindows(state)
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

def ShowPendingLargeDiff(state: dict<any>, entry: dict<any>, delay_ms: number)
    if !IsDiffOpen(state)
        return
    endif
    var left_winid = state.diff_left_winid
    var right_winid = state.diff_right_winid
    var left_bufnr = state.diff_left_bufnr
    var right_bufnr = state.diff_right_bufnr

    win_execute(left_winid, 'diffoff')
    win_execute(right_winid, 'diffoff')

    var msg = [
        printf('Large diff detected: %s', entry.file),
        printf('Rendering diff in %.1fs...', delay_ms / 1000.0),
    ]
    buffer.SetLines(left_bufnr, msg)
    buffer.SetLines(right_bufnr, msg)

    state.current_diff_file = ''
    state.current_diff_section = ''
enddef

export def OpenDiff(target_lnum: number = -1, explicit_view_id: number = -1)
    var view_id: number = explicit_view_id > 0 ? explicit_view_id : view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    StopCursorTimer(state)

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

    var status_height: number = get(g:, 'gitu_status_height', 15)

    var left_winid: number = get(state, 'diff_left_winid', -1)
    var right_winid: number = get(state, 'diff_right_winid', -1)
    var left_bufnr: number = get(state, 'diff_left_bufnr', -1)
    var right_bufnr: number = get(state, 'diff_right_bufnr', -1)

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

    var left_lines: list<string> = []
    var right_lines: list<string> = []
    var left_name: string = ''
    var right_name: string = ''

    if entry.section == 'staged'
        left_lines = GetBlobLines(state.cwd, 'HEAD:' .. entry.file)
        right_lines = GetBlobLines(state.cwd, ':' .. entry.file)
        left_name = printf('[GitU:HEAD] %s', entry.file)
        right_name = printf('[GitU:STAGE] %s', entry.file)
    elseif entry.section == 'unstaged'
        left_lines = GetBlobLines(state.cwd, ':' .. entry.file)
        if left_lines == ['']
            left_lines = GetBlobLines(state.cwd, 'HEAD:' .. entry.file)
        endif
        var full_path = state.cwd .. '/' .. entry.file
        right_lines = filereadable(full_path) ? readfile(full_path) : ['']
        if empty(right_lines)
            right_lines = ['']
        endif
        left_name = printf('[GitU:STAGE] %s', entry.file)
        right_name = printf('[GitU:WORKTREE] %s', entry.file)
    else # untracked
        left_lines = ['']
        var full_path = state.cwd .. '/' .. entry.file
        right_lines = filereadable(full_path) ? readfile(full_path) : ['']
        if empty(right_lines)
            right_lines = ['']
        endif
        left_name = printf('[GitU:BASE] %s', entry.file)
        right_name = printf('[GitU:WORKTREE] %s', entry.file)
    endif

    left_bufnr = SetupDiffPaneBuffer(left_winid, view_id, left_name, left_lines)
    right_bufnr = SetupDiffPaneBuffer(right_winid, view_id, right_name, right_lines)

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

    if IsStatusBufferVisible(state)
        noautocmd win_gotoid(state.winid)
    endif
    CleanDiffJumpList(state.winid)
enddef

export def ToggleOrOpenDiff()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    StopCursorTimer(state)
    if IsDiffOpen(state)
        CloseDiff(key)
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
        var scroll_char = direction > 0 ? "\<C-e>" : "\<C-y>"
        var feed_cmd = printf('call feedkeys("%d%s", "xt")', count, scroll_char)
        win_execute(target_winid, feed_cmd)
        redraw
    endif
enddef

export def OnStatusCursorMoved()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    StopCursorTimer(state)

    if !state.diff_enabled || !IsDiffOpen(state) || !IsStatusActive(state)
        return
    endif

    var cur_l = line('.')
    var entry = get(state.line_map, string(cur_l), {})
    if empty(entry) || get(entry, 'file', '') == ''
        return
    endif

    if entry.file == get(state, 'current_diff_file', '') && entry.section == get(state, 'current_diff_section', '')
        return
    endif

    var is_large = IsLargeDiffEntry(state, entry)
    var delay_ms = is_large ? LargeDiffDelayMs() : NormalDiffDelayMs()

    if is_large
        ShowPendingLargeDiff(state, entry, delay_ms)
    endif

    state.cursor_timer = timer_start(delay_ms, (_) => {
        if !has_key(views, key)
            return
        endif
        var cur_s = views[key]
        cur_s.cursor_timer = -1
        if !cur_s.diff_enabled || !IsDiffOpen(cur_s) || !IsStatusActive(cur_s)
            return
        endif
        if getcurpos(cur_s.winid)[1] != cur_l
            return
        endif
        OpenDiff(cur_l, view_id)
    })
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
    StopCursorTimer(state)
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
        StopCursorTimer(state)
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
    if !get(state, 'initialized', false) || !get(state, 'is_hidden', false)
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
        StopCursorTimer(state)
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
