# TransitDrop

> Catch completed Chrome downloads in a macOS menu-bar tray and drag them back out as real files — onto any web app, Finder, or native app that accepts a file drop.

TransitDrop is a native macOS menu-bar app paired with a minimal Chrome MV3 extension. When you download a file in Chrome, it lands as a draggable tile in the menu-bar tray. From there you can drag it straight into SharePoint, Gmail, Outlook, Finder, or any drop target — no digging through `~/Downloads`, no re-uploading.

The interesting part is the handoff: Chrome runs native messaging hosts as short-lived stdio subprocesses, so the host can't own a persistent UI. TransitDrop solves this with a file-spool inbox between a tiny host binary and an always-on tray app. See [Architecture](#architecture).

## Features

- **Drag real files out of a menu-bar tray** using AppKit's native file-URL drag source — the dragged item is a genuine file, so sandboxed web/native drop targets accept it.
- **Automatic capture** of completed Chrome downloads via the MV3 extension, toggleable from the popup.
- **Manual file add** through the tray; manual and captured files share the same tile/drag path.
- **Persistent captures** across restarts, with automatic 24-hour expiry.
- **No Dock icon** — runs as an `LSUIElement` menu-bar app.

## Components

| Path | What it is |
| --- | --- |
| `extension/` | Chrome MV3 extension — listens for completed downloads, sends them to the host |
| `src/Host/` | `TransitDropHost` — short-lived native-messaging stdio binary |
| `src/App/` | `TransitDrop.app` — always-on menu-bar tray with the drag source |
| `scripts/` | Build and native-host registration scripts |

## Research notes

- AppKit file drag-out must come from the native app. Apple documents file drags through the dragging pasteboard as file URLs, file contents, file promises, or file paths. For real existing files, use file URLs; Apple warns that plain string paths do not grant sandbox access and recommends `NSURL`, bookmarks, or filename pasteboard types instead. See Apple: [Dragging Files](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/DragandDrop/Tasks/DraggingFiles.html).
- AppKit drag sources are normal views conforming to the dragging source flow; an `NSView` can start a dragging session with `NSDraggingItem` and an `NSPasteboardWriting` object. See Apple: [Drag and Drop](https://developer.apple.com/documentation/AppKit/drag-and-drop).
- Chrome native messaging launches the host in a separate process and communicates over stdin/stdout with length-prefixed UTF-8 JSON. The host manifest path must be absolute on macOS, and the user-level manifest goes under `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/`. See Chrome: [Native messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging).
- Chrome `runtime.connectNative()` keeps a host process alive while the port exists; `runtime.sendNativeMessage()` starts a fresh host process per message. This app intentionally uses one-shot `sendNativeMessage()` and a file-spool handoff so Chrome's subprocess never owns UI state. See Chrome: [Native messaging protocol](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging#native-messaging-protocol).
- Chrome download items expose `filename` as an absolute local path. `downloads.onChanged` fires when `state` changes, and `downloads.search({ id })` is used after completion to read the final path, including conflict-renamed names such as `name (1).ext`. See Chrome: [chrome.downloads](https://developer.chrome.com/docs/extensions/reference/api/downloads).

## Architecture

The riskiest part is the Chrome subprocess to always-on tray-window handoff. Chrome starts a native messaging host as a short-lived stdio process, so the host is not the UI app. TransitDrop handles that by putting a separate `TransitDropHost` binary inside the app bundle:

1. The extension listens for completed downloads while capture is enabled.
2. On `state.current === "complete"`, it calls `chrome.downloads.search({ id })` to fetch the final absolute path.
3. It sends one native message to `com.hamzah.transitdrop`.
4. `TransitDropHost` writes that message to `~/Library/Application Support/TransitDrop/inbox/`, launches/nudges `TransitDrop.app`, posts a distributed notification, then returns an ACK to Chrome.
5. The tray app drains the inbox on launch, notification, and a 1-second timer. It waits briefly for the file to exist and for size/modification metadata to stabilize before adding a tile.
6. Captures are persisted in `captures.json`; expired entries are deleted after 24 hours on launch and every 10 minutes.

## Requirements

- macOS (Apple Silicon — the build targets `arm64-apple-macos26.0`)
- Swift toolchain (`swiftc`, ships with the Xcode command line tools)
- Google Chrome

## Build

```sh
./scripts/build.sh
```

The app bundle is written to:

```text
build/TransitDrop.app
```

## Install the native messaging host

Chrome needs the final extension ID in `allowed_origins`. Load the extension first:

1. Open `chrome://extensions`.
2. Enable Developer mode.
3. Choose "Load unpacked" and select `extension/`.
4. Copy the extension ID Chrome assigns.

Then register the host:

```sh
./scripts/install_native_host.sh <extension-id>
```

The script writes:

```text
~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.hamzah.transitdrop.json
```

## Run

```sh
open build/TransitDrop.app
```

The app is an LSUIElement menu-bar app, so it has no Dock icon. Use the menu-bar item to show the tray, add files manually, or quit.

## Verification status

Implemented and locally buildable:

- Native AppKit drag source using file URL `NSDraggingItem` pasteboard writers.
- Manual file add and Chrome-captured file add share the same tile/drag path.
- Capture timestamps persist across restarts.
- Chrome-captured files expire and are removed after 24 hours; manually added files expire from the tray without deleting the underlying file.
- Missing files are shown explicitly in the tray.
- MV3 toggle persists in `chrome.storage.local`.
- Native host registration script for Chrome on macOS.

Real SharePoint, Gmail, and Outlook web drop verification still requires an interactive logged-in browser session and a physical drag from the native AppKit window. Do not treat those provider targets as certified until that manual test is run.

## License

[MIT](LICENSE)
