vim9script

if exists('b:did_ftplugin')
    finish
endif
b:did_ftplugin = 1

import autoload 'gitu/show/view.vim' as show

setlocal nowrap
setlocal cursorline
setlocal nonumber
setlocal norelativenumber
setlocal signcolumn=no
setlocal foldcolumn=0
setlocal nospell
setlocal nobuflisted
setlocal bufhidden=hide

nnoremap <buffer> <silent> q <ScriptCmd>show.Close()<CR>
nnoremap <buffer> <silent> u <ScriptCmd>show.Refresh()<CR>
nnoremap <buffer> <silent> dd <ScriptCmd>show.ToggleOrOpenDiff()<CR>
nnoremap <buffer> <silent> gf <ScriptCmd>show.GoToFile()<CR>
nnoremap <buffer> <silent> o <ScriptCmd>show.GoToFile()<CR>
nnoremap <buffer> <silent> <CR> <ScriptCmd>show.GoToFile()<CR>
nnoremap <buffer> <silent> <C-o> <ScriptCmd>show.JumpBack(v:count1)<CR>
nnoremap <buffer> <silent> <C-i> <ScriptCmd>show.JumpForward(v:count1)<CR>
nnoremap <buffer> <silent> yy <ScriptCmd>show.YankCommitHash()<CR>
nnoremap <buffer> <silent> go <ScriptCmd>show.OpenCommitWeb()<CR>
nnoremap <buffer> <silent> gp <ScriptCmd>show.OpenPullRequestWeb()<CR>
nnoremap <buffer> <silent> <C-j> <ScriptCmd>show.MoveSubView(1, v:count1)<CR>
nnoremap <buffer> <silent> <C-k> <ScriptCmd>show.MoveSubView(-1, v:count1)<CR>
nnoremap <buffer> <silent> <Tab> <ScriptCmd>show.CycleFocus(1)<CR>
nnoremap <buffer> <silent> <S-Tab> <ScriptCmd>show.CycleFocus(-1)<CR>

augroup GitUShowBuffer
    autocmd! * <buffer>
    autocmd BufHidden <buffer> show.OnBufHidden(str2nr(expand('<abuf>')))
    autocmd BufEnter <buffer> show.OnBufEnter(str2nr(expand('<abuf>')))
    autocmd BufWipeout <buffer> show.OnBufWipeout(str2nr(expand('<abuf>')))
augroup END
