import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Assinatura de release: a mesma chave de upload do AraraShield (Artemis App
// Studio). Localmente vem de android/key.properties (fora do git); no CI, das
// variáveis ANDROID_KEYSTORE_PATH, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD e
// ANDROID_STORE_PASSWORD (secrets do repositório). Sem nenhuma das duas, o
// release sai com a chave de debug.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
fun signingValue(prop: String, env: String): String? =
    (keystoreProperties[prop] as String?) ?: System.getenv(env)?.takeIf { it.isNotBlank() }

val releaseStoreFile: File? = signingValue("storeFile", "ANDROID_KEYSTORE_PATH")?.let { f ->
    listOf(file(f), rootProject.file(f), rootProject.file("app/$f")).firstOrNull { it.exists() }
}

android {
    namespace = "br.com.araramail"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "br.com.araramail"
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Retorno do login OAuth (br.com.araramail:/oauth).
        manifestPlaceholders["appAuthRedirectScheme"] = "br.com.araramail"
    }

    signingConfigs {
        if (releaseStoreFile != null) {
            create("release") {
                storeFile = releaseStoreFile
                keyAlias = signingValue("keyAlias", "ANDROID_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "ANDROID_KEY_PASSWORD")
                storePassword = signingValue("storePassword", "ANDROID_STORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Tema AppCompat da janela: o diálogo de biometria (local_auth) quebra sem ele no Android 7/8.
    implementation("androidx.appcompat:appcompat:1.7.0")
}

flutter {
    source = "../.."
}
