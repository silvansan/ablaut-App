# Privacy Policy — ablaut

**Last updated: 9 December 2026**

ablaut is a listener app for live translated audio at events. This policy
describes what the app does with your information.

## In short

The app has no accounts and no sign-up. It does not profile you, show you
advertising, or contain analytics or tracking SDKs. What you save stays on
your phone.

The app does transmit audio in one case, and it is not the listening case: see
**Microphone** below.

## What the app stores on your device

- The listener channels and events you choose to save
- Whether you have dismissed certain prompts
- Listener passwords for saved channels that need one, so that you do not have
  to type them in again

Saved channels are kept in the operating system's ordinary app storage.
Passwords are kept separately, in the platform's secure store — the Keychain on
iOS, the equivalent on Android — not alongside the rest.

All of it stays on your phone, is removed when you uninstall the app, and is
never sent anywhere except back to the server that asked for the password in
the first place.

## Permissions, and why each one exists

| Permission | Why | What happens to the data |
| --- | --- | --- |
| **Camera** | Scanning an event QR code | The image is decoded on your phone and discarded. No photo is stored or transmitted |
| **Photo library** | Choosing a saved image that contains a QR code | Read on your phone to find the code, then discarded |
| **Microphone** | **Speaker and translator mode only.** Not used when listening | See below |
| **Notifications** | Showing playback controls while the app is in the background | No data leaves the phone |
| **Bluetooth** | Routing audio to headphones and detecting when they disconnect | No data leaves the phone |
| **Keep awake / battery** | Keeping the audio alive with the screen off | No data leaves the phone |

If you only ever listen, the microphone is never used. It is requested only
when you open a channel in speaker or translator mode, which happens through a
separate link given to you by the event organiser.

## Microphone, when you are speaking or translating

In speaker or translator mode, the app captures your voice and sends it live
to the ablaut server named in the link you opened, so that listeners on that
channel can hear it.

The app does not record it, store it, or keep a copy. What the server does with
it is up to whoever runs that server — see the next section.

## Servers the app connects to

ablaut only connects to a server when you open a listener or speaker link, or
scan a QR code. There is no default server and no central ablaut service.

Each server is run by the organisation holding the event. To deliver audio,
that server necessarily sees technical connection information such as your IP
address and the channel you joined, and it decides for itself what it keeps and
for how long. **That server's operator, not this app, is responsible for it.**
If you want to know what an event's server records, ask the organisers.

## Checking for updates (Android only)

The Android build asks GitHub whether a newer release exists. That request
contains no information about you, though GitHub sees the IP address it came
from, as it would for any web request. The iOS build does not do this.

## What the app does not do

- No account, login, email address or phone number
- No advertising, no ad identifiers, no advertising networks
- No analytics or crash-reporting service is active in the released builds
- Nothing is sold or shared with third parties, because nothing is collected
- No location access

## Children

The app is not directed at children and collects no personal information from
anyone, including children.

## Changes

If the app starts handling information differently, this page changes with it
and the date at the top is updated. The version in the App Store listing always
points here.

## Contact

Questions about this policy: **<add a contact email here before submitting>**

For questions about a particular event's audio or server, contact that event's
organisers — they operate the server, not the makers of this app.

The App Store privacy label for this app, and the reasoning behind each
answer, is recorded in [docs/APP_PRIVACY.md](docs/APP_PRIVACY.md).
