# Telegram sidebar patch

Drag **All Chats** to any position in the sidebar of Telegram for macOS. The app saves that position locally and still syncs custom folder order through Telegram. You can also set the copy's Finder and Dock icon from an `.icns` file.

## Requirements

- Apple Silicon Mac with Python 3.11+ and Xcode or its command-line tools
- An original app from [Telegram's direct download](https://macos.telegram.org/)

## Tested builds

The patch on `main` was tested on **Telegram for macOS 13.3.0, build 283602** for Apple Silicon, with and without a custom icon. A separate port for **13.2.0, build 283467** passed native drag, persistence, and icon tests on `verify/telegram-13.2.0-283467`.

## Build a copy

```sh
python3 patch.py "$HOME/Downloads/Telegram Patched.app" \
  --source /Applications/Telegram.app \
  --icon "$HOME/Pictures/MyIcon.icns"
```

`--source` defaults to `/Applications/Telegram.app`. If that app is already patched or updated, point it at an original backup of the supported build. Omit `--icon` to use Telegram's Appearance picker. To change a custom icon, build a new copy with a different `.icns` file.

The script creates a separate, ad hoc-signed app and refuses an existing output path. Quit the running Telegram before opening the copy. Then press and hold **All Chats** and drag it to the desired slot. macOS may ask the locally signed copy for access to your existing Telegram data.

## Newer Telegram builds

Launch your AI coding agent of choice from the root of this repo. Give it the path to a pristine copy of the newer `Telegram.app` and ask it to follow [AGENTS.md](AGENTS.md) to port and test the patch. Each build needs its own executable fingerprint and verified patch locations.
