# Develop from another laptop

Clone your GitHub repository, then run the commands below from its root. The laptop needs Git and, for command-line transfers, an OpenSSH client. The plugin uses KOReader’s bundled Lua modules on the Kindle.

## Test changes

With Lua or LuaJIT installed on the laptop, run:

```sh
lua tests/dashboard_lifecycle.lua
lua tests/dashboard_weather.lua
```

The gold test uses KOReader’s `rapidjson` module. With LuaJIT and a compatible `rapidjson` installed locally, run:

```sh
luajit tests/dashboard_gold.lua
```

You can also copy just the test to a temporary location on the Kindle and run it from the Kindle’s KOReader directory:

```sh
LUA_CPATH='./common/?.so;;' ./luajit /tmp/dashboard_gold.lua plugins/personaldashboard.koplugin/gold.lua
```

The tests use fixtures. The gold test substitutes its file and network operations, so it leaves the device cache alone.

## Deploy over USB

Close KOReader. Before replacing an existing installation, copy the current plugin directory somewhere private outside `koreader/plugins/`. Copy in the new `personaldashboard.koplugin` directory from the clone, eject the Kindle, then restart KOReader. To roll back, restore the saved directory while KOReader is closed and restart it again.

## Deploy over SSH

Use KOReader’s SSH server on your local network. Create a separate SSH key on each laptop and install **only its public key** in KOReader’s authorized keys. Keep the private key on that laptop. Enable key-based login, then verify the Kindle host key against a trusted copy or fingerprint before connecting.

Store the connection details in the laptop’s `~/.ssh/config`, outside the clone. Replace the placeholders with the address and port shown in KOReader.

```sshconfig
Host kindle-dashboard
    HostName KINDLE_LAN_ADDRESS
    Port KINDLE_SSH_PORT
    User root
    IdentityFile ~/.ssh/kindle_dashboard
    IdentitiesOnly yes
    StrictHostKeyChecking yes
```

With KOReader’s SSH server running, test the connection:

```sh
ssh kindle-dashboard 'test -d /mnt/us/koreader/plugins'
```

Keep the dashboard closed during installation, but leave KOReader running while you use its SSH server. Stage the plugin in a unique directory outside the active plugin directory:

```sh
make_stage='mktemp -d /mnt/us/koreader/personaldashboard-install.XXXXXX'
stage=$(ssh kindle-dashboard "$make_stage") &&
    tar -cf - personaldashboard.koplugin |
    ssh kindle-dashboard "tar -xf - -C '$stage'"
```

Check that the staged files are present, then activate the update. The command keeps the old plugin under the staging directory, outside the active plugin list.

```sh
ssh kindle-dashboard sh -s -- "$stage" <<'SH'
set -eu
stage=$1
active=/mnt/us/koreader/plugins/personaldashboard.koplugin
candidate=$stage/personaldashboard.koplugin
for file in _meta.lua main.lua weather.lua gold.lua COPYING; do
    test -s "$candidate/$file"
done
if [ -d "$active" ]; then
    mv "$active" "$stage/previous"
fi
if ! mv "$candidate" "$active"; then
    if [ -d "$stage/previous" ]; then mv "$stage/previous" "$active"; fi
    exit 1
fi
sync
if [ -d "$stage/previous" ]; then printf 'Rollback directory %s/previous\n' "$stage"; fi
SH
```

Restart KOReader normally and reopen Personal Dashboard. For a rollback, move the current installation out of the active plugins directory, move the saved `previous` directory back to `plugins/personaldashboard.koplugin`, and restart KOReader.

## Keep private data out of Git

- Keep SSH keys, device addresses, private notes, and logs outside the clone. If a machine-specific file belongs alongside the project, put it in the ignored `.local/` directory.
- Keep KOReader settings and caches on the Kindle. The development clone needs the plugin source and tests only.
- Review `git status --short`, `git diff --cached --name-only`, and `git diff --cached` before committing. Ignore rules apply to untracked files. If a private file is already tracked, removing it in a later commit still leaves it in earlier history.
- Use your GitHub-provided noreply address for the commit author if you want to keep your email private. Set it per clone with `git config --local user.email`.
