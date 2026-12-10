# Code Documentation – My Notes

**Language:** [🇩🇪 Deutsch](DOKUMENTATION.de.md) · [🇬🇧 English](DOKUMENTATION.en.md)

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
┌───────────────────────── Flutter (Dart) ──────────────────────────┐
│                                                                   │
│  Screens ──► AppState (Provider) ──► LocalStore  (SQLite)         │
│  + components       │                                                │
│  + dialogs       ├──► SyncService ───► MemosApi ──► Memos server  │
│                  ├──► BackupService ─► BackupArchive (ZIP)        │
│                  ├──► AttachmentService (attachment files)        │
│                  ├──► WidgetService ─► HomeWidget ────┐           │
│                  └──► LogService (log file)            │          │
└────────────────────────────────────────────────────────┼──────────┘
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
- **State and work are separate:** `AppState` manages state and settings and coordinates. The actual work (sending, backup, attachment files, widget) is done by small services in `lib/services/`. The public interface of `AppState` stayed the same.
- **Screens only coordinate:** Large screens are split into building blocks (`lib/components/…`) and dialogs (`lib/dialogs/…`).

---

## 2. Project Structure

### Dart (`lib/`)

```
lib/
├── main.dart                 # Entry point, theme, widget links, app lifecycle
├── models/                   # Data models (note, task, view, space, Markdown parser)
├── state/                    # AppState: state and settings, coordinates the services
├── services/                 # Background work
│   ├── api.dart              #   Memos REST API
│   ├── sync_service.dart     #   Sending and syncing with the server
│   ├── backup_service.dart   #   Backup folder, writing, rotation
│   ├── attachment_service.dart #  Attachment files
│   ├── widget_service.dart   #   Updating the home screen widget
│   ├── store.dart            #   Entry point of local storage
│   └── store/                #   SQLite (schema, LocalStore) and backup format (ZIP)
├── screens/                  # Screens (home, note, settings)
├── dialogs/                  # Dialogs (spaces, views, drawing, link note)
└── components/                  # Reusable building blocks
    ├── home/                 #   Side menu, note card, card preview
    └── note_editor/          #   Toolbar, search, attachments, location, relations

android/app/src/main/
├── kotlin/…/                 # MainActivity, widget (provider, service, action dialog)
├── res/                      # Layouts, colors, themes of the widget
└── AndroidManifest.xml
```

