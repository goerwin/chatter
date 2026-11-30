# Floater

<p align="center">
  <img src="Resources/Generated/readme-icon.png" width="128" alt="Floater icon">
</p>

A native macOS chat app for local AI models. Choose Gemma 4 E4B or Apple Intelligence.

Requires macOS 26 or later. Gemma uses llama.cpp; Apple Intelligence requires a supported Mac with Apple Intelligence enabled and ready.

## Features

- **One window:** your chats on the left and the conversation in the middle, with a dock icon like any other app.
- **Chats:** start one with **New Chat** (Command+N) or just type. Chats are saved locally, newest first. Right-click a chat or press Delete to remove it.
- **Composer:** Return sends, Shift+Return adds a new line. Stop interrupts a reply, and Retry replaces a stopped or failed one.
- **Markdown:** replies format headings, lists, links, quotes, tables, and code. Copy keeps the original Markdown.
- **Models:** pick the model from the toolbar. It applies to the next reply.
- **Updates:** use **Floater > Check for Updates...**.

## Build and run

```sh
make dev-app
```

Builds sign in one of three ways:

- **Apple certificate:** set `CODE_SIGNING_IDENTITY` (Developer ID for releases, or an Apple Development certificate). The build checks revocation because macOS can move apps signed with a revoked certificate to the Trash.
- **Local certificate:** otherwise, builds use the self-signed `Goerwin Local Code Signing` identity when its keychain exists (override with `LOCAL_SIGNING_IDENTITY` and `LOCAL_SIGNING_KEYCHAIN`). It needs no Apple account, can't be revoked by Apple, and keeps the same app identity across rebuilds. `make install` creates it on first use and signs the installed app with it, through the shared installer in [dotfiles](https://github.com/goerwin/dotfiles).
- **Ad-hoc:** without either, builds sign ad-hoc. macOS treats each ad-hoc build as a new app.

## Models

Gemma 4 E4B is selected by default. Install its runner with Homebrew:

```sh
brew install llama.cpp
```

The first Gemma request downloads Google's official 4-bit E4B model (about 5.2 GB) to the Hugging Face cache. Later requests use the cached model offline. Floater runs `llama-completion` for each request and releases it afterward; no background server stays running. Only the final answer appears in the result.

Switch models from the toolbar picker. The choice applies to the next reply, including follow-ups in existing chats.

## Install

Install the app in `/Applications` with `make install`, which uses the shared installer from [dotfiles](https://github.com/goerwin/dotfiles).

## Releases

Run `make release-patch`, `make release-minor`, or `make release-major` to preview and confirm a version tag push. Keep the working tree clean first. You can also run **Release** from the GitHub Actions tab with a tag.

Pushing a `vMAJOR.MINOR.PATCH` tag publishes `Floater-<version>.dmg`, `Floater-<version>-SHA256SUMS`, and the signed Sparkle `appcast.xml`. Verify the DMG with `shasum -c Floater-<version>-SHA256SUMS`.

GitHub Actions needs the repository secrets `MAC_APP_CERTIFICATE`, `MAC_BUILD_CERTIFICATE_BASE64`, `MAC_BUILD_CERTIFICATE_BASE64_PASSWORD`, and `SPARKLE_PRIVATE_KEY` to publish releases. The Sparkle key must match `SUPublicEDKey` in `Resources/Info.plist`, shared with Key Remapper.

## License

[MIT](LICENSE). The Floater name and original artwork are reserved.
