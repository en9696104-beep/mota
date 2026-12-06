package com.mota.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// 应用内更新：把下载好的 APK 通过 FileProvider 授权后交给系统安装器。
object ApkInstaller {
    const val CHANNEL = "com.mota.app/apk_installer"

    fun handle(call: MethodCall, result: MethodChannel.Result, context: Context) {
        when (call.method) {
            "installApk" -> install(call, result, context)
            else -> result.notImplemented()
        }
    }

    private fun install(call: MethodCall, result: MethodChannel.Result, context: Context) {
        val path = call.argument<String>("path")
        if (path.isNullOrEmpty()) {
            result.error("NO_PATH", "APK path is empty", null)
            return
        }
        val apk = File(path)
        if (!apk.exists()) {
            result.error("NOT_FOUND", "APK file not found", null)
            return
        }
        try {
            val uri: Uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                apk,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            result.error("INSTALL_FAILED", e.message, null)
        }
    }
}
