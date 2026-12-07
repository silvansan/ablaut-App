# Distributing the iOS app without a paid Apple account

The App Store and TestFlight both need a paid Apple Developer Program
membership ($99/year). AltStore Classic does not: you host the `.ipa` and a
source JSON on your own server, users add the source URL in AltStore, and
Apple never reviews it.

## What the 7-day expiry actually is

AltStore signs the app **on the user's device, with the user's own Apple ID**,
at install time. Apple grants a free developer signature 7 days.

That expiry belongs to the signature on that device. It has nothing to do with
the file on your server, so:

- **Re-uploading the `.ipa` refreshes nobody.** Only the user's own AltStore
  can renew their signature.
- You upload once per release, not on a timer.
- Each user refreshes weekly, with AltServer reachable over WiFi or USB.
- A free Apple ID can hold **3 sideloaded apps** at a time.

With a *paid* account the signature lasts a year instead of a week, but then
TestFlight is the easier road anyway.

## Who this suits

The AV team and away translators — a handful of people who need background
audio with the screen off, which the browser cannot do, and who can manage a
weekly refresh.

Not the congregation. Weekly refreshes and a computer for the initial setup
will not survive a hundred people; they use the browser, which plays audio
perfectly well.

## What CI produces

Every iOS build uploads an `altstore-ipa` artifact containing:

- `ablaut.ipa` — unsigned. AltStore signs it on the device.
- `source.json` — the AltStore source, with the real version, build number,
  byte size and SHA-256 of that `.ipa`.

Set the repository variable `ALTSTORE_BASE_URL` to wherever you host the
files, for example `https://apps.example.com`. Without it the URLs point at
`example.invalid` and you would have to edit them by hand.

## Publishing a release

1. Download the `altstore-ipa` artifact from the iOS workflow run.
2. Copy `ablaut.ipa` and `source.json` to the web root behind Nginx Proxy
   Manager, next to an `ablaut-icon.png`.
3. Check `https://<your-host>/source.json` loads over HTTPS.

Users then open AltStore, add that URL under Sources, and install.

In ablaut-studio, set **iOS app source URL** in Settings to the same address
and the listener page shows an install link to anyone on an iPhone.

## Caveats

- Serve over HTTPS. AltStore will not load a source over plain HTTP.
- `source.json` must stay valid JSON; a truncated upload breaks the source
  for everyone.
- Bump the version in `pubspec.yaml` for each release. AltStore decides there
  is an update by comparing `version` and `buildVersion`, so reusing them
  leaves users on the old build.
