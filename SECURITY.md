# Security

Hera has no server and no accounts. Health data stays on the device (see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)).

Found a problem? Please use **Security → Report a vulnerability** in this repository, so it isn't public before it is fixed.
Never put health data, keys or screenshots with private values into an issue.

This repository holds no keys, certificates, provisioning profiles or personal data. CI reads its signing keys from repository
secrets. People's own Claude and ElevenLabs keys live only in their iCloud Keychain.
