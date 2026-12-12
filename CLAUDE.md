# dotfiles

bash, git, tmux, wezterm, nvim, mise and Claude Code config, symlinked into `$HOME` by `link.sh`. The README
has the layout, the install order and what each piece does; read it first. This file is what the README
does not say: the rules for changing things here, and the traps already fallen into.

## Rules

- **This repo is public.** No secrets, API keys, board or project IDs, home network addresses or host names.
  Per-machine values go in files the repo never sees (`~/.bashrc.local`, `~/.gitconfig.local`,
  `~/.config/restic-backup.env`, a project's `CLAUDE.local.md`); secrets go in the keyring.
- **The owner does all committing.** Leave work uncommitted in a worktree under `.claude/worktrees/` on a
  `feature/pb/<name>` branch, and say which worktree and branch it is in and that it is uncommitted.
  Commits are SSH-signed, so anything that rewrites commits has to re-sign them (`git rebase -f -S`). No
  Claude attribution in commit messages or PR bodies.
- **One change per worktree, based on current `origin/main`.** Fetch first: the default base can lag. Before
  handing a worktree over, check it still applies to `origin/main`; a worktree left on an old base has ended
  in a commit from the wrong place and a PR with nothing to compare.
- **Check for unfinished worktrees before starting something new** (`git worktree list`, then
  `git status --short` in each). Work has been forgotten there for weeks and then asked for again.
- **Never run `link.sh` or `install/backup.sh` from a worktree.** They link to wherever they are run from, so
  every link ends up pointing into a directory that will be deleted. Test them against a throwaway `HOME`
  (`HOME=<empty dir> ./link.sh`) or with `install/backup.sh --dry-run`.
- **Opt-in pieces stay opt-in.** `link.sh` runs on every machine; anything only some machines should have
  (the backup in `backup/`) is set up by its own `install/` script and linked by that script alone.

## Testing changes without touching the live setup

- **nvim**: point a throwaway config dir at the worktree and run headless, e.g.
  `XDG_CONFIG_HOME=<dir with nvim -> worktree/config/nvim> nvim --headless -c "luafile test.lua"`.
- **mise tools**: `MISE_GLOBAL_CONFIG_FILE=<worktree>/config/mise/config.toml` makes the shims resolve
  against the worktree's pins.
- **tmux**: use a private server, `tmux -L <name> -f /dev/null`, so the real one is untouched. Stand-ins for
  `nvim` or `claude` in a pane must be copies of `/bin/sleep` under that name; a wrapper script that execs
  sleep reports as `sleep`.
- **git config**: `HOME=<dir with .gitconfig -> worktree/home/gitconfig>`, since delta reads `~/.gitconfig`
  itself. `git config --global --get` does not follow `[include]` on git 2.39; use `git config --get`
  inside a repo.
- **Bootstrap**: `Containerfile.debian` builds a clean Debian 12 and `test/bootstrap.sh` runs the install
  scripts, `link.sh` twice and nvim in it. CI (`.github/workflows/ci.yml`) runs that, shellcheck on every
  `*.sh` and gitleaks on the history, so run `git ls-files -z '*.sh' | xargs -0 shellcheck` before handing
  over. A new install script that should be covered goes into `test/bootstrap.sh`.

## Traps

- **mise shims fail outside a config that names the tool** ("No version is set for shim"). A language server
  that is merely installed does not run; it has to be in `config/mise/config.toml`.
- **`npm:typescript` is pinned to 5.** Version 7 is the native preview and ships no `tsserver.js`, so
  `ts_ls` will not start with it.
- **`vim.pack` rewrites `nvim-pack-lock.json` from every plugin on disk**, and the plugin directory is shared
  by all worktrees. A plugin another worktree installed leaks into the lock file of whichever config starts
  next: strip stray entries before handing over.
- **The `gitcommit` treesitter parser is left out on purpose.** Its generated parser takes many minutes to
  compile. If a parser build hangs after a cut-off headless run: `pkill -f 'tree-sitter build'; pkill -x cc1`
  and remove `~/.cache/tree-sitter/lock/*.lock`.
- **`jsonc` has no parser of its own** in nvim-treesitter `main`; init.lua registers `json` for it.
- **Roslyn is a global dotnet tool**, and dotnet comes from mise, which sets `DOTNET_ROOT` only inside a
  mise project. init.lua sets `DOTNET_ROOT` and `PATH` itself so the server starts from anywhere.
- **`tmux list-panes` without `-t` answers for the window on screen**, not the caller's. Hooks and scripts
  pass `-t "$TMUX_PANE"`. Popups inherit a stale `TMUX_PANE`, which is why `project.sh` takes the pane id as
  an argument.
- **Claude Code hooks**: stdin `cwd` is the worktree root after `EnterWorktree`; hooks inherit `TMUX` and
  `TMUX_PANE`; hook changes in `settings.json` are picked up without a restart.
  Hooks matched for one event run in parallel. A `UserPromptSubmit` hook's stdout is added to Claude's
  context, so `waiting.sh` prints nothing. The `permission_prompt` notification comes about six seconds
  after the prompt. To test a hook, pipe it a payload (`{"hook_event_name": ..., "tool_input": ...}`), with
  `TMUX` and `TMUX_PANE` pointing at a private server; target its sessions as `-t name:`, since a bare
  name can match a window instead.
- **Status-bar and picker scripts call git with `--no-optional-locks`**, so they never take the index lock
  of a repo nvim or Claude is working in.
- **Tailscale and the NAS**: with accepted routes, Linux sends home-network traffic through the subnet
  router even on that network, and the NAS refuses the NFS mount. `lan-before-tailscale.service` (set up by
  `install/backup.sh`) is the fix; a mount failing with "No such device" is the symptom.
