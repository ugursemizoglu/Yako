package com.yakamoz.yako

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.OpenableColumns
import android.util.Log
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.Executors

/**
 * "ogrenme" klasörü (lib/library/files.dart). Klasörü kullanıcı Android'in kendi
 * ekranında seçer; Yako yalnızca o klasöre ulaşır, depolama izni istemez.
 */
class LibraryBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "yako/library")
    private val prefs = activity.getSharedPreferences("kutuphane", Context.MODE_PRIVATE)
    private val resolver = activity.contentResolver

    /** Aynı klasör iki kez açılmasın diye dosya işleri sırayla yapılır. */
    private val worker = Executors.newSingleThreadExecutor()
    private var picking: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<List<String>>("path").orEmpty()
        val name = call.argument<String>("name").orEmpty()
        when (call.method) {
            "ready" -> work(result) { ready() }
            "pick" -> pick(result)
            "choose" -> choose(result)
            "list" -> work(result) {
                children(folder(path)).filter { !it.dir && !it.name.endsWith(PART) }.map {
                    mapOf("name" to it.name, "size" to it.size, "modified" to it.modified)
                }
            }
            "read" -> work(result) { read(uriOf(path, name)) }
            "readPdf" -> work(result) { readPdf(uriOf(path, name)) }
            "write" -> work(result) {
                put(path, name, replace = true, call.argument<ByteArray>("bytes")!!.inputStream())
            }
            "copy" -> work(result) {
                val source = resolver.openInputStream(Uri.parse(call.argument("uri")))
                    ?: throw IOException()
                put(path, name, call.argument<Boolean>("replace") == true, source)
            }
            "delete" -> work(result) {
                DocumentsContract.deleteDocument(resolver, uriOf(path, name))
            }
            "uri" -> work(result) { uriOf(path, name).toString() }
            "openLink" -> openLink(Uri.parse(call.argument("url")), result)
            "awake" -> {
                val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (call.argument<Boolean>("on") == true) activity.window.addFlags(flag)
                else activity.window.clearFlags(flag)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun work(result: MethodChannel.Result, job: () -> Any?) {
        worker.execute {
            val answer: () -> Unit = try {
                val value = job().let { if (it is Unit) null else it }
                ({ result.success(value) })
            } catch (e: Exists) {
                ({ result.error("exists", null, null) })
            } catch (e: TooBig) {
                ({ result.error("too_big", null, null) })
            } catch (e: SecurityException) {
                ({ result.error("no_folder", null, null) })
            } catch (e: Exception) {
                Log.w("Yako", "Kütüphane: ${e.javaClass.simpleName}") // Dosya adı loga yazılmaz.
                ({ result.error("failed", null, null) })
            }
            activity.runOnUiThread(answer)
        }
    }


    // --- Klasör ---

    private val tree get() = prefs.getString("tree", null)?.let(Uri::parse)

    private fun ready(): Boolean {
        val tree = tree ?: return false
        if (resolver.persistedUriPermissions.none { it.uri == tree && it.isWritePermission }) {
            return false
        }
        // Klasör telefondan silinmiş olabilir.
        return try {
            resolver.query(
                document(prefs.getString("root", null) ?: return false),
                arrayOf(Document.COLUMN_DOCUMENT_ID), null, null, null,
            )?.use { it.moveToFirst() } ?: false
        } catch (e: Exception) {
            false
        }
    }

    private fun pick(result: MethodChannel.Result) {
        // Klasör hazır dursun ki kullanıcı yalnızca "Bu klasörü kullan"a bassın.
        try {
            @Suppress("DEPRECATION")
            File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS),
                ROOT,
            ).mkdirs()
        } catch (e: SecurityException) {
            // Açılamazsa kullanıcı Documents'ı seçer, klasör onun içinde açılır.
        }
        val start = DocumentsContract.buildDocumentUri(STORAGE, "primary:Documents/$ROOT")
        open(
            Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                .putExtra("android.provider.extra.INITIAL_URI", start),
            PICK, result,
        )
    }

    private fun choose(result: MethodChannel.Result) = open(
        // SRT'nin türünü telefonlar tanımaz; uzantıyı Dart denetler.
        Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*")
            .addCategory(Intent.CATEGORY_OPENABLE)
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true),
        CHOOSE, result,
    )

    private fun open(intent: Intent, request: Int, result: MethodChannel.Result) {
        picking?.success(null)
        picking = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, request)
        } catch (e: ActivityNotFoundException) {
            picking = null
            result.error("no_app", null, null)
        }
    }

    fun onActivityResult(request: Int, code: Int, data: Intent?) {
        if (request != PICK && request != CHOOSE) return
        val waiting = picking ?: return
        picking = null
        if (code != Activity.RESULT_OK || data == null) return waiting.success(null)
        if (request == PICK) {
            val uri = data.data ?: return waiting.success(null)
            work(waiting) { adopt(uri) }
        } else {
            val clip = data.clipData
            val uris = if (clip == null) {
                listOfNotNull(data.data)
            } else {
                (0 until clip.itemCount).map { clip.getItemAt(it).uri }
            }
            work(waiting) { uris.map { mapOf("uri" to it.toString(), "name" to nameOf(it)) } }
        }
    }

    /** Seçilen "ogrenme" klasörünü, başka klasörse içindeki "ogrenme"yi kullanır. */
    private fun adopt(uri: Uri): Boolean {
        val access =
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        resolver.takePersistableUriPermission(uri, access)
        val old = tree
        val picked = DocumentsContract.getTreeDocumentId(uri)
        val name = resolver.query(
            DocumentsContract.buildDocumentUriUsingTree(uri, picked),
            arrayOf(Document.COLUMN_DISPLAY_NAME), null, null, null,
        )?.use { if (it.moveToFirst()) it.getString(0) else null }.orEmpty()
        prefs.edit().putString("tree", uri.toString()).commit()
        val root = if (name.lowercase() in setOf(ROOT, "öğrenme")) picked else child(picked, ROOT)
        prefs.edit().putString("root", root).commit()
        if (old != null && old != uri) {
            try {
                resolver.releasePersistableUriPermission(old, access)
            } catch (e: SecurityException) {
                // İzin zaten geri alınmış.
            }
        }
        return true
    }

    // --- Dosyalar ---

    private class Doc(
        val id: String,
        val name: String,
        val dir: Boolean,
        val size: Long,
        val modified: Long,
    )

    private fun document(id: String) =
        DocumentsContract.buildDocumentUriUsingTree(tree ?: throw SecurityException(), id)

    private fun children(parent: String): List<Doc> {
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(
            tree ?: throw SecurityException(), parent,
        )
        val columns = arrayOf(
            Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
            Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED,
        )
        val cursor = resolver.query(uri, columns, null, null, null) ?: throw IOException()
        return cursor.use {
            buildList {
                while (it.moveToNext()) {
                    val dir = it.getString(2) == Document.MIME_TYPE_DIR
                    add(Doc(it.getString(0), it.getString(1), dir, it.getLong(3), it.getLong(4)))
                }
            }
        }
    }

    /** Alt klasör; yoksa açar. */
    private fun child(parent: String, name: String): String =
        children(parent).firstOrNull { it.dir && it.name.equals(name, ignoreCase = true) }?.id
            ?: DocumentsContract.getDocumentId(create(parent, Document.MIME_TYPE_DIR, name))

    private fun create(parent: String, type: String, name: String) =
        DocumentsContract.createDocument(resolver, document(parent), type, name)
            ?: throw IOException()

    private fun folder(path: List<String>) =
        path.fold(prefs.getString("root", null) ?: throw SecurityException(), ::child)

    private fun find(parent: String, name: String) =
        children(parent).firstOrNull { !it.dir && it.name.equals(name, ignoreCase = true) }

    private fun uriOf(path: List<String>, name: String) =
        document((find(folder(path), name) ?: throw IOException()).id)

    /** Önce yanına yazar; yarıda kalırsa eski dosya olduğu gibi durur. */
    private fun put(path: List<String>, name: String, replace: Boolean, source: InputStream) =
        source.use {
            val parent = folder(path)
            if (!replace && find(parent, name) != null) throw Exists()
            children(parent).filter { it.name.endsWith(PART) }.forEach {
                DocumentsContract.deleteDocument(resolver, document(it.id))
            }
            val part = create(parent, "application/octet-stream", name + PART)
            try {
                (resolver.openOutputStream(part, "wt") ?: throw IOException())
                    .use { out -> source.copyTo(out, 1 shl 16) }
                find(parent, name)?.let {
                    DocumentsContract.deleteDocument(resolver, document(it.id))
                }
                DocumentsContract.renameDocument(resolver, part, name)
            } catch (e: Exception) {
                try {
                    DocumentsContract.deleteDocument(resolver, part)
                } catch (_: Exception) {
                    // Bir sonraki yazmada temizlenir.
                }
                throw e
            }
            Unit
        }

    private fun read(uri: Uri): ByteArray {
        val bytes = ByteArrayOutputStream()
        (resolver.openInputStream(uri) ?: throw IOException()).use {
            val chunk = ByteArray(1 shl 16)
            while (true) {
                val count = it.read(chunk)
                if (count < 0) break
                bytes.write(chunk, 0, count)
                if (bytes.size() > MAX_TEXT) throw TooBig()
            }
        }
        return bytes.toByteArray()
    }

    /** PDF'teki yazı; Android 15'ten eskisinde telefonun yazı okuyucusu yok. */
    private fun readPdf(uri: Uri): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.VANILLA_ICE_CREAM) return ""
        val file = resolver.openFileDescriptor(uri, "r") ?: throw IOException()
        return file.use {
            PdfRenderer(it).use { pdf ->
                buildString {
                    for (i in 0 until minOf(pdf.pageCount, MAX_PAGES)) {
                        pdf.openPage(i).use { page ->
                            page.textContents.forEach { part -> append(part.text).append('\n') }
                        }
                        if (length > MAX_TEXT) break
                    }
                }
            }
        }
    }

    private fun nameOf(uri: Uri) =
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }.orEmpty()

    private fun openLink(uri: Uri, result: MethodChannel.Result) {
        if (uri.scheme != "https" && uri.scheme != "http") {
            return result.error("failed", null, null)
        }
        try {
            activity.startActivity(
                Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("no_app", null, null)
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    private class Exists : Exception()
    private class TooBig : Exception()

    private companion object {
        const val ROOT = "ogrenme"
        const val PART = ".yako-part"
        const val STORAGE = "com.android.externalstorage.documents"
        const val PICK = 4106
        const val CHOOSE = 4107
        const val MAX_PAGES = 300
        const val MAX_TEXT = 5 * 1024 * 1024
    }
}
