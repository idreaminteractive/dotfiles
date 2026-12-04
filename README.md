# DotFiles For Dave

Dotfiles for exe.dev VMs (and other Linux machines).

## Bare exe.dev VM setup

`setup-exe.sh` bootstraps a fresh exe.dev VM. It is idempotent, so it is safe to
re-run.

It:

- installs [mise](https://mise.jdx.dev) to `~/.local/bin` if missing and activates
  it in `~/.bashrc`
- creates `/workspace` (using passwordless `sudo` when necessary) with a
  `mise.toml` containing `zellij`, `task`, `neovim`, and `lazygit` (all
  `latest`) and installs them
- installs `lsd` and [starship](https://starship.rs) into `~/.local/bin` (only on
  exe.dev, where this script runs) and wires `starship` into `~/.bashrc`
- installs `bash_aliases` as `~/.bash_aliases` (from the local checkout when
  available, otherwise from GitHub) and sources it from `~/.bashrc`
- copies the zellij config from `zellij/` in this repo (or fetches it from GitHub
  when the script is piped in, controlled by `DOTFILES_REF`, default `main`) to
  `/workspace/zellij` and symlinks `~/.config/zellij` to it
- clones the LazyVim starter nvim config to `~/.config/nvim`, updating it with a
  fast-forward pull if it is already there
- installs the [tidewave CLI](https://github.com/tidewave-ai/tidewave_app) to
  `~/.local/bin`
- checks the VM's attached exe.dev integrations for the `bb` HTTP proxy and the
  GitHub integration, exporting `GH_HOST=github.int.exe.xyz` when GitHub is
  attached, and printing the fix when either is missing

Run it on a new VM with `new --setup-script`:

```sh
cat setup-exe.sh | ssh exe.dev new --setup-script /dev/stdin
```

Or pipe it into an existing VM:

```sh
ssh my-vm.exe.xyz 'bash -s' < setup-exe.sh
```

Integrations are attached by the exe.dev control plane, not from inside the VM,
so the script can only verify them. If it reports one missing, attach it from
your local machine:

```sh
ssh exe.dev integrations attach bb auto:all
ssh exe.dev integrations list                          # find/create the GitHub one
ssh exe.dev integrations attach <github-name> auto:all
```

## Other files

- `install.sh` - older Omarchy/flypod-oriented installer
- `bash_aliases`, `bash_profile`, `tmux.conf`, `zellij/`, `starship.toml`
