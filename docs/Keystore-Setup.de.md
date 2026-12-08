# Android Release-Signatur (Keystore-Setup)
  
Damit App-Updates auf Android reibungslos funktionieren, müssen alle Builds (Laptop 1, Laptop 2 und GitHub Actions) mit demselben Signaturschlüssel erstellt werden. Andernfalls blockiert Android die Installation (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`).

## 1. Keystore einmalig erstellen

Erstelle den Schlüssel auf dem Hauptrechner per PowerShell:

```powershell
cd Pfad\zu\deinem\Keyordner
keytool -genkey -v -keystore .\app-dev-key.p12 -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 -alias devkey
```
* **Backup:** Speichere die `.p12`-Datei inklusive Passwörtern sicher im Passwortmanager und kopiere sie lokal auf alle weiteren Entwicklungsrechner.
* **Git-Schutz:** Trage `*.p12`, `*.jks`, `*.keystore` und `key.properties` in die `.gitignore` ein, damit sie niemals ins Repository gelangen.

## 2. Lokale Konfiguration (Laptop 1 & Laptop 2)

Erstelle auf jedem Entwicklungsrechner die lokale Datei `android/key.properties`:

```properties
storePassword=DEIN_PASSWORT
keyPassword=DEIN_PASSWORT
keyAlias=devkey
storeFile=Pfad\\zu\\deinem\\Keyordner\\app-dev-key.p12
```
## 3. Gradle-Anbindung (`android/app/build.gradle.kts`)

Passe das Build-Skript so an, dass es lokal die `key.properties` und auf GitHub die Umgebungsvariablen ausliest:

```kotlin
import java.util.Properties
import java.io.FileInputStream

plugins {
    [...]
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {

    //
    namespace ...
    compileSdk ...
    ndkVersion ...
    compileOptions ...
    defaultConfig ...
    //

    signingConfigs {
        create("release") {
            val storeFilePath = keystoreProperties.getProperty("storeFile") ?: System.getenv("STORE_FILE")
            if (storeFilePath != null && file(storeFilePath).exists()) {
                keyAlias = keystoreProperties.getProperty("keyAlias") ?: System.getenv("KEY_ALIAS")
                keyPassword = keystoreProperties.getProperty("keyPassword") ?: System.getenv("KEY_PASSWORD")
                storePassword = keystoreProperties.getProperty("storePassword") ?: System.getenv("STORE_PASSWORD")
                storeFile = file(storeFilePath)
            }
        }
    }

    buildTypes {
        // if no key availibe it use the local debug.keystore
        // risk: in case of a new key Android cannot install a update
        release {
            val hasReleaseKey = signingConfigs.getByName("release").storeFile != null
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                println("WARN: no release-keystore found – use debug-signatur as fallback - look at android/app/build.gradle.kts")
                signingConfigs.getByName("debug")
            }
        }
    }
```

## 4. GitHub Actions einrichten

### A) Keystore in Base64 umwandeln (PowerShell)
```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("Pfad\zu\deinem\Keyordner\app-dev-key.p12")) | Set-Clipboard
```

### B) Repository Secrets hinterlegen
Lege unter **Settings → Secrets and variables → Actions** folgende Secrets an:
* `KEYSTORE_BASE64`: Inhalt aus der Zwischenablage
* `STORE_PASSWORD`: Passwort des Keystores
* `KEY_PASSWORD`: Passwort des Alias
* `KEY_ALIAS`: `devkey`

### C) Workflow-Schritte ergänzen (`.github\workflows\release-apk.yml`)
```yaml
- name: Keystore dekodieren
  run: echo "${{ secrets.KEYSTORE_BASE64 }}" | base64 --decode > ${{ runner.temp }}/app-dev-key.p12

- name: Release APK bauen
  env:
    STORE_FILE: ${{ runner.temp }}/app-dev-key.p12
    STORE_PASSWORD: ${{ secrets.STORE_PASSWORD }}
    KEY_PASSWORD: ${{ secrets.KEY_PASSWORD }}
    KEY_ALIAS: ${{ secrets.KEY_ALIAS }}
  run: flutter build apk --release
```

## 5. Checkliste für Updates
1. **Einmaliger Wechsel:** Falls bereits eine ältere App-Version mit einem anderen Keystore installiert ist, vorher Daten sichern (z. B. JSON-Export), alte App deinstallieren und die neu signierte Version installieren.
2. **Identische Signatur:** Ab sofort für alle Builds ausschließlich `app-dev-key.p12` verwenden.
3. **Build-Nummer erhöhen:** Vor jedem neuen Release die Zahl hinter dem `+` in der `pubspec.yaml` hochzählen (z. B. `version: 1.1.0+3`).
4. **Gleiche Build-Art:** Durchgehend dieselbe Methode nutzen (entweder immer `--split-per-abi` oder immer Standard-APK).