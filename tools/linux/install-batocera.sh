#!/bin/bash
# Install SpaceInvadersIG-linux into Batocera's Ports menu.
#
# 1. Copy the whole SpaceInvadersIG-linux folder to your Batocera box, e.g. over the network
#    to \\BATOCERA\share\roms\ports\ (or anywhere under /userdata).
# 2. On Batocera open a terminal (F1 > Applications > xterm, or SSH as root) and run:
#       bash /userdata/roms/ports/SpaceInvadersIG-linux/install-batocera.sh
# 3. Pick "Space Invaders Infinity Gene" under Ports.
#
# In game: Back+Start opens the settings menu (it has "Quit game"); Hotkey+Start also quits.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
PORTS=/userdata/roms/ports
DEST="$PORTS/SpaceInvadersIG"
[[ -d /userdata ]] || { echo "This doesn't look like Batocera (no /userdata)."; exit 1; }
mkdir -p "$PORTS"

if [[ "$SRC" != "$DEST" ]]; then
  if [[ -e "$DEST" ]]; then
    # Keep saves and settings from an earlier install.
    for keep in userdata display.toml window.toml; do
      [[ -e "$DEST/$keep" ]] && rm -rf "$SRC/$keep" && cp -a "$DEST/$keep" "$SRC/$keep"
    done
    rm -rf "$DEST"
  fi
  mv "$SRC" "$DEST"
fi

# Fullscreen on a TV; Low power preset is a good start on N100-class machines (change with
# Back+Start in game).
sed -i 's/^fullscreen = .*/fullscreen = true/' "$DEST/display.toml"

LAUNCHER="$PORTS/Space Invaders Infinity Gene.sh"
cat > "$LAUNCHER" <<'EOF'
#!/bin/bash
cd /userdata/roms/ports/SpaceInvadersIG && exec ./play-controller.sh
EOF
chmod +x "$LAUNCHER" "$DEST"/*.sh "$DEST/siig"

# Hotkey+Start sends Alt+F4, which closes the game (Batocera's evmapy pad-to-key mapping).
cat > "$LAUNCHER.keys" <<'EOF'
{
  "actions_player1": [
    { "trigger": ["hotkey", "start"], "type": "key", "target": ["KEY_LEFTALT", "KEY_F4"] }
  ]
}
EOF

# Refresh the game list.
curl -s http://127.0.0.1:1234/reloadgames >/dev/null 2>&1 || true
echo "Installed. Find \"Space Invaders Infinity Gene\" under Ports."
