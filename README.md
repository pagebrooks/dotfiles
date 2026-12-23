# dotfiles

bash, git, tmux, wezterm, nvim, mise and Claude Code config, symlinked into `$HOME`. Works on Debian 12
(personal laptop) and Ubuntu under WSL with wezterm on Windows (work machine) from the same files: bashrc
and init.lua detect WSL at runtime; per-machine values live in gitignored `.local` files.

## Install

```sh
git clone https://github.com/pagebrooks/dotfiles.git ~/projects/dotfiles
cd ~/projects/dotfiles
install/deps.sh            # apt packages, fd/bat symlinks, delta, mise, fzf; on WSL also win32yank + wsl.conf
install/nvim.sh            # Neovim release into ~/.local (stable | nightly | vX.Y.Z)
install/tree-sitter-cli.sh # tree-sitter CLI; nvim-treesitter needs it to build parsers
./link.sh                  # symlinks; backs up anything real that is in the way
~/.local/bin/mise install  # go, node, and nvim's language servers and formatters (config/mise/config.toml)
install/roslyn.sh          # C# language server for nvim; run where `dotnet` resolves (a project with a mise pin)
install/wezterm.sh         # optional: wezterm from its apt repo (not on WSL)
install/wezterm-windows.sh # WSL: point wezterm on Windows at home/wezterm.lua (run from this checkout)
install/openmono.sh        # OpenMono Nerd font for wezterm; on WSL it installs into Windows for your user
install/claude-code.sh     # optional: Claude Code
install/backup.sh          # opt-in, per machine: weekly restic backup of $HOME to a NAS (see Backups)
install/model-archive.sh   # opt-in, one machine: weekly archive of open-weight models on the NAS (see Model archive)
```

`link.sh` also installs this repo's pre-commit hook when [pre-commit](https://pre-commit.com) is on the machine
(`uv tool install pre-commit`): gitleaks scans what is staged and refuses a commit that holds a key or token,
because the repo is public. `mise install` provides gitleaks.

Then open a new terminal (bashrc execs tmux) and start nvim once; `vim.pack` clones the plugins at the
lockfile revisions and nvim-treesitter builds the parsers.

## Layout

- `home/<name>` → `~/.<name>`: `bashrc`, `inputrc`, `gitconfig`, `tmux.conf`, `wezterm.lua`
- `config/<dir>` → `~/.config/<dir>`: `nvim/` (whole dir, so vim.pack keeps the lockfile in the repo),
  `tmux/` (status bar scripts), `git/ignore`, `mise/config.toml`
- `config/claude/` → `~/.claude/`: `rules/personal.md`, `statusline.sh`, `hooks/`, and each directory in
  `skills/` (one link per skill, so skills from elsewhere can sit beside them)
- `bin/<cmd>` → `~/.local/bin/<cmd>`: small commands of my own, e.g. `fc` and `asana`
- `backup/`: the scripts and systemd units of the opt-in backup and model archive. `link.sh` links none of
  it; only `install/backup.sh` and `install/model-archive.sh` do, on the machines where you run them.
- `install/`: one script per tool that is not in Debian's packages. `link.sh` is the only script a new machine
  needs after the installs; it is safe to re-run.

Per-machine files, never committed:

- `~/.bashrc.local` — local env; sourced at the end of bashrc. Not for API keys: every process started from the
  shell inherits what it exports, Claude Code and everything it runs included. Keys go in the keyring (below).
  On the work machine also the line that loads the work setup's shell environment; coming last, its `BROWSER`
  wins over the one bashrc sets
- `~/.config/restic-backup.env` — where this machine backs up to (NAS address, export, repository path);
  written by `install/backup.sh`. The repository password is in `~/.config/restic/password`, mode 600
- `~/.config/weather-location` — one line, the place the status bar shows the temperature for (`Town, ST`,
  an airport code, `lat,long`); without it wttr.in goes by the machine's IP address
- `~/.gitconfig.local` — `[user] email`, `signingkey`, `[credential]` helpers; included at the end of gitconfig.
  On the work machine also the work setup's `[include]` and `init.templateDir`
- `~/.config/user-dirs.dirs` — on the work machine, `XDG_PROJECTS_DIR="$HOME/projects"`: the work setup
  defaults to `~/Projects`, while `CDPATH` and the tmux project picker use `~/projects`
- `~/.claude/CLAUDE.md` — machine-specific Claude Code instructions (e.g. work stack and branch model); the shared
  ones are `config/claude/rules/personal.md`
- `~/.claude/settings.json` — Claude Code rewrites it, so it stays per-machine; `link.sh` only sets its `statusLine`
  and adds the hooks in `config/claude/hooks/` and a few permission rules (below), each once
