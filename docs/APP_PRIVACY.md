# App Privacy answers (App Store Connect)

The record of how the App Store privacy label was answered, and why. Keep it
current: the label is a statement Apple can act on, and an inaccurate one is
grounds for rejection or removal.

Answers can be changed at any time without shipping an app update.

## What to enter

App Store Connect > the app > **App Privacy**.

| Field | Value |
| --- | --- |
| Privacy Policy URL | `https://github.com/ablaut-live/ablaut-App/blob/main/PRIVACY.md` |
| User Privacy Choices URL | leave empty — optional, and there is nothing to choose |
| Do you or your third-party partners collect data from this app? | **No** |

Then press **Publish**. Answering is not enough; until it is published, review
stays blocked. Publishing needs an Account Holder, Admin or App Manager.

The label then reads **Data Not Collected**.

## The test being applied

Apple defines collection as transmitting data off the device in a way that lets
you or your third-party partners access it *for longer than is necessary to
service the request in real time*. Transmitting is not collecting; retaining
is.

"Third-party partners" means analytics tools, ad networks, SDKs and vendors
whose code is in the app — not a server that somebody else operates.

## Category by category

| Apple category | Answer | Why |
| --- | --- | --- |
| Contact Info | Not collected | No accounts, no sign-up, no email or phone anywhere in the app |
| Health & Fitness | Not collected | No such feature |
| Financial Info | Not collected | No purchases, no payments |
| Location | Not collected | No location permission is declared in `Info.plist` and none is requested |
| Sensitive Info | Not collected | No such feature |
| Contacts | Not collected | The address book is never read |
| User Content — Audio | **Not collected** | See *Audio* below |
| User Content — Photos or Videos | Not collected | A chosen image is decoded on the device to read a QR code, then discarded. Nothing is uploaded |
| User Content — Other | Not collected | Saved channels and listener passwords stay on the device |
| Browsing History | Not collected | No browser, no history |
| Search History | Not collected | No search |
| Identifiers | Not collected | No user ID, no device ID, no advertising identifier |
| Purchases | Not collected | None |
| Usage Data | Not collected | No analytics SDK is active. See *Firebase* below |
| Diagnostics | Not collected | No crash or performance reporting is active. See *Firebase* below |
| Surroundings | Not collected | No such feature |
| Other Data | Not collected | — |

## Audio, the one that needs the argument

In speaker and translator mode the app captures the microphone and publishes it
to a LiveKit room on the ablaut server named in the link
(`livekit_speaker_service.dart`, `setMicrophoneEnabled(true)`). Listeners hear
it live.

It is **not** collected, because nothing retains it:

- the app does not record it, buffer it to disk, or keep a copy
- ablaut-Studio has no recording or archiving feature. There is no egress, no
  object storage for media, and the HLS egress that once wrote segments was
  removed entirely
- LiveKit relays the packets and keeps nothing

So the audio exists only for as long as it takes to deliver it in real time,
which is exactly the line Apple's definition draws.

When listening — what nearly every user does — the microphone is never opened
at all.

## Firebase

`pubspec.yaml` carries `firebase_core`, `firebase_analytics` and
`firebase_crashlytics`, and the iOS build links them. They never initialise:
there is no `GoogleService-Info.plist` in the repository or the build, so
`_initFirebase()` in `main.dart` fails and is caught. Nothing is configured,
nothing is sent.

This is the weakest point in the answer, because the SDKs are present. If a
reviewer asks, the answer is that they are inert without configuration.

## What would make these answers wrong

Check this list before shipping any of them:

1. **Adding a `GoogleService-Info.plist`.** Analytics or Crashlytics would then
   collect on the developer's behalf — Usage Data and Diagnostics at minimum
2. **Adding recording or archiving to ablaut-Studio.** Stored audio is retained
   beyond the real-time request, so User Content > Audio Data becomes collected
3. **Adding any analytics, attribution or crash SDK** to the app
4. **Adding accounts, profiles or sign-in** of any kind

The label and `PRIVACY.md` must always agree with each other and with the code.
