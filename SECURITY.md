# Security Policy

Pocketfire's whole promise is privacy, so security reports are taken seriously.

## Reporting a vulnerability

**Please don't open a public issue.** Report it privately through GitHub instead:
**[Report a vulnerability](https://github.com/swaraj-khan/pocketfire/security/advisories/new)** (Security tab → *Report a vulnerability*).

Please include:

- what the issue is and its impact (for example, data leaving the device, or the token exposed),
- steps to reproduce, plus the iOS version and device,
- a proof of concept, if you have one.

You'll get an acknowledgement within **7 days**. Once a fix ships, you'll be credited in the release notes unless you'd rather stay anonymous.

## What's in scope

- Any path by which chats, documents, photos or the Hugging Face token could leave the device or another app could read them
- The Hugging Face token being sent anywhere other than `huggingface.co` over HTTPS
- Malicious model files or documents causing code execution or crashes on load

## Supported versions

Security fixes go to the latest release and the `main` branch.
