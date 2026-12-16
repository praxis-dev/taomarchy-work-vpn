# Work VPN for Omarchy

A company VPN that carries only company traffic, with a bar icon that shows
whether it is on. For a Cisco ASA / AnyConnect (Secure Client) gateway whose
login is the company's sign-in page (SAML single sign-on). Omarchy itself has
no handling for such a VPN, and Cisco's own web installer does not run on it.

Part of taomarchy, an opinionated set of interface tweaks for
[Omarchy](https://omarchy.org).

## What it does

- **Bar icon.** A crossed shield when the VPN is off, a shield with a lock when
  it is on, a warning shield in the alert color when everything from the
  computer goes through the company network. Left click opens the panel, right
  click connects or disconnects.
- **Panel.** A switch to connect and disconnect; where internet traffic goes
  right now (direct or through the VPN); the address in the company network;
  the switch "Only company traffic through the VPN"; the networks and site
  names that go through it, each with a button to remove it and a field to add
  one.
- **Setup in the panel.** The first click asks for the gateway's name and, if
  the gateway has several, the connection profile. The same two settings are in
  Omarchy's widget settings.
- **Login.** Connecting opens a small window with the company sign-in page. The
  sign-in is remembered in `~/.local/share/work-vpn`, so later logins pass
  without typing. While that window waits for you, the panel says so and its
  switch brings the window to the workspace in view. A sign-in finished too
  late for the gateway (it takes one for a few minutes only) is asked for once
  more by itself. No `sudo` password is needed: NetworkManager runs the tunnel.
- **A message** when the VPN drops without being asked to, and when a connect fails.

## Install

```bash
git clone https://github.com/praxis-dev/taomarchy-work-vpn ~/.local/share/taomarchy-work-vpn
~/.local/share/taomarchy-work-vpn/install.sh
```

It installs the packages `openconnect`, `networkmanager-openconnect`,
`webkit2gtk-4.1`, `python-gobject` and `jq` if they are missing (asking for the
password), links the `work-vpn` command into `~/.local/bin` and the plugin into
`~/.config/omarchy/plugins`, and puts the icon on the bar.

Then click the shield, type the gateway (for example `vpn.example.com`),
connect, and add what is company traffic: usually the company's internal
network (for example `10.0.0.0/8`) and the names of its internal sites (for
example `corp.example.com`, which covers every site under it).

## Commands

Everything the panel does, from a terminal:

```bash
work-vpn configure vpn.example.com ["Connection profile"]
work-vpn up | down | status
work-vpn login-window              # bring the waiting login window to the workspace in view
work-vpn split on|off              # only company traffic through the VPN, or everything
work-vpn add 10.20.0.0/16          # a network or an address
work-vpn add portal.example.com    # a site: its name is looked up at the company, its addresses go through the VPN
work-vpn remove <the same>
```

A change to what goes through the VPN applies from the next connect.

## How the traffic is separated

The NetworkManager connection (`work-vpn`) is marked "never the default
route", so only the networks listed in it go into the tunnel, and only the
listed names are looked up at the company's name servers. Everything else
leaves through the normal connection and the company does not see it.

The panel's "Internet traffic" line is not the saved setting: it asks the
kernel where a packet to the internet would leave from right now. If that is
the VPN, the bar icon turns into the warning shield.

A site on a public address that only lets the company network in will refuse
you until you add it: `work-vpn add` on a site name sends its current
addresses through the VPN as well.

## Limits

- Only gateways with browser (SAML) login. A gateway that asks for a user name
  and password in the client itself is not handled.
- No posture check (Cisco Secure Firewall Posture / HostScan). A gateway that
  requires it will refuse the connection.
- Your company may require its own client or forbid split tunnels. That is
  between you and its rules; this tool only does what the gateway accepts.
- IPv4 only for the networks you add.

## Remove

```bash
work-vpn down
nmcli connection delete work-vpn
rm ~/.local/bin/work-vpn ~/.config/omarchy/plugins/praxis-dev.work-vpn
rm -r ~/.config/work-vpn ~/.local/share/work-vpn
```

and take `praxis-dev.work-vpn` off the bar in Omarchy's bar settings.

## License

MIT