- `CLAUDE.local.md` in a project — instructions for Claude that are mine alone (e.g. that project's Freedcamp
  board IDs), kept out of public repos by `config/git/ignore`

Claude Code creates its worktrees for this repo under `.claude/worktrees/`, which git does not track.

## What you get

- **Shell**: every new terminal tab execs its own tmux session. The prompt is the directory and `❯`, red after a
  failed command, with `user@host` only over SSH; branch and dirty state are in the tmux bar instead.
  History is unlimited, timestamped, and shared across panes as you type. `cd <project>` works from anywhere
  via `CDPATH`. `EDITOR` is nvim. Aliases: `vi`/`vim`, `glol`, `myip`, `weather`, `myprofile`.
- **git**: `git cs` commits with the message Claude left for that worktree (it opens in the editor first).
  Where `asana.ref` is set it also links the commit to its Asana task (below).
  SSH-signed commits, `delta` as pager, `pull.rebase`, `push.autoSetupRemote`, `main` as default branch.
  Histogram diffs with moved code shown as moves, zdiff3 conflict markers, `--fixup` commits squashed by
  `rebase -i`, the diff shown while writing a commit message, pruned remote branches, newest branches first.
  Identity and credential helper come from `~/.gitconfig.local`.
- **tmux**: prefix `C-a`, `|` and `-` split in the current path, vi copy mode. `Ctrl+h/j/k/l` move between
  panes and nvim splits alike (vim-tmux-navigator); the key goes to the program instead when there is no pane
  in that direction, and `Ctrl+j`/`Ctrl+k` always reach Claude Code's input. `prefix Ctrl+l` sends a real
  Ctrl+L. The status bar shows the active pane's path and branch (orange when the tree is dirty), battery
  on laptops, date and the weather, and names the Claude sessions waiting for you in other windows (below).
  `prefix f` opens the project picker: a popup listing every directory
  under `~/projects` and every Claude worktree inside them. Picking one cds the current pane's shell into it.
  Directories with uncommitted files are marked with an orange `●` and their count; `Ctrl+D` shows only those.
- **wezterm**: Dracula, OpenMono Nerd with JetBrains Mono fallback, F11 fullscreen, Shift+Enter inserts a
  newline in Claude Code.
- **nvim** (0.12, built-in `vim.pack`): fzf-lua, which-key, gitsigns, nvim-treesitter, mini.statusline,
  roslyn.nvim, nvim-lspconfig, Dracula. Language servers for C# (Roslyn), Go, Lua, shell, JSON, YAML, TOML,
  Python (pyright + ruff), TypeScript/JavaScript, HTML and CSS, all installed by `mise install`; treesitter
  parsers for the same set. Every buffer with a server that can format is formatted on save (Roslyn follows
  `.editorconfig`, gopls also organizes imports); `:AutoFormat` toggles that. Built-in completion with
  auto-trigger. Markdown opens in a wrapped, spell-checked read mode; `<leader>m` toggles it.
  Space is the leader; `<leader>fk` searches every keymap by description, and which-key shows the rest.

## nvim + Claude Code in one tmux window

nvim in one pane, `claude` in the other. nvim publishes its RPC socket as the tmux pane option `@nvim_socket`;
the PostToolUse hook `config/claude/hooks/nvim-follow.sh` (linked to `~/.claude/hooks/`) finds it in Claude's
window and calls into `config/nvim/lua/claude.lua`:

- Claude enters a worktree → nvim opens a tab with `tcd` set to it (and the file you were looking at, if it
  exists there); exits → back to the tab for that directory, tabs for removed worktrees are closed
- Claude edits a file → the buffer reloads right away if open, and the file is remembered

| key | |
| :- | :- |
| `<leader>cl` | open the last file Claude edited |
| `<leader>ce` | pick from the files Claude edited |
| `<leader>cs` | type `@file ` (visual: `@file L1-L2 `) into the claude prompt, without submitting |
| `<leader>cc` | jump to the claude pane |
| `<leader>cf` / `:ClaudeFollow` | stop/start following into worktrees; edits are still remembered |

Without tmux, or with no nvim in the window, the hook does nothing. After `link.sh` adds the hook, Claude Code
picks it up through its settings file watcher; nvim needs a restart to load `lua/claude.lua`.

## Claude Code hooks and permissions

`link.sh` wires the scripts in `config/claude/hooks/` into `~/.claude/settings.json`:

