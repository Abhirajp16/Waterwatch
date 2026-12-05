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

// Some plugins (e.g. geocoding_android) pin an old compileSdk (33) that is lower
// than their own AndroidX dependencies require (>= 34), which fails the build on
// AGP 9. Raise every Android module to the app's compileSdk after it is evaluated.
val forcedCompileSdk = 36
fun raiseCompileSdk(p: Project) {
    val androidExt = p.extensions.findByName("android") ?: return
    val current: Int? = runCatching {
        androidExt.javaClass.getMethod("getCompileSdk").invoke(androidExt) as Int?
    }.getOrNull()
    if (current == null || current < forcedCompileSdk) {
        val setter = androidExt.javaClass.methods.firstOrNull {
            it.name == "setCompileSdk" && it.parameterCount == 1
        } ?: androidExt.javaClass.methods.firstOrNull {
            it.name == "setCompileSdkVersion" && it.parameterCount == 1
        }
        setter?.invoke(androidExt, forcedCompileSdk)
    }
}
subprojects {
    try {
        afterEvaluate { raiseCompileSdk(this) }
    } catch (_: Exception) {
        // Project already evaluated - apply the override immediately.
        raiseCompileSdk(this)
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
