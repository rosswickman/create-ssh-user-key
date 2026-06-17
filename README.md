# create-ssh-user-key

Create a login user on a machine and install their SSH public key — with a
single command. Each person gets a small, self-contained install script that
can be run straight from this repo over `curl | sudo bash`.

For every user the script will:

1. Create the user account with a home directory and a `bash` shell (if missing).
2. Grant **passwordless sudo** via a dedicated file in `/etc/sudoers.d/`
   (can be disabled — see below).
3. Install that user's public key into `~/.ssh/authorized_keys`.

Every step is **idempotent** — re-running the script never duplicates the
user, the sudoers entry, or the key.

## Repository layout

| Path                  | Purpose                                                        |
| --------------------- | -------------------------------------------------------------- |
| `keys/<user>.pub`     | The user's **public** SSH key (never put private keys here).   |
| `scripts/<user>.sh`   | Generated, self-contained installer for that user.             |
| `script-template.sh`  | Template all `scripts/<user>.sh` files are generated from.     |
| `bin/add-user`        | Helper that adds a new user (key + script) in one command.     |
| `setup-user.sh`       | Generic installer that takes the username at runtime.          |
| `archive/`            | Old scripts kept for reference.                                |

## Adding a new user

From a clone of this repo:

```bash
bin/add-user <username> <path-to-public-key.pub>
# e.g.
bin/add-user alice ~/.ssh/id_ed25519.pub
```

This copies the key to `keys/alice.pub` and generates `scripts/alice.sh`.
Then commit and push:

```bash
git add keys/alice.pub scripts/alice.sh
git commit -m "Add alice"
git push
```

That's it — the user can now be installed on any machine (see below).

> Only ever commit **public** keys (`*.pub`). A `.gitignore` is included that
> blocks common private-key filenames as a safety net, and `bin/add-user`
> refuses anything containing a private key.

## Installing a user on a machine

Pick whichever fits the target host. All commands must run as root
(via `sudo`).

### Per-user script (simplest)

```bash
curl -fsSL https://raw.githubusercontent.com/rosswickman/create-ssh-user-key/master/scripts/alice.sh | sudo bash
```

or with `wget`:

```bash
wget -qO- https://raw.githubusercontent.com/rosswickman/create-ssh-user-key/master/scripts/alice.sh | sudo bash
```

### Generic script (no per-user script needed)

If you only added a key under `keys/` and skipped the per-user script, use the
generic installer and pass the username:

```bash
curl -fsSL https://raw.githubusercontent.com/rosswickman/create-ssh-user-key/master/setup-user.sh | sudo USERNAME=alice bash
```

### Can't pipe to `bash`? (e.g. some cloud-init / EC2 UserData)

Download, make executable, then run:

```bash
cd /root
curl -fsSL -O https://raw.githubusercontent.com/rosswickman/create-ssh-user-key/master/scripts/alice.sh
chmod +x alice.sh
./alice.sh
```

## Options

Disable the passwordless-sudo grant by setting `GRANT_SUDO=false`:

```bash
curl -fsSL https://raw.githubusercontent.com/rosswickman/create-ssh-user-key/master/scripts/alice.sh | sudo GRANT_SUDO=false bash
```

## Security notes

- Scripts download keys over HTTPS with `curl -fsSL`, so a 404 or network
  error aborts instead of writing a bad `authorized_keys`. The downloaded
  content is also validated to look like an SSH public key.
- `~/.ssh` is created `0700` and `authorized_keys` `0600`, owned by the user.
- Sudo access is granted through a validated file in `/etc/sudoers.d/`
  (checked with `visudo -c`) rather than by editing `/etc/sudoers` directly.
- **Passwordless sudo for all users is the default.** This is convenient for
  automation (e.g. Ansible push mode) but is a privileged grant — use
  `GRANT_SUDO=false` for accounts that don't need it, and remember anyone who
  can modify this repo can grant themselves root on every machine that runs
  these scripts. Treat write access to this repo accordingly.
