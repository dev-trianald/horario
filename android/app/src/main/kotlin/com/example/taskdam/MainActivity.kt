package com.example.taskdam

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.widget.Toast
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var pendingInstallFile: File? = null
    private var waitingForInstallPermission = false
    private var pendingWidgetAction: String? = null
    private var widgetChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "taskdam/app_update"
        ).setMethodCallHandler { call, result ->
            if (call.method == "getBuildNumber") {
                val packageInfo = packageManager.getPackageInfo(packageName, 0)
                val buildNumber = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    packageInfo.longVersionCode
                } else {
                    packageInfo.versionCode.toLong()
                }
                result.success(buildNumber.toInt())
                return@setMethodCallHandler
            }

            if (call.method != "installApk") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val path = call.argument<String>("path")
            val apk = path?.let { File(it).canonicalFile }
            val cache = cacheDir.canonicalFile
            if (apk == null ||
                !apk.path.startsWith("${cache.path}${File.separator}") ||
                apk.extension != "apk" ||
                !apk.isFile
            ) {
                result.error("invalid_apk", "No se encontró el APK descargado.", null)
                return@setMethodCallHandler
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                pendingInstallFile = apk
                waitingForInstallPermission = true
                try {
                    startActivity(
                        Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName")
                        )
                    )
                    result.success(null)
                } catch (error: Exception) {
                    pendingInstallFile = null
                    waitingForInstallPermission = false
                    result.error(
                        "install_permission_settings_failed",
                        error.message,
                        null
                    )
                }
                return@setMethodCallHandler
            }

            try {
                openInstaller(apk)
                result.success(null)
            } catch (error: Exception) {
                result.error("installer_failed", error.message, null)
            }
        }

        pendingWidgetAction = intent.getStringExtra(TaskdamWidgetProvider.ACTION_EXTRA)
        widgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "taskdam/android_widget"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "refresh" -> {
                        TaskdamWidgetProvider.refreshAll(this)
                        result.success(null)
                    }
                    "consumeShortcut" -> {
                        val action = pendingWidgetAction
                            ?: intent.getStringExtra(TaskdamWidgetProvider.ACTION_EXTRA)
                        pendingWidgetAction = null
                        intent.removeExtra(TaskdamWidgetProvider.ACTION_EXTRA)
                        result.success(action)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = intent.getStringExtra(TaskdamWidgetProvider.ACTION_EXTRA)
        if (action != null) {
            pendingWidgetAction = action
            widgetChannel?.invokeMethod(
                "openShortcut",
                action,
                object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        if (pendingWidgetAction == action) pendingWidgetAction = null
                        intent.removeExtra(TaskdamWidgetProvider.ACTION_EXTRA)
                    }

                    override fun error(
                        errorCode: String,
                        errorMessage: String?,
                        errorDetails: Any?
                    ) = Unit

                    override fun notImplemented() = Unit
                }
            )
        }
    }

    override fun onResume() {
        super.onResume()
        if (!waitingForInstallPermission) return

        waitingForInstallPermission = false
        val apk = pendingInstallFile
        pendingInstallFile = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.canRequestPackageInstalls() &&
            apk != null
        ) {
            try {
                openInstaller(apk)
            } catch (error: Exception) {
                Toast.makeText(
                    this,
                    "No se pudo abrir el instalador: ${error.message}",
                    Toast.LENGTH_LONG
                ).show()
            }
        } else {
            Toast.makeText(
                this,
                "Activa el permiso para instalar apps y vuelve a actualizar.",
                Toast.LENGTH_LONG
            ).show()
        }
    }

    private fun openInstaller(apk: File) {
        val uri = FileProvider.getUriForFile(
            this,
            "$packageName.updates",
            apk
        )
        val intent = Intent(Intent.ACTION_INSTALL_PACKAGE)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        startActivity(intent)
    }
}
