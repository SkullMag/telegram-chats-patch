# Porting the Telegram patch

The reference target is Telegram for macOS 13.3.0 build 283602, bundle ID `ru.keepcoder.Telegram`, using the `arm64` slice of the direct-download app. [`patch.py`](patch.py) holds its fingerprint and patch sites. [`sidebar_order.S`](sidebar_order.S) holds the assembly. Add support one verified executable at a time. Treat Intel, `arm64e`, Telegram Lite, and App Store builds as separate targets.

## Identify the new build

Start with a pristine, user-supplied app or an official download. Keep it as the source and generate a separate test bundle. Record the bundle ID, short version, build number, executable SHA-256, slice architecture and UUID. Use `CFBundleExecutable` to find the binary and its SHA-256 to distinguish different executables with the same version.

```sh
app='/path/to/Telegram.app'
plist="$app/Contents/Info.plist"
exe="$app/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$plist")"
plutil -extract CFBundleIdentifier raw "$plist"
plutil -extract CFBundleShortVersionString raw "$plist"
plutil -extract CFBundleVersion raw "$plist"
shasum -a 256 "$exe"
xcrun lipo -detailed_info "$exe"
xcrun otool -arch arm64 -l "$exe"
xcrun nm -arch arm64 -m "$exe" | xcrun swift-demangle
xcrun llvm-objdump --macho --arch=arm64 --function-starts "$exe"
xcrun llvm-objdump --macho --arch=arm64 --indirect-symbols "$exe"
```

Find the nearest available source revision and record it. Use it to understand behavior, then confirm the control flow and data layout against the shipped executable. For build 283602, the nearby source revision was `38309ec95e59be3958d1e6fe9be331d72527a38d`. It places the sidebar in `packages/SidebarUI/Sources/SidebarUI/` and the icon code in `packages/SettingsUI/Sources/SettingsUI/`. Search for the function names if the layout differs. [Reference macOS source revision](https://github.com/TelegramMessenger/telegram-macos/tree/38309ec95e59be3958d1e6fe9be331d72527a38d)

## Find the sidebar hooks

1. Start with `LeftSidebarController.viewDidLoad`, `leftSidebarEntries`, `sidebarResortRange`, `sidebarReorderedFilters`, and `ChatListFilter.sidebarId`. In a stripped binary, use `LC_FUNCTION_STARTS` for boundaries, look up `LeftSidebarController` in the Swift type metadata, and follow the signal callbacks. Find callers of the imported `updateChatListFiltersInteractively` and `TableResortController` initializer, then trace them back to this controller. Those imports have other callers.
2. Confirm the table has a leading spacer and identify the drag range that excludes the first folder for non-Premium accounts. Change that range at the sidebar call site only. Preserve the rest of the subscription checks and the Settings folder list.
3. Find the loop that creates each folder row. Reconfirm the array storage, element stride, All Chats discriminator, row ordinal, live registers, and scratch stack offsets. In build 283602 the array count is at `+0x10`, elements start at `+0x20`, and the stride is `0x68`. The specialized `sidebarId` getter distinguishes All Chats with a nil payload word at `+0x10` of the element. These are observations about that build.
4. Trace `TableView.stopResorting` to the drop closure. The table may move rows visually before the closure runs. A drop of All Chats updates the local `TGLocalAllChatsSidebarPosition` preference and returns the original filters. The renderer uses the one-based saved slot, falls back to the synced slot when unset, and clamps the saved slot if the list shrinks. A custom-folder drop translates from displayed rows to the stored order and preserves All Chats' original index in that array. Verify the displayed and stored lists correspond before using positional indexes. If a build hides folders in the sidebar, map the rows to stored filters by stable ID.

## Find the icon hook

Trace `DockControl` to `Dock.setCustomAppIcon(path:)`. In the reference build, find `setApplicationIconImage:` in `__objc_selrefs`, follow the code that loads that selector, and confirm the same image reaches the `NSWorkspace.setIcon` path. With `--icon`, the patch loads `AppIconOverride.icns` from `NSBundle.main` before the AppKit setter. Preserve the receiver, selector, image lifetime and ownership, and fallback to the original image. The icon option also sets `CFBundleIconFile` and removes `CFBundleIconName` so Finder can use the supplied file before launch. A build without `--icon` uses Telegram's normal icon path.

The reference hook sites below are unslid virtual addresses. Use the original instructions and their surrounding control flow to orient a disassembly of build 283602.

| Purpose | Address | Original instruction |
| --- | --- | --- |
| Initialize the sidebar loop | `0x10129ec4c` | `add x24, x20, #0x20` |
| Read the folder for this row | `0x10129ec60` | `ldp q1, q0, [x24, #0x20]` |
| Pass the sidebar drag range flag | `0x1012a0658` | `and w1, w0, #1` |
| Enter the sidebar drop closure | `0x1012a1248` | `ldp x1, x2, [x20, #0x10]` |
| Pass the image to AppKit | `0x100e8c084` | `mov x2, x23` |

## Add and validate a build profile

When adding a second build, select the patch data by the verified executable fingerprint and retain the existing build. Keep the version metadata, slice mapping, original instruction words, hook addresses, imported call targets, selector references, and executable padding bounds together. Share assembly only when its register, stack, and Swift ABI assumptions hold. Keep unknown builds rejected.

- Translate each virtual address through its file-backed segment using `slice_offset + segment.fileoff + address - segment.vmaddr`. The reference `executable_offset` shortcut works because all its writes are in the `__TEXT` segment at file offset zero within the slice.
- Verify the injected bytes fit in unused, mapped, executable space. The reference build uses padding after `__eh_frame` and before the end of `__TEXT`. Check the new segment and section bounds, confirm the chosen bytes are zero, and check that they have no code, metadata, or fixup references. Verify branch reach, stack alignment, register liveness, Swift ownership, and the lack of unresolved relocations. Re-find call stubs and Objective-C references for the target build.
- Check the entire source hash and each original instruction before writing. Build and re-sign a staged copy using the existing `--source` and `--icon` interface. Verify the output with `codesign --verify --strict --deep`. Read your patch back from both outputs and check branch destinations, resource metadata, and the original bundle's hash. A bad input should leave no published output.
- Exercise the reorder logic for first, middle, and last slots, moves in both directions, custom folders that cross All Chats, no-op drops, and an empty or shortened folder list. The `SIDEBAR_TEST` entry points let a native harness supply mock arrays, preferences, and array moves. Check that an All Chats drop changes the preference without changing the array used for sync. Verify the position on relaunch and the custom icon in Finder and the running Dock tile. Cover both the default icon path and the optional override.
- Quit any Telegram instance sharing the test profile before launching the copy. Under LLDB, `process launch --stop-at-entry` initially stops in `dyld`. If testing up to `LC_MAIN`, resolve the breakpoint against the loaded image and verify that it is active before continuing. Record a logged-in UI check separately from disassembly, a harness run, or a launch smoke test.

Update the supported-build list in the README when validation is complete. Keep executable copies, icons, user data, and temporary disassembly out of Git. Record the upstream source revision, verified build fingerprint, changed sites, and test results so the next port can use them.
