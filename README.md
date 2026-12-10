# <img src="asset/icon/icon_professional_cold.png" alt="" width="40" align="absmiddle"> My Notes (built with AI)

**Capture notes quickly – no Markdown knowledge needed, but fully Markdown if you want it.**

**Language:** [🇩🇪 Deutsch](README.de.md) · [🇬🇧 English](README.md)

![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white)
![Platform](https://img.shields.io/badge/Android-Target%3A%20Android%20%26%20iOS-3DDC84?logo=android&logoColor=white)
![Memos](https://img.shields.io/badge/Sync-Memos%20(self--hosted)-6c5ce7)

## 📥 Download the App

The latest Android version is available directly from GitHub Releases:

👉 **[Download the latest APK](https://github.com/homehoster/meine_notizen/releases)*
*

"My Notes" is a note app for Android and iOS. It works **standalone**: all notes are stored locally on the device and are available even without internet. If you run your own instance of **[Memos](https://usememos.com)** (usememos), the app can also **synchronize** with that server.

> ⚠️ **Minimum requirement:** Synchronization only works with **Memos 26.10.0** or later. Older Memos versions are not supported.

The main focus is **quick capture**: you create lists, tasks and headings with a tap – no Markdown knowledge required. If you like Markdown, switch to the **editor** and write everything as plain Markdown text.

> 📖 A technical description of the code is available on its own page: **[Code documentation → docs/DOKUMENTATION.en.md](docs/DOKUMENTATION.en.md)** (German only)

---

## Table of contents

1. [What can the app do?](#what-can-the-app-do)
2. [An example](#an-example)
3. [Synchronizing with Memos](#synchronizing-with-memos)
4. [Built with Flutter](#built-with-flutter)
5. [Setting up the development environment](#setting-up-the-development-environment)
6. [Running and building the app](#running-and-building-the-app)
7. [Project structure](#project-structure)
8. [Publishing a new release (workflow)](#publishing-a-new-release-workflow)
9. [Documentation](#documentation)

---

## What can the app do?

- 📝 **Create and edit notes** – a new note with one tap; changes are saved automatically.
- 👀 **View and editor** – the **view** shows the formatted note and lets you edit lists directly; the **editor** is plain Markdown with a handy toolbar.
- ✅ **Lists without Markdown** – tasks with checkboxes, bullet lists and numbered lists are added via "Add entry". Entries can be edited directly in the row, reordered via drag and drop, and nested (subtasks).
- 🔁 **Completed items tidied away** – completed tasks move into a separate, collapsible "Done" section. A main task and its subtasks are completed or reopened together.
- 🔎 **No duplicates** – if you type an entry that already exists in the note, the app suggests the existing one and can reopen it instead of creating a duplicate.
- 🖊️ **Markdown toolbar** – undo, heading 1/2, normal text, bold, italic, bullet list, numbered list, task, link, code and quote.
- 🗂️ **Overview as cards** – each note shows its heading and the first lines in the view, so you see at a glance what it is about.
- 🔎 **Search notes** – the search on the home screen filters all active notes; when adding a link, you can also search notes.
- 🔗 **Link notes** – linked Memos are shown in the note. Links can be added via search and removed again.
- 🧭 **Archive, spaces, views and tags** – archive notes, assign them to Memos spaces and create your own local filter views.
- 📌 **Organize notes** – pin notes, assign them to a space and filter by tags directly in the side menu.
- 📎 **Attachments and media** – add files, images, drawings/markups, audio recordings and your current location to a note.
- 📴 **Offline-first** – notes are stored locally; notes that are not yet synchronized are marked with a cloud symbol.
- 🔄 **Sync with Memos** – optional, with server URL and access token. See [below](#synchronizing-with-memos).
- 📱 **Home screen widget (Android)** – shows a selection of your notes directly from the same local SQLite storage as the app (no separate copy of the notes) and opens the note with one tap. Use the "+" in the widget to create a new note.
- 🌗 **Light, dark or system** – set the appearance in the settings.
- 🔐 **Token stored securely** – in the Android Keystore or the iOS Keychain, not in plain text.

---

## An example

**Without Markdown:** You tap "Add entry → Add task", type "Milk", "Bread" and "Eggs" and tick them off while shopping.

**With Markdown:** In the editor you write the same as this:

```
# Shopping

- [ ] Milk
- [ ] Bread
- [x] Eggs
```

Both ways lead to the same result – you can switch between **view** and **editor** at any time. In Memos the note is stored as ordinary Markdown text and is readable there as well.

---

## Synchronizing with Memos

The app also works without a server. If you want to sync your notes with your own Memos instance:

1. In Memos, create an **access token** under **Settings → My Account**.
2. In the app, open **Menu → Settings**.
3. Enter the **server URL** (e.g. `https://memos.example.com`) and paste the token.
4. Tap **Test & save** – the app checks the connection and starts the first synchronization.

**Good to know**

- New notes are created as **private** in Memos.
- **Spaces** use Memos spaces and are only available if the server supports the Spaces API. When a note is moved into a space, it becomes visible to that space's members; when removed, its previous visibility is restored.
- Archive, pinning and attachments are synchronized with Memos. **Views** are stored locally on the device.
- Memo links are synchronized as Memos reference relations and require an instance with relations API support.
- Memos from version **26.10.0** are supported. From this version the app uses API paths without the `v1` prefix, for example `/api/memos`.
- File, camera, microphone and location permissions are requested from the operating system when needed. Unknown file types are neither executed nor opened outside the app.
- Changes are saved locally immediately and sent to the server shortly after typing, when leaving the note, and when the app goes to the background.
- Pull down on the home screen or tap the sync symbol to start synchronization manually.
- The **Use HTTPS** switch sets the scheme in the URL field. HTTP is only intended for trusted networks (e.g. home networks) – the token is then transmitted unencrypted, and the app warns about it.
- **Delete server URL & token** removes the credentials from the device. Local notes are kept.
- If a note was changed on both the device **and** the server, the local version wins. Details: [Synchronization](docs/DOKUMENTATION.en.md#6-synchronisation) (German).

---

## Built with Flutter

The entire code is written in **[Flutter](https://flutter.dev)** (programming language **[Dart](https://dart.dev)**). A single code base produces an app for **Android and iOS**. The widget is implemented natively in **Kotlin**.

| Area                | Used                                                                                                                                              |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| Framework           | [Flutter](https://flutter.dev) / [Dart](https://dart.dev)                                                                                         |
| State management    | [provider](https://pub.dev/packages/provider)                                                                                                     |
| Local storage       | SQLite offline cache (`sqflite`) + [shared_preferences](https://pub.dev/packages/shared_preferences) for settings                                 |
| Token storage       | [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage) (Keystore / Keychain)                                                   |
| Server connection   | [http](https://pub.dev/packages/http) → [Memos API](https://usememos.com/docs/api/latest)                                                        |
| Markdown display    | [flutter_markdown](https://pub.dev/packages/flutter_markdown), links via [url_launcher](https://pub.dev/packages/url_launcher)                    |
| Home screen widget  | native Android widget (Kotlin), reads notes directly from SQLite; [home_widget](https://pub.dev/packages/home_widget) updates the widget          |
| Share log           | [share_plus](https://pub.dev/packages/share_plus)                                                                                                 |

> ℹ️ **Note on iOS:** The widget is so far only implemented for Android. The WidgetKit extension (`NoteWidget`) with App Group and the `notizapp` URL scheme entry in `Info.plist` are still missing. The Android build is currently the main target.

---

## Setting up the development environment

If you want to run or develop the code yourself, you need the following tools.

### 1. Install Git

To download the repository: [https://git-scm.com/downloads](https://git-scm.com/downloads)


### 3. Install the Flutter SDK

The official guide covers Windows, macOS and Linux:

👉 **[https://docs.flutter.dev/get-started/install](https://docs.flutter.dev/get-started/install)**

The Flutter SDK already includes Dart. The project requires a recent stable Flutter version (see `pubspec.yaml`).

Then check the installation in the terminal:

```
flutter --version
flutter doctor
```

`flutter doctor` shows what is still missing (e.g. Android licenses or Xcode).

### 3. Choose an editor / IDE

| Editor                 | Link                                                                         | Also needed                                                                                                                       |
| ---------------------- | ---------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| **Visual Studio Code** | [https://code.visualstudio.com](https://code.visualstudio.com)               | [Flutter extension](https://marketplace.visualstudio.com/items?itemName=Dart-Code.flutter) (also installs the Dart extension)    |
| **Android Studio**     | [https://developer.android.com/studio](https://developer.android.com/studio) | Plugins *Flutter* and *Dart*                                                                                                      |

Editor setup guide: [https://docs.flutter.dev/get-started/editor](https://docs.flutter.dev/get-started/editor)

### 4. For Android: set up the Android SDK

1. Install **Android Studio** ([https://developer.android.com/studio](https://developer.android.com/studio)). It includes the Android SDK.
2. In Android Studio, under *Settings → Languages & Frameworks → Android SDK → SDK Tools*, install the **Android SDK Command-line Tools**.
3. **JDK 17** (or newer) is required for the Gradle build. The JDK bundled with Android Studio is sufficient; alternatively, e.g. [Eclipse Temurin](https://adoptium.net).
4. for Windows: 
   1. Define the JAVA path in environment variables
      1. Under System variables (or User variables), click New....
         - Variable name: ```JAVA_HOME```
         - Variable value: ```C:\Program Files\Android\Android Studio\jbr (or your separate JDK path)```
      2. Find the Path variable in the same list, click Edit -> New, and add ```%JAVA_HOME%\bin```.
   2. Remove Windows Block for Android.exe and SDK
      1. **Antivirus Protection:**
      Move the Android SDK to a standard directory or add the ```Path\to\Android-SDK\``` folder as an exclusion in Windows Security (Virus & threat protection → Exclusions).
      2. **Smart App Control:** 
      If the android.exe file in the ```..\Android-SDK\cmdline-tools\latest\bin``` folder is blocked, allow it in Smart App Control.
5. Connect the Android SDK:
   ```bash
   flutter config --android-sdk Path\to\Android-SDK\
   ```
6. Accept the Android licenses:
   ```bash
   flutter doctor --android-licenses
   ```

Official guide: [https://docs.flutter.dev/platform-integration/android/setup](https://docs.flutter.dev/platform-integration/android/setup)

### 5. For iOS (Mac only)

1. Install **Xcode** from the Mac App Store: [https://developer.apple.com/xcode/](https://developer.apple.com/xcode/)
2. Install **CocoaPods**: [https://guides.cocoapods.org/using/getting-started.html](https://guides.cocoapods.org/using/getting-started.html)
3. Start Xcode once and accept the license.

Official guide: [https://docs.flutter.dev/platform-integration/ios/setup](https://docs.flutter.dev/platform-integration/ios/setup)

### 6. Provide a test device

- **Physical Android phone:** enable developer options and USB debugging, connect via USB.
- **Emulator:** create one in Android Studio via the *Device Manager* ([https://developer.android.com/studio/run/managing-avds](https://developer.android.com/studio/run/managing-avds)).
- **iOS simulator:** installed with Xcode.

---

## Running and building the app

```
# 1. Clone the repository
git clone https://github.com/<your-username>/<your-repository>.git
cd <your-repository>

# 2. Load dependencies
flutter pub get

# 3. Show available devices
flutter devices

# 4. Start the app in debug mode
flutter run
```

> 💡 In **VS Code** you can alternatively start the app with `F5` and select the target device at the bottom right.

**Release build for Android (APK):**

>💡 **Keystore-Setup**
 Before installing the app on a device for the first time, a shared keystore must be created for GitHub and all development machines. This ensures that the app is always signed with the same key. Otherwise, there is a risk that the APK cannot be installed as an update over existing release builds.
**Guide:** [Keystore Setup](docs/Keystore-Setup.en.md)

```
flutter build apk --release
```

The finished file is then located at `build/app/outputs/flutter-apk/app-release.apk`.

**Release build for iOS (Mac only):**

```
flutter build ios --release
```

> ⚠️ **Notes**
>
> - The file `android/local.properties` contains paths of your machine (SDK folder). Flutter creates it automatically; it must **not** be part of the Git repository.
> - The release build is currently signed with the debug key. For a publication (e.g. in the Play Store) you need your own signature: [https://docs.flutter.dev/deployment/android](https://docs.flutter.dev/deployment/android)

More Flutter basics: [https://docs.flutter.dev/get-started/codelab](https://docs.flutter.dev/get-started/codelab)

---

## Project structure

```
lib/
├── main.dart                 # Entry point, theme, widget links, app lifecycle
├── models/                   # Data models (note, task, Markdown parser)
├── state/                    # State management (AppState: notes, sync, widget)
├── services/                 # Server API, local storage, log
├── screens/                  # Screens (home, note, settings)
└── components/                  # Reusable building blocks (list view)

android/app/src/main/
├── kotlin/…/                 # MainActivity, widget (provider, service, action dialog)
├── res/                      # Layouts, colors, themes of the widget
└── AndroidManifest.xml
```

A description of every single file is available in the **[code documentation](docs/DOKUMENTATION.en.md)** (German).

---

## Publishing a new release (workflow)

This repository uses **GitHub Actions** (`.github/workflows/release-apk.yml`) to automatically build a release APK and publish it under **Releases** for every new version tag.

### 1. Create a new release

When all changes on `main` are tested and pushed, set a new tag (with a leading `v`) and push it to GitHub:

```
# 1. Save changes on main (if not done yet)
git add .
git commit -m "Description of the changes"
git push github main

# 2. Create and push the version tag (starts the automatic build)
git tag v0.2.2
git push github v0.2.2
```

After about 3–5 minutes the finished build appears under **Actions → Build & Release Android APK**, together with the new release including `MeineNotizen_v0.2.2.apk`.

### 2. Correct an existing tag (if a build fails)

If a fix was needed after tagging, you can move the tag to the latest commit and restart the build:

```
git tag -f v0.2.2
git push -f github v0.2.2
```

### 3. Delete a tag again (if mistyped)

```
# Delete locally
git tag -d v0.2.2

# Delete on GitHub
git push github --delete v0.2.2
```

---

## Documentation

| Page | Content |
|------|---------|
| 📖 [docs/DOKUMENTATION.en.md](docs/DOKUMENTATION.en.md) | Detailed code documentation (German): functions, data models, Markdown parser, synchronization, local storage, widget, security and dependencies |

---

*My Notes · for Memos (usememos)*
