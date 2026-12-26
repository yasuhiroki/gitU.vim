vim9script

if exists('b:current_syntax')
    finish
endif

runtime! syntax/gitu-commit.vim

b:current_syntax = 'gitu-show'
