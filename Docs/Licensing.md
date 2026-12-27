# Dependencies and licensing

Mullion and its installer are distributed under the [BSD 2-Clause License](../LICENSE). Both app bundles include the full notice, conditions and disclaimer in **Contents/Resources/LICENSE.txt**. The license covers this project's work. Apple and GitHub retain their rights to their own software.

## What ships

The [package manifest](../Package.swift) defines two local executables and their test targets. It declares no external packages. The app and installer link to macOS system frameworks and the system Swift runtime. The disk image contains no copies of Apple frameworks, SDKs, fonts, development tools or third-party libraries.

The [folded M](../Sources/Mullion/BrandArtwork.swift) is drawn in project code. AppKit and SwiftUI display system symbols and installed app icons on macOS. The documentation shows the Mullion interface with sample data. The project does not distribute a collection of system icons or symbols.

## What runs on GitHub

The [release workflow](../.github/workflows/macos.yml) references the following GitHub Actions by commit. They run on GitHub's build hosts. Their source and dependencies are not incorporated into the app, installer or disk image.

| Action | Purpose | Upstream license |
| --- | --- | --- |
| actions/checkout | Check out the source | [MIT](https://github.com/actions/checkout/blob/fbc6f3992d24b796d5a048ff273f7fcc4a7b6c09/LICENSE) |
| actions/upload-artifact | Store the disk image and checksum | [MIT](https://github.com/actions/upload-artifact/blob/ea165f8d65b6e75b540449e92b4886f43607fa02/LICENSE) |
| actions/download-artifact | Retrieve the release files | [MIT](https://github.com/actions/download-artifact/blob/634f93cb2916e3fdff6788551b99b062d0335ce0/LICENSE) |

The build uses Swift, Xcode command-line tools and utilities supplied by macOS. GitHub's hosted release runner uses its installed GitHub CLI. These tools are not redistributed with Mullion.

## Rechecking a release

Run **./Scripts/swift.sh package show-dependencies** to inspect the dependency graph. After building the DMG, mount it read-only and inspect each executable with **otool -arch all -L**. Compare each bundled license with the repository license. Recheck the upstream license links when updating the workflow or adding any dependency.
