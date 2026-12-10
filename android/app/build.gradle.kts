import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// مفتاح التوقيع: GitHub Actions بتكتب key.properties من GitHub Secrets.
// إذا الملف مش موجود: نسخ التجربة (debug) عادي، بس بناء الإصدار (release) بيفشل
// (ما منوقّع نسخة release بمفتاح التجربة بدون ما حدا ينتبه).
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKey = keystorePropertiesFile.exists()
if (hasReleaseKey) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// إعدادات Firebase للإشعارات (١.٧): من GitHub Secrets وقت البناء بس، ولا شي منها بالريبو.
// إذا مش موجودة (متل الفحص)، التطبيق بيشتغل عادي بدون إشعارات.
fun firebaseValue(name: String): String =
    (System.getenv(name) ?: "").trim().filter { it.isLetterOrDigit() || it in ":_.-" }

android {
    namespace = "app.rasil"
    // SQLCipher بيطلب compileSdk 37 أو أحدث (هاد بس للبناء، ما بيغيّر شي عالموبايلات)
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // libsignal مبني بـ Java 21 وبيحتاج desugaring
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    packaging {
        resources {
            // ملفات libsignal للكمبيوتر (ويندوز وماك)، ما إلها لزوم عالموبايل
            excludes += setOf("libsignal_jni*.dylib", "signal_jni*.dll")
            excludes += setOf("assets/acknowledgments/libsignal-testing.md")
        }
        jniLibs {
            // ملف libsignal للتجارب الداخلية فقط
            excludes += setOf("**/libsignal_jni_testing.so")
            // arm64 بس (موبايلات اليوم): منشيل نسخ المعالجات التانية
            excludes += setOf("lib/x86_64/**", "lib/x86/**", "lib/armeabi-v7a/**")
        }
    }

    defaultConfig {
        applicationId = "app.rasil"
        // SQLCipher وKeystore (AES-GCM) بيحتاجوا أندرويد ٦ (API 23) أو أحدث
        minSdk = maxOf(flutter.minSdkVersion, 23)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        buildConfigField("String", "FIREBASE_PROJECT_ID", "\"${firebaseValue("FIREBASE_PROJECT_ID")}\"")
        buildConfigField("String", "FIREBASE_SENDER_ID", "\"${firebaseValue("FIREBASE_SENDER_ID")}\"")
        buildConfigField("String", "FIREBASE_API_KEY", "\"${firebaseValue("FIREBASE_API_KEY")}\"")
        buildConfigField("String", "FIREBASE_APP_ID", "\"${firebaseValue("FIREBASE_APP_ID")}\"")
    }

    buildFeatures {
        buildConfig = true
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            // بدون key.properties ما في توقيع هون، والفحص تحت بيوقّف البناء برسالة واضحة
            if (hasReleaseKey) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

// بناء release بدون مفتاح التوقيع: منوقّف من الأول برسالة واضحة.
// (فحوصات الوحدة متل testReleaseUnitTest ما بتحتاج توقيع، فما منوقّفها)
if (!hasReleaseKey) {
    gradle.taskGraph.whenReady {
        val wantsRelease = allTasks.any { t ->
            t.project == project &&
                t.name.contains("Release") &&
                !t.name.contains("UnitTest") && !t.name.contains("AndroidTest") &&
                (t.name.startsWith("assemble") || t.name.startsWith("bundle") ||
                    t.name.startsWith("package") || t.name.startsWith("install"))
        }
        if (wantsRelease) {
            throw GradleException(
                "Release build needs android/key.properties (signing key). " +
                    "It is missing, and release builds are never signed with the debug key. " +
                    "Create key.properties (storeFile, storePassword, keyAlias, keyPassword) or build with --debug."
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_21
    }
}

flutter {
    source = "../.."
}

dependencies {
    // libsignal الرسمي من Signal (نفس يلي بيستعمله تطبيق سيغنال)
    implementation("org.signal:libsignal-android:0.108.6")
    // قاعدة بيانات مشفّرة بالكامل على الموبايل (SQLCipher)
    implementation("net.zetetic:sqlcipher-android:4.18.0@aar")
    implementation("androidx.sqlite:sqlite:2.7.0")
    // الإشعارات (١.٧): Firebase Cloud Messaging بس (بدون Analytics ولا غيره)
    implementation("com.google.firebase:firebase-messaging:25.0.1")
    // الدفعة ٢: ضغط الفيديو وعرضه (Media3)، ومشاركة ملف الكاميرا (FileProvider)
    implementation("androidx.media3:media3-transformer:1.11.1")
    implementation("androidx.media3:media3-effect:1.11.1")
    implementation("androidx.media3:media3-common:1.11.1")
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-ui:1.11.1")
    implementation("androidx.core:core:1.17.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // فحوصات Kotlin على الكمبيوتر (JVM بس، بدون موبايل): ./gradlew :app:testDebugUnitTest
    testImplementation("junit:junit:4.13.2")
}
