# Geplante Verzeichnisstruktur

## Ordnerstruktur

```text
lib/
├── main.dart
├── core/        locales.dart, log.dart
├── API/         deine Lösung (api, contract, config, versions/) + api_factory.dart
├── Daten/
│   ├── Modelle/ note, space, saved_view
│   ├── AppDB/   schema, local_store, local_data, store.dart
│   ├── Medien/  attachment_service
│   ├── Sync/    sync_service
│   ├── Backup/  backup_service, backup_archive
│   └── app_state.dart
└── UI/
    ├── Hauptanzeige/  home_screen, home_drawer, note_card, note_preview
    ├── Notiz/         note_screen, toolbar, Anhang-/Standort-/Verknüpfungs-Bereiche, suported_edit
    ├── Einstellungen/ settings_screen, language_section
    ├── Dialoge/       space, view, drawing, memo_search
    ├── Helfer/        task_doc, note_toc, note_media_actions, note_search_bar, theme, …
    └── Widget/        widget_service
```

## Testen

Im Projektverzeichnis ausführen:

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

---

## API-Architektur

Die API wird zentral organisiert und so aufgebaut, dass spätere Änderungen an der Serverkommunikation möglichst unabhängig vom Rest der Anwendung erfolgen können.

```text
API/
├── api.dart
├── api_contract.dart
├── api_config.dart
└── versions/
    ├── api_v1.dart
    └── api_v1_endpoints.dart
```

| Datei | Aufgabe |
| :--- | :--- |
| `api.dart` | Zentraler Zugangspunkt für die gesamte App. |
| `api_contract.dart` | Einheitliche Funktionsdefinitionen, die jede API-Version erfüllen muss. |
| `api_config.dart` | Verwaltung der Serveradresse und Auswahl der API-Version. |
| `api_factory.dart` |`createMemosApi(...)`` ist die einzige Stelle, die eine Version kennt.|
| `api_v1.dart` | Bisherige Serverkommunikation (Version 1). |
| `api_v2.dart` | Zukünftige Serverkommunikation (Version 2). |

### Ziel der API-Struktur

Die übrige Anwendung soll ausschließlich über den zentralen API-Zugangspunkt mit dem Server kommunizieren.

Der `api_contract.dart` definiert dafür eine einheitliche Schnittstelle. Die jeweiligen API-Versionen implementieren diesen Vertrag.

Dadurch bleibt beispielsweise der Sync-Service unabhängig von der verwendeten API-Version. Bei einem Wechsel von API v1 auf API v2 muss somit nicht die gesamte Synchronisierungslogik angepasst werden.

Das Server-JSON-Mapping steckt aber noch in den Modellen (Note.fromServer). Das ist der Rest, den du bei einer v2 anfassen müsstest.

---

## Offen

1. `note_screen.dart` ist noch eine Datei. Die Aufteilung in Ansicht, Editor und Markdown ist ein Umbau am Code, kein Verschieben. Ohne Compiler wollte ich das nicht blind machen.
2. `settings_screen.dart` ist ebenfalls noch eine Datei. Das gilt für die Aufteilung in Abschnitte (Zugang, Backup, Log, Rechte).
3. `Daten/app_state.dart` importiert `UI/Widget/widget_service.dart`. Das ist die einzige Abhängigkeit von Daten zu UI. Das Widget lag bei dir unter UI. Willst du die strikte Regel, verschiebe ich es nach Daten/Widget.