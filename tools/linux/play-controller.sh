#!/bin/sh
# Space Invaders Infinity Gene - full game, controller.
D="$(cd "$(dirname "$0")" && pwd)"
cd "$D" || exit 1
exec ./siig --game_data_root="$D/game" --license_mask=1 --dlc_path="$D/dlc" \
  --user_data_root="$D/userdata" "$@"
