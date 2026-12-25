group = "com.hovr.locate_now_button"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.20"
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "com.hovr.locate_now_button"

    // The location button library needs compileSdk 37 and AGP 9.1+.
    compileSdk = 37

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") { java.srcDirs("src/main/kotlin") }
        getByName("test") { java.srcDirs("src/test/kotlin") }
    }

    defaultConfig {
        minSdk = 24
    }

    testOptions {
        unitTests.all { it.useJUnitPlatform() }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        // Zero-warning rule: any compiler warning fails the build.
        allWarningsAsErrors = true
    }
}

dependencies {
    // shortcut: alpha library, the only official API for the button; move to stable when released.
    implementation("androidx.core.locationbutton:locationbutton:1.0.0-alpha01")
    // Already used by the button at runtime; needed here for its theme.
    implementation("androidx.appcompat:appcompat:1.7.1")
    testImplementation("org.jetbrains.kotlin:kotlin-test")
}
