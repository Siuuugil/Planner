plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.siuuugil.game_planner"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications 예약 알림용
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.siuuugil.game_planner"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // 모든 릴리스 빌드를 레포의 고정 키로 서명해야 폰에서 덮어쓰기 업데이트가 된다.
    // (키를 지정하지 않으면 빌드 머신마다 랜덤 디버그 키가 생겨 "패키지 충돌"로 설치 실패)
    signingConfigs {
        create("shared") {
            storeFile = file("../ci-debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    // 앱 안 목소리 엔진(sherpa_onnx)은 64비트 폰 것만 넣는다: 다른 기기는 폰 기본 음성으로 읽는다
    packaging {
        jniLibs {
            for (abi in listOf("armeabi-v7a", "x86", "x86_64")) {
                excludes += "lib/$abi/libonnxruntime.so"
                excludes += "lib/$abi/libsherpa-onnx-*.so"
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("shared")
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
    implementation("androidx.core:core:1.13.1") // FileProvider (앱 안 업데이트)
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
