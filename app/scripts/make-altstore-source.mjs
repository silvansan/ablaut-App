#!/usr/bin/env node
/**
 * Builds the AltStore Classic source JSON for the unsigned .ipa.
 *
 * AltStore Classic needs no paid Apple Developer account and no Apple review:
 * you host the .ipa and a source JSON, and users add the source URL in
 * AltStore. The app is signed on the user's own device with their own Apple
 * ID at install time, which is also why it has to be refreshed every 7 days —
 * that expiry belongs to the signature on the device, not to the file here.
 * Re-uploading this .ipa does not refresh anyone's installation.
 *
 * Usage:
 *   ALTSTORE_BASE_URL=https://apps.example.com node scripts/make-altstore-source.mjs <ipa> <out.json>
 */

import { createHash } from 'node:crypto'
import { readFileSync, statSync, writeFileSync } from 'node:fs'
import { basename } from 'node:path'

const [ipaPath, outPath] = process.argv.slice(2)

if (!ipaPath || !outPath) {
  console.error('usage: make-altstore-source.mjs <ipa> <out.json>')
  process.exit(1)
}

// Where the .ipa will be served from. Without it the file still builds, but
// the download URL is a placeholder the operator must replace.
const baseUrl = (process.env.ALTSTORE_BASE_URL || 'https://example.invalid').replace(/\/+$/, '')

function readPubspecVersion() {
  const pubspec = readFileSync(new URL('../pubspec.yaml', import.meta.url), 'utf8')
  const match = pubspec.match(/^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$/m)

  if (!match) {
    throw new Error('Could not read a version line of the form x.y.z+n from pubspec.yaml')
  }

  return { buildVersion: match[2], version: match[1] }
}

const { buildVersion, version } = readPubspecVersion()
const ipa = readFileSync(ipaPath)
const size = statSync(ipaPath).size
const sha256 = createHash('sha256').update(ipa).digest('hex')

const source = {
  name: 'ablaut',
  subtitle: 'Live translation for events',
  description:
    'Listen to live translation channels. The app exists so audio keeps playing with the screen off, which a browser cannot do.',
  website: 'https://github.com/silvansan/ablaut-App',
  apps: [
    {
      name: 'ablaut',
      bundleIdentifier: 'com.ablaut.mobile',
      developerName: 'ablaut',
      subtitle: 'Live translation listener',
      localizedDescription:
        'Listen to live translation channels over WebRTC, with lock-screen controls and background playback.',
      iconURL: `${baseUrl}/ablaut-icon.png`,
      // Declared so AltStore can show what the app asks for. The microphone is
      // used by the speaker side; listeners only play audio.
      appPermissions: {
        privacy: {
          NSMicrophoneUsageDescription: 'Publish audio to a translation channel.',
        },
      },
      versions: [
        {
          version,
          buildVersion,
          date: new Date().toISOString().slice(0, 10),
          downloadURL: `${baseUrl}/${basename(ipaPath)}`,
          size,
          sha256,
          minOSVersion: '15.0',
          localizedDescription: `ablaut ${version} (build ${buildVersion}).`,
        },
      ],
    },
  ],
}

writeFileSync(outPath, `${JSON.stringify(source, null, 2)}\n`)

console.log(`Wrote ${outPath}`)
console.log(`  version    ${version}+${buildVersion}`)
console.log(`  size       ${size} bytes`)
console.log(`  sha256     ${sha256}`)
console.log(`  downloadURL ${source.apps[0].versions[0].downloadURL}`)

if (!process.env.ALTSTORE_BASE_URL) {
  console.warn('\nALTSTORE_BASE_URL was not set, so the URLs point at example.invalid.')
  console.warn('Set it to where you host the files, e.g. https://apps.example.com')
}
