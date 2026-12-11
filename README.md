# Live Captions

An iPhone app that captions any video you watch, for example in Safari, and shows
the captions in a floating picture-in-picture window. Speech is turned into text on
the phone by Apple's speech engine, so it's free and works offline for on-device
languages.

## How it works

- **Phone sound mode:** a screen-broadcast extension (`Broadcast/`) receives the
  phone's app audio while the broadcast runs, converts it to 16 kHz mono and passes
  it to the app through a shared memory-mapped file in the App Group
  `group.065171d5292164e3.3`. It keeps no video, to stay under the extension's
  memory limit. iOS shows a red recording pill while it runs.
- **Microphone mode:** listens through the mic. Needs no extension, so it still works
  if the extension can't be signed. Play the video out loud for this one.
- The app (`App/`) runs `SFSpeechRecognizer` in rolling segments (a new segment at
  each pause or every 50 seconds) and draws the text into frames for an
  `AVSampleBufferDisplayLayer`, which feeds the picture-in-picture window.
- Each session is saved as a text file under Documents/Transcripts (also visible in
  the Files app). Settings: text size, text color, language. Settings > Activity log
  shows what the app and the extension did, for troubleshooting.

## Build

GitHub Actions builds an unsigned IPA on every push to `main`
(`.github/workflows/build.yml`). Download `LiveCaptions-unsigned-ipa` from the run,
sign it in ESign and install.

The App Group comes from the signing profile, not from the build. The extension
(`PlugIns/CaptionBroadcast.appex`) has to be signed too, or Phone sound mode won't
appear. If ESign won't install the app with the extension, remove the plugin in
ESign and use Microphone mode.
