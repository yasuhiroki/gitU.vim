# gitU.vim

A Vim plugin for Git operations, written in Vim9 script.

## Features

- **3-Pane Git Log Viewer (`:GitULog`)**: Interactive commit log graph (including unstaged/staged changes and stashes), commit details/file list, and diff preview panes in a new tab page.
- **Commit Actions (`a`, `fi`, `ri`, `rw`)**: Action runner on the selected commit in `:GitULog`. Supports `fixup` (`f` / `fi`) to create a `git commit --fixup` with staged changes, `rebase` (`r` / `ri`) to launch an interactive rebase (`git rebase -i`) in a terminal buffer, and `reword` (`w` / `rw`) to create a `git commit --fixup=reword` commit in a new commit editor tab.
- **Interactive Git Status (`:GitUStatus` / `:GitU`)**: Fast overview of staged, unstaged, and untracked files.
  - `<<` / `>>`: Stage (`git add`) / unstage (`git restore --staged`) file(s)
  - `dd`: Toggle side-by-side (`vimdiff`) diff preview (while open, automatically updates on cursor move; pre-detects large diffs and delays rendering by 3 seconds)
  - `pp`: 3-way vertical patch editor (`HEAD` | `STAGE` | `CURRENT`)
  - `o` / `gf` / `<CR>`: Open the file under cursor (`<C-o>` / `<C-i>` navigates back/forward while ignoring diff buffers)
- **Interactive Git Show (`:GitUShow [rev]`)**: Inspect a commit (or stash) in a top details pane (same format as `:GitULog` top-right) with `dd` toggling side-by-side (`vimdiff`) diffs against the parent commit.
- **Git Commit Editor (`:GitUCommit`)**: Opens a commit editor in a new tab respecting `commit.template`, `core.commentChar`, `commit.verbose`, `prepare-commit-msg` hooks, and merge/squash messages.
- **3-Pane Git Blame Viewer (`:GitUBlame`)**: Inspect line-by-line blame annotations alongside commit details/diff and file contents, with `<CR>` to blame parent commits and `<C-o>` / `<C-i>` history navigation.
- **Asynchronous Git Proxy (`:GitU <args...>`)**: Run any Git commands asynchronously directly from Vim with completion (e.g., `:GitU push`, `:GitU fetch`, `:GitU checkout <branch>`). Running `:GitU` without arguments opens the status viewer.
- **Optional GitHub CLI (`gh`) Integration (`:GitUIssue`, `:GitUPr`, `:GitUProject`, `:GitUGh`)**: Multi-pane viewers for listing and inspecting GitHub Issues, Pull Requests (with file-filterable diffs), and Projects/items.

### Screenshot

`:GitUStatus`
<img width="100%" alt="image" src="https://github.com/user-attachments/assets/d4f4a82c-b812-4190-84df-79a603dcffbc" />

show diff in `:GitUStatus`
<img width="100%" alt="image" src="https://github.com/user-attachments/assets/ce60d67b-b709-4cdb-8e67-14b360295ef3" />

`:GitULog`
<img width="100%" alt="image" src="https://github.com/user-attachments/assets/fab6a25e-12cc-4499-a3f3-811064983812" />

`:GitUBlame`
<img width="100%" alt="image" src="https://github.com/user-attachments/assets/baccab14-0b47-4bbf-9a7e-2e77a9e58343" />

## Requirements

- Vim 9.2.0250 or later
- `git` command
- *(Optional)* `gh` (GitHub CLI) for `:GitUIssue`, `:GitUPr`, `:GitUProject`, and `:GitUGh`

## Usage

```vim
" Open 3-pane interactive Git log viewer
:GitULog
:GitULog --all
:GitULog <pattern>       " Filter commits matching diff pattern (-G)

" Open interactive Git status
:GitUStatus
:GitU

" Run arbitrary Git commands asynchronously with completion
:GitU push
:GitU fetch --prune
:GitU checkout <branch>
:GitU stash pop

" Open interactive commit viewer (defaults to HEAD)
:GitUShow
:GitUShow HEAD~1

" Open commit editor in a new tab (write and close :wq to commit)
:GitUCommit
:GitUCommit --amend

" Open 3-pane interactive Git blame viewer for the current file
:GitUBlame
:GitUBlame HEAD~3

" Optional GitHub CLI (gh) views (list & show)
:GitUIssue
:GitUIssue show 123
:GitUPr
:GitUPr show 45
:GitUProject
:GitUProject show 1 --owner <owner>
:GitUGh issue list --state all
```

### Key Mappings

#### Within `:GitULog` panes:
- `q`: Close the GitU view and cancel background jobs
- `u`: Update / refresh the view
- `a`: Action prompt for selected commit (`fixup` / `f` / `fi`, `rebase` / `r` / `ri`, `reword` / `w` / `rw`)
- `fi`: Create a fixup commit (`git commit --fixup=<hash>`) targeting the selected commit using staged changes
- `ri`: Start interactive rebase (`git rebase -i`) targeting the selected commit
- `rw`: Create a reword commit (`git commit --fixup=reword:<hash>`) targeting the selected commit in a new commit editor tab
- `yy` (in log pane): Copy commit hash of the current line
- `dd` (in log pane): Drop the stash entry on the current line (`git stash drop`) after confirmation
- `go`: Open the commit on GitHub in the web browser
- `gp`: Open the pull request containing the commit on GitHub in the web browser
- `<C-j>` / `<C-k>`: Scroll downwards / upwards in the diff pane without moving cursor focus
- `<Tab>` / `<S-Tab>`: Cycle focus across panes
- `<CR>` (in log pane): Open `:GitUShow` for the commit or stash entry under cursor (force-refreshes unstaged/staged entries in place)
- `<CR>` (in commit pane): Jump to diff of the selected file

