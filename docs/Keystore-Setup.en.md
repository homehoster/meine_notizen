# Android Release Signing (Keystore Setup)

To ensure app updates on Android work smoothly, all builds (Laptop 1, Laptop 2, and GitHub Actions) must be created using the same signing key. Otherwise, Android will block the installation (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`).
  
## 1. Create a Keystore Once

Generate the key on your primary machine using PowerShell:

```powershell
cd Path\to\your\keyfolder
keytool -genkey -v -keystore .\app-dev-key.p12 -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 -alias devkey
```
* **Backup:** Store the `.p12` file along with its passwords securely in a password manager and copy it locally to all other development machines.
* **Git Protection:** Add `*.p12`, `*.jks`, `*.keystore`, and `key.properties` to your `.gitignore` file so they are never committed to the repository.

## 2. Local Configuration (Laptop 1 & Laptop 2)

Create the local file `android/key.properties` on each development machine:

```properties
storePassword=YOUR_PASSWORD
keyPassword=YOUR_PASSWORD
keyAlias=devkey
storeFile=Path\\to\\your\\keyfolder\\app-dev-key.p12
```
## 3. Gradle Integration (`android/app/build.gradle.kts`)

Update the build script to read `key.properties` locally and environment variables on GitHub:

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
        // If no key is available, it uses the local debug.keystore
        // Risk: In case of a new key, Android cannot install an update
        release {
            val hasReleaseKey = signingConfigs.getByName("release").storeFile != null
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                println("WARN: No release keystore found – using debug signature as fallback - check android/app/build.gradle.kts")
                signingConfigs.getByName("debug")
            }
        }
    }
```

## 4. Set Up GitHub Actions

### A) Convert Keystore to Base64 (PowerShell)
```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("Path\to\your\keyfolder\app-dev-key.p12")) | Set-Clipboard
```

### B) Add Repository Secrets
Navigate to **Settings → Secrets and variables → Actions** and add the following secrets:
* `KEYSTORE_BASE64`: Content from your clipboard
* `STORE_PASSWORD`: Keystore password
* `KEY_PASSWORD`: Alias password
* `KEY_ALIAS`: `devkey`

### C) Add Workflow Steps (`.github\workflows\release-apk.yml`)
```yaml
- name: Decode Keystore
  run: echo "${{ secrets.KEYSTORE_BASE64 }}" | base64 --decode > ${{ runner.temp }}/app-dev-key.p12

- name: Build Release APK
  env:
    STORE_FILE: ${{ runner.temp }}/app-dev-key.p12
    STORE_PASSWORD: ${{ secrets.STORE_PASSWORD }}
    KEY_PASSWORD: ${{ secrets.KEY_PASSWORD }}
    KEY_ALIAS: ${{ secrets.KEY_ALIAS }}
  run: flutter build apk --release
```

## 5. Checklist for Updates
1. **One-Time Migration:** If an older version of the app signed with a different keystore is already installed, back up your data first (e.g., JSON export), uninstall the old app, and install the newly signed version.
2. **Identical Signature:** From now on, exclusively use `app-dev-key.p12` for all builds.
3. **Increment Build Number:** Before every new release, increase the number after the `+` in `pubspec.yaml` (e.g., `version: 1.1.0+3`).
4. **Consistent Build Type:** Always use the same build method (either consistently `--split-per-abi` or consistently standard APK).
