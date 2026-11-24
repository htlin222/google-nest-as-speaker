# Independent audio outputs

When a connected Bluetooth output is selected, Nest Player plays to that device
while macOS and other apps retain their existing default output.

Use Core Audio to enumerate connected outputs and AVPlayer.audioOutputDeviceUniqueID
to route this app. Keep Cast playback and its muted-by-default Mac monitor.
Website playback needs a relay-only backend session with no Cast connection.
Never fall back to the system default when the selected device disappears.

Rejected: changing the global default output, which would redirect other apps;
requiring a Cast session for Bluetooth, which would defeat independent playback.

Acceptance: local and website audio, transport/seek/completion, device removal,
unchanged system output, existing tests, rebuilt app, and an explicit physical
test to Select 4 Go with the system output set to external headphones.
