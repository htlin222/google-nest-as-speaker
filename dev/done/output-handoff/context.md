# Output handoff — 2026-11-22

User requests keeping seconds when switching outputs. Native output feature is
already implemented and uncommitted alongside earlier Bilibili Range fixes.
Packaged app must use dev.htlin.nest-player preferences, not SwiftPM NestPlayer.
Current user setup: system external headphones; app Select 4 Go. No global or
hardware volume changes. Existing app restart: inspect exact project process,
terminate that app, then open dist/Nest Player.app; do not create duplicate windows.

Changes: selectOutput snapshots activeTrack/currentTime/pending start and autoplay;
native switches reuse DeviceAudioPlayer.selectOutput. Cross-output requests take
startAt/autoplay. Native startup waits for ready and completes a muted seek before
playing or reporting paused. Cast play_media uses current_time/autoplay, and the
ownership monitor accepts an owned PAUSED startup when autoplay=false.

Pinned PyChromecast 14.1.0 API verified from official tagged media.py. AVPlayer
seek completion behavior verified in Apple docs. Tests first reproduced missing
Cast position/autoplay handling. 43 original Swift + 46 Python passed; 4 new
Swift tests added. Initial paused AVPlayer test using a fake device UID failed:
AVPlayer validates UIDs even when paused, so use a real connected output with
autoplay=false and conditionally skip if no default exists. All other device
policy tests remain hardware-independent and never play audio.

AudioOutputSmoke --switch-output NAME now checks an advancing clock on a second
native output, then returns paused at 3.25s. Use silent WAV to avoid playing user
content into their headphones. Pending tests/build status is in tasks.md.

47 Swift + 46 Python tests pass. Paused startup test uses a valid default output
and a 16-bit WAV; invalid output UIDs can fail AVPlayer asset readiness, even when
autoplay=false. It remains paused and conditionally skips when no output exists.
Physical Select 4 Go probe failed before playback because the device disconnected;
system_profiler confirms it is absent. Asked the user asynchronously to reconnect.
Proceeding with a silent Mac-speaker/headphones handoff probe while awaiting reply.

Final: silent Mac speaker ↔ external-headphones physical probe returned ok=true,
covering advancing playback, switching back paused at 3.25s, resume, seek and
natural completion, with system output unchanged. Added both local-file and
HTTP-fixture variants to the paused seek-before-play test; all 47 Swift tests
and 46 Python tests pass. Release bundle rebuilt, deep/strict signature and
diff checks pass. Reopened the packaged app with its existing saved selection.
Select 4 Go remains disconnected; optional Bluetooth-specific retest is pending.