| File | Purpose |
|------|---------|
| `main.dart` | Entry point. Initializes `AppState` and the widget, builds `MaterialApp` (light/dark/system/paper), processes widget links (`openWidgetUri`) and forwards app lifecycle events to `AppState`. |
| **`models/`** | |
| `models/note.dart` | Data model `Note` including attachments, location, relations, title detection and JSON/server conversion. |
| `models/task_doc.dart` | Markdown parser/serializer for lists (`Task`, `TaskSeg`, `TextSeg`), helper functions for tasks and the widget preview (`widgetPreview`). |
| `models/saved_view.dart`, `models/space.dart` | Local filter view and Memos space. |
| **`state/`** | |
| `state/app_state.dart` | Central state: notes, settings, navigation, backup settings. Delegates work to the services and implements `SyncHost` for the `SyncService`. |
| **`services/`** | |
| `services/api.dart` | `MemosApi`: HTTP access to the Memos REST API. |
| `services/sync_service.dart` | `SyncService`: sending notes to the server (delayed, immediately, in bulk), full synchronization, `mergeNotes` (pure merge function). Also contains the `SyncHost` interface. |
| `services/backup_service.dart` | `BackupService`: choose and check the backup folder, write the ZIP to the folder (Android SAF or file system), rotation `…_1.zip` to `…_n.zip`. |
| `services/attachment_service.dart` | `AttachmentService`: store attachment files locally (from path, bytes or stream), delete them, load and cache server attachments. |
| `services/widget_service.dart` | `WidgetService`: create thumbnails for the widget and update the widget. |
| `services/store.dart` | Entry point of local storage; only exports the files in `services/store/`. |
| `services/store/local_store.dart` | `LocalStore`: read/write SQLite, sync status, attachment cache. |
| `services/store/schema.dart` | Database tables and schema version. |
| `services/store/local_data.dart` | `LocalData`: snapshot returned by `load()`. |
| `services/store/backup_archive.dart` | `BackupArchive`: ZIP format of the backup (create and import). |
| `services/log.dart` | `LogService`: optional, size-limited log file; sharing via the system share menu. |
| `services/locales.dart` | Load language files, `tr()` for translating. |
| **`screens/`** | |
| `screens/home_screen.dart` | Home screen: title bar with search and sync, banners, list of note cards. |
| `screens/note_screen.dart` | Note screen: coordinates view, editor, Markdown mode, search and the „+“ menu. |
| `screens/settings_screen.dart` | Server, token, HTTPS switch, appearance, editing, import & export, logging. |
| **`components/home/`** | |
| `components/home/home_drawer.dart` | Side menu: all notes, archive, spaces, views, tags, settings. |
| `components/home/note_card.dart` | Note card with action menu and status icons; `shareNote`. |
| `components/home/note_preview.dart` | Preview on the card (`NotePreview`, `HomeAttachmentPreview`, `TaskPreview`). |
| **`components/note_editor/`** | |
| `components/note_editor/note_toolbar.dart` | Markdown toolbar. |
| `components/note_editor/note_search_bar.dart` | Search bar and `findSearchMatches`. |
| `components/note_editor/note_attachment_section.dart` | Attachments, pending uploads, image preview. |
| `components/note_editor/note_location_section.dart` | Location row and „add location“. |
| `components/note_editor/note_relation_section.dart` | Linked notes and „link note“. |
| `components/note_editor/note_media_actions.dart` | „+“ menu and media actions (file, image, photo, drawing, markup, audio). |
| **other `components/`** | |
| `components/note_editor/note_suported_edit.dart` | Interactive list (tasks, bullet list, numbered list) in the view. |
| `components/menu_helpers.dart` | `menuLabel`, `visibilityIcon`, `visibilityLabel` (previously duplicated in two screens). |
| `components/show_message.dart` | `showMessage`: SnackBar that only appears while the context is still mounted. |
| `components/markdown_image_blocker.dart`, `components/app_version_text.dart`, `components/language_section.dart` | Image blocking, version display, language selection. |
| **`dialogs/`** | |
| `dialogs/space_dialogs.dart` | Create/edit/delete a space and choose a space for a note. |
| `dialogs/view_dialogs.dart` | Create/edit a saved view. |
| `dialogs/drawing_dialog.dart` | Drawing canvas (drawing and „mark image“). |
| `dialogs/memo_search_dialog.dart` | Search a note to link. |

#### Where do I change what?

| I want to … | File |
|-------------|------|
| change **when/how** data is sent to the server | `services/sync_service.dart` |
| change how server and local state are **merged** | `SyncService.mergeNotes` |
| change a **backup target** or the rotation | `services/backup_service.dart` |
| change the **backup format** | `services/store/backup_archive.dart` |
| add a **table** | `services/store/schema.dart` (and raise the version) |
| handle **attachment** storage/loading differently | `services/attachment_service.dart` |
| change the **widget** (thumbnails, update) | `services/widget_service.dart` and the Kotlin files |
| add an entry to the **„+“ menu** | `components/note_editor/note_media_actions.dart` |
| extend the **toolbar** | `components/note_editor/note_toolbar.dart` |
| change the **side menu** | `components/home/home_drawer.dart` |
| change the **note card** | `components/home/note_card.dart`, `note_preview.dart` |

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

`AppState` is a `ChangeNotifier` and is provided via `provider`. It holds the state and coordinates; services do the work:

| Service | What `AppState` uses it for |
|---------|-----------------------------|
| `SyncService` | Sending and synchronizing (`sync()`, `pushNow()`, delayed sending) |
| `BackupService` | Choose/check the backup folder, write a backup |
| `BackupArchive` | Create and import the ZIP |
| `AttachmentService` | Store/delete attachment files, load server attachments |
| `WidgetService` | Update the widget |
| `LocalStore` | SQLite |

`AppState` implements the `SyncHost` interface (in `sync_service.dart`). Through it the `SyncService` reads and changes state (note list, error, sync flag, spaces) without knowing `AppState` itself. This keeps it independent and easy to test.

**Fields (selection)**

