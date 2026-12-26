vim9script

import autoload 'gitu/core/buffer.vim'
import autoload 'gitu/core/git.vim'
import autoload 'gitu/core/notify.vim'
import autoload 'gitu/core/view.vim'
import autoload 'gitu/log/github.vim'
import autoload 'gitu/log/parser.vim' as log_parser
import autoload 'gitu/show/parser.vim' as parser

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

def StopShowJobs(key: string)
    git.StopByKey('gitu_show_' .. key)
enddef

def IsShowBufferVisible(state: dict<any>): bool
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

def IsShowActive(state: dict<any>): bool
    if !IsShowBufferVisible(state)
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

export def IsShowDiffBuffer(bufnr: number): bool
    if bufnr <= 0 || !bufexists(bufnr)
        return false
    endif
    return getbufvar(bufnr, 'gitu_show_diff', 0) == 1
enddef

export def CleanDiffJumpList(winid: number = 0)
    var target_win = winid > 0 && win_id2win(winid) > 0 ? winid : win_getid()
    var jl = getjumplist(target_win)
    var wiped: dict<bool> = {}
    if !empty(jl) && !empty(jl[0])
        for item in jl[0]
            var bnr = get(item, 'bufnr', -1)
            if bnr > 0 && !has_key(wiped, string(bnr)) && IsShowDiffBuffer(bnr)
                if empty(win_findbuf(bnr))
                    silent! execute 'bwipeout! ' .. bnr
                    wiped[string(bnr)] = true
                endif
            endif
        endfor
    endif
    for bnr in range(1, bufnr('$'))
        if !has_key(wiped, string(bnr)) && IsShowDiffBuffer(bnr) && empty(win_findbuf(bnr))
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
        b:gitu_show_diff = 1
        nnoremap <buffer> <silent> q <ScriptCmd>CloseDiff()<CR>
        nnoremap <buffer> <silent> <expr> <C-j> v:count1 .. "\<C-e>"
        nnoremap <buffer> <silent> <expr> <C-k> v:count1 .. "\<C-y>"
        nnoremap <buffer> <silent> <Tab> <ScriptCmd>CycleFocus(1)<CR>
        nnoremap <buffer> <silent> <S-Tab> <ScriptCmd>CycleFocus(-1)<CR>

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
    state.current_diff_file = ''
    state.current_diff_old_file = ''

    if state.winid > 0 && win_id2win(state.winid) > 0
        setwinvar(state.winid, '&winfixheight', 0)
        if IsShowBufferVisible(state)
            noautocmd win_gotoid(state.winid)
        endif
    endif
    CleanDiffJumpList(state.winid)
enddef

def ResolveParentRef(state: dict<any>): dict<string>
    if state.parent_hash != ''
        return { ref: state.parent_hash, label: state.parent_hash[0 : 6] }
    endif
    if state.is_stash
        var out: list<string> = systemlist(['git', '-C', state.cwd, 'rev-parse', '--short', '--verify', state.rev .. '^1'])
        if v:shell_error == 0 && !empty(out)
            return { ref: state.rev .. '^1', label: trim(out[0]) }
        endif
    endif
    return { ref: '', label: 'BASE' }
enddef

def DiffPaneNames(state: dict<any>, entry: dict<any>, parent_info: dict<string>): dict<string>
    var old_path: string = entry.old_file != '' ? entry.old_file : entry.file
    var left_label: string = (entry.status == 'A' || parent_info.ref == '') ? 'BASE' : parent_info.label
    var right_label: string = state.is_stash ? state.rev : (state.commit_hash != '' ? state.commit_hash[0 : 6] : state.rev)
    var left: string = printf('[GitU:%s] %s', left_label, old_path)
    var right: string = printf('[GitU:%s] %s', right_label, entry.file)
    if left == right
        left = printf('[GitU:PARENT] %s', old_path)
    endif
    return { left: left, right: right }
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
    var show_height: number = get(g:, 'gitu_show_height', 15)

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
    endif

    var left_bufnr: number = SetupDiffPaneBuffer(left_winid, view_id, left_name, entry.file, left_lines)
    var right_bufnr: number = SetupDiffPaneBuffer(right_winid, view_id, right_name, entry.file, right_lines)

    state.diff_left_bufnr = left_bufnr
    state.diff_right_bufnr = right_bufnr

    win_execute(left_winid, 'diffthis')
    win_execute(right_winid, 'diffthis')
    win_execute(left_winid, 'diffupdate')

    state.current_diff_file = entry.file
    state.current_diff_old_file = entry.old_file

    if show_height > 0 && IsShowBufferVisible(state)
        setwinvar(state.winid, '&winfixheight', 1)
        win_execute(state.winid, 'resize ' .. string(show_height))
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

