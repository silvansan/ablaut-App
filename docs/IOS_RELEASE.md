# Releasing the iOS app

iOS builds go to **TestFlight**, from the `TestFlight` workflow
(`.github/workflows/testflight.yml`), on every `v*` tag and on demand from
Actions.

Sideloading through AltStore was investigated and dropped. It cannot be made
to work for listeners: AltStore borrows the free development signature Apple
grants any Apple ID, so every single user needs AltServer running on their own
computer, paired with their own phone, and a re-signature every 7 days. That is
a signing constraint, not a hosting one, so no amount of hosting the `.ipa`
somewhere better would have fixed it.

## What has to exist in App Store Connect

Before the first upload can land:

- the app record for `com.ablaut.mobile`
- a distribution certificate and a provisioning profile for that bundle ID
- an App Store Connect **Team** API key — an *Individual* key cannot use the
  provisioning endpoints

All three need Certificates & Identifiers access, which on an **individual**
Apple Developer enrolment belongs to the Account Holder alone. Users added to
an individual enrolment get App Store Connect access only; Apple does not treat
them as members of the Developer Program team.

## Secrets

Set under Settings > Secrets and variables > Actions. The format matters and is
not guessable from the name — it is whatever `testflight.yml` does with it.

| Secret | Format |
| --- | --- |
| `APPLE_TEAM_ID` | the 10-character team ID, plain |
| `APPSTORE_API_ISSUER_ID` | plain |
| `APPSTORE_API_KEY_ID` | plain |
| `APPSTORE_API_PRIVATE_KEY` | **raw `.p8` contents**, `-----BEGIN PRIVATE KEY-----` lines and all. Not base64 |
| `BUILD_CERTIFICATE_BASE64` | **base64** of the distribution `.p12` |
| `P12_PASSWORD` | the password used when exporting the `.p12` from Keychain |
| `BUILD_PROVISION_PROFILE_BASE64` | **base64** of the `.mobileprovision` |

On a Mac:

```sh
base64 -i Certificates.p12 | tr -d '\n' | pbcopy   # BUILD_CERTIFICATE_BASE64
base64 -i profile.mobileprovision | tr -d '\n' | pbcopy
pbcopy < AuthKey_XXXXXXXXXX.p8                      # APPSTORE_API_PRIVATE_KEY, raw
```

No `KEYCHAIN_PASSWORD` is needed: `apple-actions/import-codesign-certs` creates
and tears down its own keychain.

Whoever holds the Apple account can add these themselves — for a personal-account
repository GitHub requires only collaborator access to create secrets, so the
private files never have to be sent to anyone.

If any of the three private secrets is missing the job **skips with a warning**
rather than failing, so that a `v*` tag can still produce an Android release
without a red run.

## Build numbers

`manageAppVersionAndBuildNumber` is `false`, so App Store Connect takes the
build number straight from `app/pubspec.yaml`. It refuses a build number it has
seen before.

So the `+N` in `version: x.y.z+N` must increase on **every** upload, including a
re-upload of the same version after a failure. Forgetting this is the most
common reason a second upload is rejected.

## Dependency floor: no private Apple APIs

App Store 0.3.5 (8) was **rejected under Guideline 2.5.1** for referencing a
non-public API:

```
RPSystemBroadcastPickerView.buttonPressed:
```

Nothing in this app calls that. It came from **flutter_webrtc**, which used that
private UIKit selector to open the ReplayKit screen-broadcast picker — a feature
ablaut does not use at all. Apple scans the binary's symbols, so an unused code
path in a dependency is still a rejection.

The fix is upstream, in **flutter_webrtc 1.6.0**:

> `[iOS] fix: replace the private RPSystemBroadcastPickerView buttonPressed:
> selector with public UIKit APIs, App Store review rejected binaries
> containing it (#2121)`

The catch is that **`livekit_client` pins `flutter_webrtc` to one exact
version**, deliberately, so that only one WebRTC-SDK pod ends up in the build.
flutter_webrtc therefore cannot be bumped on its own — the LiveKit version is
what decides it:

| livekit_client | pinned flutter_webrtc | private selector |
| --- | --- | --- |
| 2.8.1 (what 0.3.5 (8) shipped) | 1.4.0 | **present — rejected** |
| 2.10.0 | 1.6.0 | gone |
| 2.13.0 | 1.6.2+hotfix.3 | gone |
| **2.13.2 (current floor)** | **1.6.3** | gone |
| 2.14.0+ | 1.6.3 / 1.7.0 | gone |