- **`waiting.sh`**: marks the tmux pane when Claude asks for a permission or an answer, or finishes its turn,
  and clears the mark when it is working again. `config/tmux/claude-waiting.sh` turns the marks into a chip at
  the left of the status bar's right side, in every window but the one the session is in: pink `? name` for a
  question, cyan `✓ name` for a finished turn, where the name is the repo (or `repo/worktree`). A permission
  prompt shows after about six seconds, which is when Claude Code sends its notification.
- **`shellcheck-edit.sh`**: after Claude edits a shell script (`.sh`, `.bash`, or a sh/bash shebang), runs
  shellcheck on it and hands any findings back to Claude, which fixes them in the same turn.
- **`dotnet-format.sh`**: notes the `.cs` files Claude edits and, when its turn ends, runs `dotnet format` on
  just those, per solution (or project where there is no solution). Once per turn, not per edit, because every
  run loads the workspace. A failure goes back to Claude once; where `dotnet` does not resolve it does nothing.
- **`nvim-follow.sh`**: see the section above.

Permission rules: `Bash(fc get:*)` is allowed (below), and `secret-tool lookup`, `secret-tool search` and
`pass show` are denied, so Claude does not read the keyring or the password store itself. The deny rules match
the command as typed; they stop an accident, not a script written to get around them.

## Freedcamp from Claude Code

`fc` (in `bin/`) calls the Freedcamp API with a secured key: `fc get /tasks/<id>`, `fc post /tasks '<json>'`,
`fc delete PATH`. It reads the key and secret from the GNOME keyring (or `pass` where there is none) on each call
and signs the request itself, so the key is never in an environment variable, a command line or Claude's
transcript. The `freedcamp` skill (`config/claude/skills/`) tells Claude how to use it and the API's quirks;
each project's `CLAUDE.local.md` names its board. `fc get` runs without a prompt, `fc post` and `fc delete` ask.

Store the key once per machine (`secret-tool` is in `libsecret-tools`, which `deps.sh` installs; it prompts for
the value, so nothing lands in shell history):

```sh
secret-tool store --label='Freedcamp API key' service freedcamp kind api_key
secret-tool store --label='Freedcamp API secret' service freedcamp kind api_secret
```

On WSL, with no keyring, use `pass insert freedcamp/api_key` and `pass insert freedcamp/api_secret` instead.

## Asana task links in commits

Opt-in, per repo: where `git config asana.ref true` is set (or an `includeIf` for the work directories in
`~/.gitconfig.local` sets it), `git cs` makes sure the commit message ends in `Ref: <Asana task URL>`, which
`gh pr create --fill` then carries into the pull request.

- After you save the message, if it has no Asana link, a picker pops up with the open tasks of the current
  project, yours first (●). Enter adds the link; Esc commits without one.
- Where tasks have a state (New, Active, Resolved or Closed, in a custom field or as the board column),
  only those in state Active are listed; ctrl-o shows every open task. `asana fields` counts the columns
  and field values the project's tasks carry, when the filter needs checking.
- ctrl-s in the picker changes the project, for the next sprint. The choice is remembered
  (`~/.local/state/asana/state.json`); `asana project` changes it outside a commit.
- The task is remembered for the branch (`branch.<name>.asanatask`), so later commits in the worktree show
  the `Ref:` line in the editor already. Delete that line to pick another task; a link pasted by hand is
  kept and remembered too.

`asana pick` on its own prints the picked task's URL. The token is a personal access token (Asana: Settings >
Apps > Developer apps), read from the keyring on each call like `fc`'s:

```sh
secret-tool store --label='Asana token' service asana kind token   # or, on WSL: pass insert asana/token
```

## Backups

Opt-in: a machine backs up only after you run `install/backup.sh` on it. That script asks once for the NAS
address, NFS export and repository path, then sets up everything a fresh install lacks: `restic` and
`nfs-common`, an automount line in `/etc/fstab`, the scripts in `~/.local/bin`, and a systemd user timer.
`install/backup.sh --dry-run` prints what it would do and changes nothing.

- **When**: Fridays around 09:00, or at the next login if the machine was off (`restic-backup.timer`).
- **What**: `$HOME` minus caches, `node_modules`, containers and disk images; 52 weekly snapshots are kept.
- **If it fails**: a desktop notification that stays until dismissed, with the date of the last good backup.
  The script opens the repository before it starts and exits non-zero when it cannot, so a NAS that is off
  or unreachable is a failure, not a silent skip.
- **Check**: `backup-status.sh` shows the timer, the last run, the snapshots and the end of the log
  (`~/.local/share/restic/backup.log`). `restic-backup.sh --dry-run` tries a run without writing anything.

