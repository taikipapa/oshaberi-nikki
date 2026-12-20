import java.security.KeyStore
import java.security.MessageDigest
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.daitaina.oshaberinikki"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.daitaina.oshaberinikki"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        manifestPlaceholders["adMobAppId"] = "ca-app-pub-3940256099942544~3347511713"
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        // Google Play numbering is independent of the iOS build number.
        versionCode = 11
        versionName = flutter.versionName
    }

    // Only the verified local upload certificate may sign a release.
    val uploadDir = File(System.getProperty("user.home"), ".config/oshaberi-nikki")
    val uploadFile = uploadDir.resolve("upload.jks")
    val uploadProperties = uploadDir.resolve("upload.properties")
    if (!uploadFile.isFile || !uploadProperties.isFile) {
        tasks.configureEach {
            if (name == "preReleaseBuild" || name == "validateSigningRelease") {
                doFirst { error("Verified local upload credentials are missing") }
            }
        }
    }
    signingConfigs {
        create("upload") {
            storeFile = uploadFile
            if (uploadProperties.isFile && uploadFile.isFile) {
                val values = Properties()
                uploadProperties.inputStream().use { values.load(it) }
                storePassword = values.getProperty("storePassword")
                keyAlias = values.getProperty("keyAlias")
                keyPassword = values.getProperty("keyPassword")
                val keys = KeyStore.getInstance(uploadFile, requireNotNull(storePassword).toCharArray())
                val cert = requireNotNull(keys.getCertificate(keyAlias))
                val digest = MessageDigest.getInstance("SHA-256").digest(cert.encoded)
                require(digest.joinToString("") { "%02x".format(it) } ==
                    "337613c62efde4299c4c85a062b1e723bc4aa8cabb2a93edc81a241927aeb5a5") {
                    "Upload certificate does not match Google Play"
                }
                storeType = keys.type
            }
        }
    }

    buildTypes {
        release {
            proguardFiles("proguard-rules.pro")
            manifestPlaceholders["adMobAppId"] = "ca-app-pub-2833241675946579~8381649947"
            signingConfig = signingConfigs.getByName("upload")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("org.bouncycastle:bcprov-jdk18on:1.79")
    implementation("com.google.android.play:review:2.0.2")
}