`app/pubspec.yaml` holds `livekit_client` at `>=2.13.2 <2.14.0`. Two deliberate
choices in that line:

- **The floor is 2.13.2, not 2.10.0.** 2.13.2 also carries three Darwin
  crash/leak fixes from the 1.6.2 hotfix series and drops the compromised
  eMudhra CA root from the bundled TURN/TLS roots (CVE-2026-111943).
- **The ceiling excludes 2.14.0**, which delivers LiveKit's Rust core
  (`livekit_ffi`) as a bundled cdylib through Flutter Native Assets. That is a
  build-system change, not a dependency bump, and it has not been tried against
  this project's iOS signing setup. Raise the ceiling only together with an
  actual TestFlight build.

From 2.12.0 onward LiveKit requires **Dart 3.10 / Flutter 3.38**, so
`environment.sdk` is `>=3.10.0`. CI pins Flutter 3.44.6, which satisfies it.

### The CI guard

`app/scripts/check-ios-private-apis.sh` fails the build if an installed pod
references a private selector. It runs in two places:

- **`ios.yml`**, after every PR's iOS build — so a transitive bump that
  reintroduces one is caught by the pull request that causes it
- **`testflight.yml`**, after the signed IPA and before `altool` — so a release
  cannot leave for Apple with one in it

It flags a file only when that file mentions both the class and the private
selector, so an unrelated pod with its own public `buttonPressed` handler does
not trip it. Run it by hand after a local build with:

```sh
cd app && bash scripts/check-ios-private-apis.sh
```

Add to its `CHECKS` list whenever App Review names another symbol. One line per
`ClassName:selector`.

`ios.yml` also uploads the resolved `pubspec.lock` as an artifact
(`resolved-pubspec-lock`), because working out *which* dependency version
produced a rejection is most of the work.

### One regression to watch

flutter_webrtc 1.5.0 moved iOS/macOS onto the AVAudioEngine audio device
module, and upstream issue
[#2142](https://github.com/flutter-webrtc/flutter-webrtc/issues/2142) reports
that a **receive-only** iOS app can ask for microphone permission when the
audio session is torn down. There is no changelog entry fixing it as of 1.7.0.

It cannot crash ablaut — `NSMicrophoneUsageDescription` is declared, and
honestly so, because speaker mode publishes a microphone. The visible symptom
would be a *listener* seeing a microphone prompt on leaving a channel. Worth
watching on the first TestFlight build; it is not a reason to stay on a
rejected binary.

## Known rough edge: signing style

`ios/ExportOptions.plist` asks for `signingStyle: manual`, but
`app/ios/Runner.xcodeproj` is currently set to `CODE_SIGN_STYLE = Automatic`
with `CODE_SIGN_IDENTITY[sdk=iphoneos*] = "iPhone Developer"` — a *development*
identity, not a distribution one. The export half is therefore manual while the
archive half is automatic and aimed at the wrong identity.

That mismatch is the most likely first failure, and it shows up as the archive
step failing to find a profile or identity rather than as anything to do with
the secrets. Two ways out, once there are real credentials to test against:

1. Make the archive manual too — set `CODE_SIGN_STYLE = Manual`,
   `PROVISIONING_PROFILE_SPECIFIER` and a distribution `CODE_SIGN_IDENTITY` in
   the Xcode project, matching the installed profile.
2. Go the other way: automatic signing with `-allowProvisioningUpdates` and the
   API key, dropping the provisioning profile secret entirely and letting Xcode
   create what it needs.

The project also hard-codes `DEVELOPMENT_TEAM = JLK4XBR3ST`. That must be the
same team as `APPLE_TEAM_ID`, or the archive signs against one team while the
export expects another.

## After the upload

TestFlight is not automatic distribution:

- builds must clear **Beta App Review** before external testers see them — a
  full review on the first build of a version, usually not on later builds of
  that same version
- an internal group must exist before an external one can be created
- external testing allows up to **10,000** testers, invited by a public link
  that can be open to anyone or filtered by device and OS
- **builds expire after 90 days**, so a quarterly release is the minimum just to
  keep the app alive on testers' phones

That expiry is why TestFlight suits interpreters and staff, and why the App
Store proper is the answer for listeners: one review, then a permanent link and
no expiry.
