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

// flutter_stripe compiles against Stripe's optional card-issuing library, which
// needs Google's private Tap and Pay SDK (not on any public repository). It is
// never shipped, but AGP 9's lint tries to download it and fails release builds.
subprojects {
    if (name == "stripe_android") {
        configurations.matching { it.name.endsWith("LintChecksClasspath") }.configureEach {
            exclude(group = "com.google.android.gms", module = "play-services-tapandpay")
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
