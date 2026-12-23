# Clipnest

A clipboard history for Mac. Copy as you always do, press `⌥V`, pick, and it is pasted into the app you are in.

<img src="docs/history.png" width="300"> <img src="docs/preview.png" width="380"> <img src="docs/shelf.png" width="300">

- **History** of text, links, images, files, colours and code, with the app each clip came from. Kept until you say otherwise.
- **Search and filters.** Just start typing.
- **Pins**, and the clips you paste most often.
- **Previews** with `space`: large images, full text, colour values, and links with their trackers marked and removable.
- **Shelf** for files. Drag them to the top centre of the screen, drag them out where you need them.
- **Private.** Everything stays on your Mac and the app never goes online. Passwords marked as confidential are never saved, and you can exclude any app.

## Download

Get `Clipnest.dmg` from the [latest release](https://github.com/OmarAtef10/Clipnest/releases/latest). It needs a Mac with Apple Silicon (M1 or newer) and macOS 14 or later.

macOS will say it can't check the app, because it isn't registered with Apple's paid developer program. To open it, go to System Settings > Privacy & Security, scroll down and click **Open Anyway**.

## Keys

| Key | Does |
|---|---|
| `⌥V` | Open or close (can be changed) |
| `↑` `↓` | Choose |
| `↩` or `1`–`9` | Paste |
| `space` | Preview |
| `⇥` | History, Pinned, Shelf |
| `esc` | Close the preview, the search, then the panel |

## Build

Needs macOS 14 or later on Apple Silicon and Apple's command line tools (`xcode-select --install`). Xcode is not needed.

```bash
tools/install.sh
```

This builds the app, puts it in Applications and starts it. To only build it, run `./build.sh`.

The app asks for one permission, which macOS calls "Accessibility" or "Device Control and Data Access". It is used to press `⌘V` for you, and to find the position of your text cursor for the paste animation. It never reads your text. Without it, picking a clip copies it and you press `⌘V` yourself.

macOS ties that permission to the app's signature. If you rebuild often, create a code signing certificate named `Clipboard App Local Signing` in Keychain Access. Otherwise the permission has to be given again after each build.

## Release

Push a version tag. GitHub then runs the checks, builds the app and publishes it.

```bash
git tag v0.2.0 && git push origin v0.2.0
```

## Check

```bash
swift run Checks
./build.sh && tools/demo.sh /tmp/clipnest-demo
```

The first checks the logic. The second runs the app with made-up clips, presses its keys, and saves a picture of every screen.

## Where things are

- `Sources/ClipCore`: recognising, cleaning and saving clips. No windows.
- `Sources/Clipnest`: the app.
- `Sources/Checks`: automatic checks.
- `shared`: test cases and the tracker list, meant to be used by the Windows app too.

Clips are saved in `~/Library/Application Support/Clipnest`.

## Licence

MIT, see [LICENSE](LICENSE).
