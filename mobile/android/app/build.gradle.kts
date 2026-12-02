import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ---------------------------------------------------------------------------
// Release signing is supplied ONLY through environment variables (CI secrets
// in GitHub Actions, or an exported shell for a local release build). No
// keystore path, alias or password is committed, and `key.properties` is no
// longer read: a file on disk is one more place for key material to leak.
//
//   ANDROID_KEYSTORE_PATH      absolute path to the .jks/.keystore on the build host
//   ANDROID_KEYSTORE_PASSWORD  keystore password
//   ANDROID_KEY_ALIAS          upload key alias
//   ANDROID_KEY_PASSWORD       key password
//   ANDROID_KEYSTORE_TYPE      optional: JKS or PKCS12 (auto-detected when unset)
//
// With none of them set the release artifact is left UNSIGNED (CI uses this to
// compile-check R8 without secrets). A partial set is a configuration error:
// building a half-signed release is never intended.
// ---------------------------------------------------------------------------
val releaseSigningEnv: Map<String, String?> = mapOf(
    "ANDROID_KEYSTORE_PATH" to System.getenv("ANDROID_KEYSTORE_PATH"),
    "ANDROID_KEYSTORE_PASSWORD" to System.getenv("ANDROID_KEYSTORE_PASSWORD"),
    "ANDROID_KEY_ALIAS" to System.getenv("ANDROID_KEY_ALIAS"),
    "ANDROID_KEY_PASSWORD" to System.getenv("ANDROID_KEY_PASSWORD"),
)
val missingReleaseSigningEnv: Set<String> =
    releaseSigningEnv.filterValues { it.isNullOrBlank() }.keys
val hasReleaseSigning: Boolean = missingReleaseSigningEnv.isEmpty()
val releaseTaskRequested: Boolean = gradle.startParameter.taskNames.any {
    it.contains("Release", ignoreCase = true)
}

if (releaseTaskRequested &&
    !hasReleaseSigning &&
    missingReleaseSigningEnv.size < releaseSigningEnv.size
) {
    throw GradleException(
        "Release signing is partially configured; missing: " +
            missingReleaseSigningEnv.joinToString(", ") +
            ". Set all four variables or none (an unsigned build is only for compile checks).",
    )
}

// Optional CI override so the store build number can be bumped without editing
// pubspec.yaml. The default stays the pubspec value (`version: 2.0.0+1` → 1).
val versionCodeOverride: Int? = System.getenv("VERSION_CODE")?.trim()?.toIntOrNull()

android {
    namespace = "com.u3set.mobile"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.u3set.mobile"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml, unless VERSION_CODE is set in
        // the environment. When using split APKs, 1000 * ABI_VERSION is added
        // automatically by Flutter; an AAB uses this value as-is.
        versionCode = versionCodeOverride ?: flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(releaseSigningEnv.getValue("ANDROID_KEYSTORE_PATH")!!)
                storePassword = releaseSigningEnv["ANDROID_KEYSTORE_PASSWORD"]
                keyAlias = releaseSigningEnv["ANDROID_KEY_ALIAS"]
                keyPassword = releaseSigningEnv["ANDROID_KEY_PASSWORD"]
                // Unset (null) keeps AGP's own detection, so both JKS and the
                // PKCS12 keystore `keytool` creates by default in JDK 17 work.
                storeType = System.getenv("ANDROID_KEYSTORE_TYPE")?.takeIf { it.isNotBlank() }
            }
        }
    }

    buildTypes {
        release {
            // No debug-key fallback: without the environment above the AAB is
            // unsigned, and Play rejects it instead of shipping a debug signature.
            signingConfig = signingConfigs.findByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
