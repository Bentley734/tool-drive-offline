# iTool for Apple TV

Version 3.0.24.

Browse 1,299 documented TOOL shows on Apple TV. The catalog, concert photos, and theme artwork are bundled with the app. Use the Siri Remote to move between the catalog controls and show list. Select a show to see its recordings and setlist. Press Back to return.

## Appearance

Liquid Glass is the default on first launch. An existing theme choice takes precedence. Open **Appearance** on the catalog screen and choose **Front Row**, **Night Shift**, **Graphite**, **Laser Grid**, **Liquid Glass**, or **OLED Black**. Choose from 22 logos in the scrollable **Logo** grid. Front Row has two stage photos. Liquid Glass has nine wallpapers and a **Shuffle** option for a different concert photo on the next launch. Your Apple TV remembers these choices.

**Liquid Glass controls** also works with Front Row, Night Shift, Graphite and Laser Grid. Turning it off while using the Liquid Glass theme takes you back to your preceding standard theme. The app uses native Liquid Glass controls on tvOS 26 or later and translucent materials on earlier supported versions. Reduce Transparency uses solid surfaces.

Choose **OLED Black** for search fields or drop-down boxes independently of your theme. Turn off **Show hero** for a compact catalog that keeps the iTool heading, show counts and **Pick a show**.

## Listening

Choose an available recording to stream audio from the Tool Drive Project. Now Playing includes a track queue, seeking, an equalizer and a full-screen audio visualizer. Choose from seven visualizers, including the original **Ripple Rings** and the new **Phase Pendulums**, **Signal Wavefront** and **Eclipse Array**. Apple TV remembers the choice. Bookmark a show to find it under **Saved**. The catalog refreshes automatically after launch when a connection is available. **Library** lets you play saved recordings or refresh manually. Apple TV can reclaim cached audio when it needs storage space. Streaming and new downloads need an internet connection.

## Review a recording

Open **Tool Drive account** to sign in on Apple TV, or sign in when you select **Rate & review** on a recording. Choose a sound rating from 1 to 10 and use the Apple TV keyboard to write the review. **Publish review** saves it to your Tool Drive Project account. Open the same recording to edit it later. If your account needs a display name before its first review, the setup screen offers a QR code.

## Run the app

Open **Tool Drive Offline TV.xcodeproj** in Xcode 26 or later. Choose the **Tool Drive Offline TV** scheme and an Apple TV running tvOS 17 or later. For a physical Apple TV, pair it with Xcode, select your development team under **Signing & Capabilities**, and press **Run**. Use a unique bundle identifier if required by your team. The supplied device IPA needs signing before installation.

To use the prebuilt simulator copy, unzip **Tool.Drive.Offline.tvOS.Simulator.zip** and drag **Tool Drive Offline TV.app** into a running Apple TV simulator. Archive credits are in **Resources/NOTICE.md**.
