package com.nihonlist.app.util

import android.content.Context
import android.os.Environment
import com.nihonlist.app.AppStore
import com.nihonlist.app.data.importer.BackupManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** 自动备份：每天首次保存及练习作答变化时覆盖写入「文件」可见的 Documents/NihonList/Backups/NihonList-backup.json，只保留一份。 */
object AutoBackup {
    private const val PREFS = "auto_backup"
    private const val KEY_LAST_DAY = "autoBackup.lastDay"

    suspend fun backupIfNeeded(context: Context, store: AppStore, enabled: Boolean, force: Boolean = false) {
        if (!enabled) return
        val app = context.applicationContext
        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        if (!force && prefs.getString(KEY_LAST_DAY, null) == today) return
        prefs.edit().putString(KEY_LAST_DAY, today).apply()
        withContext(Dispatchers.IO) {
            runCatching {
                val dir = File(app.getExternalFilesDir(Environment.DIRECTORY_DOCUMENTS) ?: app.filesDir, "NihonList/Backups")
                dir.mkdirs()
                val backup = File(dir, "NihonList-backup.json")
                val tmp = File(dir, "NihonList-backup.json.tmp")
                tmp.writeText(BackupManager.export(store), Charsets.UTF_8)
                if (backup.exists()) backup.delete()
                tmp.renameTo(backup)
            }
        }
    }
}
