# Search tools

Search file contents with `rg` (or the harness's dedicated search tool), not `grep`, `egrep`, or `fgrep`.

- Search contents: `rg pattern path/`. Filter command output: `cmd | rg pattern`.
- List files: `rg --files` (filter with `-g '*.ts'`).
- Use `git grep` only for what `rg` can't do, such as searching another revision (`git grep foo origin/main`) or the staged versions of files (`--cached`). Never use `--no-index` or `--untracked`.
- `rg` reads the user's ripgrep config, which excludes pi's `auth.json`. Don't bypass it with `--no-config` or globs that target it.
