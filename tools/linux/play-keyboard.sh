#!/bin/sh
# Space Invaders Infinity Gene - full game, keyboard and mouse.
# Space = fire/OK, Shift = back, A/D = move, arrows = d-pad, Esc = pause, F1 = settings.
D="$(cd "$(dirname "$0")" && pwd)"
exec "$D/play-controller.sh" --mnk_mode=true "$@"