| Field | Meaning |
|-------|---------|
| `baseUrl`, `token` | Credentials. The URL is stored in `shared_preferences`, the token in the Keystore/Keychain. |
| `configured` | `true` if URL **and** token are set. |
| `themeSelection` | System, light, dark or paper. |
| `notes`, `visible` | All notes and the visible, sorted list (pinned first, then most recently changed). |
| `navigation`, `selectedNotes` | Current main view and filtered notes (all, archive, space, view or tag). |
| `spaces`, `spacesSupported`, `savedViews` | Spaces loaded from the server and their availability, as well as locally stored views. |
| `widgetIds` | IDs of the notes that should appear in the widget. |
| `syncing`, `error` | Status and last error message of the synchronization. |
| `notice` | One-time notice, e.g. when the local file was restored. |
| `logEnabled` | Logging on/off (default: off). |
| `automaticBackupsEnabled`, `backupFolderUri`, `backupFolderError`, `backupError` | State of the backup settings. |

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
| `addPendingAttachment()` / `addPendingBytes()` / `addPendingStream()` / `setLocation()` | Stores media locally for later upload or attaches the current location. |
| `toggleWidget()` | Adds a note to the widget selection or removes it. |
| `sync()` | Full synchronization with the server (delegates to `SyncService`). |
| `saveSettings()` / `testConnection()` | Saves credentials or checks the connection. |
| `clearServerSettings()` | Removes server URL and token; local notes remain. |
| `chooseBackupFolder()` / `exportBackupNow()` / `importBackup()` | Choose the backup folder, trigger an export, restore a backup. |
| `onForeground()` / `onBackground()` | Reaction to the app lifecycle (see Section 6). |

---

## 6. Synchronization

Synchronization lives in the `SyncService` (`lib/services/sync_service.dart`). `AppState` calls it and provides the state via `SyncHost`.

### Timing at a Glance

| What | When |
|------|------|
| **Save locally** | 600 ms after the last input |
| **Send to server** | 4 s after the last local save, **immediately** when leaving the note, **immediately** when going to the background / closing |
| **Full sync** | On app start (if configured), via the sync symbol, by pulling down, after „Testen & speichern“ (“Test & save”) |
| **Update widget** | On app start, when returning to the app, when going to the background |

If a note is sent while you are still typing, the app sends the newer state again after the idle period.

### Sending a Single Note (`SyncService.push`)

1. New note (`local-…`): create via `POST`, adopt the server ID (including in the widget selection).
2. Send changed fields (`dirtyFields`) in bulk via `PATCH`: `content`, `pinned`, `state`, `visibility`, `space`, `location`.
3. Set relations (`relations`).
4. Upload pending attachments and set the note's attachment list.
5. If the note changed again in the meantime, the affected field stays marked and the newer state is sent again after the idle period.

### Flow of `sync()`

