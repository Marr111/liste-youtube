package it.marr111.liste_youtube

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "it.marr111.liste_youtube/saf_sync"
    private val preferencesName = "liste_youtube"
    private val treePreference = "sync_tree_uri"
    private val chooseFolderRequest = 4107
    private val saveBackupRequest = 4108
    private val safExecutor = Executors.newSingleThreadExecutor()
    private var methodChannel: MethodChannel? = null
    private var pendingFolderResult: MethodChannel.Result? = null
    private var pendingBackupResult: MethodChannel.Result? = null
    private var pendingBackupBytes: ByteArray? = null

    override fun onDestroy() {
        safExecutor.shutdown()
        super.onDestroy()
    }

    private fun runSafAsync(result: MethodChannel.Result, task: () -> Any?) {
        safExecutor.execute {
            try {
                val value = task()
                runOnUiThread { result.success(value) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(
                        "saf_error",
                        error.message ?: "Operazione SAF non riuscita",
                        null
                    )
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "chooseFolder" -> chooseFolder(result)
                    "getFolderUri" -> result.success(savedTreeUri()?.toString())
                    "listProtocolPaths" -> runSafAsync(result) { listProtocolPaths() }
                    "readFile" -> {
                        val path = validatedPath(call.argument("path"))
                        runSafAsync(result) { readFile(path) }
                    }
                    "writeImmutable" -> {
                        val path = validatedPath(call.argument("path"))
                        val bytes = call.argument<ByteArray>("bytes")
                            ?: throw IllegalArgumentException("bytes is required")
                        runSafAsync(result) { writeImmutable(path, bytes) }
                    }
                    "getInitialSharedText" -> result.success(consumeSharedText())
                    "openYoutube" -> result.success(openYoutube(call.argument<String>("url")))
                    "saveBackup" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                            ?: throw IllegalArgumentException("bytes is required")
                        saveBackup(bytes, result)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("saf_error", error.message ?: "Operazione SAF non riuscita", null)
            }
        }
    }

    private fun chooseFolder(result: MethodChannel.Result) {
        if (pendingFolderResult != null) {
            result.error("busy", "Selezione cartella già in corso", null)
            return
        }
        pendingFolderResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        startActivityForResult(intent, chooseFolderRequest)
    }

    @Deprecated("Retained for compatibility with the Flutter activity result flow")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == saveBackupRequest) {
            val result = pendingBackupResult
            val bytes = pendingBackupBytes
            pendingBackupResult = null
            pendingBackupBytes = null
            if (resultCode != Activity.RESULT_OK || data?.data == null || bytes == null) {
                result?.success(false)
                return
            }
            try {
                contentResolver.openOutputStream(data.data!!, "w")?.use { stream ->
                    stream.write(bytes)
                    stream.flush()
                } ?: throw IllegalStateException("Il provider non può salvare il backup")
                result?.success(true)
            } catch (error: Exception) {
                result?.error("backup", error.message ?: "Esportazione non riuscita", null)
            }
            return
        }
        if (requestCode != chooseFolderRequest) return
        val result = pendingFolderResult
        pendingFolderResult = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            result?.success(false)
            return
        }

        val uri = data.data!!
        val flags = data.flags and
            (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        try {
            contentResolver.takePersistableUriPermission(uri, flags)
            getSharedPreferences(preferencesName, MODE_PRIVATE)
                .edit()
                .putString(treePreference, uri.toString())
                .apply()
            result?.success(true)
        } catch (error: Exception) {
            result?.error("permission", "Non è stato possibile conservare l'accesso SAF", null)
        }
    }

    private fun saveBackup(bytes: ByteArray, result: MethodChannel.Result) {
        if (pendingBackupResult != null) {
            result.error("busy", "Esportazione già in corso", null)
            return
        }
        pendingBackupResult = result
        pendingBackupBytes = bytes
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/json"
            putExtra(Intent.EXTRA_TITLE, "liste-youtube-backup.json")
        }
        startActivityForResult(intent, saveBackupRequest)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val text = sharedText(intent)
        if (text != null) {
            setIntent(Intent(this, MainActivity::class.java))
            methodChannel?.invokeMethod("sharedText", text)
        }
    }

    private fun consumeSharedText(): String? {
        val text = sharedText(intent)
        if (text != null) setIntent(Intent(this, MainActivity::class.java))
        return text
    }

    private fun sharedText(source: Intent?): String? =
        if (source?.action == Intent.ACTION_SEND &&
            source.type == "text/plain"
        ) {
            source.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        } else {
            null
        }

    private fun openYoutube(url: String?): Boolean {
        require(!url.isNullOrBlank()) { "URL video mancante" }
        val target = Uri.parse(url)
        return try {
            startActivity(
                Intent(Intent.ACTION_VIEW, target).setPackage("com.google.android.youtube")
            )
            true
        } catch (_: ActivityNotFoundException) {
            startActivity(Intent(Intent.ACTION_VIEW, target))
            false
        }
    }

    private fun savedTreeUri(): Uri? {
        val value = getSharedPreferences(preferencesName, MODE_PRIVATE)
            .getString(treePreference, null) ?: return null
        return Uri.parse(value)
    }

    private fun rootTreeUri(): Uri =
        savedTreeUri() ?: throw IllegalStateException("Scegli una cartella di sincronizzazione")

    private fun rootDocumentUri(): Uri {
        val tree = rootTreeUri()
        return DocumentsContract.buildDocumentUriUsingTree(
            tree,
            DocumentsContract.getTreeDocumentId(tree)
        )
    }

    private fun validatedPath(value: String?): List<String> {
        val path = value ?: throw IllegalArgumentException("path is required")
        val parts = path.split('/')
        require(parts.none { it.isEmpty() || it == "." || it == ".." }) {
            "Percorso SAF non valido"
        }
        val devicePattern = Regex("[A-Za-z0-9_-]{1,64}")
        val isFormat = path == "format.json"
        val isMeta = parts.size == 3 && parts[0] == "devices" &&
            devicePattern.matches(parts[1]) && parts[2] == "meta.json"
        val isJournal = parts.size == 5 && parts[0] == "devices" &&
            devicePattern.matches(parts[1]) && parts[2] == "journal" &&
            Regex("\\d{4}-(0[1-9]|1[0-2])").matches(parts[3]) &&
            Regex("[0-7][0-9A-HJKMNP-TV-Z]{25}\\.jsonl").matches(parts[4])
        require(isFormat || isMeta || isJournal) { "File fuori dall'allowlist del journal" }
        return parts
    }

    private fun listProtocolPaths(): List<String> {
        val result = mutableListOf<String>()
        fun walk(directoryUri: Uri, prefix: String) {
            val documentId = DocumentsContract.getDocumentId(directoryUri)
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
                rootTreeUri(),
                documentId
            )
            contentResolver.query(
                childrenUri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE
                ),
                null,
                null,
                null
            )?.use { cursor ->
                val idColumn = cursor.getColumnIndexOrThrow(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID
                )
                val nameColumn = cursor.getColumnIndexOrThrow(
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME
                )
                val mimeColumn = cursor.getColumnIndexOrThrow(
                    DocumentsContract.Document.COLUMN_MIME_TYPE
                )
                while (cursor.moveToNext()) {
                    val name = cursor.getString(nameColumn) ?: continue
                    if (name == "." || name == ".." || name.contains('/')) continue
                    val path = if (prefix.isEmpty()) name else "$prefix/$name"
                    if (cursor.getString(mimeColumn) == DocumentsContract.Document.MIME_TYPE_DIR) {
                        if (path.count { it == '/' } < 8) {
                            val child = DocumentsContract.buildDocumentUriUsingTree(
                                rootTreeUri(),
                                cursor.getString(idColumn)
                            )
                            walk(child, path)
                        }
                    } else if (validatedFilePath(path)) {
                        result.add(path)
                    }
                }
            }
        }
        walk(rootDocumentUri(), "")
        return result.sorted()
    }

    private fun validatedFilePath(path: String): Boolean =
        try {
            validatedPath(path)
            !path.endsWith(".part")
        } catch (_: IllegalArgumentException) {
            false
        }

    private fun findChild(parentUri: Uri, name: String): Uri? {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
            rootTreeUri(),
            DocumentsContract.getDocumentId(parentUri)
        )
        contentResolver.query(
            childrenUri,
            arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME
            ),
            null,
            null,
            null
        )?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID
            )
            val nameColumn = cursor.getColumnIndexOrThrow(
                DocumentsContract.Document.COLUMN_DISPLAY_NAME
            )
            while (cursor.moveToNext()) {
                if (cursor.getString(nameColumn) == name) {
                    return DocumentsContract.buildDocumentUriUsingTree(
                        rootTreeUri(),
                        cursor.getString(idColumn)
                    )
                }
            }
        }
        return null
    }

    private fun directory(parentUri: Uri, name: String): Uri {
        val existing = findChild(parentUri, name)
        if (existing != null) {
            val mime = contentResolver.query(
                existing,
                arrayOf(DocumentsContract.Document.COLUMN_MIME_TYPE),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    cursor.getString(
                        cursor.getColumnIndexOrThrow(
                            DocumentsContract.Document.COLUMN_MIME_TYPE
                        )
                    )
                } else null
            }
            require(mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                "Un file impedisce la creazione della directory $name"
            }
            return existing
        }
        return DocumentsContract.createDocument(
            contentResolver,
            parentUri,
            DocumentsContract.Document.MIME_TYPE_DIR,
            name
        ) ?: throw IllegalStateException("Il provider SAF non ha creato $name")
    }

    private fun parentDirectory(parts: List<String>): Uri {
        var current = rootDocumentUri()
        for (part in parts.dropLast(1)) current = directory(current, part)
        return current
    }

    private fun readFile(parts: List<String>): ByteArray {
        val parent = parentDirectory(parts)
        val file = findChild(parent, parts.last())
            ?: throw IllegalStateException("File SAF non trovato")
        return contentResolver.openInputStream(file)?.use { it.readBytes() }
            ?: throw IllegalStateException("Il provider SAF non può leggere il file")
    }

    private fun writeImmutable(parts: List<String>, bytes: ByteArray): Boolean {
        val parent = parentDirectory(parts)
        val name = parts.last()
        if (findChild(parent, name) != null) return false
        val temporaryName = "$name.part"
        if (findChild(parent, temporaryName) != null) {
            throw IllegalStateException("Esiste già un segmento temporaneo incompleto")
        }
        val temporary = DocumentsContract.createDocument(
            contentResolver,
            parent,
            "application/octet-stream",
            temporaryName
        ) ?: throw IllegalStateException("Il provider SAF non può creare il segmento temporaneo")
        contentResolver.openOutputStream(temporary, "wt")?.use { stream ->
            stream.write(bytes)
            stream.flush()
        } ?: throw IllegalStateException("Il provider SAF non può scrivere il segmento")
        val renamed = DocumentsContract.renameDocument(contentResolver, temporary, name)
        if (renamed == null) {
            throw IllegalStateException(
                "Il provider SAF non supporta la rinomina atomica; il file .part è stato lasciato intatto"
            )
        }
        return true
    }
}
