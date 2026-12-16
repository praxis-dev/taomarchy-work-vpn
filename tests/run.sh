#!/usr/bin/env bash
# Runs bin/work-vpn against a fake nmcli and ip that keep the connection in files.
set -euo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/fake" "$tmp/prop"

cat > "$tmp/fake/nmcli" <<EOF2
#!/usr/bin/env bash
prop="$tmp/prop"
case "\$*" in
  "-t -f NAME con show") echo work-vpn ;;
  "-t -f NAME,STATE con show --active") cat "$tmp/active" 2>/dev/null || true ;;
  "-g "*" con show work-vpn") cat "\$prop/\$2" 2>/dev/null || true ;;
  "con mod work-vpn "*)
    shift 3
    while (( \$# >= 2 )); do
      key=\$1 value=\$2; shift 2
      case "\$key" in
        +*) file="\$prop/\${key#+}"; old=\$(cat "\$file" 2>/dev/null || true)
            case ",\$old," in *",\$value,"*) ;; *) echo "\${old:+\$old,}\$value" > "\$file" ;; esac ;;
        -*) file="\$prop/\${key#-}"
            tr ',' '\n' < "\$file" | grep -Fvx -- "\$value" | paste -sd, > "\$file.new" || true; mv "\$file.new" "\$file" ;;
        *) echo "\$value" > "\$prop/\$key" ;;
      esac
    done ;;
  *) echo "fake nmcli: \$*" >&2; exit 1 ;;
esac
EOF2
cat > "$tmp/fake/ip" <<EOF2
#!/usr/bin/env bash
case "\$*" in
  "-4 -o addr show") echo "5: vpn0    inet 10.9.8.7/23 brd 10.9.9.255 scope global vpn0" ;;
  "-4 -o route get 1.1.1.1") echo "1.1.1.1 via 192.168.1.1 dev \$(cat "$tmp/default") src 192.168.1.16 uid 1000" ;;
esac
EOF2
cat > "$tmp/fake/getent" <<'EOF2'
#!/usr/bin/env bash
[[ $2 == portal.example.com ]] && printf '203.0.113.7 STREAM portal.example.com\n203.0.113.7 DGRAM\n'
exit 0
EOF2
chmod +x "$tmp/fake/"*
export PATH="$tmp/fake:$PATH" WORK_VPN_CONFIG="$tmp/config"
export WORK_VPN_ROOT="$tmp/root"
mkdir -p "$tmp/root/usr/lib/NetworkManager/VPN" "$tmp/root/usr/lib/girepository-1.0" "$tmp/root/usr/lib/python3.99/site-packages/gi"
touch "$tmp/root/usr/lib/NetworkManager/VPN/nm-openconnect-service.name" "$tmp/fake/openconnect"

run="$here/bin/work-vpn"
failed=0
check() { # label jq-filter expected
  local got; got=$("$run" status --json | jq -c "$2")
  if [[ $got == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: got $got, expected $3"; failed=1; fi
}
refuses() { # label args...
  local label=$1; shift
  if "$run" "$@" >/dev/null 2>&1; then echo "FAIL $label: accepted"; failed=1; else echo "ok   $label"; fi
}

echo yes > "$tmp/prop/ipv4.never-default"; echo wlan0 > "$tmp/default"
check "no gateway yet, one package missing" '[.state, .gateway, .missing]' '["off","",["webkit2gtk-4.1"]]'
refuses "does not connect without a gateway" up
touch "$tmp/root/usr/lib/girepository-1.0/WebKit2-4.1.typelib"

"$run" configure https://VPN.Example.com/portal "Staff VPN"
check "gateway saved, clean" '[.gateway, .group, .missing]' '["vpn.example.com","Staff VPN",[]]'
grep -q 'gateway=vpn.example.com,' "$tmp/prop/vpn.data" && echo "ok   connection follows the gateway" || { echo "FAIL connection follows the gateway"; failed=1; }
refuses "rejects a gateway with shell characters" configure 'vpn.example.com;reboot'
refuses "rejects a profile with shell characters" configure vpn.example.com '$(reboot)'
printf 'GATEWAY=$(touch %s/ran)\nGROUP=x\n' "$tmp" > "$tmp/config"
check "settings file is data, not a script" '.gateway' '""'
[[ ! -e $tmp/ran ]] && echo "ok   nothing from the settings file ran" || { echo "FAIL the settings file ran a command"; failed=1; }
"$run" configure vpn.example.com

check "off" '[.state, .address, .internet, .split]' '["off","","",true]'

echo "work-vpn:activating" > "$tmp/active"
check "connecting" '.state' '"connecting"'

echo "work-vpn:activated" > "$tmp/active"; echo "10.9.8.7/23" > "$tmp/prop/IP4.ADDRESS"
check "on, only company traffic" '[.state, .address, .internet]' '["on","10.9.8.7","direct"]'

echo vpn0 > "$tmp/default"
check "on, all traffic" '.internet' '"vpn"'

"$run" split off >/dev/null; check "split off is saved" '.split' 'false'
"$run" split on >/dev/null;  check "split on is saved" '.split' 'true'

"$run" add 10.0.0.0/8 >/dev/null; "$run" add 192.0.2.5 >/dev/null
check "networks added" '.routes' '["10.0.0.0/8","192.0.2.5/32"]'
"$run" add https://Portal.Example.com/login >/dev/null
check "site added with its public address" '[.domains, .routes]' '[["portal.example.com"],["10.0.0.0/8","192.0.2.5/32","203.0.113.7/32"]]'
"$run" remove 192.0.2.5 >/dev/null; "$run" remove portal.example.com >/dev/null
check "removed" '[.domains, .routes]' '[[],["10.0.0.0/8","203.0.113.7/32"]]'

cat > "$tmp/fake/hyprctl" <<EOF2
#!/usr/bin/env bash
case "\$*" in
  "clients -j") cat "$tmp/clients" ;;
  "activeworkspace -j") echo '{"id":3}' ;;
  dispatch*) echo "\$2" >> "$tmp/dispatched" ;;
esac
EOF2
chmod +x "$tmp/fake/hyprctl"
echo '[{"class":"other","address":"0x1"}]' > "$tmp/clients"
refuses "no login window to bring up" login-window
echo '[{"class":"other","address":"0x1"},{"class":"work-vpn-login","address":"0xabc"}]' > "$tmp/clients"
"$run" login-window
want='hl.dsp.window.move({ workspace = "3", follow = false, window = "address:0xabc" })
hl.dsp.focus({ window = "address:0xabc" })'
[[ $(cat "$tmp/dispatched") == "$want" ]] && echo "ok   login window brought to the workspace in view" || { echo "FAIL login window: $(cat "$tmp/dispatched")"; failed=1; }
echo '[{"class":"work-vpn-login","address":"0xabc\"}) os.exit("}]' > "$tmp/clients"
refuses "rejects a window address that is not one" login-window

refuses "rejects a shell-shaped value" add '$(reboot)'
refuses "rejects a bare word" add intranet
refuses "rejects an unknown split value" split maybe

exit $failed
