# Work VPN (Omarchy plugin `praxis-dev.work-vpn`)

Public, open source. Keep every detail of a real setup out of code, tests,
commits, the README and any image: gateway names, connection profiles,
company networks and site names, addresses. Examples use `example.com` and
the documentation address ranges.

- `bin/work-vpn`: configure, up, down, status, watch, login-window, split, add, remove
- `bin/work-vpn-login`: the SAML login in an embedded browser window; prints the
  session token and the certificate pin for NetworkManager
- `Widget.qml`: the bar icon and the panel; follows `work-vpn watch`
- `install.sh`: packages, the command's link, the plugin's link, the bar
- `i18n/`: every user-facing string

## Where the settings are

- Gateway and connection profile: the widget's settings (`gateway`, `group`),
  copied by the widget into `~/.config/work-vpn/config` with `work-vpn
  configure`, so the command works alone. A gateway in the widget's settings
  wins; one only in the file is taken into the settings.
- What goes through the VPN and the split switch: the NetworkManager
  connection `work-vpn` (`ipv4.routes`, `ipv4.dns-search`, `ipv4.never-default`).

## Rules

- This kind of gateway offers its login only to an embedded browser. The
  `openconnect` command alone ends with "No SSO handler", and NetworkManager's
  own login dialog fails with "Failed to generate SAML AuthnRequest"; hence
  `work-vpn-login`.
- NetworkManager needs the certificate as `pin-sha256:` of the public key, taken
  from a connection that passed normal verification.
- The session token goes to `nmcli` in a mode 600 temporary file that is deleted
  right after; never print or log it.
- The settings file is read as data, never sourced. Every value that reaches
  `nmcli` or the login is checked against a pattern first.
- A change to the connection (split, add, remove) applies from the next connect;
  a new connect needs a new login.
- The widget does not poll: `work-vpn watch` prints one JSON line per
  NetworkManager event. It must stop the `nmcli monitor` it started.
- The widget's `state` IPC call answers without the gateway, addresses or names.
- Text from the command is cut to length in `report()` and shown as plain
  text; every `Text` sets `textFormat: Text.PlainText`.
- Never edit `/usr/share/omarchy`.
- QML changes need `omarchy restart shell`; the symlinked folder is not
  hot-reloaded, and neither `reloadPlugins` nor turning the plugin off and on
  loads the new file.

## Checks

```bash
tests/run.sh && omarchy plugin validate .
omarchy agent look plugin .
omarchy-shell praxis-dev.work-vpn state
```

`omarchy plugin validate` rejects the symlink in `~/.config/omarchy/plugins`;
run it on this folder.
