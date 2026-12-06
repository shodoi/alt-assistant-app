import org.gradle.api.GradleException
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.isFile) {
        keystorePropertiesFile.inputStream().use { load(it) }
    }
}

fun resolveReleaseConfigValue(propertyKey: String, envKey: String): String? {
    val envValue = System.getenv(envKey)?.trim()?.takeIf { it.isNotEmpty() }
    if (envValue != null) {
        return envValue
    }
    return keystoreProperties.getProperty(propertyKey)?.trim()?.takeIf { it.isNotEmpty() }
}

val configuredApplicationId =
    resolveReleaseConfigValue("applicationId", "ANDROID_APPLICATION_ID")
        ?: "com.shodoi.alt_assistant_app"

val releaseStorePath = resolveReleaseConfigValue("storeFile", "ANDROID_KEYSTORE_PATH")
val releaseStorePassword = resolveReleaseConfigValue("storePassword", "ANDROID_KEYSTORE_PASSWORD")
val releaseKeyAlias = resolveReleaseConfigValue("keyAlias", "ANDROID_KEY_ALIAS")
val releaseKeyPassword = resolveReleaseConfigValue("keyPassword", "ANDROID_KEY_PASSWORD")

val releaseStoreFile = releaseStorePath?.let { path ->
    val appRelativeOrAbsolute = file(path)
    if (appRelativeOrAbsolute.isAbsolute || appRelativeOrAbsolute.exists()) {
        appRelativeOrAbsolute
    } else {
        rootProject.file(path)
    }
}

val missingReleaseSigningKeys = listOfNotNull(
    if (releaseStorePath == null) "storeFile / ANDROID_KEYSTORE_PATH" else null,
    if (releaseStorePassword == null) "storePassword / ANDROID_KEYSTORE_PASSWORD" else null,
    if (releaseKeyAlias == null) "keyAlias / ANDROID_KEY_ALIAS" else null,
    if (releaseKeyPassword == null) "keyPassword / ANDROID_KEY_PASSWORD" else null,
)

val hasCompleteReleaseSigningConfig =
    missingReleaseSigningKeys.isEmpty() && releaseStoreFile?.isFile == true

android {
    namespace = "com.example.my_alt_generator"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = configuredApplicationId
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasCompleteReleaseSigningConfig) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            ndk {
                abiFilters.clear()
                abiFilters.add("arm64-v8a")
            }
        }
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
    }
}

val appTaskPrefix = if (project.path == ":") ":" else "${project.path}:"
val releaseBuildTaskNames = setOf(
    "assembleRelease",
    "bundleRelease",
    "installRelease",
    "packageRelease",
    "packageReleaseBundle",
    "signReleaseBundle",
    "validateSigningRelease",
)

gradle.taskGraph.whenReady {
    val isReleaseBuildRequested = allTasks.any { task ->
        task.path.startsWith(appTaskPrefix) &&
            (task.name in releaseBuildTaskNames ||
                (task.name.endsWith("Release") &&
                    (task.name.startsWith("assemble") ||
                        task.name.startsWith("bundle") ||
                        task.name.startsWith("package") ||
                        task.name.startsWith("install"))))
    }
    if (isReleaseBuildRequested && !hasCompleteReleaseSigningConfig) {
        val reasons = listOfNotNull(
            if (missingReleaseSigningKeys.isNotEmpty()) {
                "Missing signing properties/env vars: ${missingReleaseSigningKeys.joinToString(", ")}"
            } else {
                null
            },
            if (releaseStorePath != null && releaseStoreFile?.isFile != true) {
                "Keystore file not found: ${releaseStoreFile?.path ?: releaseStorePath}"
            } else {
                null
            },
        ).joinToString("; ")
        throw GradleException(
            "Release signing is not configured ($reasons). " +
                "Provide android/key.properties (see android/key.properties.example) " +
                "or set ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD, " +
                "ANDROID_KEY_ALIAS, and ANDROID_KEY_PASSWORD."
        )
    }
}

dependencies {
    implementation("androidx.exifinterface:exifinterface:1.4.1")

    testImplementation("junit:junit:4.13.2")
    testImplementation("androidx.test:core:1.7.0")
    testImplementation("org.robolectric:robolectric:4.16")
}

flutter {
    source = "../.."
}
