vim9script

import autoload 'gitu/core/buffer.vim'
import autoload 'gitu/core/gh.vim'
import autoload 'gitu/core/git.vim'
import autoload 'gitu/core/notify.vim'
import autoload 'gitu/core/view.vim'
import autoload 'gitu/blame/parser.vim'
import autoload 'gitu/gh/parser.vim' as gh_parser
import autoload 'gitu/gh/view.vim' as gh_view
import autoload 'gitu/log/github.vim'

var next_view_id: number = 0
var views: dict<dict<any>> = {}

const BLAME_DATE_PROP_PREFIX = 'GitUBlameDate'
const BLAME_DATE_COLORS = [
    {gui: '#ffeca7', cterm: 229},
    {gui: '#ffdd8c', cterm: 222},
    {gui: '#ffdd7c', cterm: 221},
    {gui: '#fba447', cterm: 215},
    {gui: '#f68736', cterm: 208},
    {gui: '#f37636', cterm: 202},
    {gui: '#ca6632', cterm: 166},
    {gui: '#c0513f', cterm: 167},
    {gui: '#a2503a', cterm: 131},
    {gui: '#793738', cterm: 95},
]

def EnsurePropTypes()
    for i in range(10)
        var name = BLAME_DATE_PROP_PREFIX .. string(i)
        if !hlexists(name)
            execute printf('highlight default %s guifg=%s ctermfg=%d', name, BLAME_DATE_COLORS[i].gui, BLAME_DATE_COLORS[i].cterm)
        endif
        if empty(prop_type_get(name))
            prop_type_add(name, {'highlight': name})
        endif
    endfor
enddef

export def CalculateAgeIndices(entries: list<dict<any>>): list<number>
    if empty(entries)
        return []
    endif

    var min_time: number = 0
    var max_time: number = 0
    var has_valid_time: bool = false

    for entry in entries
        var t: number = get(entry, 'author_time', 0)
        if t > 0
            if !has_valid_time
                min_time = t
                max_time = t
                has_valid_time = true
            else
                if t < min_time
                    min_time = t
                endif
                if t > max_time
                    max_time = t
                endif
            endif
        endif
    endfor

    if !has_valid_time || max_time == min_time
        return repeat([0], len(entries))
    endif

    var indices: list<number> = []
    var span: float = (max_time - min_time) * 1.0
    for entry in entries
        var t: number = get(entry, 'author_time', 0)
        if t <= 0
            add(indices, 0)
        else
            var rate: float = (max_time - t) * 1.0 / span
            var idx: number = float2nr(floor(rate * 10.0))
            if idx >= 10
                idx = 9
            elseif idx < 0
                idx = 0
            endif
            add(indices, idx)
        endif
    endfor

    return indices
enddef

export def ApplyDateAgeHighlights(bufnr: number, entries: list<dict<any>>)
    if !bufexists(bufnr)
        return
    endif

    EnsurePropTypes()

    var line_count: number = len(getbufline(bufnr, 1, '$'))
    if line_count > 0
        silent! prop_clear(1, line_count, {'bufnr': bufnr})
    endif

    if empty(entries)
        return
    endif

    var indices = CalculateAgeIndices(entries)
    var buckets: dict<list<list<number>>> = {}
    for i in range(10)
        buckets[string(i)] = []
    endfor

    for i in range(len(indices))
        var lnum = i + 1
        var color_idx = indices[i]
        add(buckets[string(color_idx)], [lnum, 1, lnum, 17])
    endfor

    for i in range(10)
        var items = buckets[string(i)]
        if !empty(items)
            prop_add_list({'type': BLAME_DATE_PROP_PREFIX .. string(i), 'bufnr': bufnr}, items)
        endif
    endfor
enddef

def SetWindowsBind(blame_winid: number, file_winid: number, enabled: bool)
    var val: number = enabled ? 1 : 0
    if blame_winid > 0 && win_id2win(blame_winid) > 0
        setwinvar(blame_winid, '&scrollbind', val)
        setwinvar(blame_winid, '&cursorbind', val)
    endif
    if file_winid > 0 && win_id2win(file_winid) > 0
        setwinvar(file_winid, '&scrollbind', val)
        setwinvar(file_winid, '&cursorbind', val)
    endif
