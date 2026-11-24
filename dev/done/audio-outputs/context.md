# Independent audio outputs — 2026-11-22

User requests a selectable Bluetooth target for children's music while their
other apps use external headphones. Named physical target: Select 4 Go.
Latest user screenshot shows external headphones selected as the macOS output.
Do not change system defaults or hardware volume in product code.

Swift 6.3.3, macOS SDK 26, minimum macOS 14. AVPlayer's per-player output UID
is available since macOS 10.9, confirmed in installed AVPlayer.h and Apple docs:
https://developer.apple.com/documentation/avfoundation/avplayer/audiooutputdeviceuniqueid

PlayerModel owns Cast clocks, local muted video, optional Mac monitor, playlists,
sleep timer, alarms and phone remote. A separate device player can own the clock
for Bluetooth and reuse the existing muted video display.

Preserve existing uncommitted website fixes: Bilibili needs upstream Range even
for a Nest plain GET; YouTube channel UCKZqdBZnrATsSRzM1a5ifAg has tested videos
that return 403 even with Range. New preflight reports that explicitly. Previous
validation: 39 Swift and 42 Python tests, physical Bilibili PLAYING, packaged IPC.
Do not read browser cookies without explicit authorization.

Implemented: AudioOutputDevices.swift enumerates alive Core Audio outputs and
observes hardware changes; DeviceAudioPlayer pins AVPlayer's UID while starting
muted, owns progress/transport/notifications, and stops on missing devices.
PlayerModel routes local files natively and requests output=device for websites.
The Python service retains a relay without ensure_cast and does not stop a
previously connected Cast receiver when ending a device-only session.

Physical checks on 2026-11-22: --audio-output-smoke with the user's Bilibili URL
returned ok=true for PLAYING/pause/seek/resume/stop. A 12-second silent local WAV
also passed --test-completion. Both checked that the player UID was Select 4 Go
and that the macOS default UID did not change. system_profiler afterwards shows
external headphones as the default output. Subjective audible confirmation was
requested asynchronously but has not yet arrived. Hardware volume is never set.

Probe now restores the user's original playlist after testing. Finished/failed
device sessions advance generation and cancel pending preparation to reject late
relay events. Stop sends a dominating generation so delayed play cannot revive it.
Core Audio CFString properties return retained values; use Unmanaged and
takeRetainedValue per SDK ownership comments, avoiding raw ARC pointer warnings.
Cache tests must wait for metadata publication: receiving the final HTTP body
byte can precede the server's metadata write, so an immediate second GET may
legitimately arrive before cache publication.

Final verification: 42 Swift + 44 Python tests pass; skill validator and diff
checks pass. scripts/build_app.sh rebuilt dist/Nest Player.app and deep/strict
signature verification passed. The frozen helper's output=device session resolved
the supplied Bilibili video, served 4096 audio bytes, then stopped and shut down;
no casting event occurred. Debug physical probes exercised website playback and
a local WAV including natural completion. No hardware volume or system output
setter was added. An older app process may still be running; open -n launches
the rebuilt bundle without forcibly quitting that user's existing instance.

Follow-up: user saw No Cast speakers because the SwiftPM probe persisted its
selection in the NestPlayer defaults domain, while the packaged app uses
dev.htlin.nest-player. Confirmed the former has audioOutputUID and the latter
does not. Added explicit packaged launch selection with --audio-output NAME,
using unambiguous name matching and the normal selectOutput path to persist the
UID in the correct app domain. Empty Cast discovery now prompts Choose an audio
output; Cast errors no longer overwrite the Bluetooth output's status. The
requested target remains connected and macOS remains on external headphones.

Follow-up verification: 43 Swift tests pass (including explicit-name ambiguity
and unavailable-device checks). Rebuilt and restarted the packaged app with
--audio-output 'Select 4 Go', confirmed its real defaults domain now stores the
UID, then restarted again without arguments. The live phone-state API reports
speaker=soundcore Select 4 Go and detail=Ready to play on soundcore Select 4 Go;
system_profiler still reports external headphones as the macOS default. Also
guarded serviceReady so the Cast helper startup event cannot overwrite a device
output's status. CLI discovery still finds the physical Nest and Cast group.
