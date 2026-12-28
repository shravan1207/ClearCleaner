# ClearCleaner (iOS — Build on GitHub Actions, Sideload from Windows)

ClearCleaner is a native SwiftUI iOS app built to free up iPhone storage quickly **without a Mac or Xcode**:

- **Large Videos**: Ranks every video in Photos from largest to smallest (exact `PHAssetResource` file size), lets you preview inline, select top storage hogs, and delete safely.
- **Direct Upload from the App**:
  - **Direct Wi-Fi Upload to Windows PC** (streams multi-GB 4K videos straight from disk to `tools/windows_receiver.py` with live progress, no cloud cap).
  - **Cloud / Share Export** (sends full-resolution videos via the iOS Share sheet to Google Drive, OneDrive, Dropbox, iCloud Drive, or Files).
- **Similar Photos**: On-device Vision (`VNGenerateImageFeaturePrintRequest`) clustering with an adjustable sensitivity slider and automatic **KEEP** selection (highest resolution / largest / newest).

---

## 1. Build the Unsigned `.ipa` (No Mac Required)

1. Push this folder to a **GitHub** repository (branch `main`).
2. Open the repo on GitHub → **Actions** → **Build Unsigned IPA** → **Run workflow** (it also runs automatically on every push to `main`).
3. Wait a couple of minutes for the `macos-latest` runner to finish using XcodeGen + `xcodebuild`.
4. Download the **ClearCleaner-unsigned-ipa** artifact and unzip it to get `ClearCleaner-unsigned.ipa`.

> Tip: Public GitHub repos get free macOS runner minutes; private repos use the macOS minute multiplier from your monthly quota.

---

## 2. Sideload onto iPhone 17 Pro from Windows

### Option A: Sideloadly (Fastest)
1. Install **iTunes** and **iCloud** from Apple's website (not the Microsoft Store versions).
2. Install **Sideloadly** on Windows.
3. On your **iPhone 17 Pro**: enable **Settings → Privacy & Security → Developer Mode** and reboot.
4. Connect the iPhone 17 Pro via USB and tap **Trust**.
5. Drag `ClearCleaner-unsigned.ipa` into Sideloadly, enter your Apple ID (a free/secondary Apple ID works), and click **Start** (complete 2FA when prompted).
6. On iPhone: **Settings → General → VPN & Device Management → [your Apple ID] → Trust**.

### Option B: SideStore (Refresh Wirelessly Without PC After Setup)
1. Perform initial SideStore pairing from Windows once, then configure the WireGuard loopback VPN on-device.
2. Import `ClearCleaner-unsigned.ipa` into SideStore so you can refresh before the 7-day free-account expiration without plugging into Windows.

*(Note: Free Apple IDs limit you to 3 active sideloaded apps and require re-signing every 7 days.)*

---

## 3. Fast Wi-Fi Upload to Your Windows PC

1. On Windows (same Wi-Fi network as your iPhone), run:
   ```powershell
   python tools/windows_receiver.py --port 8080 --out received_videos
   ```
   *(If Windows Firewall prompts, allow Python on Private networks.)*
2. Copy the printed URL (e.g., `http://192.168.1.5:8080`).
3. Open **ClearCleaner → Upload** tab, paste the URL, and tap **Test PC Receiver Connection**.
4. Go to **Large Videos** → select your largest videos → tap **Upload PC**.
5. Verify the files appear in `received_videos/`, tap **Select Uploaded → Delete** in ClearCleaner.
6. **Crucial:** Open **Photos → Utilities → Recently Deleted → Select → Delete All** to reclaim the gigabytes immediately.

---

## Project Structure

- `project.yml` — XcodeGen spec (iOS 17+, Swift 5.9, no paid entitlements).
- `.github/workflows/build-ipa.yml` — Cloud build producing `ClearCleaner-unsigned.ipa`.
- `ClearCleaner/` — SwiftUI app, PhotoKit scanner, Vision similarity clustering, streaming HTTP uploader.
- `tools/windows_receiver.py` — Zero-dependency streaming HTTP receiver for Windows.
