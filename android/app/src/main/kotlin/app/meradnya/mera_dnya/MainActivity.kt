package app.meradnya.mera_dnya

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

class MainActivity : FlutterActivity() {
    private data class PendingExport(val text: String, val result: MethodChannel.Result)
    private var pendingExport: PendingExport? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.meradnya/files")
            .setMethodCallHandler { call, result ->
                if (call.method != "saveCsv") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val text = call.argument<String>("text")
                val name = call.argument<String>("name")
                if (text == null || name == null) {
                    result.error("INVALID_EXPORT", "Missing export content or file name", null)
                } else if (pendingExport != null) {
                    result.error("EXPORT_PENDING", "A file chooser is already open", null)
                } else {
                    openFileChooser(name, text, result)
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun openFileChooser(name: String, text: String, result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "text/csv"
            putExtra(Intent.EXTRA_TITLE, name)
        }
        pendingExport = PendingExport(text, result)
        try {
            startActivityForResult(intent, CREATE_CSV)
        } catch (failure: Exception) {
            pendingExport = null
            result.error("FILE_CHOOSER", failure.message, null)
        }
    }

    @Deprecated("FlutterActivity receives the Storage Access Framework callback here.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != CREATE_CSV) return
        val export = pendingExport ?: return
        pendingExport = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            export.result.success(false)
            return
        }
        Thread {
            try {
                val stream = contentResolver.openOutputStream(uri, "wt")
                    ?: throw IOException("Cannot open the selected document")
                stream.bufferedWriter(Charsets.UTF_8).use { writer -> writer.write(export.text) }
                runOnUiThread { export.result.success(true) }
            } catch (failure: Exception) {
                runOnUiThread { export.result.error("EXPORT_WRITE", failure.message, null) }
            }
        }.start()
    }

    private companion object {
        const val CREATE_CSV = 712
    }
}
