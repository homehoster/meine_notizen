# 📘 Git-Kurzanleitung (GitHub & Gitea)

Diese Anleitung beschreibt die wichtigsten Git-Abläufe für dieses Projekt – abgestimmt auf die beiden konfigurierten Server **`github`** (GitHub) und **`origin`** (Gitea).

## Inhaltsverzeichnis

1. [Remote-Git nach Lokal kopieren (Klonen & Aktualisieren)](#1-remote-git-nach-lokal-kopieren-klonen--aktualisieren)
2. [Lokales Git nach Remote kopieren (Commit & Push)](#2-lokales-git-nach-remote-kopieren-commit--push)
3. [Git-Ziel ändern oder verwalten (Gitea & GitHub)](#3-git-ziel-ändern-oder-verwalten-gitea--github)
4. [Branch erstellen und nach Remote kopieren](#4-branch-erstellen-und-nach-remote-kopieren)
5. [Branches vergleichen und wechseln](#5-branches-vergleichen-und-wechseln)
6. [Branch mergen und anschließend löschen](#6-branch-mergen-und-anschließend-löschen)
7. [Git Tags & Releases (Automatischer APK-Build)](#7-git-tags--releases-automatischer-apk-build)

---

## 1. Remote-Git nach Lokal kopieren (Klonen & Aktualisieren)

### Projekt komplett neu herunterladen (Klonen)
Lädt das gesamte Repository inklusive Historie in einen neuen lokalen Ordner herunter:

```bash
# Von GitHub klonen
git clone https://github.com

# Oder von Gitea klonen
git clone https://cloudzuhause.de
```

### Bestehendes lokales Projekt aktualisieren
Holt die neuesten Änderungen vom Server und führt sie mit deinem aktuellen lokalen Branch zusammen:

```bash
# Änderungen von GitHub holen
git pull github main

# Änderungen von Gitea (origin) holen
git pull origin main
```

### ⚠️ Force-Befehl: Lokalen Stand komplett durch Remote überschreiben
Wenn du lokal etwas kaputt gemacht hast und deinen Rechner **exakt auf den Stand vom Server** zurücksetzen willst (alle ungespeicherten und lokalen Änderungen gehen dabei verloren!):

```bash
git fetch github
git reset --hard github/main
```

---

## 2. Lokales Git nach Remote kopieren (Commit & Push)

### Änderungen speichern und hochladen
Git arbeitet in drei Schritten: Dateien vormerken (`add`), lokal als Paket sichern (`commit`) und auf den Server hochladen (`push`).

```bash
# 1. Alle geänderten Dateien vormerken
git add .

# 2. Änderungen mit Beschreibung lokal speichern
git commit -m "Kurze Beschreibung der Änderungen"

# 3. Auf GitHub hochladen
git push github main

# 4. Optional: Auch auf Gitea (origin) hochladen
git push origin main
```

### ⚠️ Force-Befehl: Remote-Stand mit lokalem Stand überschreiben
Wenn du lokal einen Commit rückgängig gemacht oder geändert hast und der Server deinen Push ablehnt, erzwingst du das Überschreiben des Servers:

```bash
# Sicherere Variante (bricht ab, falls jemand anderes inzwischen gepusht hat)
git push --force-with-lease github main

# Radikale Variante (überschreibt den Server bedingungslos)
git push -f github main
```

---

## 3. Git-Ziel ändern oder verwalten (Gitea & GitHub)

### Aktuelle Ziele (Remotes) anzeigen
Zeigt alle hinterlegten Server-Adressen und ihre Kurznamen an:

```bash
git remote -v
```

### Neues Ziel hinzufügen oder URL ändern
Du kannst beliebig viele Server parallel verwalten (z. B. `github` und `origin` für Gitea):

```bash
# Ein neues Ziel hinzufügen (z. B. unter dem Namen "gitea")
git remote add gitea https://cloudzuhause.de

# Die Adresse eines bestehenden Ziels ändern (z. B. für "origin")
git remote set-url origin https://cloudzuhause.de

# Ein Ziel aus der lokalen Konfiguration entfernen
git remote remove origin
```

### ⚠️ Force-Befehl: Gesamtes lokales Projekt auf ein neues Ziel spiegeln
Wenn du ein komplett leeres Repository auf einem neuen Server mit allen Branches und Tags deines lokalen Repos überschreiben willst:

```bash
git push --mirror https://cloudzuhause.de
```

---

## 4. Branch erstellen und nach Remote kopieren

### Neuen Branch erstellen und auf den Server laden
Ein Branch ist ein isolierter Arbeitsbereich, um neue Funktionen zu testen, ohne den stabilen `main`-Branch zu gefährden.

```bash
# 1. Neuen Branch erstellen und direkt hineinwechseln
git checkout -b mein-test-branch

# 2. Änderungen auf dem neuen Branch speichern
git add .
git commit -m "Test-Änderungen im neuen Branch"

# 3. Neuen Branch erstmals auf GitHub hochladen und verknüpfen (-u)
git push -u github mein-test-branch
```
*(Durch `-u` merkt sich Git das Ziel – danach reicht auf diesem Branch ein einfaches `git push`.)*

### ⚠️ Force-Befehl: Bestehenden Branch auf einen anderen Stand zwingen
Falls ein Branch-Name bereits existiert und du ihn lokal oder auf dem Server hart auf deinen aktuellen Stand umbiegen willst:

```bash
# Lokalen Branch neu erstellen oder auf aktuellen Stand überschreiben (-B)
git checkout -B mein-test-branch

# Remote-Branch hart mit lokalem Stand überschreiben
git push -f github mein-test-branch
```

---

## 5. Branches vergleichen und wechseln

### Vorhandene Branches anzeigen
```bash
git branch      # Nur lokale Branches (* markiert den aktiven Branch)
git branch -r   # Nur Remote-Branches auf den Servern
git branch -a   # Alle Branches (lokal + Remote)
```

### Zwischen Branches wechseln
```bash
git checkout main
# oder
git checkout mein-test-branch
```

### Branches miteinander vergleichen
Zeigt, welche Commits oder Code-Zeilen sich zwischen zwei Branches unterscheiden:

```bash
# Zeigt Commits, die in "mein-test-branch" sind, aber noch nicht in "main"
git log main..mein-test-branch --oneline

# Zeigt die genauen Code-Unterschiede (Diff) zwischen beiden Branches
git diff main..mein-test-branch

# Zeigt nur die Liste der geänderten Dateinamen
git diff --name-only main..mein-test-branch
```

### ⚠️ Force-Befehl: Branch wechseln und ungespeicherte Änderungen verwerfen
Normalerweise blockiert Git den Wechsel, wenn du ungespeicherte Änderungen hast, die überschrieben würden. Mit `-f` verwirfst du diese sofort:

```bash
git checkout -f main
```

---

## 6. Branch mergen und anschließend löschen

### Erfolgreichen Branch in `main` zusammenführen (Merge)
Wechsle immer zuerst in den **Ziel-Branch** (`main`) und hole dir dann die Änderungen aus dem Test-Branch:

```bash
# 1. Auf main wechseln und sicherstellen, dass er aktuell ist
git checkout main
git pull github main

# 2. Änderungen aus dem Test-Branch in main übernehmen
git merge mein-test-branch

# 3. Aktualisierten main auf GitHub hochladen
git push github main
```

### Branch nach dem Merge aufräumen (Löschen)
```bash
# 1. Branch lokal löschen
git branch -d mein-test-branch

# 2. Branch auf GitHub löschen
git push github --delete mein-test-branch

# 3. Veraltete Remote-Verweise lokal bereinigen
git fetch --all --prune
```

### ⚠️ Force-Befehle: Merge abbrechen oder ungemergten Branch löschen
* **Wenn beim Mergen Konflikte auftreten und du sofort abbrechen willst:**
  ```bash
  git merge --abort
  ```
* **Wenn ein Test gescheitert ist und du den Branch löschen willst, obwohl er NICHT gemerged wurde** (großes `-D` erzwingt das Löschen):
  ```bash
  git branch -D mein-test-branch
  ```
* **Remote-Branch auf dem Server löschen (ist immer endgültig):**
  ```bash
  git push github --delete mein-test-branch
  ```

---

## 7. Git Tags & Releases (Automatischer APK-Build)

### Vorhandene Tags anzeigen
Zeigt alle gesetzten Versions-Markierungen in deinem Projekt an:

```bash
git tag
```

### Neuen Release-Tag erstellen und hochladen
Ein Tag markiert einen festen Stand im Code (z. B. eine fertige App-Version). Durch das Pushen eines Tags mit führendem `v` startet auf GitHub automatisch der **GitHub Actions Workflow** (`.github/workflows/release-apk.yml`), baut die APK und erstellt ein Release.

```bash
# 1. Sicherstellen, dass alle Änderungen auf main gepusht sind
git checkout main
git push github main

# 2. Neuen Versions-Tag erstellen
git tag v0.2.2

# 3. Tag auf GitHub hochladen (löst den automatischen APK-Build aus)
git push github v0.2.2
```

### Tag wieder löschen (falls vertippt)
```bash
# Lokal löschen
git tag -d v0.2.2

# Auf GitHub löschen
git push github --delete v0.2.2
```

### ⚠️ Force-Befehl: Bestehenden Tag auf neueren Commit verschieben
Wenn ein Release-Build fehlgeschlagen ist und du nach einem Fix denselben Versions-Tag (z. B. `v0.2.2`) erneut verwenden willst, verschiebst du den Tag hart auf deinen aktuellen Commit und stößt den Build neu an:

```bash
# Tag lokal auf den aktuellen Stand erzwingen (-f)
git tag -f v0.2.2

# Tag auf GitHub überschreiben (-f) – startet den Build neu
git push -f github v0.2.2
```
Verwende Code mit Vorsicht.
Soll ich dir diese Anleitung auch direkt als fertige, herunterladbare GIT_ANLEITUNG.md-Datei generieren?
KI-Antworten können Fehler enthalten. Weitere Informationen
Git Tags / Releases
07:38
Hier ist das eigenständige Kapitel Git Tags & Releases zum direkten Kopieren und Einfügen in deine bestehende Anleitung:
markdown
## 7. Git Tags & Releases (Automatischer APK-Build)

### Was ist ein Git Tag?
Ein Tag ist ein festes Lesezeichen auf einem bestimmten Commit (z. B. `v0.2.2` für eine fertige App-Version). Im Gegensatz zu einem Branch wandert ein Tag bei neuen Commits nicht mit. In diesem Projekt startet jeder gepushte Tag mit führendem `v` automatisch den **GitHub Actions Workflow** (`.github/workflows/release-apk.yml`), der die Android-APK baut und als GitHub Release veröffentlicht.

### Vorhandene Tags anzeigen
```bash
# Alle lokalen Tags auflisten
git tag

# Alle Tags vom Server holen
git fetch github --tags
```

### Neuen Release-Tag erstellen und hochladen
```bash
# 1. Sicherstellen, dass alle Änderungen auf main gepusht sind
git checkout main
git push github main

# 2. Neuen Versions-Tag auf dem aktuellen Commit erstellen
git tag v0.2.2

# 3. Tag auf GitHub hochladen (startet den automatischen APK-Build)
git push github v0.2.2
```
*(Tipp: Passe vor dem Taggen in der `pubspec.yaml` unter `version: 0.2.2+3` auch die Versionsnummer der App an, damit Android die neue APK sauber als Update erkennt.)*

### Pre-Release veröffentlichen & Release Notes anpassen

* **Automatisch als Pre-Release (über den Tag-Namen):**  
  Wenn im Workflow `prerelease: ${{ contains(github.ref_name, '-') }}` hinterlegt ist, wird jeder Tag mit einem Bindestrich automatisch als Vorabversion (*Pre-Release*) markiert – und überschreibt nicht die stabile *Latest*-Version:
  ```bash
  git tag v0.2.2-beta.1
  git push github v0.2.2-beta.1
  ```
* **Nachträglich auf GitHub bearbeiten:**  
  Öffne auf GitHub **Releases**, klicke beim gewünschten Release oben rechts auf das **Stift-Symbol (Edit)**, passe den Beschreibungstext (*Release Notes*) an und setze unten bei Bedarf den Haken bei **`Set as a pre-release`**.

### Tag wieder löschen (z. B. bei Tippfehler)
```bash
# 1. Tag lokal löschen
git tag -d v0.2.2

# 2. Tag auf GitHub löschen
git push github --delete v0.2.2
```
*(Hinweis: Das Löschen eines Tags entfernt auf GitHub nur den Tag – ein bereits erstelltes Release unter „Releases“ musst du bei Bedarf zusätzlich kurz in der GitHub-Weboberfläche löschen.)*

### ⚠️ Force-Befehle: Bestehenden Tag verschieben oder alle Tags erzwingen
* **Bestehenden Tag auf einen neueren Commit verschieben** (z. B. wenn der automatische Build fehlgeschlagen ist und du nach einem Fix dieselbe Versionsnummer erneut bauen lassen willst):
  ```bash
  # Tag lokal auf den aktuellen Commit erzwingen (-f)
  git tag -f v0.2.2

  # Tag auf GitHub hart überschreiben (-f) – startet den Workflow erneut
  git push -f github v0.2.2
  ```
* **Alle lokalen Tags auf einmal zum Server hochladen / überschreiben:**
  ```bash
  git push -f github --tags
  ```