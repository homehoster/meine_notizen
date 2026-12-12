import 'package:sqflite/sqflite.dart';

/// Aktuelle Version des SQLite-Schemas.
///
/// Wird an `openDatabase(version: …)` übergeben. Sobald sich Tabellen ändern,
/// muss die Version erhöht und in `openDatabase` ein `onUpgrade` ergänzt
/// werden. Das Android-Widget (`NoteWidgetService.kt`) liest die Tabellen
/// `notes` und `widget_ids` direkt – Änderungen daran auch dort nachziehen.
const localSchemaVersion = 1;

/// Legt alle Tabellen für eine neue Datenbank an (`onCreate`).
///
/// Übersicht:
///  - `meta`                 – reserviert für Schlüssel/Wert-Metadaten
///  - `notes`                – Notizen inkl. Sync-Zustand (dirty, deleted, …)
///  - `attachments`          – Anhänge, die der Server kennt (+ lokaler Cache)
///  - `pending_attachments`  – Dateien, die noch hochgeladen werden müssen
///  - `relations`            – Verknüpfungen zwischen Notizen
///  - `saved_views`          – lokale Filteransichten (JSON)
///  - `spaces`               – Memos-Bereiche (JSON, Offline-Cache)
///  - `widget_ids`           – Notizen, die das Widget anzeigt
///  - `sync_state`           – Serverversion, Spaces-Unterstützung usw.
Future<void> createLocalSchema(Database db, int version) async {
  await db.execute(
    'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  );
  await db.execute('''
      CREATE TABLE notes (
        id TEXT PRIMARY KEY,
        content TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        server_updated_at TEXT,
        pinned INTEGER NOT NULL DEFAULT 0,
        dirty INTEGER NOT NULL DEFAULT 0,
        deleted INTEGER NOT NULL DEFAULT 0,
        state TEXT NOT NULL DEFAULT 'normal',
        visibility TEXT NOT NULL DEFAULT 'PRIVATE',
        visibility_before_space TEXT,
        space TEXT,
        tags_json TEXT NOT NULL DEFAULT '[]',
        location_json TEXT,
        dirty_fields_json TEXT NOT NULL DEFAULT '[]',
        local_revision INTEGER NOT NULL DEFAULT 0,
        server_revision TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        last_sync_attempt_at TEXT,
        last_sync_error TEXT
      )
    ''');
  await db.execute('''
      CREATE TABLE attachments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_uid TEXT UNIQUE,
        note_id TEXT NOT NULL,
        filename TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        size INTEGER NOT NULL DEFAULT 0,
        local_path TEXT,
        sha256 TEXT,
        transfer_status TEXT NOT NULL DEFAULT 'missing',
        storage_type TEXT NOT NULL DEFAULT 'LOCAL',
        last_used_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY(note_id) REFERENCES notes(id) ON DELETE CASCADE
      )
    ''');
  await db.execute('CREATE INDEX idx_attachments_note ON attachments(note_id)');
  await db.execute(
    'CREATE INDEX idx_attachments_status ON attachments(transfer_status)',
  );
  await db.execute('''
      CREATE TABLE pending_attachments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        note_id TEXT NOT NULL,
        local_path TEXT NOT NULL,
        filename TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        size INTEGER NOT NULL DEFAULT 0,
        sha256 TEXT,
        upload_status TEXT NOT NULL DEFAULT 'pending',
        uploaded_uid TEXT,
        upload_attempt_count INTEGER NOT NULL DEFAULT 0,
        last_attempt_at TEXT,
        last_error TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY(note_id) REFERENCES notes(id) ON DELETE CASCADE
      )
    ''');
  await db.execute('''
      CREATE TABLE relations (
        memo_id TEXT NOT NULL,
        related_memo_id TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'REFERENCE',
        memo_snippet TEXT,
        related_memo_snippet TEXT,
        PRIMARY KEY(memo_id, related_memo_id, type),
        FOREIGN KEY(memo_id) REFERENCES notes(id) ON DELETE CASCADE
      )
    ''');
  await db.execute(
    'CREATE TABLE saved_views (id TEXT PRIMARY KEY, data_json TEXT NOT NULL, updated_at TEXT NOT NULL)',
  );
  await db.execute(
    'CREATE TABLE spaces (name TEXT PRIMARY KEY, data_json TEXT NOT NULL, updated_at TEXT NOT NULL)',
  );
  await db.execute(
    'CREATE TABLE widget_ids (note_id TEXT PRIMARY KEY, FOREIGN KEY(note_id) REFERENCES notes(id) ON DELETE CASCADE)',
  );
  await db.execute(
    'CREATE TABLE sync_state (key TEXT PRIMARY KEY, value TEXT, updated_at TEXT NOT NULL)',
  );
}