#### Within `:GitUStatus` buffer:
- `<<` (Normal / Visual): Stage the file(s) under cursor or in visual selection (`git add`)
- `>>` (Normal / Visual): Unstage the file(s) under cursor or in visual selection (`git restore --staged`)
- `dd`: Toggle side-by-side (`vimdiff`) diff preview of the file under cursor (focus stays on status window)
- `pp`: Open 3-way vertical patch editor (`HEAD` | `STAGE` | `CURRENT`)
- `cc`: Open commit editor tab (`:GitUCommit`)
- `o` / `gf` / `<CR>`: Open the file under cursor in the current window
- `<C-o>` / `<C-i>`: Navigate jumplist backward / forward (ignoring status diff buffers)
- `<C-j>` / `<C-k>`: Scroll downwards / upwards in the diff or patch view without moving cursor focus
- `<Tab>` / `<S-Tab>`: Cycle focus across status and diff panes
- `u`: Update / refresh the status view
- `q`: Close the status view (or close the diff preview when pressed inside a diff pane)

#### Within 3-Way Patch Editor (`pp`):
- `do` / `dp`: Pull or put diff changes across panels
- `:w` (in center STAGE panel): Write staged changes directly into the Git index
- `<C-j>` / `<C-k>`: Scroll downwards / upwards across the 3 panels
- `q`: Exit diff mode, close panels, and return to status view

#### Within `:GitUShow` buffer:
- `dd`: Toggle side-by-side (`vimdiff`) diff preview against the parent commit (focus stays on show window)
- `o` / `gf` / `<CR>`: Open the file under cursor from the working tree in the current window
- `<C-o>` / `<C-i>`: Navigate jumplist backward / forward (ignoring show diff buffers)
- `yy`: Copy commit hash
- `go`: Open the commit on GitHub in the web browser
- `gp`: Open the pull request containing the commit on GitHub in the web browser
- `<C-j>` / `<C-k>`: Scroll downwards / upwards in the diff view without moving cursor focus
- `<Tab>` / `<S-Tab>`: Cycle focus across show and diff panes
- `u`: Update / refresh the show view
- `q`: Close the show view (or close the diff preview when pressed inside a diff pane)

#### Within `:GitUBlame` buffer:
- `<CR>`: Re-blame file at the parent commit prior to the selected line's commit
- `<C-o>` / `<C-i>`: Step backward / forward through blame commit history
- `yy`: Copy commit hash of the current blame line
- `go`: Open the commit on GitHub in the web browser
- `gp`: Open the pull request containing the commit in Vim (`:GitUPr`, requires `gh`)
- `<C-j>` / `<C-k>`: Scroll downwards / upwards in the commit detail pane without moving cursor focus
- `<Tab>` / `<S-Tab>`: Cycle focus across panes
- `u`: Refresh the blame view
- `q`: Close the blame view

#### Within `:GitUIssue` / `:GitUPr` / `:GitUProject` panes:
- `j` / `k`: Navigate items (automatically updates detail and diff/item panes)
- `<CR>` (in list pane): Force update details for the item under cursor
- `<CR>` (in detail pane): Filter PR diff to the selected file under `--- Files ---`, or inspect the selected Project item under `--- Items ---`
- `go`: Open the current issue, pull request, or project in the web browser
- `yy`: Copy the `#number` of the current item
- `<C-j>` / `<C-k>`: Scroll downwards / upwards in the sub-view (diff / detail pane)
- `<Tab>` / `<S-Tab>`: Cycle focus across panes
- `u`: Refresh the view
- `q`: Close the view

## Configuration

```vim
" Height (in rows) of the top-right commit detail pane in :GitULog (default: 15)
let g:gitu_commit_height = 15

" Maximum number of commits fetched by default in :GitULog (default: 1000, 0 for unlimited)
let g:gitu_log_max_count = 1000

" Height (in rows) of the status window when split with diff / patch panels (default: 15)
let g:gitu_status_height = 15

" Height (in rows) of the top commit detail pane in :GitUShow when split with diff panels (default: 15)
let g:gitu_show_height = 15

" Height (in rows) of the top commit detail/diff pane in :GitUBlame (default: 15)
let g:gitu_blame_detail_height = 15

" Width (in columns) of the left blame annotation pane in :GitUBlame (default: 55)
let g:gitu_blame_width = 55

" Executable name or path for GitHub CLI (default: 'gh')
let g:gitu_gh_executable = 'gh'
```

## Reference

Inspired by

- [gin.vim](https://github.com/lambdalisue/vim-gin)
- [agit.vim](https://github.com/cohama/agit.vim)

## License

[MIT License](./LICENSE)
