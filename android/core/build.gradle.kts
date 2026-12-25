// Plain Kotlin, no Android: runs and is tested on the JVM (docs/android.md "Structure")
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}
kotlin { compilerOptions { jvmTarget = JvmTarget.JVM_17 } }
java { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
dependencies {
    api(libs.coroutines.core)
    api(libs.serialization.json)
    api(libs.okhttp)
    testImplementation(libs.kotlin.test)
    testImplementation(libs.coroutines.test)
    testImplementation(libs.mockwebserver)
}
tasks.test {
    // the answers tools/test-api recorded are the parsers' test
    val examples = rootDir.resolve("../api/examples")
    inputs.dir(examples)
    systemProperty("sofa.examples", examples.path)
}
