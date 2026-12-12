# Geplante Verzeichnisstruktur

## Hauptordner bleiben

```text
lib/
├── main.dart
│
├── UI/
│   ├── Hauptanzeige/
│   ├── Notizen/
│   ├── Einstellungen/
│   ├── Helfer/
│   └── Widget/
│
├── Daten/
│   ├── AppDB/
│   ├── Medien/
│   └── Sync/
│
└── API/
    ├── api.dart
    ├── api_contract.dart
    └── versions/
        ├── api_v1.dart
        └── api_v2.dart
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

## 1. Aufteilung der bestehenden Dateien

| Bisherige Datei / Ordner | Neuer Speicherort |
| :--- | :--- |
| `screens/home_screen.dart` | `UI/Hauptanzeige/` |
| `components/home/*` | `UI/Hauptanzeige/` |
| `screens/note_screen.dart` | `UI/Notizen/` |
| `components/note_editor/*` | `UI/Notizen/Editor/` |
| `screens/settings_screen.dart` | `UI/Einstellungen/` |
| `components/language_section.dart` | `UI/Einstellungen/` |
| `dialogs/*` | `UI/Helfer/Dialoge/` |
| `components/show_message.dart` | `UI/Helfer/` |
| `components/menu_helpers.dart` | `UI/Helfer/` |
| `services/store/*` | `Daten/AppDB/` |
| `services/attachment_service.dart` | `Daten/Medien/` |
| `services/sync_service.dart` | `Daten/Sync/` |
| `services/backup_service.dart` | `Daten/Backup/` |
| `services/api.dart` | `API/` |
| `state/app_state.dart` | `UI/Helfer/` |
| `models/*` | `Daten/Modell/` |

---

## 2. API-Architektur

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
| `api_v1.dart` | Bisherige Serverkommunikation (Version 1). |
| `api_v2.dart` | Zukünftige Serverkommunikation (Version 2). |

### Ziel der API-Struktur

Die übrige Anwendung soll ausschließlich über den zentralen API-Zugangspunkt mit dem Server kommunizieren.

Der `api_contract.dart` definiert dafür eine einheitliche Schnittstelle. Die jeweiligen API-Versionen implementieren diesen Vertrag.

Dadurch bleibt beispielsweise der Sync-Service unabhängig von der verwendeten API-Version. Bei einem Wechsel von API v1 auf API v2 muss somit nicht die gesamte Synchronisierungslogik angepasst werden.

---

## 3. Grundprinzip der neuen Struktur

Die Anwendung wird in drei zentrale Bereiche aufgeteilt:

* **UI:** Benutzeroberfläche, Bildschirme und UI-Hilfsfunktionen.
* **Daten:** Datenbank, Modelle, Medien, Backups und Synchronisierung.
* **API:** Zentrale und versionsunabhängige Kommunikation mit dem Server.

Ziel ist eine klare Trennung der Verantwortlichkeiten, eine bessere Wartbarkeit und eine einfachere Erweiterbarkeit der Anwendung.