enddef

def SyncWindowPositions(blame_winid: number, file_winid: number, lnum: number)
    SetWindowsBind(blame_winid, file_winid, false)

    if blame_winid > 0 && win_id2win(blame_winid) > 0
        win_execute(blame_winid, printf('normal! %dG0zz', lnum))
    endif
    if file_winid > 0 && win_id2win(file_winid) > 0
        win_execute(file_winid, printf('normal! %dG0zz', lnum))
    endif

    SetWindowsBind(blame_winid, file_winid, true)
    if blame_winid > 0 && win_id2win(blame_winid) > 0
        win_execute(blame_winid, 'syncbind')
    endif
enddef

def CurrentHistoryItem(state: dict<any>): dict<any>
    if empty(state.history) || state.history_idx < 0 || state.history_idx >= len(state.history)
        return {}
    endif
    return state.history[state.history_idx]
enddef

def UpdateFileBufferName(state: dict<any>, hist_item: dict<any>)
    var rev_label: string = hist_item.rev == '' ? 'WORKTREE' : hist_item.rev[0 : 6]
    var buf_title = printf('[GitU:BlameFile #%d] %s (%s)', state.id, hist_item.rel_file, rev_label)
    if bufexists(state.file_bufnr)
        win_execute(state.file_winid, 'silent! file ' .. fnameescape(buf_title))
    endif
enddef

def LoadCommitDetail(view_id: number, hash: string)
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]

    if hash == '' || hash =~ '^0\+$'
        buffer.SetLines(state.detail_bufnr, ['Not committed yet (working tree changes).'])
        return
    endif

    git.Run(['show', '--stat', '--patch', hash], {
        cwd: state.cwd,
        task_key: 'gitu_blame_detail_' .. key,
        on_exit: (res: dict<any>) => {
            if !has_key(views, key)
                return
            endif
            var cur_state = views[key]
            if res.status != 0
                buffer.SetLines(cur_state.detail_bufnr, empty(res.stderr) ? ['Failed to load commit detail.'] : res.stderr)
                return
            endif
            var lines = empty(res.stdout) ? ['(No diff change)'] : res.stdout
            buffer.SetLines(cur_state.detail_bufnr, lines)
            buffer.ResetWindowTop(cur_state.detail_winid)
        },
    })
enddef

export def OnBlameCursorMoved(force: bool = false)
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var entry = GetCurrentLineEntry(state)
    var hash: string = get(entry, 'hash', '')
    if hash == ''
        return
    endif
    if !force && hash == state.current_hash
        return
    endif

    state.current_hash = hash
    LoadCommitDetail(view_id, hash)
enddef

def OnBlameLoaded(view_id: number, res: dict<any>)
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var cur_state = views[key]

    if res.status != 0
        SetWindowsBind(cur_state.blame_winid, cur_state.file_winid, false)
        var err_lines: list<string> = empty(res.stderr) ? ['Failed to run git blame.'] : res.stderr
        buffer.SetLines(cur_state.blame_bufnr, err_lines)
        buffer.SetLines(cur_state.file_bufnr, [])
        buffer.SetLines(cur_state.detail_bufnr, err_lines)
        ApplyDateAgeHighlights(cur_state.blame_bufnr, [])
        cur_state.entries = []
        cur_state.loaded = true
        return
    endif

    var parsed = parser.ParseLinePorcelain(res.stdout)
    cur_state.entries = parsed.entries

    if empty(parsed.blame_lines)
        SetWindowsBind(cur_state.blame_winid, cur_state.file_winid, false)
        buffer.SetLines(cur_state.blame_bufnr, ['(Empty file)'])
        buffer.SetLines(cur_state.file_bufnr, [''])
        buffer.SetLines(cur_state.detail_bufnr, ['(Empty file)'])
        ApplyDateAgeHighlights(cur_state.blame_bufnr, [])
        cur_state.loaded = true
        return
    endif

    var hist_item = CurrentHistoryItem(cur_state)
    UpdateFileBufferName(cur_state, hist_item)

    SetWindowsBind(cur_state.blame_winid, cur_state.file_winid, false)
    buffer.SetLines(cur_state.blame_bufnr, parsed.blame_lines)
    buffer.SetLines(cur_state.file_bufnr, parsed.file_lines)
    ApplyDateAgeHighlights(cur_state.blame_bufnr, cur_state.entries)

    var target_lnum: number = get(hist_item, 'lnum', 1)
    var max_lnum: number = len(parsed.blame_lines)
    if target_lnum < 1
        target_lnum = 1
    elseif target_lnum > max_lnum
        target_lnum = max_lnum
    endif

    SyncWindowPositions(cur_state.blame_winid, cur_state.file_winid, target_lnum)
    cur_state.loaded = true

    if cur_state.blame_winid > 0 && win_id2win(cur_state.blame_winid) > 0
        win_execute(cur_state.blame_winid, 'gitu#blame#view#OnBlameCursorMoved(true)')
    endif
