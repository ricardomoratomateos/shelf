# Shelf

A menu bar app for macOS that keeps things at the edge of the screen while they are on their way somewhere else. Working name. Written in [Blood](https://github.com/anomalyco/blood), with a thin Objective-C shim.

## Use it

Drag something towards the middle of the right edge of the screen. A drop zone appears there: drop it, and it waits as a card.

- **Files and folders**, one or many. Many dropped together are one card with a count, and leave together. A card refers to the original file: Shelf never moves, changes or deletes it.
- **Pictures** dragged from a browser are written to a temporary file.
- **Links** show their title and host. **Text** shows its first lines.

Drag a card into any app, as many times as you want. Double-click opens a file or a link (several files are shown in Finder). The cross removes a card, and **Clear the shelf** in the menu removes all of them. Cards that do not fit are never dropped: scroll the pile, or click the pill below it.

The shelf is empty again after you quit. It has no network code, so a link keeps only the title that the drag carried. It asks for no permission.

## Build it

You need an Apple Silicon Mac with macOS 15.2 or newer, the Xcode Command Line Tools and Blood 0.0.23.

```sh
./packaging/build_app.sh
open dist/Shelf.app
```

## How it is built

- `domain/`: which of the forms that a drag carries is kept.
- `application/`: receiving a drop.
- `infrastructure/`: the bridge to macOS.
- `native/`: AppKit; `native/shelf_mac.h` is the contract.
- `packaging/`: the app bundle and its icon.

```sh
blood check && blood lint && blood test
```

## License

[MIT](LICENSE)
