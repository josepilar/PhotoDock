<img src="Artwork/PhotoDock.png" alt="PhotoDock camera icon" width="96" align="right">

# PhotoDock

Back up Camera Roll photos to [Immich](https://immich.app/) and browse your library on an **iPhone or iPod touch running iOS 6–10**. PhotoDock is an independent, native Objective-C app. Once installed, it talks directly to your server over Wi-Fi. Your Mac can be off.

[Download](https://github.com/josepilar/PhotoDock/releases/latest) · [Compatibility](#compatibility) · [API key permissions](#immich-api-key) · [Build and install](#build-and-install) · [First connection](#first-connection) · [Troubleshooting](#troubleshooting)

## What it does

- **Back up still photos.** Open PhotoDock on your saved Wi-Fi network to upload originals, including screenshots. It tracks successful uploads and accepts Immich's duplicate confirmations. Videos are skipped. PhotoDock never deletes photos from the phone or server.
- **Browse your library.** Pull down to refresh the grid. Tap a photo to open it, swipe between photos, pinch or double-tap to zoom, and rotate for landscape. Tap once to toggle the controls. You can view photo details, run a slideshow, or share a resized preview.
- **Browse offline.** PhotoDock caches thumbnails and selected photo details. When available, it can use a matching Camera Roll photo for a larger view. Remote originals are never downloaded. The default offline thumbnail cache limit is **100 MB**.

> [!IMPORTANT]
> **Auto Upload is on at first setup.** It covers all existing still images in the Camera Roll, including saved images and screenshots. Originals can contain location data. To browse only, turn off **Auto Upload** before tapping **Connect** and use a read-only key.

## Compatibility

PhotoDock 1.7.2 targets **iOS 6.0 through 10.3.x** on jailbroken iPhones and iPod touch devices. Check the iOS version installed on the device, even if the model is listed. The same 32-bit ARMv7 package covers this range. [iOS 11 dropped 32-bit apps](https://developer.apple.com/support/upcoming-requirements/). iOS 5 and earlier lack several of the UIKit controls PhotoDock uses.

| Device | Target iOS versions | Hardware testing |
| --- | --- | --- |
| iPhone 3GS | 6 | Untested |
| iPhone 4 | 6–7 | Tested on 6.1.3 |
| iPhone 4S | 6–9 | Untested |
| iPhone 5 | 6–10 | Untested |
| iPhone 5c, 5s | 7–10 | Untested |
| iPhone 6, 6 Plus | 8–10 | Untested |
| iPhone 6s, 6s Plus, SE (1st gen) | 9–10 | Untested |
| iPhone 7, 7 Plus | 10 | Untested |
| iPod touch (4th gen) | 6 | Untested |
| iPod touch (5th gen) | 6–9 | Untested |
| iPod touch (6th gen) | 8–10 | Untested |

The ranges follow [Apple’s hardware compatibility tables](https://developer.apple.com/library/archive/documentation/DeviceInformation/Reference/iOSDeviceCompatibility/DeviceCompatibilityMatrix/DeviceCompatibilityMatrix.html) and [iOS versions by device](https://iosref.com/ios). The original iPhone and iPhone 3G lack ARMv7. iPads are outside the target list.

**What’s been tested.** Camera Roll uploads and Immich browsing have been used on an iPhone 4 running iOS 6.1.3. The 1.7 UIKit tests on that phone exercised the grid at 320×480, 320×568, 375×667 and 414×736 points, plus viewer rotation, zoom and a simulated 256 MB memory budget. The 1.7.1 test loaded four sample photos, revisited them without repeating requests, and verified cache cleanup. Other iOS versions and hardware still need real-device checks.

- The grid uses four or five columns according to the available width. Some iOS versions may scale the app in compatibility mode.
- On devices with 256 MB of RAM, PhotoDock loads one large preview at a time, uses smaller previews and limits thumbnail requests. Uploads still send the original files.
- The 150 MB viewer cache includes up to 24 MiB of decoded images and 8 MiB of compressed previews in RAM, or 8 MiB and 2 MiB on 256 MB devices. The remaining budget is available for temporary storage. Each viewer uses a separate folder, which PhotoDock removes on exit. If the app is interrupted, it removes leftover files at the next launch.

**Testing another device?** [Open an issue](https://github.com/josepilar/PhotoDock/issues/new) with the model, iOS version, PhotoDock version and Immich version. Mention whether installation, connecting, browsing, opening a photo, rotation and a test upload worked. Use a test account and sample images. Omit serial numbers, device IDs, network names, addresses, keys and personal photos.

## Immich API key

In the Immich web app, open your profile menu → **Account Settings → API Keys**. Create a dedicated key for this phone and select only the permissions below. You can revoke it later without changing your password or affecting other clients.

| Permission | Needed for | Immich request |
| --- | --- | --- |
| `asset.read` | Connecting, listing photos, and reading photo details | `POST /api/search/metadata` |
| `asset.view` | Grid thumbnails and larger previews | `GET /api/assets/{id}/thumbnail` |
| `asset.upload` | Automatic uploads and manual **Sync** | `POST /api/assets` |

For **gallery only**, grant `asset.read` and `asset.view`. For **gallery and backup**, grant all three. PhotoDock does not need original download, edit, delete, or administrator permissions.

See [Immich account settings](https://docs.immich.app/features/user-settings/) and the [Immich v4.0.1 API schema](https://github.com/immich-app/immich/blob/v4.0.1/open-api/immich-openapi-specs.json) used to check these permissions. Other server versions may behave differently.

## Build and install

These instructions assume a **jailbroken device with Cydia** and a compatible iOS version from the table above. Choose a [release download](https://github.com/josepilar/PhotoDock/releases/latest) or build from source.

| File | Installation |
| --- | --- |
| [PhotoDock-Cydia.zip](https://github.com/josepilar/PhotoDock/releases/latest/download/PhotoDock-Cydia.zip) | Recommended for a Mac with Python 3. Extract it, open Terminal in the extracted folder, and follow [Install with Cydia](#install-with-cydia). No SDK or compiler needed. |
| [PhotoDock.deb](https://github.com/josepilar/PhotoDock/releases/latest/download/PhotoDock.deb) | Use a Debian package installer on your jailbroken device. |
| [PhotoDock.ipa](https://github.com/josepilar/PhotoDock/releases/latest/download/PhotoDock.ipa) | Requires an installer that supports ad hoc signatures. Apple’s standard USB installer will reject this file. |

### Optional build from source

You'll need Xcode Command Line Tools, Homebrew, Python 3.10 or newer, and your own copy of `iPhoneOS6.1.sdk` from Xcode 4.6.x. Set `IOS_SDK` to the absolute path of your SDK directory. Run these commands in the same terminal.

```sh
git clone https://github.com/josepilar/PhotoDock.git
cd PhotoDock
brew install make ldid webp
export IOS_SDK="/absolute/path/to/iPhoneOS6.1.sdk"
tools/setup.sh
tools/build.sh
tests/run.sh
python3 tests/verify.py
```

Setup fetches the linker and WebP sources into `.build/`. The tests use generated data and a loopback server, so you can run them without a phone, an Immich account, or a key. The verifier checks the ARMv7 executable against the SDK, compares the package contents, and validates the icons and Cydia index.

### Install with Cydia

Connect the Mac and phone to the same trusted private network. Start the temporary package source on the Mac.

```sh
python3 tools/serve.py --port 8087
```

1. In Cydia, open **Sources → Edit → Add** and enter the address printed by the Mac.
2. Open the new source, choose **PhotoDock**, and install it.
3. Remove the temporary source from Cydia and press **Control-C** on the Mac. The server also stops automatically after 30 minutes.

The temporary source uses plain HTTP and an unsigned package index. Only use it on a trusted LAN. It serves the package and index from `dist/cydia/`. If your Mac uses a different interface from `en0`, pass `--ip` followed by the Mac's private network address.

### Maintainer builds

Use [Build PhotoDock → Run workflow](https://github.com/josepilar/PhotoDock/actions/workflows/release.yml) on `main` to build all three downloads without publishing a release. The **PhotoDock** artifact is available for 14 days.

Builds use `macos-latest` by default. If the queue is slow, start a new manual run with **Use an Intel Mac** checked. Each run uses one Mac and produces the same ARMv7 app format.

Pushing a tag matching the app version, such as `v1.7.2`, creates a public GitHub Release using the default runner. If a release already exists for that tag, the workflow leaves it and its downloads unchanged. Bump the short version and build number in `App/Info.plist` before tagging a new version.

The workflow runs only the package verifier. Run `tests/run.sh` locally for the full offline suite. The runner checks out the pinned SDK revision from the repository named by the `IOS_SDK_REPOSITORY` Actions secret (`owner/repository`). It needs read access to that source. The SDK stays outside the release files. No Immich account, device credentials or signing certificates are needed.

## First connection

1. Join the Wi-Fi network where you want PhotoDock to work. Open the app and enter the server address **first**, for example `https://photos.example.com`. A custom port and an optional trailing `/api` are supported. Use the final address because PhotoDock refuses redirects.
2. Enter the dedicated key. Editing the address clears the key field to prevent sending it to a different server.
3. Choose **Auto Upload**, then tap **Connect**. Allow access to Photos if you want backups. To change access later, open **Settings → Privacy → Photos** in iOS.
4. Keep PhotoDock open for the initial backup. Check **Settings → Backup History** for pending and failed uploads. Confirm the photos appear in Immich before removing any originals yourself.

<details>
<summary>Optional USB key entry from a paired Mac</summary>

On the initial connection screen, enter the server address and leave the key field empty. Connect exactly one paired, supported iPhone or iPod touch over USB, then run the following on the Mac.

```sh
brew install libimobiledevice
python3 tools/pair.py
```

Check the model identifier and iOS version printed by the helper, then enter the key at the hidden prompt. The helper uses a temporary file in the phone's shared media directory. Keep the setup screen open until the helper confirms removal, then check the address and tap **Connect**. Use manual entry if you prefer to avoid the temporary file.

</details>

## Everyday use

- **Backup** runs when you open or return to PhotoDock on the saved Wi-Fi network. iOS can suspend the app in the background. Reopen it to resume, or tap **Sync** to start a manual scan even when Auto Upload is off. Pulling down refreshes the gallery.
- **Full-screen previews** have a separate **150 MB** temporary cache. Recent photos stay in RAM. As you swipe further, older compressed Immich previews move to temporary files and can reopen without another download. Returning to the grid clears this cache and keeps your offline thumbnails. A memory warning can clear previews sooner, and the app skips writes when storage is low.
- **Storage** lets you set the offline thumbnail **Cache Limit** from Off to 500 MB in 5 MB steps. **Clear Cache** removes offline thumbnails and photo details while preserving photos and backup history. The limit applies to the cache, excluding temporary uploads and history.
- **Server** lets you change the address or key. Saving a replacement starts a separate backup history with Auto Upload off. To change the saved Wi-Fi network, disconnect and reconnect on the new network. Check the Auto Upload switch again before connecting.

## Privacy and security

Use a trusted, isolated network for this legacy device. Prefer HTTPS with a certificate and TLS configuration the phone supports. **HTTP exposes the API key, photos, and metadata to anyone able to observe the traffic.** Matching a Wi-Fi name alone cannot authenticate the network.

PhotoDock stores the key in the iOS Keychain when available. If Keychain storage fails, it uses a file with iOS data protection and owner-only permissions. A jailbroken device can expose local data to other software. **Settings → Server → Disconnect** removes the saved key and offline cache. The server address and local backup records can remain on the phone. Revoke the key in Immich if you lose the phone or retire it.

Keep API keys, real server addresses, device identifiers, photos, and unredacted logs out of commits and issue reports.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Connection fails or a redirect is refused | Use the final URL, check the port and saved Wi-Fi, and verify the phone trusts the HTTPS certificate. |
| HTTP 401 or 403 | Check that the key is active and has the permissions for the failing request. A successful connection only tests the photo listing. |
| Grid loads but images stay blank | Check `asset.view`. Newly uploaded images may need time for Immich to generate thumbnails. Pull down to refresh. |
| Uploads are pending | Check Photos access, the saved Wi-Fi, and `asset.upload`. Leave PhotoDock open and tap **Sync**. |

## License

PhotoDock is available under the [MIT License](LICENSE). This project is independent of Immich.

The build uses [cctools-port](https://github.com/tpoechtrager/cctools-port) for linking and [libwebp](https://developers.google.com/speed/webp) for image decoding. The app bundles libwebp's license and patent notices. Apple SDKs and third-party toolchains are excluded from this repository.
