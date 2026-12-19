vim9script

if exists('b:did_ftplugin')
    finish
endif
b:did_ftplugin = 1

import autoload 'gitu/log/view.vim' as log

setlocal nowrap
setlocal cursorline
setlocal nonumber
setlocal norelativenumber
setlocal signcolumn=no
setlocal foldcolumn=0
setlocal nospell
setlocal nobuflisted

nnoremap <buffer> <silent> q <ScriptCmd>log.Close()<CR>
nnoremap <buffer> <silent> u <ScriptCmd>log.Refresh()<CR>
nnoremap <buffer> <silent> a <ScriptCmd>log.PromptAction()<CR>
nnoremap <buffer> <silent> fi <ScriptCmd>log.Fixup()<CR>
nnoremap <buffer> <silent> ri <ScriptCmd>log.RebaseInteractive()<CR>
nnoremap <buffer> <silent> rw <ScriptCmd>log.Reword()<CR>
nnoremap <buffer> <silent> yy <ScriptCmd>log.YankCommitHash()<CR>
nnoremap <buffer> <silent> dd <ScriptCmd>log.DropStash()<CR>
nnoremap <buffer> <silent> go <ScriptCmd>log.OpenCommitWeb()<CR>
nnoremap <buffer> <silent> gp <ScriptCmd>log.OpenPullRequestWeb()<CR>
nnoremap <buffer> <silent> <CR> <ScriptCmd>log.OnLogCursorMoved(true)<CR>
nnoremap <buffer> <silent> <C-j> <ScriptCmd>log.MoveDiffView(1, v:count1)<CR>
nnoremap <buffer> <silent> <C-k> <ScriptCmd>log.MoveDiffView(-1, v:count1)<CR>
nnoremap <buffer> <silent> <Tab> <ScriptCmd>log.CycleFocus(1)<CR>
nnoremap <buffer> <silent> <S-Tab> <ScriptCmd>log.CycleFocus(-1)<CR>

command! -buffer -nargs=1 -complete=customlist,log.ActionComplete GitULogAction log.ExecuteAction(<f-args>)

augroup GitULogBuffer
    autocmd! * <buffer>
    autocmd CursorMoved <buffer> log.OnLogCursorMoved(false)
    autocmd BufWipeout <buffer> log.OnBufWipeout()
augroup END
