# Code Documentation – My Notes

This page describes **how the app is structured and what it does in detail**. An introduction for users and the setup of the development environment can be found in the **[README](../README.en.md)**.

> ℹ️ Labels in quotation marks, such as „Meine Notizen öffnen“, are the German texts shown in the app. The app is available in several languages; the labels are quoted here as they appear in the German version.

## Table of Contents

1. [Overview and Architecture](#1-overview-and-architecture)
2. [Project Structure](#2-project-structure)
3. [Data Models](#3-data-models)
4. [Markdown Parser for Lists](#4-markdown-parser-for-lists)
5. [State Management (AppState)](#5-state-management-appstate)
6. [Synchronization](#6-synchronization)
7. [Local Storage](#7-local-storage)
8. [Memos API](#8-memos-api)
9. [Screens](#9-screens)
10. [Home Screen Widget (Android)](#10-home-screen-widget-android)
11. [Settings, Security and Privacy](#11-settings-security-and-privacy)
12. [Logging](#12-logging)
13. [Android Configuration](#13-android-configuration)
14. [iOS Status](#14-ios-status)
15. [Dependencies](#15-dependencies)
16. [Known Limitations](#16-known-limitations)

---

## 1. Overview and Architecture

„Meine Notizen“ (“My Notes”) is an **offline-first app**: the source of truth for the user is always the local storage. The connection to a Memos server is optional and runs in the background.

```
┌──────────────────────── Flutter (Dart) ────────────────────────┐
│                                                                │
│  Screens ──► AppState (Provider) ──► LocalStore  (SQLite)      │
│  (UI)            │                                             │
│                  ├──► MemosApi ──► Memos server (REST, Bearer) │
│                  ├──► HomeWidget ─────────────┐                │
│                  └──► LogService (log file)   │                │
└───────────────────────────────────────────────┼────────────────┘
                                                ▼
                       ┌──────────── Android (Kotlin) ───────────┐
                       │ NoteWidgetProvider ► NoteWidgetService  │
                       │ MainActivity (widget links via channel) │
                       └─────────────────────────────────────────┘
```

Basic principles:

- **One source of truth:** `AppState` holds the list of notes; the screens read it via `provider`.
- **Markdown as the format:** A note is a single Markdown text (`content`). The list view is only a convenient editing interface on top of it – what is stored is always Markdown.
- **Local first:** Every change is saved locally first and only then sent to the server (with a delay).

---

## 2. Project Structure

### Dart (`lib/`)

| File | Purpose |
|------|---------|
| `main.dart` | Entry point. Initializes `AppState` and the widget, builds `MaterialApp` (light/dark/system, teal colour scheme), processes widget links (`openWidgetUri`) and forwards app lifecycle events to `AppState`. |
| `models/note.dart` | Data model `Note` including title detection and JSON/server conversion. |
| `models/task_doc.dart` | Markdown parser/serializer for lists (`Task`, `TaskSeg`, `TextSeg`), helper functions for tasks and the widget preview (`widgetPreview`). |
| `state/app_state.dart` | Central state: notes, settings, sync, delayed sending, widget updates. |
| `services/api.dart` | `MemosApi`: HTTP access to the Memos REST API. |
| `services/store.dart` | `LocalStore`: local SQLite database and offline cache. |
| `services/log.dart` | `LogService`: optional, size-limited log file; sharing via the system share menu. |
| `screens/home_screen.dart` | Home screen with note cards, side menu, sync display. |
| `screens/note_screen.dart` | Note view and editor with toolbar. |
| `screens/settings_screen.dart` | Server, token, HTTPS switch, appearance, logging. |
| `widgets/task_seg_view.dart` | Interactive list (tasks, bullet list, numbered list) in the view. |

### Android (`android/app/src/main/`)

| File | Purpose |
|------|---------|
| `kotlin/…/MainActivity.kt` | Flutter activity. Receives `notizapp://` links and passes them on to Flutter via a `MethodChannel`. |
| `kotlin/…/NoteWidgetProvider.kt` | Widget provider: builds the layout, connects the list and sets the click actions. |
| `kotlin/…/NoteWidgetService.kt` | `RemoteViewsService`: supplies title, preview and image thumbnail for each widget row. |
| `kotlin/…/WidgetActionActivity.kt` | Small dialog when tapping „+“ in the widget („Meine Notizen öffnen“ / „Neue Notiz“). |
| `res/layout/note_widget.xml`, `note_widget_row.xml` | Layout of the widget and of a list row. |
| `res/drawable/widget_bg.xml`, `widget_fab_bg.xml` | Background of the widget and the round „+“ button. |
| `res/xml/note_widget_info.xml` | Widget metadata (minimum size 110 dp, resizable, no periodic update). |
| `res/values/…`, `values-night/…` | Themes and widget colours for light and dark system mode. |

---

## 3. Data Models

### `Note`

| Field | Type | Meaning |
|-------|------|---------|
| `id` | `String` | Server ID (the part after `memos/`) or `local-<timestamp>` for notes never sent yet. |
| `content` | `String` | Complete Markdown text of the note. |
| `updated` | `DateTime` | Time of the last change (used for sorting). |
| `pinned` | `bool` | „Pinned“ status; pinned notes appear at the top. |
| `dirty` | `bool` | Local change not yet on the server. |
| `deleted` | `bool` | Marked for deletion, deletion not yet on the server. |
| `state`, `visibility`, `space` | Status and visibility | Normal/archived, Memos visibility and assigned space. |
| `tags`, `attachments` | Lists | Tags and file attachments delivered by the server. For older server responses, tags are detected from the Markdown. |
| `pendingAttachments`, `location` | Local media | Files still to be uploaded, as well as location data. |
| `busy` | `bool` | In memory only: a send operation is currently running (not stored). |

`SavedView` stores name, icon and optional filters locally. A view can filter by text, tag, pin status, attachments and location; Memos provides no endpoint for this. `MemoSpace` represents name, title, description and icon of a Memos space.

Important properties:

- `isLocal` → `id` starts with `local-`.
- `title` → first non-empty line, without the Markdown prefix (`#`, `-`, `* `, `[ ]`). Empty note: „Leere Notiz“ (“Empty note”).

### List Model (`task_doc.dart`)

A document is split into **segments**:

| Class | Meaning |
|-------|---------|
| `TextSeg` | Continuous text without lists (rendered as Markdown). |
| `TaskSeg` | Continuous list of one type (`TaskListType.task`, `bullet` or `numbered`) with root entries. |
| `Task` | A list entry: `text`, `done`, `children` (subtasks). |

---

## 4. Markdown Parser for Lists

`parseDoc(String)` splits the text line by line; `serializeDoc(List<Segment>)` writes it back.

**Recognized lines**

| Type | Pattern | Example |
|------|---------|---------|
| Task | `- [ ] Text` / `- [x] Text` (also `*`) | `- [x] Eggs` |
| Bullet list | `- Text` / `* Text` | `- Bread` |
| Numbered list | `1. Text` | `2. Milk` |

- **Nesting:** The indentation determines the level (2 spaces or 1 tab = 1 level).
- **Segment change:** If the list type changes or normal text follows, a new segment begins.
- **Writing back:** Each level is indented by 2 spaces; tasks are written as `- [ ]`/`- [x]`, bullets as `-`, and numbered items are **renumbered**. Empty entries without subentries are omitted.

**Task logic**

| Function | Behaviour |
|----------|-----------|
| `toggleTask` | Toggles an entry **including all subtasks** and then updates the parents. |
| `syncParents` | A parent task counts as done when **all** children are done. |
| `hasDoneTask` | `true` if the entry or a descendant is done (for the „Done“ section). |
| `reopenTask` | Sets an entry including its children to not done. |
| `findTasks` | Searches tasks across the whole note whose text contains the input (duplicate search). |
| `reorderVisible` | Reorders without mixing up hidden (done) entries. |
| `removeTask` | Removes an entry recursively. |
| `widgetPreview` | Builds the preview for the widget (see [Section 10](#10-home-screen-widget-android)). |

> **When is the text reformatted?** The serializer only runs when you edit a list in the **view**. Text you write in the **editor** stays unchanged until you change a list in the view. See also [Known Limitations](#16-known-limitations).

---

## 5. State Management (AppState)

`AppState` is a `ChangeNotifier` and is provided via `provider`.

**Fields (selection)**

| Field | Meaning |
|-------|---------|
| `baseUrl`, `token` | Credentials. The URL is stored in `shared_preferences`, the token in the Keystore/Keychain. |
| `configured` | `true` if URL **and** token are set. |
| `themeMode` | System, light or dark. |
| `notes`, `visible` | All notes and the visible, sorted list (pinned first, then most recently changed). |
| `navigation`, `selectedNotes` | Current main view and filtered notes (all, archive, space, view or tag). |
| `spaces`, `spacesSupported`, `savedViews` | Spaces loaded from the server and their availability, as well as locally stored views. |
| `widgetIds` | IDs of the notes that should appear in the widget. |
| `syncing`, `error` | Status and last error message of the synchronization. |
| `notice` | One-time notice, e.g. when the local file was restored. |
| `logEnabled` | Logging on/off (default: off). |

**Important methods**

| Method | Purpose |
|--------|---------|
| `init()` | Loads settings, token and local notes, updates the widget and – if configured – starts synchronization. |
| `create()` | Creates a local note (`local-…`). |
| `saveContent()` | Saves text locally and schedules sending. |
| `finishEditing()` | When leaving a note: save locally, discard an empty new note, otherwise send immediately. |
| `deleteNote()` | Marks as deleted (local notes disappear immediately) and deletes on the server. |
| `archive()` / `restore()` | Archives or restores a note. |
| `setPinned()` / `assignSpace()` | Changes pin status or Memos space. When changing space, space and visibility are updated together. |
| `saveView()` / `deleteView()` | Saves or removes a local filter view. |
| `addPendingAttachment()` / `setLocation()` | Stores media locally for later upload or attaches the current location. |
| `toggleWidget()` | Adds a note to the widget selection or removes it. |
| `sync()` | Full synchronization with the server. |
| `saveSettings()` / `testConnection()` | Saves credentials or checks the connection. |
| `clearServerSettings()` | Removes server URL and token; local notes remain. |
| `onForeground()` / `onBackground()` | Reaction to the app lifecycle (see Section 6). |

---

## 6. Synchronization

### Timing at a Glance

| What | When |
|------|------|
| **Save locally** | 600 ms after the last input |
| **Send to server** | 4 s after the last local save, **immediately** when leaving the note, **immediately** when going to the background / closing |
| **Full sync** | On app start (if configured), via the sync symbol, by pulling down, after „Testen & speichern“ (“Test & save”) |
| **Update widget** | On app start, when returning to the app, when going to the background |

If a note is sent while you are still typing, the app sends the newer state again after the idle period.

### Flow of `sync()`

1. All notes with `dirty` or `deleted` are sent to the server (`POST` for new, `PATCH` for changed, `DELETE` for deleted).
2. The note list is loaded from the server (page by page, 200 per page).
3. **Merging:**
   - Note only on the server → adopted.
   - Note on both sides and **unchanged** locally → the server state is copied into the existing object (an open editor keeps its reference this way).
   - Note on both sides and **changed/deleted** locally → the local state remains.
   - Local note never sent before → kept.
   - Unchanged note that no longer exists on the server → removed locally.
4. Archived and normal notes are merged; the result and the spaces are stored locally.

At start or full sync, the app reads the server version via `GET /api/instance/profile` and checks `GET /api/spaces` independently. Only with `404` or `501` is the Spaces API considered unavailable; the side menu then hides the spaces section. Other server or network errors remain visible as sync errors. The profile version is used for diagnostics and does not replace the API function check.

### New Notes

A new note first receives the ID `local-<microseconds>`. On the first send, the server creates it (`visibility: PRIVATE`) and the app replaces the ID with the server ID (including in the widget selection). **Empty** local notes are never sent and are discarded when leaving.

### Conflicts

There is **no content merging** („last write wins“): if the same note is changed on two devices, the device that synchronizes first or last overwrites the other state. The device with unsent changes wins at the next sync.

### Errors

If an operation fails, the note stays marked as `dirty` (cloud symbol) and is sent again at the next sync. A banner „Sync-Fehler …“ („Sync error …“) with the **Retry** button appears on the home screen.

---

## 7. Local Storage

The active local offline cache is located in `notiz_app.sqlite` in the app documents folder (`getApplicationDocumentsDirectory`). The database uses WAL, foreign keys and SQL transactions. Earlier `notes.json` data is not migrated automatically.

Important tables:

| Table | Content |
|-------|---------|
| `notes` | Note content, status, visibility, space, dirty state and sync timestamps |
| `attachments` | Server UID, file name, MIME type, size, local path, SHA-256 and download status |
| `pending_attachments` | Local files to upload, checksum, upload status and error attempts |
| `relations` | Relations between notes |
| `saved_views` / `spaces` / `widget_ids` | Local views, spaces and widget selection |
| `sync_state` | Instance profile, server version and synchronization metadata |

Attachments are stored as files under `attachments/`. The database only contains metadata and file paths. Attachments no longer assigned to a note, or not used for at least 30 days, are cleaned up regularly. Files waiting for upload are only removed after a successful transfer.

**Writing (`save`)**

Write operations run in a queue. Related changes are replaced within one SQLite transaction. New schema versions are managed through an internal schema version.

**Loading (`load`)**

- Existing SQLite data is loaded as the active offline cache.

Settings (URL, theme, logging) are stored in `shared_preferences`; the token is stored in secure storage.

### Backup, Export and Import

Export and automatic backups use a versioned ZIP file:

```text
manifest.json
data.json
files/
  attachment-<id>.bin
  pending-<id>.bin
```

`data.json` contains the local note, view, space and sync state. Attachment files are archived separately; checksums in the manifest protect against damaged or incomplete imports. Local files are included. Server attachments not yet downloaded locally remain as server references and are therefore not available without a server connection.

Under **Settings → Import & export** you can select a backup folder, create an immediate export and import a ZIP backup. Android uses SAF with a persistently stored folder grant. On other file systems the file selection URIs are used. The app checks the stored read/write permission and accessibility at start, when returning to the app and before writing. If access is missing, the settings show the reason; selecting the folder again restores the permission. The automatic backup option stays enabled when access is missing. A warning banner on the home screen offers actions to renew folder access or to disable backups; it disappears once access has been restored.

Automatic backups are optional and are created after every local save. Retention can be set to 2 to 10 versions (default: 5). They are named `notiz_app_backup_1.zip` to `notiz_app_backup_n.zip`; `_1` is the newest and `_n` the oldest backup. Manual exports keep a timestamp in the file name.
An import replaces the local data set but does not change any data on the Memos server. The archive is validated before replacing; invalid archives are rejected.

---

## 8. Memos API

`MemosApi` talks to the REST API of the Memos instance. Authentication via the header `Authorization: Bearer <token>`. Each request has a timeout of 30 seconds.

| Purpose | Request |
|---------|---------|
| Check connection | `GET /api/memos?pageSize=1` |
| Load notes | `GET /api/memos?pageSize=200&state=NORMAL` or `state=ARCHIVED` (page by page) |
| Create note | `POST /api/memos` with `{"content": …, "visibility": "PRIVATE"}` |
| Change note | `PATCH /api/memos/{id}?updateMask=…` for changed fields such as `content`, `state`, `pinned`, `space`, `visibility` or `location` |
| Delete note | `DELETE /api/memos/{id}` |
| Spaces | `GET /api/spaces`; create, change and delete via `POST`, `PATCH` and `DELETE /api/spaces/{id}` |
| Upload attachment | `POST /api/attachments:upload` (initialize and transfer in limited chunks), then `PATCH /api/memos/{id}/attachments` with the complete attachment list as attachment objects (an empty list removes all attachments from the note) |
| Load attachment | `GET /file/attachments/{uid}` |

When changing space, the app sets `space` and `visibility` in one update; Memos restricts the assignment to one space per note on the server side. Notes in a space are released with `SPACE` visibility for space members. The app remembers the previous visibility locally and restores it when the note is removed from the space.

Files up to 100 MB are first stored in the app's private storage and then transferred in chunks of up to 2 MB. If linking fails after the upload, the upload ID is kept locally so that the file content does not have to be transferred again. Unknown file types are not launched; images, audio and text/JSON can be viewed or played within the app.

**Server URL:** `normalizeBaseUrl` removes spaces and trailing `/`, adds `https://` if no scheme is given and rejects invalid URLs.

> 📌 The app supports Memos from version **26.10.0**. From this version the REST paths without the `v1` prefix are valid, for example `/api/memos` and `/api/spaces`. Older Memos servers are not supported. API documentation: <https://usememos.com/docs/api/latest>

---

## 9. Screens

### Home Screen (`home_screen.dart`)

- **Note cards:** heading plus preview for each note; completed tasks are hidden. Pinned notes appear at the top.
- **Side menu:** all notes, archive, (if available) Memos spaces, locally stored views and all tags of normal notes. Space, view and tag lists are each limited to a third of the available menu area and scroll if needed; empty lists take no space.
- **Stored views:** name, icon and filters for text, tag, pin status, attachments and location. Create, edit and delete via the plus and three-dot menus.
- **Spaces:** managed via Memos; create, edit and delete in the three-dot menu. Deletion is destructive on the server, so it is confirmed. The menu warns that Memos also deletes all notes in the space.
- **Note actions:** archive/restore, pin, assign to a space or remove the assignment, and delete.
- **Symbols on the card:** cloud (not yet synchronized), widget symbol (shown in the widget), menu with the note actions.
- **Sync:** symbol in the title bar and pull-to-refresh; a progress circle during synchronization.
- **Banners:** sync errors (with „Erneut“ / “Retry”) and a restore notice (with „OK“).
- **Empty state:** without configuration and without notes, „Server & Token einrichten“ („Set up server & token“) appears.
- **Side menu:** app icon, „Meine Notizen – für UseMemo“, and at the bottom a compact „Einstellungen“ (“Settings”) row with the app version below.
- **New note:** floating „+“ button.

### Note (`note_screen.dart`)

Two modes, switchable at the top:

**View**

- Text is shown as Markdown (headings, bold, links …).
- Lists are **directly editable** (see `TaskSegView`).
- „+“ button with a choice: add **task**, **bullet list** or **numbered list**. The new entry is appended to the last list of the same type or created as a new list.
- Further actions via „+“: file, image from gallery, photo, drawing, markup of an image, audio recording and current location. Uploads are queued offline.
- Attachments are opened within the app. Unknown file types are not executed or passed to an external app; locations open a map link when selected.
- Links only open if they start with `http`, `https` or `mailto`; other link types are blocked.

**Editor**

- Plain Markdown text in a monospaced font.
- Toolbar (scrollable): **Undo**, **H1**, **H2**, **Abc** (normal text), **Bold**, **Italic**, **Bullet list**, **Numbered list**, **Task**, **Link**, **Code**, **Quote**.
- New, empty notes open directly in the editor.

**Saving:** automatic 600 ms after the last change; when leaving, the note is saved and sent immediately. A new note without content is discarded.

**Title bar:** widget selection (symbol) and delete.

### Interactive List (`widgets/task_seg_view.dart`)

- **Row:** drag handle (drag and drop), checkbox (for tasks; with a „partial“ state if only some subtasks are done), directly editable text field, „+“ for an entry at the same level, menu with **Add subtask** and **Delete**.
- **Bullet/numbered list:** instead of the checkbox, `-` or the running number is shown.
- **Ending input:** loss of focus or confirmation. Empty entries without subentries are removed.
- **Avoiding duplicates:** when typing in a **new** entry, the app shows up to 4 existing tasks with matching text („Bereits vorhanden – antippen statt neu anlegen“, “Already exists – tap instead of creating a new one”). Tapping one reopens the existing entry (including completed ones, with subtasks) and discards the new one.
- **Section „Erledigt (n)“ („Done (n)“):** collapsible, only for task lists. Shows completed tasks, including nested ones; tapping the checkbox reopens them.

### Settings (`settings_screen.dart`)

| Element | Function |
|---------|----------|
| **Use HTTPS** | Switch sets `https://` or `http://` in the URL field. Also follows input in the URL field. A warning appears for HTTP. |
| **Server URL** | Address of the Memos instance. |
| **Access token** | Hidden input (without suggestions and autocorrect). |
| **Test & save** | Checks the connection and then saves URL and token. |
| **Delete server URL & token** | After confirmation; local notes remain. |
| **Appearance** | System / light / dark. |
| **Enable logging** | Default: off. |
| **Share log** | Opens the share menu with a copy of the log file. |

For camera, microphone and location the app requests the platform permission when needed. File selection and gallery use the system dialog.

---

## 10. Home Screen Widget (Android)

### What the Widget Shows

- Title row „Notizen“ (“Notes”) – tapping opens the app.
- Scrollable list with **title** and **preview** (up to 5 lines) for each note – tapping opens exactly that note.
- „+“ button: floats at the bottom right above the list without taking its own row; dialog with **Meine Notizen öffnen** and **Neue Notiz**. The list uses the area down to the bottom edge.
- Empty state: „Noch keine Notizen“ (“No notes yet”).
- Size: at least 110 × 110 dp, resizable horizontally and vertically.

**Selection:** if notes are marked via the widget symbol, the widget shows only those; if none are marked, it shows all visible notes.

**Preview (`widgetPreview`):** the first non-empty line is the title (shown separately). Up to 5 further lines are built; Markdown characters are removed, tasks appear as `☐ …`, bullets as `• …`, numbered items as `1. …`. Completed tasks are omitted.

### Data Flow

```
AppState._updateWidget()
   ├─ updates the image thumbnail cache if needed
   └─ HomeWidget.updateWidget('NoteWidgetProvider')
        └─ NoteWidgetProvider.onUpdate()
             ├─ connects the list to NoteWidgetService
             └─ sets the click actions
                  └─ NoteWidgetService opens notiz_app.sqlite read-only
                       ├─ reads notes and widget selection from notes / widget_ids
                       └─ provides title, preview and thumbnail path
```

The app and the widget thus use the same local note data. The database remains the only source for notes; the widget does not create a separate JSON copy of the notes. The widget selection is already stored in `widget_ids`. The thumbnail path is only a display cache and contains no note data.

### When Is the Widget Updated?

Only on **app start**, when **returning to the app**, and when **going to the background or closing** (and again afterwards, if new notes received a server ID). There is **no** periodic update (`updatePeriodMillis="0"`), since the app supplies the data itself.

### Links (`notizapp://…`)

| Link | Effect |
|------|--------|
| `notizapp://note/<id>` | Opens the note with this ID |
| `notizapp://new-note` | Creates a new note and opens it |
| `notizapp://actions` | Shows a menu at the bottom („Meine Notizen öffnen“ / „Neue Notiz“) |
| `notizapp://home` | Opens the app (home screen) |

`MainActivity` only accepts the scheme `notizapp` with these four targets. If a link arrives before Flutter is ready, it is cached and delivered after the „ready“ signal. Flutter's automatic deep linking is switched off (`flutter_deeplinking_enabled=false`), because the links are processed by the app itself.

---

## 11. Settings, Security and Privacy

| Measure | Implementation |
|---------|----------------|
| **Token protected** | `flutter_secure_storage` (Android Keystore / iOS Keychain), no plain text in `shared_preferences`. |
| **HTTPS as default** | The switch defaults to HTTPS. HTTP is possible; the app warns about unencrypted transmission. |
| **Cleartext traffic (Android)** | `usesCleartextTraffic="true"` is required for HTTP to work at all. Control lies with the switch in the app. |
| **No cloud backup** | `android:allowBackup="false"` – notes and widget data are not part of the device backup. |
| **Links checked** | Only `http`, `https`, `mailto` are opened. |
| **File attachments** | Unknown binary files are not executed or launched outside the app. Files are stored in the app's private storage before upload (maximum 100 MB). |
| **Location** | The current location is only recorded after confirmation in the context menu and when the operating system permission has been granted. |
| **Widget links checked** | Only scheme `notizapp` and four fixed targets. |
| **Notes private** | New notes are created in Memos with `PRIVATE`. |
| **Avoiding data loss** | Atomic saving, backup copies; damaged files are kept rather than discarded. |
| **Log private** | The log file lies in the app folder, not in `Downloads`, and is only shared via the share menu. |

---

## 12. Logging

- **Default: off.** Can be enabled in the settings.
- Logged are, among others, sync start/end, HTTP requests (method, URL, status code, duration) and errors.
- **Location:** app-private folder (`getApplicationSupportDirectory()/logs/notizen.log`) – the same on Android and iOS.
- **Size:** at most 5 MB. If the limit is exceeded, only the newer part (about 3 MB) is kept, starting at the beginning of a line.
- **Writing:** lines are buffered and written as a block after at most 2 seconds or 50 lines; the buffer is flushed immediately when going to the background.
- **DNS resolution:** only when logging is active, the host name is also resolved and logged (troubleshooting).
- **Sharing:** „Log teilen“ (“Share log”) copies the file to the cache and opens the system share menu.
- In the release build nothing is written to the system console (logcat).

> ℹ️ The log file contains the server address and error messages. Check it before you share it.

---

## 13. Android Configuration

| Setting | Value |
|---------|-------|
| Package / application ID | `com.github.homehoster.meine_notizen` |
| App name | „Meine Notizen“ (“My Notes”) |
| Java target | 17 |
| Android Gradle Plugin / Kotlin | 9.1.0 / 2.4.0 (see `settings.gradle.kts`) |
| Permissions | `INTERNET`, `RECORD_AUDIO`, `ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION` |
| `allowBackup` | `false` |
| `usesCleartextTraffic` | `true` (for the optional HTTP mode) |
| `flutter_deeplinking_enabled` | `false` |
| Launch mode | `singleTop` |
| Release signing | Debug key (set up your own key for publication) |

The widget is registered as a `receiver` (`NoteWidgetProvider`) and a `service` (`NoteWidgetService`, protected by `BIND_REMOTEVIEWS`); `WidgetActionActivity` is not exported.

---

## 14. iOS Status

The Dart code runs on iOS. Not **yet** implemented:

- **Widget:** WidgetKit extension `NoteWidget` with App Group `group.com.github.homehoster.meine_notizen` (the app already calls `HomeWidget.setAppGroupId`).
- **URL scheme:** `notizapp` must be registered in `Info.plist`; iOS also needs its own handling for these links, since `MainActivity.kt` only covers Android.
- **HTTP:** For unencrypted connections iOS needs an entry in `Info.plist` (`NSAppTransportSecurity`, e.g. `NSAllowsLocalNetworking` for home network addresses).

---

## 15. Dependencies

| Package | Purpose |
|---------|---------|
| `provider` | State management |
| `http` | Access to the Memos API |
| `flutter_secure_storage` | Token in the Keystore / Keychain |
| `shared_preferences` | Settings (URL, theme, logging) |
| `path_provider`, `path` | Storage locations for notes and the log |
| `home_widget` | Data exchange with the home screen widget |
| `flutter_markdown` | Rendering Markdown in the view |
| `url_launcher` | Opening links |
| `share_plus` | Sharing the log file |
| `file_picker` | Selecting files via the system dialog |
| `sqflite` | Local SQLite database |
| `archive` | ZIP export and import |
| `crypto` | SHA-256 checksums for attachment files |
| `saf_stream`, `saf_util` | Writing, listing and rotating Android SAF backups |
| `image_picker` | Selecting images or using the camera |
| `record`, `audioplayers` | Recording and playing audio |
| `geolocator` | Location permission and current coordinates |

> ℹ️ `flutter_markdown` is no longer developed by the Flutter team. A successor is `flutter_markdown_plus`.

---

## 16. Known Limitations

- **Conflicts:** No merging of text changes from two devices („last write wins“, see [Section 6](#6-synchronization)).
- **Changing server:** Local notes refer to the IDs of the previous server. Unsent changes would be lost on a different server. Before switching, all notes should be synchronized and the local notes deleted.
- **List reformatting:** When editing in the view, the serializer rewrites lists: `*` becomes `-`, numbering is recalculated, indentation is unified to 2 spaces. List-like lines in code blocks are recognized as lists; multi-line list entries (continuation lines) are not supported.
- **Images:** Images from Markdown (`![](https://…)`) are loaded automatically by the rendering package, including in the cards on the home screen.
- **Server version:** Spaces, archive and chunked uploads require matching endpoints on the Memos instance. Only the Spaces capability is detected automatically; if other endpoints are missing, the sync reports the server error (see [Section 8](#8-memos-api)).
- **Stored views:** Views are local and are not synchronized between devices or via Memos.
- **Location:** Location data is platform-specific and requires a permission. Synchronization requires a Memos version that supports the `location` field.
- **Widget:** Android only; updated only when opening and leaving the app.
- **iOS:** Widget and link handling are still missing (see [Section 14](#14-ios-status)).
