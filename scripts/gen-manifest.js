#!/usr/bin/env node
// Generate the Homebrew Channel package manifest for a built IPK.
// Field layout mirrors a real manifest (e.g. org.webosbrew.hbchannel).
// Usage: node scripts/gen-manifest.js <ipk-path> <release-tag> > <id>.manifest.json
const fs = require('fs');
const crypto = require('crypto');

const ipkPath = process.argv[2];
const tag = process.argv[3];
// The building repo (GITHUB_REPOSITORY in Actions), so a fork's manifest never points at someone else's release.
const repoName = process.env.GITHUB_REPOSITORY;
if (!ipkPath || !tag || !/^[A-Za-z0-9-]+\/[A-Za-z0-9._-]+$/.test(repoName || '')) {
  console.error('usage: GITHUB_REPOSITORY=<owner>/<repo> gen-manifest.js <ipk-path> <release-tag>');
  process.exit(2);
}
const REPO = 'https://github.com/' + repoName;

const appinfo = JSON.parse(fs.readFileSync('app/appinfo.json', 'utf8'));
const bytes = fs.readFileSync(ipkPath);
const id = appinfo.id;

const manifest = {
  id: id,
  version: appinfo.version,
  type: appinfo.type,
  title: appinfo.title,
  appDescription: 'Switches off LG TV surveillance: ad delivery, ACR and always-on voice capture.',
  iconUri: REPO.replace('github.com', 'raw.githubusercontent.com') + '/main/app/largeIcon.png',
  sourceUrl: REPO,
  rootRequired: true,
  // Point at this release, not latest: the Homebrew Channel can hold on to
  // an older manifest, and its hash must still match the IPK it downloads.
  ipkUrl: REPO + '/releases/download/' + tag + '/' + id + '.ipk',
  ipkHash: { sha256: crypto.createHash('sha256').update(bytes).digest('hex') }
};

process.stdout.write(JSON.stringify(manifest, null, 2) + '\n');
