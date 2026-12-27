# Distributing Mullion

The [download link](https://github.com/TylerMaus/Mullion/releases/latest/download/Mullion.dmg) points to the installer attached to the latest GitHub release. It starts working after the first successful release. Share the disk image with Mac users. The automatically generated source archives are for developers.

## Local build

Run **./build.sh --dmg** in the project directory on a Mac with Xcode installed. It creates **Mullion.dmg** and **Mullion.dmg.sha256** alongside the app. Both the installer and the enclosed Mullion app contain arm64 and x86_64 executables.

The disk image contains **Install Mullion.app** and **Start Here.txt**. Installation copies the app to the current account’s Applications folder. A running copy blocks replacement, and an existing installation requires confirmation. The installer leaves profiles, preferences and macOS privacy settings alone.

Run **./Scripts/swift.sh test** after building. Verify the checksum with **shasum -a 256 -c Mullion.dmg.sha256**. See [Testing.md](Testing.md) for the manual checklist.

## GitHub Releases

The workflow in **.github/workflows/macos.yml** runs on pushes, pull requests and manual dispatches. It builds and tests on a macOS runner. Only successful pushes to the default branch or version tags starting with **v** run the release job. Those releases include the installer and checksum as direct downloads. The release job needs repository contents write access.

Default branch pushes use a tag such as **mac-build-12**. For a named version, update **CFBundleShortVersionString** and **CFBundleVersion** in **Resources/Info.plist** and push a tag such as **v1.0.1**. The installer inherits these fields during packaging. Generated disk images are ignored by Git so the source history stays small.

## Signing for other Macs

Without signing credentials the workflow produces an ad hoc build and labels it accordingly. Gatekeeper may block a downloaded copy. An ad hoc signature can also change between builds, so an older Accessibility grant may no longer match the installed executable.

For public releases, use a consistent Apple Developer ID Application identity and notarize the disk image. In the repository’s **Settings → Secrets and variables → Actions**, configure all five secrets below. Keep signing material out of the repository, build artifacts and issue reports.

| Repository secret | Value |
| --- | --- |
| MULLION_CERTIFICATE_BASE64 | Base64 representation of the Developer ID Application certificate and signing key exported as a password-protected .p12 |
| MULLION_CERTIFICATE_PASSWORD | Password used to protect the .p12 |
| MULLION_APPLE_ID | Apple account used for notarization |
| MULLION_TEAM_ID | Apple Developer team identifier |
| MULLION_APP_PASSWORD | App-specific password for notarization |

The release build imports the identity into the ephemeral macOS runner, signs both binaries and the disk image, submits the image to Apple, waits for acceptance and staples the ticket. A partial signing configuration fails the build. Pull-request builds and non-release branches do not use these secrets.

For a local signed build, set **MULLION_SIGN_IDENTITY** to the installed Developer ID Application identity and **MULLION_NOTARY_PROFILE** to a configured notarytool keychain profile before running the same build command. Setting the notary profile sends the signed disk image to Apple. Verify the downloaded release on a clean Mac before recommending it to users.
