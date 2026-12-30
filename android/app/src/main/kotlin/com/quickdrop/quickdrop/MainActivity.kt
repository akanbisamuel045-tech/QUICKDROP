package com.quickdrop.quickdrop

import android.app.DownloadManager
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val PLATFORM_CHANNEL = "com.quickdrop.quickdrop/platform"
        private const val COPY_BUFFER_SIZE = 64 * 1024
    }

    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PLATFORM_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDeviceName" -> result.success(resolveDeviceName())
                    "getDefaultQuickDropDir" -> result.success(resolveDefaultQuickDropDir())
                    "exportToMediaStore" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val relativeDir = call.argument<String>("relativeDir")
                        val fileName = call.argument<String>("fileName")
                        val mimeType = call.argument<String>("mimeType")

                        if (sourcePath.isNullOrBlank() ||
                            relativeDir.isNullOrBlank() ||
                            fileName.isNullOrBlank()
                        ) {
                            result.error(
                                "INVALID_ARGS",
                                "sourcePath, relativeDir, and fileName are required",
                                null
                            )
                            return@setMethodCallHandler
                        }

                        Thread {
                            try {
                                val exportedPath = exportToMediaStore(
                                    sourcePath = sourcePath,
                                    rawRelativeDir = relativeDir,
                                    fileName = fileName,
                                    mimeType = mimeType
                                )
                                runOnUiThread { result.success(exportedPath) }
                            } catch (error: Throwable) {
                                runOnUiThread {
                                    result.error(
                                        "EXPORT_FAILED",
                                        error.message ?: error.javaClass.simpleName,
                                        null
                                    )
                                }
                            }
                        }.start()
                    }
                    "scanFile" -> {
                        val path = call.argument<String>("path")
                        if (!path.isNullOrBlank()) {
                            MediaScannerConnection.scanFile(
                                applicationContext,
                                arrayOf(path),
                                null,
                                null
                            )
                        }
                        result.success(true)
                    }
                    "acquireMulticastLock" -> {
                        acquireMulticastLock()
                        result.success(true)
                    }
                    "releaseMulticastLock" -> {
                        releaseMulticastLock()
                        result.success(true)
                    }
                    "openFile" -> {
                        val path = call.argument<String>("path")
                        val isDirectory = call.argument<Boolean>("isDirectory") ?: false
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "path is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val opened = openSavedItem(path = path, isDirectory = isDirectory)
                            result.success(opened)
                        } catch (error: Throwable) {
                            result.error(
                                "OPEN_FAILED",
                                error.message ?: error.javaClass.simpleName,
                                null
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        releaseMulticastLock()
        super.onDestroy()
    }

    private fun acquireMulticastLock() {
        try {
            if (multicastLock == null) {
                val wifiManager =
                    applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                multicastLock = wifiManager?.createMulticastLock("quickdrop_lan_discovery")?.apply {
                    setReferenceCounted(false)
                }
            }
            val lock = multicastLock
            if (lock != null && !lock.isHeld) {
                lock.acquire()
            }
        } catch (_: Throwable) {
        }
    }

    private fun releaseMulticastLock() {
        try {
            val lock = multicastLock
            if (lock != null && lock.isHeld) {
                lock.release()
            }
        } catch (_: Throwable) {
        }
    }

    private fun resolveDeviceName(): String {
        try {
            val globalName = Settings.Global.getString(
                contentResolver,
                Settings.Global.DEVICE_NAME
            )?.trim()
            if (!globalName.isNullOrEmpty()) {
                return globalName
            }
        } catch (_: Throwable) {
        }

        try {
            val bluetoothName = Settings.Secure.getString(
                contentResolver,
                "bluetooth_name"
            )?.trim()
            if (!bluetoothName.isNullOrEmpty()) {
                return bluetoothName
            }
        } catch (_: Throwable) {
        }

        val manufacturer = Build.MANUFACTURER?.trim().orEmpty()
        val model = Build.MODEL?.trim().orEmpty()
        return when {
            model.isEmpty() && manufacturer.isEmpty() -> "Android Device"
            model.isEmpty() -> capitalizeWord(manufacturer)
            manufacturer.isEmpty() -> model
            model.startsWith(manufacturer, ignoreCase = true) -> model
            else -> "${capitalizeWord(manufacturer)} $model"
        }
    }

    private fun capitalizeWord(value: String): String {
        if (value.isEmpty()) return value
        return value.replaceFirstChar { ch ->
            if (ch.isLowerCase()) ch.titlecase() else ch.toString()
        }
    }

    @Suppress("DEPRECATION")
    private fun resolveDefaultQuickDropDir(): String {
        val downloads = Environment.getExternalStoragePublicDirectory(
            Environment.DIRECTORY_DOWNLOADS
        )
        val quickDropDir = File(downloads, "QuickDrop")
        try {
            if (!quickDropDir.exists()) {
                quickDropDir.mkdirs()
            }
        } catch (_: Throwable) {
            // Scoped Storage may defer directory creation until first MediaStore write.
        }
        return quickDropDir.absolutePath
    }

    @Suppress("DEPRECATION")
    private fun exportToMediaStore(
        sourcePath: String,
        rawRelativeDir: String,
        fileName: String,
        mimeType: String?
    ): String {
        val sourceFile = File(sourcePath)
        if (!sourceFile.exists() || !sourceFile.isFile) {
            throw IllegalArgumentException("Source file does not exist: $sourcePath")
        }

        val relativeDir = rawRelativeDir
            .replace('\\', '/')
            .trim('/')
        val resolvedMimeType = mimeType?.takeIf { it.isNotBlank() }
            ?: "application/octet-stream"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val collectionUri = if (
                relativeDir == "Download" || relativeDir.startsWith("Download/")
            ) {
                MediaStore.Downloads.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Files.getContentUri("external")
            }

            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, resolvedMimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, "$relativeDir/")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }

            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(collectionUri, values)
                ?: throw IllegalStateException("Failed to create MediaStore entry for $fileName")

            try {
                val outStream = resolver.openOutputStream(uri)
                    ?: throw IllegalStateException("Failed to open output stream for $fileName")
                outStream.use { output ->
                    FileInputStream(sourceFile).use { input ->
                        val buffer = ByteArray(COPY_BUFFER_SIZE)
                        while (true) {
                            val read = input.read(buffer)
                            if (read <= 0) break
                            output.write(buffer, 0, read)
                        }
                        output.flush()
                    }
                }

                val finalizeValues = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                resolver.update(uri, finalizeValues, null, null)

                var actualDisplayName = fileName
                try {
                    resolver.query(
                        uri,
                        arrayOf(MediaStore.MediaColumns.DISPLAY_NAME),
                        null,
                        null,
                        null
                    )?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val nameIdx = cursor.getColumnIndex(
                                MediaStore.MediaColumns.DISPLAY_NAME
                            )
                            if (nameIdx >= 0) {
                                val queried = cursor.getString(nameIdx)
                                if (!queried.isNullOrBlank()) {
                                    actualDisplayName = queried
                                }
                            }
                        }
                    }
                } catch (_: Throwable) {
                }

                return "/storage/emulated/0/$relativeDir/$actualDisplayName"
            } catch (error: Throwable) {
                try {
                    resolver.delete(uri, null, null)
                } catch (_: Throwable) {
                }
                throw error
            }
        }

        // Legacy API < 29 path
        val destDir = File(Environment.getExternalStorageDirectory(), relativeDir)
        if (!destDir.exists()) {
            destDir.mkdirs()
        }

        val dotIdx = fileName.lastIndexOf('.')
        val stem = if (dotIdx > 0) fileName.substring(0, dotIdx) else fileName
        val ext = if (dotIdx > 0) fileName.substring(dotIdx) else ""
        var destFile = File(destDir, fileName)
        var attempt = 1
        while (destFile.exists()) {
            destFile = File(destDir, "$stem ($attempt)$ext")
            attempt++
        }

        FileInputStream(sourceFile).use { input ->
            FileOutputStream(destFile).use { output ->
                val buffer = ByteArray(COPY_BUFFER_SIZE)
                while (true) {
                    val read = input.read(buffer)
                    if (read <= 0) break
                    output.write(buffer, 0, read)
                }
                output.flush()
            }
        }

        MediaScannerConnection.scanFile(
            applicationContext,
            arrayOf(destFile.absolutePath),
            arrayOf(resolvedMimeType),
            null
        )
        return destFile.absolutePath
    }

    private fun openSavedItem(path: String, isDirectory: Boolean): Boolean {
        if (isDirectory) {
            val intent = Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            return try {
                startActivity(intent)
                true
            } catch (_: Throwable) {
                false
            }
        }

        val file = File(path)
        val uri: Uri = resolveViewUri(path, file)
            ?: throw IllegalStateException("File not found: $path")
        val mimeType = resolveMimeType(file.name)

        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mimeType)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }

        if (viewIntent.resolveActivity(packageManager) != null) {
            startActivity(viewIntent)
            return true
        }

        val fallbackIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "*/*")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val chooser = Intent.createChooser(fallbackIntent, "Open with").apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(chooser)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun resolveViewUri(path: String, file: File): Uri? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val normalized = path.replace('\\', '/')
            val match = when {
                normalized.startsWith("/storage/emulated/0/Download/") ->
                    Pair(MediaStore.Downloads.EXTERNAL_CONTENT_URI, "Download/")
                normalized.startsWith("/storage/emulated/0/Documents/") ->
                    Pair(MediaStore.Files.getContentUri("external"), "Documents/")
                else -> null
            }

            if (match != null) {
                val (collectionUri, rootPrefix) = match
                val relativePart = normalized.substringAfter("/storage/emulated/0/")
                val lastSlash = relativePart.lastIndexOf('/')
                val relDir = if (lastSlash >= 0) relativePart.substring(0, lastSlash + 1) else rootPrefix
                val displayName = if (lastSlash >= 0) relativePart.substring(lastSlash + 1) else file.name

                try {
                    contentResolver.query(
                        collectionUri,
                        arrayOf(MediaStore.MediaColumns._ID),
                        "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?",
                        arrayOf(displayName, relDir),
                        "${MediaStore.MediaColumns.DATE_ADDED} DESC"
                    )?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val id = cursor.getLong(0)
                            return ContentUris.withAppendedId(collectionUri, id)
                        }
                    }
                } catch (_: Throwable) {
                }
            }
        }

        if (!file.exists()) {
            return null
        }

        return FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            file
        )
    }

    private fun resolveMimeType(fileName: String): String {
        val ext = fileName.substringAfterLast('.', "").lowercase()
        if (ext.isNotEmpty()) {
            MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)?.let { return it }
        }
        return "*/*"
    }
}
