package com.nihonlist.app.data.prefs

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.nihonlist.app.data.AIProvider
import com.nihonlist.app.data.DisplayMode
import com.nihonlist.app.data.GrammarLibrary
import com.nihonlist.app.data.GrammarTapBehavior
import com.nihonlist.app.data.OnlineDictionary
import com.nihonlist.app.data.SingleStyle
import com.nihonlist.app.data.StudyMode
import com.nihonlist.app.data.TapBehavior
import com.nihonlist.app.data.VocabLibrary
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

private val Context.settingsDataStore: DataStore<Preferences> by preferencesDataStore(name = "nihonlist_settings")

/**
 * 用户偏好（DataStore Preferences）。字段与 iOS UserSettingsKeys / AppSettingsSnapshot 一一对应；
 * AI API Key 在 iOS 端存 Keychain，Android 端无同等 Keychain，暂存于本机 DataStore（见 MIGRATION_NOTES.md）。
 */
@Serializable
data class AppSettings(
    val animationsEnabled: Boolean = true,
    val hapticFeedbackEnabled: Boolean = true,
    val displayMode: DisplayMode = DisplayMode.BILINGUAL,
    val singleStyle: SingleStyle = SingleStyle.SLIDE,
    val tapBehavior: TapBehavior = TapBehavior.DEFAULT,
    val grammarDisplayMode: DisplayMode = DisplayMode.BILINGUAL,
    val grammarSingleStyle: SingleStyle = SingleStyle.SLIDE,
    val grammarTapBehavior: GrammarTapBehavior = GrammarTapBehavior.DEFAULT,
    /** 系统 TTS 语速，0.1–0.9，默认 0.45（对应 iOS 0.45）。 */
    val speechRate: Float = 0.45f,
    val reminderEnabled: Boolean = false,
    val reminderHour: Int = 20,
    val reminderMinute: Int = 0,
    val appBadgeEnabled: Boolean = false,
    val dictionaries: List<OnlineDictionary> = DEFAULT_DICTIONARIES,
    val aiEndpoint: String = "https://api.deepseek.com/chat/completions",
    val aiModel: String = "deepseek-chat",
    val aiApiKey: String = "",
    val autoBackupEnabled: Boolean = true,
    val playMeaningInDictation: Boolean = false,
    val studyMode: StudyMode = StudyMode.WORDS,
    val vocabLibrary: VocabLibrary = VocabLibrary.STANDARD,
    val grammarLibrary: GrammarLibrary = GrammarLibrary.STANDARD,
    val grammarDefaultLevel: String = "N5",
    val dictationRepeatCount: Int = 1,
    val dictationInterval: Double = 2.0,
    val dictationAutoNext: Boolean = true,
    val dictationLoopPlaylist: Boolean = false,
    val dictationContentMode: DisplayMode = DisplayMode.BILINGUAL,
) {
    val aiProvider: AIProvider get() = AIProvider.matching(aiEndpoint) ?: AIProvider.CUSTOM
    val enabledDictionaries: List<OnlineDictionary> get() = dictionaries.filter { it.enabled }
    val aiSummary: String
        get() = "%s · %s".format(aiProvider.title, if (aiModel.isBlank()) "未设置模型" else aiModel)

    companion object {
        val DEFAULT_DICTIONARIES = listOf(
            OnlineDictionary("youdao", "有道日语词典", "https://dict.youdao.com/result?word=@word@&lang=ja", true, true),
            OnlineDictionary("weblio", "Weblio 日中中日", "https://cjjc.weblio.jp/content/@word@", true, true),
            OnlineDictionary("weblio-jp", "Weblio 国語辞典", "https://www.weblio.jp/content/@word@", true, true),
            OnlineDictionary("jisho", "Jisho", "https://jisho.org/search/@word@", true, true),
            OnlineDictionary("takoboto", "Takoboto", "https://takoboto.jp/?q=@word@", false, true),
            OnlineDictionary("bing", "必应搜索", "https://cn.bing.com/search?q=@word@", false, true),
        )
    }
}

class SettingsStore(private val context: Context) {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    private val key = stringPreferencesKey("settings.json")

    val settings: Flow<AppSettings> = context.settingsDataStore.data.map { prefs ->
        prefs[key]?.let { runCatching { json.decodeFromString<AppSettings>(it) }.getOrNull() } ?: AppSettings()
    }

    suspend fun update(transform: (AppSettings) -> AppSettings) {
        context.settingsDataStore.edit { prefs ->
            val current = prefs[key]?.let { runCatching { json.decodeFromString<AppSettings>(it) }.getOrNull() } ?: AppSettings()
            prefs[key] = json.encodeToString(AppSettings.serializer(), transform(current))
        }
    }

    /** 重置全部设置（对应 UserSettingsDefaults.reset）。 */
    suspend fun reset() {
        context.settingsDataStore.edit { it.clear() }
    }

    suspend fun exportSnapshot(): AppSettings {
        val prefs = context.settingsDataStore.data.first()
        return prefs[key]?.let { runCatching { json.decodeFromString<AppSettings>(it) }.getOrNull() } ?: AppSettings()
    }

    suspend fun importSnapshot(snapshot: AppSettings) {
        context.settingsDataStore.edit { prefs -> prefs[key] = json.encodeToString(AppSettings.serializer(), snapshot) }
    }
}