// Gradle-проект Android для Android Studio (шаблон Flutter 3.38).
// Путь к Flutter SDK берётся из android/local.properties (flutter.sdk=…);
// файл создаёт Android Studio или `flutter pub get`.
pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    // AGP 9.3.1 + Gradle 9.5.1 (05.12.2026, владелец: «делаем»;
    // 9.3.1 — шаблон Flutter 3.50, AGP 9.3 требует Gradle не ниже 9.5.0,
    // Android Studio — не старше Quail 2). Раньше: 1.6.3 — 9.1.0 (шаблон
    // Flutter 3.47), 2.3.2 — 9.1.1 (ниже Flutter 3.50 не собирает).
    // Встроенный Kotlin и новый DSL пока выключены (gradle.properties).
    id("com.android.application") version "9.3.1" apply false
    // KGP остаётся в classpath: при android.builtInKotlin=false Flutter Gradle
    // Plugin сам подключает его к :app и к плагинам, которые уже перешли на
    // встроенный Kotlin. Flutter 3.50 требует KGP не ниже 2.4.10.
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
    // Базовый профиль запуска (Baseline Profile): модуль-генератор и плагин
    // подключаются только при -Pogneliss.baselineProfile=true (ниже).
    id("com.android.test") version "9.3.1" apply false
    // 1.5.0: первая стабильная, что работает с AGP 9.
    id("androidx.baselineprofile") version "1.5.0" apply false
}

include(":app")

// Генератор базового профиля — только по запросу (нужен телефон по USB):
//   gradlew :app:generateBaselineProfile -PognelissBaselineProfile=true
// См. docs/guides/BASELINE_PROFILE.md. Обычная сборка его не подключает.
// Флаг без точки (-PognelissBaselineProfile=true) и переменная окружения — для
// PowerShell: он делит «-Pogneliss.baselineProfile=true» по точке на два
// аргумента, и флаг до Gradle не доходил (21.11.2026).
if (providers.gradleProperty("ogneliss.baselineProfile").orNull == "true" ||
    providers.gradleProperty("ognelissBaselineProfile").orNull == "true" ||
    providers.environmentVariable("OGNELISS_BASELINE_PROFILE").orNull == "1") {
    include(":baselineprofile")
}
