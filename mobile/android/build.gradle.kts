allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// geocoding_android 3.3.1 (from geocoding ^3.0.0) compiles against android-33, but the
// AndroidX libraries it depends on need compileSdk 34+, which AGP 9 enforces
// (checkReleaseAarMetadata). Raise only that plugin's compileSdk; its minSdk and the
// app's own SDK settings are unchanged. Remove once geocoding is upgraded (5.x uses 36).
subprojects {
    if (name == "geocoding_android") {
        afterEvaluate {
            extensions.getByName("android").withGroovyBuilder {
                setProperty("compileSdk", 36)
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
