package com.nihonlist.app

import android.app.Application
import android.content.Context
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.nihonlist.app.data.ContentRepository
import com.nihonlist.app.data.SearchTextNormalizer
import com.nihonlist.app.data.db.AppDatabase
import com.nihonlist.app.data.prefs.SettingsStore
import com.nihonlist.app.util.SpeechController
import kotlinx.coroutines.launch

class AppContainer(context: Context) {
    val db: AppDatabase = AppDatabase.build(context)
    val prefs: SettingsStore = SettingsStore(context)
    val content: ContentRepository = ContentRepository(context, db)
    val store: AppStore = AppStore(context, db, prefs, content)
    val speech: SpeechController = SpeechController(context)
}

class NihonListApplication : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        SearchTextNormalizer.init(this)
        container = AppContainer(this)
    }
}

/** 全局 ViewModel：持有 AppStore 的 StateFlow，并向 Compose 暴露协程入口。 */
class AppViewModel(application: Application) : AndroidViewModel(application) {
    private val container: AppContainer = (application as NihonListApplication).container
    val store: AppStore = container.store
    val speech: SpeechController = container.speech
    val content: ContentRepository = container.content
    val prefs: SettingsStore = container.prefs

    val state = store.state
    val ui = store.ui
    val settings = store.settings
    val contentVersion = store.contentVersion

    init {
        viewModelScope.launch { store.initialize() }
    }

    fun launch(block: suspend AppStore.() -> Unit) {
        viewModelScope.launch { store.block() }
    }
}