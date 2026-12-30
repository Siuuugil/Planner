package com.siuuugil.game_planner

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

/// 다른 플러그인의 FileProvider와 이름이 겹치지 않게 따로 둔다
class UpdateFileProvider : FileProvider()

/// 앱 안 업데이트: 받은 APK가 릴리스의 것과 같은지(SHA-256) 확인하고 안드로이드 설치 화면을 연다.
/// 받기는 Dart 쪽 lib/data/phone_update.dart
class AppUpdate(private val activity: Activity, messenger: BinaryMessenger) {
    private val dir = File(activity.cacheDir, "update")

    init {
        MethodChannel(messenger, "myplanner/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "dir" -> result.success(dir.apply { mkdirs() }.path)
                // 앱 안 목소리(lib/ai/app_voice.dart): 145MB라 구글 백업에 안 들어가는 곳에 둔다
                "voiceDir" -> result.success(File(activity.noBackupFilesDir, "voice").apply { mkdirs() }.path)
                "canInstall" -> result.success(canInstall())
                "openSettings" -> result.success(open(settings()))
                "install" -> {
                    // 파일 이름만 받는다: 이 폴더 밖의 파일은 못 연다
                    val file = File(dir, File(call.argument<String>("name").orEmpty()).name)
                    val want = call.argument<String>("sha256").orEmpty()
                    Thread {
                        val same = try {
                            want.length == 64 && sha256(file).equals(want, ignoreCase = true)
                        } catch (e: java.io.IOException) {
                            false
                        }
                        activity.runOnUiThread { result.success(if (!same) "bad" else if (open(installer(file))) "opened" else "failed") }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun canInstall() =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || activity.packageManager.canRequestPackageInstalls()

    private fun settings() =
        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))

    private fun installer(file: File) = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(
            FileProvider.getUriForFile(activity, "${activity.packageName}.update", file),
            "application/vnd.android.package-archive",
        )
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    }

    private fun open(intent: Intent) = try {
        activity.startActivity(intent)
        true
    } catch (e: Exception) { // 설치 화면이 없거나 막힌 기기
        false
    }

    private fun sha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { s ->
            val buf = ByteArray(1 shl 16)
            while (true) {
                val n = s.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }
}