enddef

def LoadBlame(view_id: number)
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var hist_item = CurrentHistoryItem(state)
    if empty(hist_item)
        return
    endif

    state.loaded = false
    var args: list<string> = ['blame', '--line-porcelain']
    if hist_item.rev != ''
        add(args, hist_item.rev)
    endif
    extend(args, ['--', hist_item.rel_file])

    git.Run(args, {
        cwd: state.cwd,
        task_key: 'gitu_blame_' .. key,
        on_exit: (res: dict<any>) => OnBlameLoaded(view_id, res),
    })
enddef

def SetupDetailPaneMappings()
    nnoremap <buffer> <silent> q <ScriptCmd>Close()<CR>
    nnoremap <buffer> <silent> gp <ScriptCmd>OpenPullRequest()<CR>
    nnoremap <buffer> <silent> <Tab> <ScriptCmd>CycleFocus(1)<CR>
    nnoremap <buffer> <silent> <S-Tab> <ScriptCmd>CycleFocus(-1)<CR>
enddef

def SetupFilePaneMappings()
    nnoremap <buffer> <silent> q <ScriptCmd>Close()<CR>
    nnoremap <buffer> <silent> u <ScriptCmd>Refresh()<CR>
    nnoremap <buffer> <silent> <CR> <ScriptCmd>BlameParent()<CR>
    nnoremap <buffer> <silent> <C-o> <ScriptCmd>HistoryBack()<CR>
    nnoremap <buffer> <silent> <C-i> <ScriptCmd>HistoryForward()<CR>
    nnoremap <buffer> <silent> gp <ScriptCmd>OpenPullRequest()<CR>
    nnoremap <buffer> <silent> <C-j> <ScriptCmd>MoveDetailView(1, v:count1)<CR>
    nnoremap <buffer> <silent> <C-k> <ScriptCmd>MoveDetailView(-1, v:count1)<CR>
    nnoremap <buffer> <silent> <Tab> <ScriptCmd>CycleFocus(1)<CR>
    nnoremap <buffer> <silent> <S-Tab> <ScriptCmd>CycleFocus(-1)<CR>
    augroup GitUBlameFilePane
        autocmd! * <buffer>
        autocmd CursorMoved <buffer> gitu#blame#view#OnBlameCursorMoved(false)
    augroup END
enddef

