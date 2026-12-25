vim9script

if exists('b:current_syntax')
    finish
endif

syntax cluster GitULogPrefix contains=GitULogPrefixFeat,GitULogPrefixFix,GitULogPrefixDocs,GitULogPrefixRefactor,GitULogPrefixPerf,GitULogPrefixTest,GitULogPrefixChore,GitULogPrefix

syntax match GitULogGraph /^[*|/\\_. -]\+/ nextgroup=GitULogHash
syntax match GitULogSpecial /^[*|/\\_. -]*\*\s*\[\%(Unstaged changes\|Staged changes\|stash@{\d\+}\)\]/ contains=GitULogStash nextgroup=GitULogHash skipwhite
syntax match GitULogStash /\<stash@{\d\+}/ contained
syntax match GitULogHash /\<\x\{7,40\}\>/ contained nextgroup=GitULogRefs,@GitULogPrefix skipwhite
syntax match GitULogRefs /([^)]*)/ contained contains=GitULogRefOrigin nextgroup=@GitULogPrefix skipwhite
syntax match GitULogRefOrigin /\%((\|\s\|,\)\@<=origin\/[^, )]\+/ contained

syntax match GitULogPrefix /\<[a-zA-Z][a-zA-Z0-9_-]*\%(([^)]\+)\)\?!\?:/ contained
syntax match GitULogPrefixFeat /\<feat\%(([^)]\+)\)\?!\?:/ contained
syntax match GitULogPrefixFix /\<fix\%(([^)]\+)\)\?!\?:/ contained
syntax match GitULogPrefixDocs /\<docs\%(([^)]\+)\)\?!\?:/ contained
syntax match GitULogPrefixRefactor /\<refactor\%(([^)]\+)\)\?!\?:/ contained
syntax match GitULogPrefixPerf /\<perf\%(([^)]\+)\)\?!\?:/ contained
syntax match GitULogPrefixTest /\<test\%(([^)]\+)\)\?!\?:/ contained
syntax match GitULogPrefixChore /\<\%(chore\|ci\|build\|style\|revert\)\%(([^)]\+)\)\?!\?:/ contained

syntax match GitULogAuthor /<[^>]\+>/
syntax match GitULogDate /(\d\{4\}-\d\{2\}-\d\{2\} \d\{2\}:\d\{2\})$/

highlight default link GitULogGraph Delimiter
highlight default link GitULogSpecial Special
highlight default link GitULogStash Identifier
highlight default link GitULogHash Identifier
highlight default link GitULogRefs Statement
highlight default link GitULogRefOrigin diffRemoved
highlight default link GitULogPrefix Keyword
highlight default link GitULogPrefixFeat diffAdded
highlight default link GitULogPrefixFix Special
highlight default link GitULogPrefixDocs Function
highlight default link GitULogPrefixRefactor PreProc
highlight default link GitULogPrefixPerf Constant
highlight default link GitULogPrefixTest String
highlight default link GitULogPrefixChore Title
highlight default link GitULogAuthor Type
highlight default link GitULogDate Comment

highlight default link diffAdded Statement
highlight default link diffRemoved Special

b:current_syntax = 'gitu-log'