export def CloseDiff(key: string = '')
    var lookup_key = key != '' ? key : view.GetKey(view.GetCurrentId())
    if !has_key(views, lookup_key)
        return
    endif
    var state = views[lookup_key]
    state.diff_enabled = false
    CloseDiffWindows(state)
enddef

export def OpenDiff(target_lnum: number = -1, explicit_view_id: number = -1)
    var view_id: number = explicit_view_id > 0 ? explicit_view_id : view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]

    if !IsShowActive(state)
        return
    endif

    var lnum = target_lnum > 0 ? target_lnum : getcurpos(state.winid)[1]
    var entry: dict<any> = get(state.line_map, string(lnum), {})
    if empty(entry) || get(entry, 'file', '') == ''
        return
    endif

    state.diff_enabled = true

    var parent_info: dict<string> = ResolveParentRef(state)
    var names: dict<string> = DiffPaneNames(state, entry, parent_info)
    var old_path: string = entry.old_file != '' ? entry.old_file : entry.file
    var left_lines: list<string> = []
    var right_lines: list<string> = []

    if entry.is_binary
        left_lines = (entry.status == 'A' || parent_info.ref == '') ? [''] : ['(Binary file)']
        right_lines = entry.status == 'D' ? [''] : ['(Binary file)']
    else
        left_lines = (entry.status == 'A' || parent_info.ref == '') ? [''] : GetBlobLines(state.cwd, parent_info.ref .. ':' .. old_path)
        right_lines = entry.status == 'D' ? [''] : GetBlobLines(state.cwd, state.rev .. ':' .. entry.file)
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
    var entry: dict<any> = get(state.line_map, string(line('.')), {})
    if IsDiffOpen(state)
        var is_same_file: bool = !empty(entry)
            && get(entry, 'file', '') == get(state, 'current_diff_file', '')
            && get(entry, 'old_file', '') == get(state, 'current_diff_old_file', '')
        if empty(entry) || get(entry, 'file', '') == '' || is_same_file
            CloseDiff(key)
        else
            OpenDiff()
        endif
    else
        if empty(entry) || get(entry, 'file', '') == ''
            return
        endif
        state.diff_enabled = true
        OpenDiff()
    endif
enddef

