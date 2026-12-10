# Refactoring – Umstellung

Das ZIP enthält nur **neue und geänderte** Dateien, mit derselben Ordnerstruktur wie im Projekt. Entpacke es im **Projektstamm** (dort, wo `pubspec.yaml` liegt) und bestätige das Überschreiben.

## Neu angelegt

```text
lib/dialogs/                 drawing_dialog, memo_search_dialog, space_dialogs, view_dialogs
lib/services/                attachment_service, backup_service, sync_service, widget_service
lib/services/store/          backup_archive, local_data, local_store, schema
lib/components/home/            home_drawer, note_card, note_preview
lib/components/note_editor/     note_attachment_section, note_location_section,
                             note_media_actions, note_relation_section,
                             note_search_bar, note_toolbar
lib/components/                 menu_helpers, show_message
```

## Ersetzt (gleicher Dateiname, neuer Inhalt)

```text
lib/services/store.dart      jetzt nur noch Einstiegspunkt (exportiert store/*)
lib/state/app_state.dart     schlank, delegiert an die Services
lib/screens/home_screen.dart
lib/screens/note_screen.dart
docs/DOKUMENTATION.de.md
docs/DOKUMENTATION.en.md
```

## Unverändert (nicht im ZIP)

`main.dart`, `models/*`, `services/api.dart`, `services/log.dart`, `services/locales.dart`,
`screens/settings_screen.dart`, `components/note_editor/note_suported_edit.dart`, `components/markdown_image_blocker.dart`,
`components/app_version_text.dart`, `components/language_section.dart`, `pubspec.yaml`, alle Android-/iOS-Dateien.

> Die öffentliche Schnittstelle von `AppState` ist gleich geblieben. Deshalb mussten
> `settings_screen.dart`, `main.dart` und die übrigen Dateien nicht angepasst werden.
> `import '../services/store.dart'` funktioniert weiter (`LocalStore`, `LocalData`, `BackupArchive`).

## Verhalten

Es wurde **kein Verhalten geändert**. Bekannte Schwächen sind im Code und in der
Dokumentation als „Bekannte Schwäche“ vermerkt, aber bewusst noch nicht behoben:
N+1-Abfragen in `LocalStore.load()`, Voll-Neuschreiben in `writeData()`,
Backup bei jedem Speichern.

## Prüfen

```bash
flutter pub get
flutter analyze
flutter run
```

Der Code wurde **nicht kompiliert**. Importpfade und Klammern wurden geprüft, aber
`flutter analyze` kann noch Kleinigkeiten melden (z. B. nicht genutzte Imports oder Lints).

Manueller Test nach dem Umbau:

- [ ] App startet, Notizen sind sichtbar
- [ ] Notiz anlegen, bearbeiten, verlassen → wird zum Server gesendet
- [ ] Sync per Ziehen nach unten
- [ ] Aufgaben abhaken, verschachteln, per Drag-and-drop sortieren
- [ ] Anhang hinzufügen (Datei, Bild, Foto, Zeichnung, Audio), öffnen, entfernen
- [ ] Standort hinzufügen und entfernen
- [ ] Notiz verknüpfen und Verknüpfung entfernen
- [ ] Suche in der Notiz (Editor- und Markdown-Modus)
- [ ] Bereich anlegen, Notiz zuordnen, Bereich löschen
- [ ] Ansicht anlegen und bearbeiten
- [ ] Backup-Ordner wählen, Export, automatisches Backup, Import
- [ ] Widget zeigt Notizen, Tippen öffnet die Notiz

---

## README: Projektstruktur ersetzen

In `README.de.md` (Abschnitt „Projektstruktur“) und `README.md` (Abschnitt „Project structure“)
den Codeblock ersetzen durch:

### Deutsch

```
lib/
├── main.dart                 # Einstiegspunkt, Theme, Widget-Links, App-Lebenszyklus
├── models/                   # Datenmodelle (Notiz, Aufgabe, Ansicht, Bereich, Markdown-Parser)
├── state/                    # AppState: Zustand und Einstellungen, koordiniert die Services
├── services/                 # Arbeit im Hintergrund
│   ├── api.dart              #   Memos-REST-API
│   ├── sync_service.dart     #   Senden und Abgleichen mit dem Server
│   ├── backup_service.dart   #   Backup-Ordner, Schreiben, Rotation
│   ├── attachment_service.dart #  Anhang-Dateien
│   ├── widget_service.dart   #   Homescreen-Widget aktualisieren
│   ├── store.dart            #   Einstiegspunkt der lokalen Speicherung
│   └── store/                #   SQLite (Schema, LocalStore) und Backup-Format (ZIP)
├── screens/                  # Bildschirme (Startseite, Notiz, Einstellungen)
├── dialogs/                  # Dialoge (Bereiche, Ansichten, Zeichnen, Notiz verknüpfen)
└── components/                  # Wiederverwendbare Bausteine
    ├── home/                 #   Seitenmenü, Notizkarte, Kartenvorschau
    └── note_editor/          #   Werkzeugleiste, Suche, Anhänge, Standort, Verknüpfungen

android/app/src/main/
├── kotlin/…/                 # MainActivity, Widget (Provider, Service, Aktions-Dialog)
├── res/                      # Layouts, Farben, Themes des Widgets
└── AndroidManifest.xml
```

### English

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