export def Open(initial_rev: string = '')
    var file_path: string = expand('%:p')
    if file_path == '' || !filereadable(file_path)
        notify.Warn('No readable file in current buffer')
        return
    endif

    var repo_root: string = git.EnsureRepoRoot(fnamemodify(file_path, ':h'))
    if repo_root == ''
        return
    endif

    var initial_lnum: number = line('.')
    var orig_filetype: string = &filetype

    next_view_id += 1
    var view_id: number = next_view_id
    var key: string = view.GetKey(view_id)

    tabnew
    t:gitu_view_id = view_id

    var detail_winid: number = win_getid()
    var detail_bufnr: number = buffer.InitCurrentScratch('gitu-diff', '[GitU:BlameDetail #' .. key .. ']')
    b:gitu_view_id = view_id
    SetupDetailPaneMappings()

    rightbelow new
    var blame_winid: number = win_getid()
    var blame_bufnr: number = buffer.InitCurrentScratch('gitu-blame', '[GitU:Blame #' .. key .. ']')
    b:gitu_view_id = view_id

    rightbelow vnew
    var file_winid: number = win_getid()
    var file_bufnr: number = buffer.InitCurrentScratch(orig_filetype, '[GitU:BlameFile #' .. key .. ']')
    b:gitu_view_id = view_id
    setlocal number
    setlocal norelativenumber
    setlocal nowrap
    setlocal cursorline
    SetupFilePaneMappings()

    var detail_height: number = get(g:, 'gitu_blame_detail_height', 15)
    if detail_height > 0
        setwinvar(detail_winid, '&winfixheight', 1)
        win_execute(detail_winid, 'resize ' .. string(detail_height))
    endif

    var blame_width: number = get(g:, 'gitu_blame_width', 55)
    if blame_width > 0
        setwinvar(blame_winid, '&winfixwidth', 1)
        win_execute(blame_winid, 'vertical resize ' .. string(blame_width))
    endif

    win_gotoid(blame_winid)

    var rel_file: string = parser.ToRepoRelativePath(repo_root, file_path)
    views[key] = {
        id: view_id,
        cwd: repo_root,
        file_path: file_path,
        detail_bufnr: detail_bufnr,
        detail_winid: detail_winid,
        blame_bufnr: blame_bufnr,
        file_bufnr: file_bufnr,
        blame_winid: blame_winid,
        file_winid: file_winid,
        entries: [],
        history: [{
            rev: initial_rev,
            rel_file: rel_file,
            lnum: initial_lnum,
        }],
        history_idx: 0,
        loaded: false,
        current_hash: '',
    }

    buffer.SetLines(detail_bufnr, ['Loading commit detail and diff...'])
    buffer.SetLines(blame_bufnr, ['Loading git blame...'])
    buffer.SetLines(file_bufnr, ['Loading file...'])

    LoadBlame(view_id)
enddef

def GetCurrentLineEntry(state: dict<any>): dict<any>
    var lnum: number = line('.')
    if lnum < 1 || lnum > len(state.entries)
        return {}
    endif
    return state.entries[lnum - 1]
enddef

export def BlameParent()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var entry = GetCurrentLineEntry(state)
    if empty(entry)
        return
    endif

    var prev_hash: string = get(entry, 'prev_hash', '')
    if prev_hash == ''
        notify.Warn('No older commit for this line (initial commit)')
        return
    endif

    var cur_hist = CurrentHistoryItem(state)
    if !empty(cur_hist)
        cur_hist.lnum = line('.')
    endif

    if state.history_idx < len(state.history) - 1
        state.history = state.history[0 : state.history_idx]
    endif

    var prev_file: string = get(entry, 'prev_file', '')
    if prev_file == '' && !empty(cur_hist)
        prev_file = cur_hist.rel_file
    endif
    var target_lnum: number = get(entry, 'orig_lnum', line('.'))

    add(state.history, {
        rev: prev_hash,
        rel_file: prev_file,
        lnum: target_lnum,
    })
    state.history_idx = len(state.history) - 1
    state.current_hash = ''

    notify.Info(printf('Blaming parent %s (%s)...', prev_hash[0 : 6], prev_file))
    LoadBlame(view_id)
enddef

export def HistoryBack()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    if state.history_idx <= 0
        notify.Info('Already at oldest blame history entry')
        return
    endif

    var cur_hist = CurrentHistoryItem(state)
    if !empty(cur_hist)
        cur_hist.lnum = line('.')
    endif

    state.history_idx -= 1
    state.current_hash = ''
    LoadBlame(view_id)
enddef

export def HistoryForward()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    if state.history_idx >= len(state.history) - 1
        notify.Info('Already at newest blame history entry')
        return
    endif

    var cur_hist = CurrentHistoryItem(state)
    if !empty(cur_hist)
        cur_hist.lnum = line('.')
    endif

    state.history_idx += 1
    state.current_hash = ''
    LoadBlame(view_id)
enddef

