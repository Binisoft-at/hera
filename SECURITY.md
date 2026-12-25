# Security

Hera has no accounts, and your own devices work out every number, not a server. Health data stays on the person's own devices unless they
switch on Claude or share chosen numbers with somebody. Shared numbers are encrypted end to end and pass through a small relay (`relay/`)
that has no key for them (see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)).

Found a problem? Please use **Security → Report a vulnerability** in this repository, so it isn't public before it is fixed.
Never put health data, keys or screenshots with private values into an issue.

This repository holds no keys, certificates, provisioning profiles or personal data. CI reads its signing keys and the key
for the relay's account from repository secrets. People's own Claude and ElevenLabs keys live only in their iCloud Keychain.
