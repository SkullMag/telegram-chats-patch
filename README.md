# Telegram sidebar patch

Drag **All Chats** to any position in the sidebar of Telegram for macOS. The app saves that position locally and still syncs custom folder order through Telegram. You can also set the copy's Finder and Dock icon from an `.icns` file.

## Requirements

- Apple Silicon Mac with Python 3.11+ and Xcode or its command-line tools
- Original **Telegram for macOS 13.3.0, build 283602**, from [Telegram's direct download](https://macos.telegram.org/). The script checks the executable fingerprint before patching.

## Build a copy

```sh
python3 patch.py "$HOME/Downloads/Telegram Patched.app" \
  --source /Applications/Telegram.app \
  --icon "$HOME/Pictures/MyIcon.icns"
```

`--source` defaults to `/Applications/Telegram.app`. If that app is already patched or updated, point it at an original backup of the supported build. Omit `--icon` to use Telegram's Appearance picker. To change a custom icon, build a new copy with a different `.icns` file.

The script creates a separate, ad hoc-signed app and refuses an existing output path. Quit the running Telegram before opening the copy. Then press and hold **All Chats** and drag it to the desired slot. macOS may ask the locally signed copy for access to your existing Telegram data.
