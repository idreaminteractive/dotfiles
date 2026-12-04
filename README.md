# DotFiles For Dave

Dotfiles for exe.dev VMs (and other Linux machines).

## Bare exe.dev VM setup

`setup-exe.sh` bootstraps a fresh exe.dev VM. It is idempotent, so it is safe to
re-run.

It:

- installs [mise](https://mise.jdx.dev) to `~/.local/bin` if missing and activates
  it in `~/.bashrc`
- creates `~/projects` with a `mise.toml` containing `zellij`, `task`, and
  `neovim` (all `latest`) and installs them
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
