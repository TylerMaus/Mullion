# Checking Mullion on macOS

Run **./Scripts/swift.sh test** for the automated tests. They use stand-in apps and windows and never ask running apps to move or quit. To regenerate interface previews, run **MULLION_RENDER=1 ./Scripts/swift.sh test** from a logged-in macOS session. The images are written under *.build* and use sample data.

Run **./build.sh --dmg** before testing to include all installer tests. The tests copy the signed bundle into a temporary project subfolder. They exercise initial installation, existing copies, damaged payloads, unrelated files, symbolic links and update confirmation.

## Manual release checks

Use a separate macOS test account, a few disposable windows and saved work. Pause other tiling utilities if their shortcuts or edge gestures overlap. Use the signed *Mullion.app* built with **./build.sh** for permission checks.

| Check | Expected result |
| --- | --- |
| Install from the disk image | Open **Mullion.dmg → Install Mullion → Install for Me**. Open the installed copy, eject the image, and confirm the app is in the current user's Applications folder. |
| Menu bar | Close the window. Check that the M remains visible and **Show Mullion** reopens the window. Check the four quick actions and the **More Positions**, **Arrange All** and **Profiles** submenus. |
| Optional login | Enable **Open at login** in a test account and sign in again. Check that the M appears. Turn off the setting after testing. |
| First launch in a fresh account | System Settings → Privacy & Security → Accessibility lists Mullion. Users can decline, continue using Clean up, and return to the permission screen later. |
| Enable Accessibility in System Settings | Mullion shows **Access granted** and the window picker populates. Subsequent launches do not prompt again. |
| Open two windows in one app | Search the picker by document name. Click a tile and verify only the selected document moves. Use a key with the other document in front and verify the focused window moves. |
| Try halves, quarters, thirds and two thirds | The app respects the menu bar and Dock. Check the gaps at 0 and 8 points. Try a window with a large minimum width and check that its title bar remains reachable. |
| Restore | After two different snaps, press Control + Option + Delete twice. Each press should undo one snap. |
| Drag an ordinary title bar | Enable edge snapping. Check each edge and corner, hold Option to bypass, and check that dragging selected text or a resize handle does not snap a window. |
| Arrange multiple windows | Try grid, columns and rows. Verify each display tiles independently, then choose **Undo arrangement** in the menu bar. |
| Save a subset of windows | Apply a named profile after moving its windows. Omitted apps should be unchanged. Rename, replace, relaunch, and check that the saved layout and its assigned shortcut persist. |
| Disconnect a display | Reapply a multi-display profile. Windows should remain reachable. Reconnect it and check display transfer in both directions. |
| Minimized and full-screen windows | They should stay out of the picker and group operations. Check the current Space with other desktops open. |
| Shortcut recorder | Try a duplicate and verify the original binding remains. Change a shortcut, clear it, and restore its default. Close the organizer and reopen it with the configured shortcut. |
| Hide and show | Hide one test app manually, then use **Hide others**. **Show hidden** should bring back only apps hidden by Mullion. |
| Quit confirmation | Choose a disposable app and cancel. Verify that it stays running. Repeat, confirm and check that ordinary save prompts are respected. Finder and Mullion should never receive quit requests. |
| Revoke Accessibility | After access changes, window commands should show setup instructions and edge snapping should stop. |

## Before sharing a binary

Inspect the final bundle with **codesign --verify --strict --verbose=2 Mullion.app**. Confirm that **Contents/Resources/LICENSE.txt** matches the project's **LICENSE**. A valid local ad hoc signature does not establish a developer's identity. Use Developer ID signing and Apple's notarization process for a downloadable release. Test the actual distributed artifact on a clean Mac.
