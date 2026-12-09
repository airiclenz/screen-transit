---
title: "Before changing install scripts, code signing or the keychain steps: read the child Notes"
refs: [screen-transit-signing.sh, deploy.sh, sources/screen-transit-core/InitService.swift]
---

The child Notes hold the rules for installing, signing and the keychain: `code-signing-identity`, `signing-script-traps`, `keychain-password-argv`, `pipefail-grep-q`, `one-install-only`, `executable-name`. List them with `capcom know tree install-signing`.
