vim9script

if exists('b:current_syntax')
    finish
endif

syntax match GitUBlameHash /\<\x\{7,40\}\>/
syntax match GitUBlameDate /^\d\{4\}-\d\{2\}-\d\{2\} \d\{2\}:\d\{2\}/
syntax match GitUBlameAuthor /<[^>]\+>$/

highlight default link GitUBlameHash Identifier
highlight default link GitUBlameDate Comment
highlight default link GitUBlameAuthor Type

# Heatmap color scale for commit dates (0: newest/peach -> 9: oldest/brown)
highlight default GitUBlameDate0 guifg=#ffeca7 ctermfg=229
highlight default GitUBlameDate1 guifg=#ffdd8c ctermfg=222
highlight default GitUBlameDate2 guifg=#ffdd7c ctermfg=221
highlight default GitUBlameDate3 guifg=#fba447 ctermfg=215
highlight default GitUBlameDate4 guifg=#f68736 ctermfg=208
highlight default GitUBlameDate5 guifg=#f37636 ctermfg=202
highlight default GitUBlameDate6 guifg=#ca6632 ctermfg=166
highlight default GitUBlameDate7 guifg=#c0513f ctermfg=167
highlight default GitUBlameDate8 guifg=#a2503a ctermfg=131
highlight default GitUBlameDate9 guifg=#793738 ctermfg=95

b:current_syntax = 'gitu-blame'
