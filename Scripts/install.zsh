#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
bin_dir="$HOME/.local/bin"

"$project_root/Scripts/build-app.sh" release

source "${DOTFILES_DIR:-$HOME/Projects/dotfiles}/lib/install-mac.zsh"
MAC_APP_NAME="Floater"
MAC_SOURCE_APP="$project_root/build/Floater.app"
mac_install_app

mkdir -p "$bin_dir"
ln -sfn "$MAC_INSTALL_DIR/Floater.app/Contents/MacOS/floater-cli" "$bin_dir/floater"
print -- "CLI command: $bin_dir/floater"
