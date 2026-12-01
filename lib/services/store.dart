// Einstiegspunkt für die lokale Speicherung.
//
// Die eigentliche Implementierung liegt im Unterordner `store/`. Diese Datei
// exportiert nur die öffentlichen Typen, damit bestehende Imports
// (`import '../services/store.dart';`) unverändert weiterfunktionieren.
//
//   store/local_data.dart     – Momentaufnahme aller geladenen Daten
//   store/schema.dart         – SQLite-Tabellen (Schema-Version 1)
//   store/local_store.dart    – Lesen/Schreiben, Sync-Status, Anhang-Cache
//   store/backup_archive.dart – ZIP-Export und -Import (Backup-Format)
export 'store/backup_archive.dart';
export 'store/local_data.dart';
export 'store/local_store.dart';
