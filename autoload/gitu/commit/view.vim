vim9script

import autoload 'gitu/core/git.vim'
import autoload 'gitu/core/notify.vim'
import autoload 'gitu/core/view.vim'
import autoload 'gitu/commit/parser.vim'

var sessions: dict<dict<any>> = {}
var next_session_id: number = 0

def OnCommitExit(tmp_msg_file: string, res: dict<any>, OnExit: any = null)
    delete(tmp_msg_file)
    if res.status != 0
        var error_output: string = empty(res.stderr) ? join(res.stdout, ' ') : join(res.stderr, ' ')
        notify.Error('Commit failed: ' .. error_output)
    else
        var summary: string = empty(res.stdout) ? 'Commit completed successfully.' : res.stdout[0]
        notify.Info(summary)
        view.RefreshAll()
    endif

    if type(OnExit) == v:t_func
        call(OnExit, [res])
    endif
enddef

def ExecuteCommit(
    repo_root: string,
    message_lines: list<string>,
    extra_args: list<string>,
    reword_target: string = '',
    OnExit: any = null
)
    var tmp_msg_file: string = tempname()
    writefile(message_lines, tmp_msg_file)

    var run_opts: dict<any> = {
        cwd: repo_root,
        task_key: 'gitu_commit_exec',
        on_exit: (res: dict<any>) => OnCommitExit(tmp_msg_file, res, OnExit),
    }

    var cmd_args: list<string>
    if reword_target != ''
        # Constraint: git forbids combining --fixup=reword:<rev> with -F/-m, so feed the message via GIT_EDITOR.
        cmd_args = ['-c', 'advice.waitingForEditor=false', 'commit'] + extra_args
        run_opts.env = {
            GITU_COMMIT_MSG_FILE: tmp_msg_file,
            GIT_EDITOR: 'sh -c ''cat "$GITU_COMMIT_MSG_FILE" > "$1"'' _',
        }
    else
        cmd_args = ['commit', '-F', tmp_msg_file] + extra_args
    endif

    git.Run(cmd_args, run_opts)
enddef

export def OnBufWrite()
    var session_key: string = get(b:, 'gitu_commit_session_key', '')
    if session_key == '' || !has_key(sessions, session_key)
        setlocal nomodified
        return
    endif

    var session = sessions[session_key]
    session.saved = true
    session.saved_lines = getline(1, '$')
    setlocal nomodified
    notify.Info('Commit message saved. Close (:wq) to commit.')
enddef

export def OnBufWipeout()
    var bufnr: number = str2nr(expand('<abuf>'))
    var session_key: string = bufnr > 0 ? getbufvar(bufnr, 'gitu_commit_session_key', '') : ''
    if session_key == ''
        session_key = get(b:, 'gitu_commit_session_key', '')
    endif
    if session_key == '' || !has_key(sessions, session_key)
        return
    endif

    git.StopByKey('gitu_commit_status_' .. session_key)
    git.StopByKey('gitu_commit_diff_' .. session_key)

    var session = sessions[session_key]
    remove(sessions, session_key)
    var OnExit: any = get(session, 'on_exit', null)

    if !session.saved
        notify.Info('Commit aborted.')
        if type(OnExit) == v:t_func
            call(OnExit, [{ status: 1, stdout: [], stderr: [], aborted: true, message: 'Commit aborted.' }])
        endif
        return
    endif

    var cleaned: list<string> = parser.FilterCommitMessage(session.saved_lines, get(session, 'comment_char', '#'))
    if empty(cleaned)
        notify.Warn('Aborting commit due to empty commit message.')
        if type(OnExit) == v:t_func
            call(OnExit, [{ status: 1, stdout: [], stderr: [], aborted: true, message: 'Empty commit message' }])
        endif
        return
    endif

    ExecuteCommit(session.repo_root, cleaned, session.extra_args, get(session, 'reword_target', ''), OnExit)
enddef

def ReplacePlaceholderLines(bufnr: number, placeholder: string, replacement: list<string>)
    if !bufexists(bufnr)
        return
    endif
    var buf_lines: list<string> = getbufline(bufnr, 1, '$')
    var idx: number = index(buf_lines, placeholder)
    if idx < 0
        return
    endif

    var was_modified: bool = !!getbufvar(bufnr, '&modified')
    var lnum: number = idx + 1
    if empty(replacement)
        deletebufline(bufnr, lnum)
    else
        setbufline(bufnr, lnum, replacement[0])
        if len(replacement) > 1
            appendbufline(bufnr, lnum, replacement[1 :])
        endif
    endif
    if !was_modified
        setbufvar(bufnr, '&modified', 0)
    endif
enddef

def AppendBufferLinesPreservingModified(bufnr: number, extra_lines: list<string>)
    if !bufexists(bufnr) || empty(extra_lines)
        return
    endif
    var was_modified: bool = !!getbufvar(bufnr, '&modified')
    var end_lnum: number = len(getbufline(bufnr, 1, '$'))
    appendbufline(bufnr, end_lnum, extra_lines)
    if !was_modified
        setbufvar(bufnr, '&modified', 0)
    endif
