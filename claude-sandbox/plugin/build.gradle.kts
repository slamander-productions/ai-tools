plugins {
    id("java")
    id("org.jetbrains.intellij.platform") version "2.20.1"
}

group = "com.claudesandbox"
version = file("../VERSION").readText().trim()

// Lokal: platformPath in gradle.properties (installierte IDE). Leer (-PplatformPath=) = CLion wird heruntergeladen (CI).
val localPlatform = providers.gradleProperty("platformPath").orNull?.takeIf { it.isNotBlank() }

repositories {
    mavenCentral()
    intellijPlatform {
        defaultRepositories()
    }
}

dependencies {
    intellijPlatform {
        if (localPlatform != null) {
            local(localPlatform)
        } else {
            clion("2026.1")
        }
        bundledPlugin("org.jetbrains.plugins.terminal")
    }
}

java {
    // Gebaut wird mit dem laufenden JDK (hier das JBR 25 der IDE), erzeugt wird Java-21-Bytecode.
    toolchain {
        languageVersion = JavaLanguageVersion.of(JavaVersion.current().majorVersion.toInt())
    }
}

tasks.withType<JavaCompile> {
    options.release.set(21)
    options.encoding = "UTF-8"
}

intellijPlatform {
    buildSearchableOptions = false
    pluginConfiguration {
        ideaVersion {
            sinceBuild = "261"
            untilBuild = provider { null }
        }
    }
}
