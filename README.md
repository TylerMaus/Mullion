<img src="Docs/Icon.png" width="80" alt="Mullion folded M">

# Mullion

A native macOS window organizer by [TylerMaus](https://github.com/TylerMaus). Snap a window into place, arrange all visible windows, or save a layout for the next time you work on a project. Mullion also lets you hide distractions or ask selected apps to quit.

**[Download Mullion.dmg](https://github.com/TylerMaus/Mullion/releases/latest/download/Mullion.dmg)** · [All releases](https://github.com/TylerMaus/Mullion/releases)

For macOS 14 or later on Apple silicon and Intel. The download becomes available after the first successful GitHub release. Check the release notes for Apple notarization status. macOS may block builds with only a local signature.

## Install in a few clicks

1. Open **Mullion.dmg** from Downloads. Double-click **Install Mullion** in the window that opens.
2. Choose **Install for Me**. Mullion goes into the Applications folder in your home folder. If you’re updating, quit the running copy first, then choose **Update**.
3. Click **Open Mullion** and eject the installer disk image in Finder.
4. Open **System Settings → Privacy & Security → Accessibility** and turn on **Mullion**. macOS may ask you to authenticate. Check that Mullion shows **Access granted**.

Click the **M in the menu bar** at the top of the screen. Choose **Left Half**, **Right Half**, **Maximize** or **Restore** to move the front window. **More Positions** includes quarters, thirds and display controls. You can also arrange all windows, apply profiles and hide other apps from this menu.

Closing the organizer leaves the M available. Press **Control + Option + M** to reopen the window. To start Mullion automatically, turn on **Settings → Open at login**. Choose **Quit Mullion** from the M menu to stop it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Mullion-dark.png">
  <img src="Docs/Mullion.png" alt="Mullion showing snap targets, keyboard shortcuts, a window picker, and controls for spacing and edge snapping">
</picture>

## If window access still says “Setup required”

Mullion checks macOS for permission every two seconds. If the switch is on but the app still cannot move windows, first quit Mullion and reopen the installed copy in **Home → Applications**. You can also restart your Mac and reopen Mullion. The sidebar will show **Access granted** once macOS confirms permission. Choose **Already enabled?** for help inside the app.

After switching between locally signed builds, macOS can display an enabled switch for an older build. If you want to renew access, use **Setup required → Reveal Mullion in Finder** to locate the running copy. In Accessibility, select only the old Mullion entry and use the minus button to remove it. Drag the installed copy from Finder into the list and turn on its switch. No other app permissions need to change.

<details>
  <summary>View the window access instructions</summary>
  <img src="Docs/AccessHelp.png" width="455" alt="Mullion’s Already enabled help with restart and permission guidance">
</details>

## Organize a desktop

- **Snap windows** lets you search by app or window title. Pick a window and click a tile. Shortcuts and menu bar actions use the focused window. Restore steps back through up to ten positions for a live window.
- **Arrange all** tiles visible windows separately on each display in a grid, columns or rows. **Undo arrangement** reverses the last group of moves during the current session.
- **Snap at screen edges** is optional. Drag a title bar to the left, right or bottom for a half, to a corner for a quarter or to the top to maximize. Release when the preview looks right. Hold Option to bypass. If macOS also snaps windows, review its tiling settings under **Desktop & Dock → Windows**.
- **Profiles** saves the positions of the windows you select. Name a layout for a person or task, then expand it to review the windows and assign a shortcut. The options menu lets you rename, replace or delete a layout. Each macOS account has its own profiles and settings.
- **Clean up** lets you keep one app visible, hide selected apps or show apps previously hidden by Mullion. Quitting requires confirmation and sends a normal quit request. Apps can ask you to save or cancel. Mullion excludes itself and background agents, and keeps Finder out of quit requests.

Profiles apply to open windows on the current desktop. They match the same live window first, then an exact title in the same app, then another available window from that app. A different document may be matched after a restart. Profiles scale to the available displays. They do not launch apps, reopen files or restore browser tabs. Hidden, minimized and native full-screen windows are excluded. Some apps enforce minimum sizes, fixed positions or resize increments.

## Default shortcuts

Hold **Control + Option** (⌃⌥) plus the keys below. In **Shortcuts**, click any binding to record another combination. Use Escape to cancel or Delete to clear. Mullion flags collisions with other bindings or keys macOS refuses to register. VoiceOver also uses Control + Option, so choose another modifier combination if needed.

| Keys | Action |
| --- | --- |
| ← → ↑ ↓ | Left, right, top and bottom halves |
| U I J K | Top left, top right, bottom left and bottom right quarters |
| D F G | Left, center and right thirds |
| E T | Left and right two thirds |
| Return / C / Delete | Maximize / center / restore |
| Command + ← or → | Previous or next display |
| A | Arrange all in a grid |
| H | Hide other apps |
| M | Show Mullion |

Profile shortcuts and undo arrangement start unassigned.

## Privacy

Mullion uses macOS Accessibility to read window titles and positions and to move and resize windows. It checks on-screen window metadata without capturing pixels. It requests neither Screen Recording nor Full Disk Access. Global shortcuts use registered hotkeys. Optional drag snapping observes mouse presses and releases. Mullion has no analytics or network service.

Saved profiles include app identifiers, window titles, display metadata and positions in plain JSON at **~/Library/Application Support/Mullion/profiles.json**. Window titles can reveal private document names. Keep this file private. Settings and shortcuts use macOS preferences. **Settings → Show in Finder** locates the profile file.

## Development and distribution

Building from source requires the macOS SDK and Xcode with Swift 5.10 or later. The project has no third-party package dependencies. To build the local app, then the universal disk image, run these commands from the project folder.

~~~sh
./build.sh
./build.sh --dmg
./Scripts/swift.sh test
MULLION_RENDER=1 ./Scripts/swift.sh test --filter OrganizerTests.testRenderOrganizer
~~~

Tests use simulated windows and apps. The optional rendering check writes sample views to the local *.build* folder. See [manual checks](Docs/Testing.md) for live Accessibility and multi-display verification.

The [GitHub workflow](.github/workflows/macos.yml) builds the DMG and runs tests. Successful pushes to the default branch and version tags publish a direct download under Releases. See [release configuration](Docs/Releasing.md) for signing, notarization and the update process.

## License

Copyright © 2026 [TylerMaus](https://github.com/TylerMaus/Mullion). Released under the [BSD 2-Clause License](LICENSE). You may modify, redistribute and use Mullion commercially. Keep the copyright notice, license conditions and disclaimer when redistributing source, and reproduce them in the documentation or other materials supplied with binaries. The build includes the license in the app's Resources directory.

Mullion uses Apple system frameworks and system-provided symbols at runtime. The folded M icon is drawn by the project itself. No third-party libraries, fonts or icon packs are bundled. See the [dependency and licensing notes](Docs/Licensing.md) for the installer and release tools.
