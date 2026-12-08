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
