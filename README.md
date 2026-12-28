# iPhone Cleaner Pro (iOS — Build on GitHub Actions, Sideload from Windows)

**iPhone Cleaner Pro** is a native SwiftUI iOS app built to free up iPhone storage quickly **without a Mac or Xcode**:

- **Large Videos**: Ranks every video in Photos from largest to smallest (exact `PHAssetResource` file size), lets you preview inline, select top storage hogs, and delete safely.
- **Direct Upload from the App**:
  - **Direct Wi-Fi Upload to Windows PC** (streams multi-GB 4K videos straight from disk to `tools/windows_receiver.py` with live progress, no cloud cap).
  - **Cloud / Share Export** (sends full-resolution videos via the iOS Share sheet to Google Drive, OneDrive, Dropbox, iCloud Drive, or Files).
- **Similar Photos**: On-device Vision (`VNGenerateImageFeaturePrintRequest`) clustering with an adjustable sensitivity slider and automatic **KEEP** selection (highest resolution / largest / newest).

---

## Supported iPhone Models & iOS Versions

Minimum requirement: **iOS 15.0 or later** (`arm64`, all 64-bit iPhones from 2015 onward).

| iOS Version | Supported iPhone Models |
| --- | --- |
| **iOS 26** | iPhone 17, 17 Pro, 17 Pro Max, 17e, iPhone Air; iPhone 16 / 16 Plus / 16 Pro / 16 Pro Max / 16e; iPhone 15 / 14 / 13 / 12 / 11 lineups; iPhone SE (2nd & 3rd gen) |
| **iOS 18** | All iOS 26 models above + iPhone XS, XS Max, XR |
| **iOS 17** | iPhone 15 / 14 / 13 / 12 / 11 lineups; iPhone XS, XS Max, XR; iPhone SE (2nd gen & later) |
| **iOS 16** | iPhone 14 / 13 / 12 / 11 lineups; iPhone XS, XS Max, XR, X, 8, 8 Plus; iPhone SE (2nd & 3rd gen) |
| **iOS 15** | iPhone 13 / 12 / 11 lineups; iPhone XS, XS Max, XR, X, 8, 8 Plus, 7, 7 Plus, 6s, 6s Plus; iPhone SE (1st & 2nd gen) |

*(Note: iPhones stuck on iOS 12–14 such as iPhone 6 / 6 Plus / 5s are not supported because SwiftUI async/await and modern `PHPhotoLibrary` APIs require iOS 15.0+.)*

---

## 1. Build the Unsigned `.ipa` (No Mac Required)

1. Push this repo to GitHub (`main` branch).
2. Open **Actions → Build Unsigned IPA** (runs on `macos-15-intel` to avoid arm64 runner queue timeouts).
3. Download the **iPhoneCleanerPro-unsigned-ipa** artifact and unzip it to get `iPhoneCleanerPro-unsigned.ipa`.

---

## 2. Sideload onto Any Supported iPhone from Windows

### Option A: Sideloadly (Fastest)
1. Install **iTunes** and **iCloud** from Apple's website (not the Microsoft Store versions).
2. Install **Sideloadly** on Windows.
3. On **iOS 16+**: enable **Settings → Privacy & Security → Developer Mode** and reboot. *(Not required on iOS 15.)*
4. Connect your iPhone via USB and tap **Trust**.
5. Drag `iPhoneCleanerPro-unsigned.ipa` into Sideloadly, enter your Apple ID (free account works), and click **Start** (complete 2FA if prompted).
6. On iPhone: **Settings → General → VPN & Device Management → [your Apple ID] → Trust**.

*(Free Apple IDs limit you to 3 active sideloaded apps and require re-signing every 7 days; Sideloadly can auto-refresh over Wi-Fi, or use SideStore for PC-free refreshes.)*

---

## 3. YouTube Multi-Account Upload (Zero Setup, Unlimited Accounts)

Because Google doesn't provide an iOS Share Extension for YouTube / YouTube Studio, **iPhone Cleaner Pro** uses a fast zero-setup workflow that works with **unlimited YouTube accounts** and **no Google Cloud or daily API limit**:

1. In **Large Videos**, select your largest videos (or tap **Select Top 10**).
2. Tap the red **YouTube** button — the app adds them to a Photos album called **`Upload to YouTube`** (takes < 1 second, **zero extra storage**).
3. Tap **Open YouTube** (or the red YouTube icon in the top-right bar anytime) to jump directly into the YouTube app.
4. Inside YouTube, switch to **any** account → tap **`+` → Upload a video → Albums → `Upload to YouTube`**.
5. After uploading finishes, return to **iPhone Cleaner Pro** → tap **`Select YT` → `Delete`**, then empty **Photos → Utilities → Recently Deleted**.

*(You can also jump directly to **YouTube Studio** from the **Upload** tab to edit titles/thumbnails/visibility or clear the album list without deleting originals.)*

---

## 4. Fast Wi-Fi Upload to Your Windows PC

1. On Windows (same Wi-Fi network as your iPhone), run:
   ```powershell
   python tools/windows_receiver.py --port 8080 --out received_videos
   ```
   *(Allow Python through Windows Firewall on Private networks if prompted.)*
2. Copy the printed URL (e.g. `http://192.168.1.5:8080`).
3. Open **iPhone Cleaner Pro → Upload** tab, paste the URL, and tap **Test PC Receiver Connection**.
4. Go to **Large Videos** → select your largest videos → tap **Upload PC**.
5. Verify the files arrived in `received_videos/`, then tap **Select Uploaded → Delete** in the app.
6. **Crucial:** Open **Photos → Utilities → Recently Deleted → Select → Delete All** to reclaim the gigabytes immediately.

---

## Project Structure

- `project.yml` — XcodeGen spec (iOS 15.0+, Swift 5.9, `iPhoneCleanerPro`, no paid entitlements).
- `.github/workflows/build-ipa.yml` — Cloud build (`macos-15-intel`) producing `iPhoneCleanerPro-unsigned.ipa`.
- `ClearCleaner/` — SwiftUI app, PhotoKit scanner, Vision similarity clustering, streaming HTTP uploader.
- `tools/windows_receiver.py` — Zero-dependency streaming HTTP receiver for Windows.