def LoadShow(view_id: number)
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var is_stash: bool = state.rev =~# '^stash@{\d\+}$'
    state.is_stash = is_stash

    var format_str: string = is_stash
        ? ('Stash: ' .. state.rev .. '%nCommit: %H%d%nAuthor: %an <%ae>%nDate:   %ad%n%n%B%n--- Files ---')
        : 'Commit: %H%d%nAuthor: %an <%ae>%nDate:   %ad%nParent: %p%n%n%B%n--- Files ---'

    var args: list<string> = [
        '-c', 'core.quotepath=false',
        'show',
        '--first-parent',
        '--raw',
        '--numstat',
        '--date=iso',
        '--format=' .. format_str,
        state.rev,
    ]

    git.Run(args, {
        cwd: state.cwd,
        task_key: 'gitu_show_' .. key,
        on_exit: (res: dict<any>) => {
            if !has_key(views, key)
                return
            endif
            var cur_state = views[key]
            if res.status != 0
                cur_state.line_map = {}
                var err_lines: list<string> = empty(res.stderr) ? ['Failed to load commit details.'] : res.stderr
                buffer.SetLines(cur_state.bufnr, err_lines)
                return
            endif

            var formatted: list<string> = log_parser.FormatCommitDetail(res.stdout)
            var meta: dict<string> = parser.ExtractCommitMeta(formatted)
            cur_state.commit_hash = meta.hash
            cur_state.parent_hash = meta.parent_hash
            cur_state.line_map = parser.BuildFileLineMap(formatted)

            var cur_lnum: number = IsShowBufferVisible(cur_state)
                ? getcurpos(cur_state.winid)[1]
                : 1

            buffer.SetLines(cur_state.bufnr, formatted)

            var first_file_lnum: number = FindFirstFileLnum(cur_state.line_map)
            var target_lnum: number = cur_lnum
            if (target_lnum <= 1 || !has_key(cur_state.line_map, string(target_lnum))) && first_file_lnum > 0
                target_lnum = first_file_lnum
            endif

            if IsShowBufferVisible(cur_state)
                win_execute(cur_state.winid, 'keepjumps normal! ' .. string(target_lnum) .. 'G0')
            endif

            if cur_state.diff_enabled && IsDiffOpen(cur_state)
                var matched_lnum: number = -1
                for [l_str, ent] in items(cur_state.line_map)
                    if get(ent, 'file', '') == cur_state.current_diff_file
                        && get(ent, 'old_file', '') == cur_state.current_diff_old_file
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

export def OpenForRepo(cwd: string, rev: string = 'HEAD')
    if cwd == ''
        return
    endif
    var target_rev: string = trim(rev) != '' ? trim(rev) : 'HEAD'

    next_view_id += 1
    var view_id: number = next_view_id
    var key: string = view.GetKey(view_id)

    tabnew
    t:gitu_view_id = view_id

    var winid: number = win_getid()
    var bufnr: number = buffer.InitCurrentScratch('gitu-show', '[GitU:Show #' .. key .. ']', 'hide')
    b:gitu_view_id = view_id
    CleanDiffJumpList(winid)

    views[key] = {
        id: view_id,
        cwd: cwd,
        rev: target_rev,
        is_stash: target_rev =~# '^stash@{\d\+}$',
        commit_hash: '',
        parent_hash: '',
        bufnr: bufnr,
        winid: winid,
        line_map: {},
        diff_enabled: false,
        diff_left_winid: -1,
        diff_right_winid: -1,
        diff_left_bufnr: -1,
        diff_right_bufnr: -1,
        current_diff_file: '',
        current_diff_old_file: '',
        is_hidden: false,
    }

    buffer.SetLines(bufnr, ['Loading commit details...'])
    LoadShow(view_id)
enddef

export def Open(rev: string = '')
    var repo_root: string = git.EnsureRepoRoot()
    if repo_root == ''
        return
    endif
    var target_rev: string = trim(rev) != '' ? trim(rev) : 'HEAD'
    OpenForRepo(repo_root, target_rev)
enddef

export def Refresh()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    LoadShow(view_id)
enddef

export def RefreshAll()
    for view_id in keys(views)
        LoadShow(str2nr(view_id))
    endfor
enddef

export def MoveSubView(direction: number, count: number = 1)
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

export def GoToFile()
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

    var target_path = state.cwd .. '/' .. entry.file
    if !filereadable(target_path)
        notify.Warn('File not found in working tree: ' .. entry.file)
        return
    endif

    state.is_hidden = true
    StopShowJobs(key)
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
    while IsShowDiffBuffer(bufnr('%')) && steps < 100
        var prev_buf = bufnr('%')
        var prev_lnum = line('.')
        silent! execute 'normal! 1' .. key
        if bufnr('%') == prev_buf && line('.') == prev_lnum
            break
        endif
        steps += 1
    endwhile

    if IsShowDiffBuffer(bufnr('%')) && orig_bufnr > 0 && bufexists(orig_bufnr)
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

export def YankCommitHash(): string
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return ''
    endif
    var state = views[key]
    var hash: string = state.commit_hash != '' ? state.commit_hash[0 : 6] : (state.is_stash ? '' : state.rev)
    if hash == ''
        notify.Warn('No commit hash available')
        return ''
    endif

    var reg: string = v:register
    setreg(reg, hash)
    if reg == '"'
        if &clipboard =~# 'unnamedplus'
            setreg('+', hash)
        endif
        if &clipboard =~# 'unnamed'
            setreg('*', hash)
        endif
    endif

    notify.Info('Copied ' .. hash)
    return hash
enddef

export def OpenCommitWeb()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    if state.commit_hash == ''
        notify.Warn('No commit hash available')
        return
    endif
    github.OpenCommit(state.cwd, state.commit_hash)
enddef

export def OpenPullRequestWeb()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    if state.commit_hash == ''
        notify.Warn('No commit hash available')
        return
    endif
    github.OpenPullRequest(state.cwd, state.commit_hash)
enddef

export def GetState(view_id: number = -1): dict<any>
    var id = view_id > 0 ? view_id : view.GetCurrentId()
    return get(views, view.GetKey(id), {})
enddef

export def OnBufHidden(abuf: number = -1)
    var view_id: number = ResolveViewId(abuf)
    var key: string = view.GetKey(view_id)
    if has_key(views, key)
        var state = views[key]
        state.is_hidden = true
        StopShowJobs(key)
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
    LoadShow(view_id)
enddef

export def OnBufWipeout(abuf: number = -1)
    var view_id: number = ResolveViewId(abuf)
    var key: string = view.GetKey(view_id)
    if has_key(views, key)
        var state = views[key]
        StopShowJobs(key)
        CloseDiff(key)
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
    buffer.CloseTabOrReset()
    if bufnr > 0 && bufexists(bufnr)
        silent! execute 'bwipeout! ' .. bufnr
    endif
enddef

export def Complete(arg_lead: string, cmd_line: string, cursor_pos: number): list<string>
    return parser.Complete(arg_lead, cmd_line, cursor_pos)
enddef

view.RegisterRefresher('show', RefreshAll)