Tailscale: with accepted routes, Tailscale on Linux sends traffic for the home network through its subnet
router even when the machine is on that network, and the NAS then refuses the NFS mount because the request
no longer comes from this machine's address. Give `install/backup.sh` the home network (e.g. `192.168.1.0/24`)
and it installs `lan-before-tailscale.service`, one routing rule that prefers the local network when it is
there and leaves Tailscale in charge when it is not.

Restore, from any machine that can mount the share and has the password file:

```sh
export RESTIC_REPOSITORY=/mnt/nas-backups/backups/<host>/restic-repo RESTIC_PASSWORD_FILE=~/.config/restic/password
restic snapshots                                       # what is there
restic restore latest --target /tmp/restore --include /home/page/projects/dotfiles/README.md
```

The password file is inside the backup it unlocks, so the backup cannot give it back: keep a copy of the
password somewhere that is not this machine.

## Model archive

Opt-in, on one machine: `install/model-archive.sh` keeps the newest revision of every Hugging Face repo in
`backup/model-archive.list` on the NAS, the full original upload (weights, tokenizer, chat template, licence,
model card). It asks once for the archive directory (default `<NAS mount>/backups/models`), which has to be on the share
`install/backup.sh` mounts. Needs `curl`, `jq` and `git`, nothing from Python.

- **When**: Saturdays around 09:00, or at the next login if the machine was off (`model-archive.timer`);
  a day after the restic backup, so the two never share the NAS link. Weeks with nothing new upstream
  download nothing.
- **Layout**: `<dir>/<org>/<model>/<revision>/` with `MANIFEST.sha256` and `SOURCE` (repo, revision,
  selection, licence, dates), and `<dir>/<org>/<model>/latest` pointing at it.
- **A new revision** is built beside the old one, every file checked against the hash Hugging Face publishes,
  and only then swapped in and the old one deleted. Files the two share are hard-linked, not downloaded
  again. An interrupted download resumes on the next run. The share needs room for what changed, not for
  two copies.
- **Kept, never deleted by the job**: a repo that is gone or refused upstream (401, 403, 404, 410, 451),
  a revision that comes back under half the archived size, and repos taken off the list. The first two
  count as a failed run, so you hear about them.
- **If it fails**: a desktop notification that stays until dismissed, naming the last failure. The log is
  `~/.local/share/model-archive/archive.log`.
- **Check**: `model-archive.sh --dry-run` lists what would be downloaded and removed;
  `model-archive.sh --verify` re-hashes the whole archive against the manifests and downloads nothing.
- **First run**: the whole list is about 600 GB. Start it by hand when the line is free:
  `systemctl --user start model-archive.service`, then follow the log.

## WSL

wezterm on Windows reads `%USERPROFILE%\.wezterm.lua`, a stub that `install/wezterm-windows.sh` writes to load
`home/wezterm.lua` over `\\wsl.localhost` and open the WSL distro by default. Its paste is `ctrl+shift+v`, so
`ctrl+v` reaches nvim's visual-block mode (Windows Terminal would need `ctrl+v` unbound). nvim reaches the
Windows clipboard through `win32yank.exe`, which `deps.sh` installs into `~/.local/bin`. `deps.sh` also disables
`appendWindowsPath` in `/etc/wsl.conf` (apply with `wsl --shutdown`), and bashrc adds no Windows directories
back to `PATH`: the work setup's doctor fails on any `/mnt/c` entry, and the install scripts call
`powershell.exe` and `reg.exe` by full path. bashrc sets `BROWSER` so links open in Windows: `wslview` where
the `wslu` package exists (Ubuntu up to 24.04), `explorer.exe` otherwise.

bashrc execs tmux only when there is a terminal, so a script that starts an interactive shell without one
(the work setup's doctor does, to see what a new shell loads) still gets the rest of the file.

## Testing the bootstrap on a clean image

`Containerfile.debian` builds a bare Debian 12 with a sudo user, and `test/bootstrap.sh` runs the install
scripts in it, `link.sh` twice (the second run must change nothing) and a first start of nvim:

```sh
podman build -t dotfiles-test -f Containerfile.debian .
podman run --rm dotfiles-test bash test/bootstrap.sh
```

It takes a few minutes and ends with every plugin cloned; the treesitter parsers build on a normal start of nvim.

## CI

`.github/workflows/ci.yml` runs on every pull request, on pushes to `main`, and weekly, because the bootstrap
downloads from other projects and can break without a change here:

- **shellcheck** on every `*.sh` in the repo, with the settings in `.shellcheckrc`
- **gitleaks** over the whole history
- **bootstrap**: the container test above

Dependabot opens one grouped pull request a month for the pinned actions.
