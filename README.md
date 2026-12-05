# Weblet

**Run the web. Locally.**

Weblet is a native iOS and iPadOS runtime for local HTML, CSS and JavaScript projects. Import a standalone HTML file or a folder containing index.html, then run it in an embedded WebKit browser served over loopback HTTP.

## Features (0.1.0 MVP)

- Import HTML files or project folders from Files.
- Persistent local project library with rename and delete.
- On-device HTTP server bound to 127.0.0.1, with an OS-assigned port.
- JavaScript, relative assets, ES modules and local fetch via ordinary HTTP.
- JavaScript console, uncaught errors and unhandled rejection capture.
- Reload and hide browser controls.
- Native SwiftUI interface; no third-party runtime dependencies.

## Install

Open [Actions](https://github.com/ACOPS1206/Weblet/actions), select a successful **Build IPA** run, and download the Weblet-unsigned artifact. Unzip it to obtain Weblet.ipa. The IPA is unsigned: sign it using your own compatible sideloading method before installing.

## Build from source

Requires macOS, Xcode with an iOS SDK, and XcodeGen.

```sh
brew install xcodegen
xcodegen generate
open Weblet.xcodeproj
```

Choose your signing team and device in Xcode. Minimum deployment target: iOS/iPadOS 17.0. The default bundle identifier is dev.acops.weblet; change it if needed.

## Try the demo

Import the Examples/Demo folder using the Files picker. The page loads CSS, an ES module, and a JSON file and prints a message in the console.

## Security and limitations

Weblet is a static file server, not a general-purpose backend. It accepts GET and HEAD only, validates the host header and paths, rejects symlinks and directory traversal, does not enable CORS, and stops its listener when the viewer closes. Imported files are copied into the app sandbox. Use only trusted HTML: scripts can still make external network requests, and loopback is not an authentication boundary. Top-level external navigation is blocked, but subresource access is not a network firewall.

The current preview uses an ephemeral WebKit data store and random HTTP port; persistent browser storage across launches is not guaranteed. Range requests, ZIP extraction, share extensions, service workers, developer inspector and per-project persistent origins are not implemented. Large imports may temporarily block the UI; individual served files are limited to 64 MiB. The server supports foreground use.

This is an early MVP; see [TESTING.md](TESTING.md) for a device verification checklist.

## License

MIT.
