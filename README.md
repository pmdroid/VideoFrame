# Video Frame

A native SwiftUI app for Apple TV running tvOS 17 or later. Stream a shared folder from a Mac, choose a synced Photos album or play locally uploaded videos. Photos and uploads work without a Mac running. Local uploads need no internet connection or cloud account.

## Update an existing installation

Wait for every upload to finish. Keep the same signing team and exact bundle identifier as the installed app. Run the updated target over the existing installation. Do not delete the app, change its identifier or use Clear TV copies. The app reads the same cache folder in place. tvOS may still reclaim cached files, so keep the originals.

The saved mat width and shuffle preference persist. Earlier versions kept shuffle only in memory. Hairline and Ivory become Narrow, Walnut and Deco become Medium, Gilt becomes Wide, and None stays None. Playback is always silent, even if the old version had sound enabled.

## First installation from Xcode

To keep signing details out of Git, set `DEVELOPMENT_TEAM` and `PRODUCT_BUNDLE_IDENTIFIER` in an ignored `Local.xcconfig` beside `Signing.xcconfig`. If you use this file, leave those values unset in the target settings.

1. Open **VideoFrame.xcodeproj** on a Mac with Xcode and tvOS platform support. The generated project is included. Xcode downloads [AMSMB2 4.0.3](https://github.com/amosavian/AMSMB2/tree/4.0.3) and its libsmb2 dependency on first build. Keep the dynamic framework embedded.
2. Add your Apple Account under **Xcode → Settings → Accounts**. Select the blue project, then **Targets → VideoFrame → Signing & Capabilities**. Choose your development team, keep automatic signing enabled and change the bundle identifier to a unique value such as `com.yourname.VideoFrame`. Xcode needs an account eligible to sign for this TV and may need internet access for provisioning.
3. Put the Mac and TV on the same network with IPv6 enabled for pairing. Leave the TV at **Settings → Remotes and Devices → Remote App and Devices**. In Xcode choose **Manage Devices** from the run destination menu (older versions use **Window → Devices and Simulators**). Select the discovered TV, pair and enter the PIN shown on the TV. Accept any trust or Developer Mode prompts. See [Apple’s pairing instructions](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub).
4. Choose the **VideoFrame** scheme and your Apple TV as the destination. Press **Command-R**. Xcode signs, installs and launches the development build. Once installed, stop debugging and launch VideoFrame from the TV Home Screen. If the development profile expires, sign and run again.

## Stream a Mac folder

1. On the Mac, open **System Settings → General → Sharing → File Sharing**. Share just the video folder. Give a named account read-only access, check SMB access under Options and turn on File Sharing. Keep the Mac awake on the same trusted LAN.
2. In Video Frame, press **Select → Browse Network Folder**. Allow local network access. Choose the Mac or enter its local hostname or IP address. To open a share directly, enter `smb://MacBook.local/Movies`.
3. Enter the Mac account name and password on TV and choose **Connect**. Leave both blank only for a share allowing guest access. Verify the address before entering credentials. The app remembers the last successful address. Login credentials stay in memory for the session.
4. Open a share, navigate to a folder and choose **Play This Folder**. Only MP4, MOV and M4V files directly inside it are listed for playback. Reopen the folder to refresh the list. The app streams file ranges without adding files to TV Uploads.
5. Choose **Select → TV Uploads** to return. On a fresh launch, the app uses the previously saved Photos album or TV uploads. Reconnect to resume network playback.

## Play an iCloud Photos album

1. In Photos on your iPhone or Mac, add videos to a named album. Use the same Apple Account as the default Apple TV profile. [Enable iCloud Photos on Apple TV](https://support.apple.com/en-ca/guide/tv/atvbcd83d31b/27/tvos/27) and let it sync.
2. In Video Frame, press **Select → Choose Photos Album**. If uploads are open, finish transfers and close uploads first. Allow Photos access when prompted. The system permission can cover more than the chosen album. The app only reads Photos and never edits or deletes media.
3. Select an album containing videos, then **Watch**. The app saves the album identifier, skips stills and refreshes when the library changes. Cloud-only videos need internet access and can take time to start.
4. Press **Select → TV Uploads** to switch back. The two sources stay separate. If an album disappears or access is denied, choose another album, check Photos permissions in Settings or switch back to TV uploads.

## Apple TV Settings

Go to **Settings → Apps → Video Frame** to set **Mat Width** (None, Narrow, Medium or Wide), **Mat Color** (Eggshell, White, Sand, Sage, Slate or Charcoal) and **Shuffle**. Defaults are Medium, Eggshell and shuffle off. Return to Video Frame to see the changes. The same preferences apply to all sources.

## Local uploads

1. In TV Uploads, press **Select** for controls if needed, then **Open uploads**.
2. On a phone or computer on the same trusted IPv4 subnet, scan the TV’s QR code or type the complete displayed address into a browser, including `http://` and the port. Enter the eight digits shown on the TV. Allow local network access if prompted. Guest Wi-Fi, client isolation and VPNs can block the connection. After a network change close and reopen uploads for a fresh address and code.
3. Select one or more MP4, MOV or M4V files. H.264 MP4 with AAC audio is a good starting point. The browser sends them sequentially. Wait for **Added** for each file. A failed transfer stops the batch. Reselect only the files still needed. Keep the app in front. Closing uploads, choosing **Watch** or leaving the app interrupts pending transfers.
4. Choose **Watch** for the framed loop. Video fills the opening proportionally, cropping the edges when the aspect ratios differ. **Select** opens the playback and source controls. **Play/Pause** toggles playback while watching. Shuffle chooses a random different clip when possible. Clips crossfade for up to 0.8 seconds, including when looping or choosing Next. Short clips use a shorter fade. Surviving clips start automatically next launch.
5. Close uploads to reveal **Clear TV copies**. Confirm to remove every cached clip in this app. Your source files stay untouched.

The app builds an in-memory video track without audio, leaving uploaded files intact. On tvOS 27 or newer it also [disconnects the player from system audio](https://developer.apple.com/documentation/avfoundation/avplayer/setdisconnectedfromsystemaudio%28_%3Acompletionhandler%3A%29) before playback. On earlier releases it uses the mixable ambient category without explicitly activating a session.

## Limits

- Use only on a trusted LAN. HTTP carries the code and videos unencrypted. Anyone who can observe the traffic can read them. Never forward the port. The receiver binds to a local IPv4 address, checks the subnet and locks after five incorrect codes. Close and reopen to reset it. There is no video download endpoint.
- Keep originals elsewhere. [tvOS can reclaim cached files](https://developer.apple.com/library/archive/documentation/General/Conceptual/AppleTV_PG/). Re-upload missing clips. This app caps each file at 2 GiB and the library at 8 GiB, checks for a further 256 MiB free and streams one upload at a time. Available space can change during a transfer.
- AVFoundation checks for playable video tracks before adding a clip. Hardware, codec and damaged media can still cause playback failure. Failed items are skipped for the session. This is a foreground player, not a system screen saver.

## Verify locally

From this directory, build without signing or installing.

```sh
xcodebuild -project VideoFrame.xcodeproj -scheme VideoFrame -destination generic/platform=tvOS CODE_SIGNING_ALLOWED=NO build
```

With Swift and ffmpeg already installed, run `bash Tests/run.sh` on macOS. It uses a temporary folder and loopback only. It checks that an audio-bearing clip produces a video-only composition, plus playlist logic, storage limits, page delivery, PIN rejection and lockout, invalid media, interrupted writes and two byte-identical uploads. The temporary test files remain under the system temporary directory.

For hardware checks follow [the scenarios](Tests/VideoFrame.feature). The Mac tests do not exercise Siri Remote focus, the physical network interface or TV rendering.