1. All notes with `dirty` or `deleted` are sent to the server (`POST` for new, `PATCH` for changed, `DELETE` for deleted).
2. The note list is loaded from the server (page by page, 200 per page), normal and archived.
3. **Merging** (`SyncService.mergeNotes`, a pure function without network or database):
   - Note only on the server → adopted.
   - Note on both sides and **unchanged** locally → the server state is copied into the existing object (an open editor keeps its reference this way).
   - Note on both sides and **changed/deleted** locally → the local state remains.
   - Local note never sent before → kept.
   - Note that no longer exists on the server → removed locally (see [Known Limitations](#16-known-limitations)).
4. The result and the spaces are stored locally.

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

The code is in the subfolder `lib/services/store/`; `lib/services/store.dart` is only the entry point:

| File | Content |
|------|---------|
| `store/local_store.dart` | `LocalStore`: load, save, sync status, attachment cache, cleanup |
| `store/schema.dart` | Tables and schema version |
| `store/local_data.dart` | `LocalData` (result of `load()`) |
| `store/backup_archive.dart` | ZIP format of the backup |

Important tables:

| Table | Content |
|-------|---------|
| `notes` | Note content, status, visibility, space, dirty state and sync timestamps |
| `attachments` | Server UID, file name, MIME type, size, local path, SHA-256 and download status |
| `pending_attachments` | Local files to upload, checksum, upload status and error attempts |
| `relations` | Relations between notes |
| `saved_views` / `spaces` / `widget_ids` | Local views, spaces and widget selection |
| `sync_state` | Instance profile, server version and synchronization metadata |

Attachments are stored as files under `attachments/`. The database only contains metadata and file paths. Attachments no longer assigned to a note, or not used for at least 30 days, are cleaned up regularly. Files waiting for upload are only removed after a successful transfer. File handling (store, delete, load) is done by the `AttachmentService`.

**Writing (`save`)**

Write operations run in a queue. Related changes are replaced within one SQLite transaction (`LocalStore.writeData`). New schema versions are managed through an internal schema version.

**Loading (`load`)**

- Existing SQLite data is loaded as the active offline cache.

Settings (URL, theme, logging) are stored in `shared_preferences`; the token is stored in secure storage.

### Backup, Export and Import

Two classes share the work:

- **`BackupArchive`** (`store/backup_archive.dart`) knows the **format**: create and import the ZIP, validation, checksums.
- **`BackupService`** (`backup_service.dart`) knows the **destination**: choose the folder, check the permission, write the file, rotation.
- `AppState` holds the switch, the chosen folder and error messages.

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

Automatic backups are optional and are created after every local save. Retention can be set to 2 to 10 versions (default: 5). They are named `notiz_app_backup_1.zip` to `notiz_app_backup_n.zip`; `_1` is the newest and `_n` the oldest backup. Manual exports keep a timestamp in the file name. During rotation the new backup is first stored as `.tmp` and only renamed to `_1.zip` at the end, so a complete backup always remains.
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

### Home Screen (`screens/home_screen.dart`)

The home screen is composed of its own building blocks: side menu (`components/home/home_drawer.dart`), note card (`components/home/note_card.dart`), card preview (`components/home/note_preview.dart`) and dialogs (`dialogs/space_dialogs.dart`, `dialogs/view_dialogs.dart`).

- **Note cards:** heading plus preview for each note; completed tasks are hidden. Pinned notes appear at the top.
- **Side menu:** all notes, archive, (if available) Memos spaces, locally stored views and all tags of normal notes. Space, view and tag lists are each limited to a third of the available menu area and scroll if needed; empty lists take no space.
- **Stored views:** name, icon and filters for text, tag, pin status, attachments and location. Create, edit and delete via the plus and three-dot menus.
- **Spaces:** managed via Memos; create, edit and delete in the three-dot menu. Deletion is destructive on the server, so it is confirmed. The menu warns that Memos also deletes all notes in the space.
- **Note actions:** archive/restore, pin, assign to a space or remove the assignment, share link, widget selection and delete.
- **Symbols on the card:** cloud (not yet synchronized), widget symbol (shown in the widget), menu with the note actions, visibility.
- **Sync:** symbol in the title bar and pull-to-refresh; a progress circle during synchronization.
- **Banners:** sync errors (with „Erneut“ / “Retry”), a restore notice (with „OK“) and a warning when the backup folder is unusable.
- **Empty state:** without configuration and without notes, „Server & Token einrichten“ („Set up server & token“) appears.
- **Side menu:** app icon, „Meine Notizen – für UseMemo“, and at the bottom a compact „Einstellungen“ (“Settings”) row with the app version below.
- **New note:** floating „+“ button.

### Note (`screens/note_screen.dart`)

The screen coordinates modes, saving and search. The building blocks are in `components/note_editor/`:

| Building block | Purpose |
|----------------|---------|
| `note_toolbar.dart` | Toolbar of the Markdown mode |
| `note_search_bar.dart` | Search bar and match search (`findSearchMatches`) |
| `note_attachment_section.dart` | Attachments, uploads, image preview |
| `note_location_section.dart` | Location row, „add location“ |
| `note_relation_section.dart` | Linked notes |
| `note_media_actions.dart` | „+“ menu and media actions |

Three modes, switchable at the top:

**View**

- Text is shown as Markdown (headings, bold, links …).
- Lists are **directly editable** (see `TaskSegView`).
- „+“ button with a choice: add **task**, **bullet list** or **numbered list**. The new entry is appended to the last list of the same type or created as a new list.
- Further actions via „+“: file, image from gallery, photo, drawing, markup of an image, audio recording, current location and a link to a note. Uploads are queued offline.
- Attachments are opened within the app. Unknown file types are not executed or passed to an external app; locations open a map link when selected.
- Links only open if they start with `http`, `https` or `mailto`; other link types are blocked.

**Editor**

- Like the view, but text sections are directly editable.

**Markdown**

- Plain Markdown text in a monospaced font.
- Toolbar (scrollable): **Undo**, **H1**, **H2**, **Abc** (normal text), **Bold**, **Italic**, **Bullet list**, **Numbered list**, **Task**, **Link**, **Code**, **Quote**.
- New, empty notes open directly in the Markdown mode.

**Saving:** automatic 600 ms after the last change; when leaving, the note is saved and sent immediately. A new note without content is discarded.

**Title bar:** search in the note, visibility, widget selection and further menu (pin, archive, space).

### Interactive List (`components/note_editor/note_suported_edit.dart`)

- **Row:** drag handle (drag and drop), checkbox (for tasks; with a „partial“ state if only some subtasks are done), directly editable text field, „+“ for an entry at the same level, menu with **Add subtask** and **Delete**.
- **Bullet/numbered list:** instead of the checkbox, `-` or the running number is shown.
- **Ending input:** loss of focus or confirmation. Empty entries without subentries are removed.
- **Avoiding duplicates:** when typing in a **new** entry, the app shows up to 4 existing tasks with matching text („Bereits vorhanden – antippen statt neu anlegen“, “Already exists – tap instead of creating a new one”). Tapping one reopens the existing entry (including completed ones, with subtasks) and discards the new one.
- **Section „Erledigt (n)“ („Done (n)“):** collapsible, only for task lists. Shows completed tasks, including nested ones; tapping the checkbox reopens them.

### Settings (`screens/settings_screen.dart`)

| Element | Function |
|---------|----------|
| **Use HTTPS** | Switch sets `https://` or `http://` in the URL field. Also follows input in the URL field. A warning appears for HTTP. |
| **Server URL** | Address of the Memos instance. |
| **Access token** | Hidden input (without suggestions and autocorrect). |
| **Test & save** | Checks the connection and then saves URL and token. |
| **Delete server URL & token** | After confirmation; local notes remain. |
| **Language** | System or one of the offered languages. |
| **Appearance** | System / light / dark / paper. |
| **Import & export** | Backup folder, automatic backups, retention, export, import. |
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
   └─ WidgetService.update(visible, widgetIds)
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

> The widget reads the tables `notes` and `widget_ids` directly. If the schema (`store/schema.dart`) changes, `NoteWidgetService.kt` must be adapted.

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
| Android Gradle Plugin / Kotlin | 9.1.1 / 2.4.0 (see `settings.gradle.kts`) |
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
| `flutter_markdown_plus` | Rendering Markdown in the view |
| `url_launcher` | Opening links |
| `share_plus` | Sharing the log file and note links |
| `file_picker` | Selecting files and folders via the system dialog |
| `sqflite` | Local SQLite database |
| `archive` | ZIP export and import |
| `crypto` | SHA-256 checksums for attachment files |
| `saf_stream`, `saf_util` | Writing, listing and rotating Android SAF backups |
| `image_picker` | Selecting images or using the camera |
| `record` | Recording audio |
| `open_filex` | Opening attachments with a suitable app |
| `geolocator` | Location permission and current coordinates |
| `package_info_plus` | Version display |

---

## 16. Known Limitations

- **Conflicts:** No merging of text changes from two devices („last write wins“, see [Section 6](#6-synchronization)).
- **Changing server:** Local notes refer to the IDs of the previous server. Unsent changes would be lost on a different server. Before switching, all notes should be synchronized and the local notes deleted.
- **List reformatting:** When editing in the view, the serializer rewrites lists: `*` becomes `-`, numbering is recalculated, indentation is unified to 2 spaces. List-like lines in code blocks are recognized as lists; multi-line list entries (continuation lines) are not supported.
- **Images:** Images from Markdown (`![](https://…)`) are loaded by the rendering package unless the „block Markdown images“ switch in the settings is on (default: blocked).
- **Server version:** Spaces, archive and chunked uploads require matching endpoints on the Memos instance. Only the Spaces capability is detected automatically; if other endpoints are missing, the sync reports the server error (see [Section 8](#8-memos-api)).
- **Stored views:** Views are local and are not synchronized between devices or via Memos.
- **Location:** Location data is platform-specific and requires a permission. Synchronization requires a Memos version that supports the `location` field.
- **Database access:** `LocalStore.load()` queries attachments, pending attachments and relations separately for each note (N+1), and `writeData()` rewrites all tables on every save. This can become noticeable with very many notes.
- **Automatic backups:** They are tied to local saving and can therefore be triggered after every change.
- **Widget:** Android only; updated only when opening and leaving the app.
- **iOS:** Widget and link handling are still missing (see [Section 14](#14-ios-status)).
