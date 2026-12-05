package com.example.tindatrack

import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private fun prepareBundledModel(
        fileName: String,
        expectedSize: Long,
        expectedHash: String,
    ): String {
        val legacyDirectory = File(filesDir, "models")
        val legacyModel = File(legacyDirectory, fileName)
        val legacyChecksum = File(legacyDirectory, "$fileName.sha256")
        if (legacyModel.isFile && legacyModel.length() == expectedSize &&
            legacyChecksum.isFile && legacyChecksum.readText().trim() == expectedHash
        ) {
            return legacyModel.absolutePath
        }
        if (legacyModel.exists() && !legacyModel.delete()) {
            throw IOException("Could not remove an outdated model copy")
        }
        legacyChecksum.delete()
        File(legacyDirectory, "$fileName.part").delete()

        val modelDirectory = File(cacheDir, "model-load")
        if (!modelDirectory.exists() && !modelDirectory.mkdirs()) {
            throw IOException("Could not create the model folder")
        }
        val modelFile = File(modelDirectory, fileName)
        val checksumFile = File(modelDirectory, "$fileName.sha256")
        if (modelFile.isFile && modelFile.length() == expectedSize &&
            checksumFile.isFile && checksumFile.readText().trim() == expectedHash
        ) {
            return modelFile.absolutePath
        }
        if (modelFile.exists() && !modelFile.delete()) {
            throw IOException("Could not remove an incomplete model copy")
        }
        checksumFile.delete()
        if (modelDirectory.usableSpace < expectedSize + 64L * 1024 * 1024) {
            throw IOException("Free up at least 550 MB of phone storage, then try again")
        }

        val stagingFile = File(modelDirectory, "$fileName.part")
        val digest = MessageDigest.getInstance("SHA-256")
        assets.open("flutter_assets/assets/models/$fileName").use { input ->
            stagingFile.outputStream().buffered().use { output ->
                val buffer = ByteArray(1024 * 1024)
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    digest.update(buffer, 0, read)
                    output.write(buffer, 0, read)
                }
            }
        }
        val actualHash = digest.digest().joinToString("") { "%02x".format(it) }
        if (stagingFile.length() != expectedSize || actualHash != expectedHash) {
            stagingFile.delete()
            throw IOException("The bundled model did not pass its integrity check")
        }
        if (!stagingFile.renameTo(modelFile)) {
            throw IOException("Could not install the bundled model file")
        }
        checksumFile.writeText(expectedHash)
        return modelFile.absolutePath
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.tindatrack/model-assets",
        ).setMethodCallHandler { call, result ->
            if (call.method == "deleteLoadedModelCopy") {
                val fileName = call.argument<String>("fileName")
                if (fileName == null || !fileName.matches(Regex("[A-Za-z0-9._-]+"))) {
                    result.error("INVALID_MODEL", "Invalid model file name", null)
                    return@setMethodCallHandler
                }
                try {
                    val copies = listOf(
                        File(cacheDir, "model-load/$fileName"),
                        File(cacheDir, "model-load/$fileName.sha256"),
                        File(cacheDir, "model-load/$fileName.part"),
                    )
                    copies.forEach { copy ->
                        if (copy.exists() && !copy.delete()) {
                            throw IOException("Could not remove the temporary model copy")
                        }
                    }
                    result.success(true)
                } catch (error: Exception) {
                    result.error("MODEL_CLEANUP_FAILED", error.message, null)
                }
                return@setMethodCallHandler
            }

            if (call.method != "copyBundledModel") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val fileName = call.argument<String>("fileName")
            val expectedSize = call.argument<Number>("expectedSize")?.toLong()
            val expectedHash = call.argument<String>("sha256")
            if (fileName == null || expectedSize == null ||
                expectedHash == null ||
                !fileName.matches(Regex("[A-Za-z0-9._-]+"))
            ) {
                result.error("INVALID_MODEL", "Invalid bundled model details", null)
                return@setMethodCallHandler
            }

            Thread {
                try {
                    val modelPath = prepareBundledModel(fileName, expectedSize, expectedHash)
                    runOnUiThread { result.success(modelPath) }
                } catch (error: Exception) {
                    runOnUiThread {
                        result.error("MODEL_COPY_FAILED", error.message, null)
                    }
                }
            }.start()
        }
    }
}