export def YankCommitHash(): string
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return ''
    endif
    var entry = GetCurrentLineEntry(views[key])
    var hash: string = get(entry, 'short_hash', '')
    if hash == '' || hash =~ '^0\+$'
        notify.Warn('No committed hash on current line')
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
    var entry = GetCurrentLineEntry(state)
    var hash: string = get(entry, 'hash', '')
    if hash == '' || hash =~ '^0\+$'
        notify.Warn('No committed hash on current line')
        return
    endif
    github.OpenCommit(state.cwd, hash)
enddef

def GetCurrentCommitHash(state: dict<any>): string
    if win_getid() == state.detail_winid
        return get(state, 'current_hash', '')
    endif
    var entry = GetCurrentLineEntry(state)
    return get(entry, 'hash', '')
enddef

export def OpenPullRequest()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var hash: string = GetCurrentCommitHash(state)
    if hash == '' || hash =~ '^0\+$'
        notify.Warn('No committed hash on current line')
        return
    endif

    if !gh.EnsureAvailable()
        return
    endif

    var pr_num: string = github.ResolvePrNumber(state.cwd, hash)
    if pr_num != ''
        gh_view.OpenCommitPrs(state.cwd, [{number: str2nr(pr_num)}])
        return
    endif

    notify.Info(printf('Searching pull request for %s...', hash[0 : 6]))
    gh.Run(['api', printf('repos/{owner}/{repo}/commits/%s/pulls', hash)], {
        cwd: state.cwd,
        task_key: 'gitu_blame_pr_' .. key,
        on_exit: (res: dict<any>) => {
            if !has_key(views, key)
                return
            endif
            if res.status != 0
                notify.Warn(empty(res.stderr)
                    ? printf('Failed to search pull request for commit %s', hash[0 : 6])
                    : join(res.stderr, ' '))
                return
            endif
            var prs = gh_parser.ParseCommitPulls(res.stdout)
            var normalized = gh_parser.NormalizeCommitPulls(prs)
            if empty(normalized)
                notify.Warn(printf('No pull request found for commit %s', hash[0 : 6]))
                return
            endif
            gh_view.OpenCommitPrs(views[key].cwd, normalized)
        },
    })
enddef

export def OpenPullRequestWeb()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var hash: string = GetCurrentCommitHash(state)
    if hash == '' || hash =~ '^0\+$'
        notify.Warn('No committed hash on current line')
        return
    endif
    github.OpenPullRequest(state.cwd, hash)
enddef

export def MoveDetailView(direction: number, count: number = 1)
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var state = views[key]
    var detail_winid: number = get(state, 'detail_winid', -1)
    if detail_winid > 0 && win_id2win(detail_winid) > 0
        buffer.ScrollWindowLines(detail_winid, direction, count)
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
    var panes: list<number> = [state.detail_winid, state.blame_winid, state.file_winid]
    var cur_win: number = win_getid()
    var idx: number = index(panes, cur_win)
    if idx < 0
        idx = 0
    else
        idx = (idx + direction + len(panes)) % len(panes)
    endif
    var target_win: number = panes[idx]
    if win_id2win(target_win) > 0
        win_gotoid(target_win)
    endif
enddef

export def Refresh()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if !has_key(views, key)
        return
    endif
    var cur_hist = CurrentHistoryItem(views[key])
    if !empty(cur_hist)
        cur_hist.lnum = line('.')
    endif
    views[key].current_hash = ''
    LoadBlame(view_id)
enddef

export def GetState(view_id: number = -1): dict<any>
    var id = view_id > 0 ? view_id : view.GetCurrentId()
    return get(views, view.GetKey(id), {})
enddef

export def OnBufWipeout()
    var view_id: number = view.GetCurrentId()
    var key: string = view.GetKey(view_id)
    if has_key(views, key)
        git.StopByKey('gitu_blame_' .. key)
        git.StopByKey('gitu_blame_detail_' .. key)
        gh.StopByKey('gitu_blame_pr_' .. key)
        remove(views, key)
    endif
enddef

export def Close()
    OnBufWipeout()
    buffer.CloseTabOrReset()
enddef
