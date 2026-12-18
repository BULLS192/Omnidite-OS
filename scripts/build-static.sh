#!/usr/bin/env bash
set -euo pipefail
mkdir -p out/oskit/profiles out/assets out/i6 out/i7
cp privacy-consent.js privacy-consent.css index.html styles.css app.js seed.js manifest.webmanifest service-worker.js out/
cp oskit/core.mjs oskit/ui.mjs oskit/boot.mjs oskit/ui.css oskit/access.css out/oskit/
cp oskit/profiles/omnidite.mjs out/oskit/profiles/
cp assets/os-icon.svg out/assets/
cp i6/activity.mjs out/i6/
cp i7/contract.mjs i7/ui.mjs out/i7/
echo "Omnidite OS static shell staged in out/"
