allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// Some plugins still ship an Android module pinned to an old compileSdk (moyasar 3.0.7 uses
// android-33) while their transitive androidx dependencies require compiling against 34+.
// Lift every plugin module to the app's compileSdk so the AAR metadata checks pass.
subprojects {
    if (name != "app") {
        afterEvaluate {
            extensions.findByName("android")?.let { android ->
                (android as com.android.build.gradle.BaseExtension).compileSdkVersion(36)
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
