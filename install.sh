#!/usr/bin/env bash
# Installs Work VPN from this folder: the packages it needs, the `work-vpn`
# command, the plugin and its icon on the bar. Run it again after moving the folder.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
packages=(openconnect networkmanager-openconnect webkit2gtk-4.1 python-gobject jq)
lacking=()
for package in "${packages[@]}"; do pacman -Q "$package" >/dev/null 2>&1 || lacking+=("$package"); done
if (( ${#lacking[@]} )); then
  echo "Installing: ${lacking[*]}"
  sudo pacman -S --needed "${lacking[@]}"
fi

mkdir -p ~/.local/bin ~/.config/omarchy/plugins
ln -sfn "$here/bin/work-vpn" ~/.local/bin/work-vpn
ln -sfn "$here" ~/.config/omarchy/plugins/praxis-dev.work-vpn
omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
omarchy bar put praxis-dev.work-vpn --section right

echo "Done. Click the shield on the bar and type your company's VPN gateway."
