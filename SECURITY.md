# Security

Found a way to read someone's progress, plans or phone link, to get round the Canvas export's
read-only rule, or to make the apps install an update that isn't signed? Please don't open a public
issue. Report it privately on GitHub: **Security → Report a vulnerability** on this repository.

You'll hear back within a week. Once it's fixed and released, you're credited in the release notes,
if you'd like.

## What's in scope

- the Mac app and the Windows app, and their updates (every release is signed; the public key is
  `tools/release/simeon-release.pub`, built into every copy)
- the study page: anything that runs a plan's text as code, or reads another page's data
- the phone link and recovery codes: the page seals them; the server should only ever see ciphertext
- the Canvas export: it must only read

The server at getsimeon.com isn't in this repository, but reports about it are welcome the same way.
