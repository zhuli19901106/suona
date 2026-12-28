allprojects {
    repositories {
        // 国内镜像优先，官方源兜底
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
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
    // 统一使用本机已安装的 Android SDK / NDK 版本，避免插件默认值触发 Gradle 自动下载。
    // 必须在根项目阶段先注册 afterEvaluate，使覆盖发生在 AGP 自己的 afterEvaluate 校验之前。
    afterEvaluate {
        val android = extensions.findByName("android") ?: return@afterEvaluate
        try {
            android.withGroovyBuilder {
                setProperty("compileSdk", 36)
                setProperty("ndkVersion", "30.0.16248370")
            }
            // jni 等插件未声明 CMake 版本时 AGP 默认要求精确的 3.22.1；
            // 这里允许使用本机已安装的更高版本 CMake，避免触发 SDK 自动下载。
            val externalNativeBuild = android.withGroovyBuilder { getProperty("externalNativeBuild") }
            val cmake = externalNativeBuild?.withGroovyBuilder { getProperty("cmake") }
            cmake?.withGroovyBuilder { setProperty("version", "3.22.1+") }
        } catch (_: Exception) {
            // 非 Android 模块或未配置 externalNativeBuild 时忽略
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
