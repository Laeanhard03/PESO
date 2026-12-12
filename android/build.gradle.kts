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
// Some plugins (e.g. file_picker 8.x) still compile against API 34, while
// flutter_plugin_android_lifecycle now requires 36, which breaks release
// builds. Compile every plugin against 36. This only changes the compile SDK:
// minSdk/targetSdk (which phones can install the app) stay the same.
// Reflection keeps this independent of the Android Gradle Plugin classpath.
subprojects {
    val forceCompileSdk: Project.() -> Unit = {
        extensions.findByName("android")?.let { android ->
            android.javaClass
                .getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                .invoke(android, 36)
        }
    }
    if (state.executed) forceCompileSdk() else afterEvaluate { forceCompileSdk() }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
