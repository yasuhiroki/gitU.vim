vim9script

if exists('b:current_syntax')
    finish
endif

b:markdown_yaml_head = 0
syntax include @GitUGhMarkdown syntax/markdown.vim
unlet! b:current_syntax
unlet! b:markdown_yaml_head

syntax case match
syntax clear markdownError
syntax clear markdownCodeBlock
syntax region markdownCodeBlock matchgroup=markdownCodeDelimiter start=/^\s*\z(`\{3,\}\).*$/ end=/^\s*\z1\ze\s*$/ keepend contained
syntax region markdownCodeBlock matchgroup=markdownCodeDelimiter start=/^\s*\z(\~\{3,\}\).*$/ end=/^\s*\z1\ze\s*$/ keepend contained
syntax match markdownBlockquote / \{,3}>\%(\s\|$\)/ contained nextgroup=@markdownBlock
syntax match markdownListMarker /\s*[-*+]\%(\s\+\S\)\@=/ contained
syntax match markdownOrderedListMarker /\s*\<\d\+\.\%(\s\+\S\)\@=/ contained

syntax match GitUGhHeader /^\(Issue\|PR\|Project\|Item\|Title\|Author\|Branch\|Review\|Assignees\|Labels\|Milestone\|Created\|Updated\|URL\|Owner\|Items\|Description\|Type\|Status\|Repository\):/
syntax match GitUGhDivider /^--- .* ---$/
syntax match GitUGhNumber /\%(^\|[^[:alnum:]_&]\)\zs#\d\+\>/
syntax match GitUGhStateOpen /\[OPEN\]/
syntax match GitUGhStateClosed /\[CLOSED\]/
syntax match GitUGhStateMerged /\[MERGED\]/
syntax match GitUGhStateDraft /\[DRAFT\]/
syntax match GitUGhAuthor /\%(^\|[^[:alnum:]_]\)\zs@[A-Za-z0-9_.-]\+/
syntax match GitUGhCommentDate /([^()]\+)\ze:$/ contained
syntax match GitUGhCommentHeader /^@[A-Za-z0-9_.-]\+ ([^()]\+):$/ contains=GitUGhAuthor,GitUGhCommentDate
syntax match GitUGhFileModified /^M\t.*/ contains=GitUGhStatusModified
syntax match GitUGhStatusModified /^M\ze\t/ contained
syntax match GitUGhItemStatus /^\s\+\[[^\]]\+\]/

syntax region GitUGhMarkdownSection
    \ matchgroup=GitUGhDivider
    \ start=/^--- \%(Description\|Comments (\d\+)\|Readme\) ---$/
    \ end=/^\ze--- \%(Description\|Comments (\d\+)\|Files\|Readme\|Items (\d\+)\) ---$/
    \ contains=@GitUGhMarkdown,GitUGhCommentHeader,GitUGhAuthor,GitUGhNumber

highlight default link GitUGhHeader Keyword
highlight default link GitUGhDivider Title
highlight default link GitUGhNumber Identifier
highlight default link GitUGhStateOpen diffAdded
highlight default link GitUGhStateClosed diffRemoved
highlight default link GitUGhStateMerged Constant
highlight default link GitUGhStateDraft Comment
highlight default link GitUGhAuthor Type
highlight default link GitUGhCommentDate Comment
highlight default link GitUGhFileModified Directory
highlight default link GitUGhStatusModified diffChanged
highlight default link GitUGhItemStatus Statement
highlight default link markdownCode Special
highlight default link markdownCodeBlock Special

highlight default link diffAdded Statement
highlight default link diffRemoved Special
highlight default link diffChanged Type

b:current_syntax = 'gitu-gh-detail'
