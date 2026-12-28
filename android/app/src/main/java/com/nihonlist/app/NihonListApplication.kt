package com.nihonlist.app

import android.app.Application
import android.content.Context
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.nihonlist.app.data.ContentRepository
import com.nihonlist.app.data.SearchTextNormalizer
import com.nihonlist.app.data.db.AppDatabase
import com.nihonlist.app.data.prefs.SettingsStore
import com.nihonlist.app.util.ExampleAudioCache
import com.nihonlist.app.util.SpeechController
import com.nihonlist.app.util.WordAudioCache
import com.nihonlist.app.util.ReminderService
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch

class AppContainer(context: Context) {
    val db: AppDatabase = AppDatabase.build(context)
    val prefs: SettingsStore = SettingsStore(context)
    val content: ContentRepository = ContentRepository(context, db)
    val store: AppStore = AppStore(context, db, prefs, content)
    val wordAudio: WordAudioCache = WordAudioCache(context)
    val exampleAudio: ExampleAudioCache = ExampleAudioCache(context)
    val speech: SpeechController = SpeechController(context, wordAudio, exampleAudio)
}

class NihonListApplication : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        SearchTextNormalizer.init(this)
        container = AppContainer(this)
        ReminderService.createChannels(this)
        ReminderService.restoreAfterBoot(this)
    }
}

/** 全局 ViewModel：持有 AppStore 的 StateFlow，并向 Compose 暴露协程入口。 */
class AppViewModel(application: Application) : AndroidViewModel(application) {
    private val container: AppContainer = (application as NihonListApplication).container
    val store: AppStore = container.store
    val speech: SpeechController = container.speech
    val wordAudio: WordAudioCache = container.wordAudio
    val exampleAudio: ExampleAudioCache = container.exampleAudio
    val content: ContentRepository = container.content
    val prefs: SettingsStore = container.prefs

    val state = store.state
    val ui = store.ui
    val settings = store.settings
    val contentVersion = store.contentVersion

    init {
        viewModelScope.launch { store.initialize() }
        val app = getApplication<NihonListApplication>()
        viewModelScope.launch {
            prefs.settings.collect { s ->
                ReminderService.syncReminder(app, s.reminderEnabled, s.reminderHour, s.reminderMinute)
            }
        }
        viewModelScope.launch {
            combine(store.state, prefs.settings) { st, s -> st.ready to s.autoBackupEnabled }.collect { (ready, enabled) ->
                if (ready && enabled) com.nihonlist.app.util.AutoBackup.backupIfNeeded(app, store, true)
            }
        }
        viewModelScope.launch {
            combine(prefs.settings, store.state) { s, _ -> s }.collect { s ->
                val summary = store.todayPlanSummary()
                val remaining = if (summary.hasTasks) maxOf(0, summary.totalTasks - summary.completedTasks) else 0
                ReminderService.updateBadge(app, remaining, s.appBadgeEnabled)
            }
        }
    }

    fun launch(block: suspend AppStore.() -> Unit) {
        viewModelScope.launch { store.block() }
    }
}