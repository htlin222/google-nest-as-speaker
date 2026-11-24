# Preserve position when changing outputs

Switching an active output preserves the active track, fractional position and
playing/paused intent. Native-to-native switches re-route the same AVPlayer;
crossing to/from Cast loads with an explicit position and autoplay flag.
Reject unavailable outputs instead of silently choosing the system default.
Do not change system output or hardware volume.

Rejected: stop then playSelected, which clears the time and can pick a highlighted
track instead of the active one; play from zero then pause/seek, which leaks audio
from the beginning and loses sub-five-second and near-end positions.

Verify regression tests, silent physical native switching, then rebuild/reopen.