enddef

def StartAsyncCommitDetails(
    session_key: string,
    bufnr: number,
    repo_root: string,
    is_amend: bool,
    is_verbose: bool,
    comment_char: string,
    placeholder: string
)
    var async_state: dict<any> = {
        status_applied: false,
        diff_done: !is_verbose,
        diff_lines: [],
    }

    git.Run(['status'], {
        cwd: repo_root,
        task_key: 'gitu_commit_status_' .. session_key,
        on_exit: (res: dict<any>) => {
            if !has_key(sessions, session_key) || !bufexists(bufnr)
                return
            endif
            var lines: list<string> = res.status == 0 ? parser.FormatStatusComments(res.stdout, comment_char) : []
            if is_verbose && async_state.diff_done
                extend(lines, parser.FormatVerboseDiffSection(async_state.diff_lines, comment_char))
            endif
            ReplacePlaceholderLines(bufnr, placeholder, lines)
            async_state.status_applied = true
        },
    })

    if is_verbose
        var diff_args: list<string> = is_amend ? ['diff', 'HEAD^', 'HEAD'] : ['diff', '--cached']
        git.Run(diff_args, {
            cwd: repo_root,
            task_key: 'gitu_commit_diff_' .. session_key,
            on_exit: (res: dict<any>) => {
                if !has_key(sessions, session_key) || !bufexists(bufnr)
                    return
                endif
                async_state.diff_lines = res.status == 0 ? res.stdout : []
                async_state.diff_done = true
                if async_state.status_applied
                    AppendBufferLinesPreservingModified(bufnr, parser.FormatVerboseDiffSection(async_state.diff_lines, comment_char))
                endif
            },
        })
    endif
enddef

def OpenCommitTab(repo_root: string, extra_args: list<string>, opts: dict<any> = {})
    var initial: dict<any> = parser.BuildCommitInitialState(repo_root, extra_args)
    var OnExit: any = get(opts, 'on_exit', null)
    if get(initial, 'error', '') != ''
        notify.Error(initial.error)
        if type(OnExit) == v:t_func
            call(OnExit, [{ status: 1, stdout: [], stderr: [initial.error], message: initial.error }])
        endif
        return
    endif

    next_session_id += 1
    var session_id: number = next_session_id
    var session_key: string = string(session_id)

    tabnew
    var winid: number = win_getid()
    var bufnr: number = bufnr('%')

    setlocal buftype=acwrite
    setlocal bufhidden=wipe
    setlocal noswapfile
    silent! execute 'noautocmd file ' .. fnameescape('[GitU:COMMIT_EDITMSG #' .. session_key .. ']')
    setlocal filetype=gitcommit

    var initial_lines: list<string> = copy(initial.lines)
    add(initial_lines, initial.status_placeholder)
    setline(1, initial_lines)
    setlocal nomodified
    cursor(get(initial, 'cursor_line', 1), 1)

    sessions[session_key] = {
        id: session_id,
        repo_root: repo_root,
        extra_args: extra_args,
        reword_target: get(initial, 'reword_target', ''),
        comment_char: initial.comment_char,
        bufnr: bufnr,
        winid: winid,
        saved: false,
        saved_lines: [],
        on_exit: OnExit,
    }

    b:gitu_commit_session_key = session_key

    augroup GitUCommitEditor
        autocmd! * <buffer>
        autocmd BufWriteCmd <buffer> OnBufWrite()
        autocmd BufWipeout <buffer> OnBufWipeout()
    augroup END

    StartAsyncCommitDetails(
        session_key,
        bufnr,
        repo_root,
        initial.is_amend,
        initial.is_verbose,
        initial.comment_char,
        initial.status_placeholder
    )
enddef

export def OpenForRepoWithOpts(repo_root: string, extra_args: list<string> = [], opts: dict<any> = {})
    if repo_root == ''
        return
    endif

    var skip_staged_check: bool = get(opts, 'skip_staged_check', false)
    if !skip_staged_check && parser.RequiresStagedChanges(extra_args)
        system(['git', '--no-optional-locks', '-C', repo_root, 'diff', '--cached', '--quiet'])
        if v:shell_error == 0
            notify.Warn('nothing to commit (use git add or << in :GitUStatus to stage changes)')
            return
        endif
    endif

    OpenCommitTab(repo_root, extra_args, opts)
enddef

export def OpenForRepo(repo_root: string, skip_staged_check: bool = false, ...extra_args: list<string>)
    OpenForRepoWithOpts(repo_root, extra_args, { skip_staged_check: skip_staged_check })
enddef

export def Open(...extra_args: list<string>)
    var repo_root: string = git.EnsureRepoRoot()
    if repo_root == ''
        return
    endif

    call(OpenForRepo, [repo_root, false] + extra_args)
enddef

export def Complete(arg_lead: string, cmd_line: string, cursor_pos: number): list<string>
    return parser.Complete(arg_lead, cmd_line, cursor_pos)
enddef
