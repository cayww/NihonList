package com.nihonlist.app.data.db

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Upsert
import kotlinx.coroutines.flow.Flow

// ---------------------------------------------------------------------------
// 词汇 / 语法（Room 结构化内容表，首启由 assets JSON 导入）
// ---------------------------------------------------------------------------

@Entity(tableName = "app_meta")
data class AppMetaEntity(@PrimaryKey val key: String, val value: String)

@Entity(tableName = "vocab_words", primaryKeys = ["id", "library"])
data class VocabWordEntity(
    val id: String,
    val library: String,
    val w: String,
    val k: String,
    val m: String,
    val l: String,
    val a: String?,
    val p: String?,
    val n: String?,
    val f: String?,
    val tJson: String?,
    val sJson: String?,
    val o: String?,
    val fr: Int?,
)

@Entity(tableName = "vocab_collections", primaryKeys = ["id", "library"])
data class VocabCollectionEntity(
    val id: String,
    val library: String,
    val name: String,
    val note: String,
    val idsJson: String,
)

@Entity(tableName = "grammar_points", primaryKeys = ["id", "library"])
data class GrammarPointEntity(
    val id: String,
    val library: String,
    val pattern: String,
    val level: String,
    val kana: String,
    val category: String,
    val meaning: String,
    val basis: String,
    val similarJson: String?,
    val sensesJson: String?,
    val comparisonsJson: String?,
    val tJson: String?,
)

@Entity(tableName = "grammar_collections", primaryKeys = ["id", "library"])
data class GrammarCollectionEntity(
    val id: String,
    val library: String,
    val name: String,
    val note: String,
    val idsJson: String,
)

// ---------------------------------------------------------------------------
// 学习状态：单词状态、语法状态、学习日志、计划、错题本、笔记、AI 缓存等
// ---------------------------------------------------------------------------

@Entity(tableName = "word_states")
data class WordStateEntity(
    @PrimaryKey val wordId: String,
    val hardness: Int = 0,
    val starredAt: Long? = null,
    val meaningOverride: String? = null,
)

@Entity(tableName = "grammar_states")
data class GrammarStateEntity(
    @PrimaryKey val pointId: String,
    val mastered: Boolean = false,
    val starred: Boolean = false,
    val starredAt: Long? = null,
    val hardness: Int = 0,
    val meaningOverride: String? = null,
)

/** 单词计划：config / lists / dayDone / known 以 JSON 列保存，等价于 iOS PlanProgress。 */
@Entity(tableName = "word_plans")
data class WordPlanEntity(
    @PrimaryKey val planKey: String,
    val configJson: String,
    val listsJson: String,
    val dayDoneJson: String,
    val knownJson: String,
    val currentDay: Int,
    val sortMode: String,
    val shuffleSeed: Long,
    val startDate: String?,
    val createdAt: Long,
)

/** 语法计划：等价于 iOS GrammarPlanProgress。 */
@Entity(tableName = "grammar_plans")
data class GrammarPlanEntity(
    @PrimaryKey val planKey: String,
    val configJson: String,
    val listsJson: String,
    val dayDoneJson: String,
    val currentDay: Int,
    val sortMode: String,
    val shuffleSeed: Long,
    val startDate: String?,
    val createdAt: Long,
)

/** 每日学习记录（打卡日历与统计）。 */
@Entity(tableName = "study_days")
data class StudyDayEntity(
    @PrimaryKey val dayKey: String,
    val learned: Int = 0,
    val reviewed: Int = 0,
    val quizCorrect: Int = 0,
    val quizTotal: Int = 0,
    val wordQuizCorrect: Int = 0,
    val wordQuizTotal: Int = 0,
    val grammarQuizCorrect: Int = 0,
    val grammarQuizTotal: Int = 0,
    val grammarLearned: Int = 0,
    val grammarReviewed: Int = 0,
    val wordCheckedIn: Boolean = false,
    val grammarCheckedIn: Boolean = false,
    val wordCheckedPlanKeysJson: String = "[]",
    val grammarCheckedPlanKeysJson: String = "[]",
    val planCheckedIn: Boolean = false,
)

/** 错题本 / 收藏本（payloadJson 保存完整 WrongBookEntry）。 */
@Entity(tableName = "wrong_book_entries")
data class WrongBookEntity(
    @PrimaryKey val id: String,
    val payloadJson: String,
    val isFavorite: Boolean,
    val addedAt: Long,
)

/** 个人笔记：键为 word:<id> / grammar:<id> / custom:<uuid>。 */
@Entity(tableName = "notes")
data class NoteEntity(
    @PrimaryKey val noteKey: String,
    val payloadJson: String,
    val updatedAt: Long,
)

/** AI 释义缓存。 */
@Entity(tableName = "ai_explanations")
data class AIExplanationEntity(
    @PrimaryKey val cacheKey: String,
    val kind: String,
    val refId: String,
    val content: String,
    val provider: String?,
    val model: String?,
    val createdAt: Long,
    val updatedAt: Long,
)

/** 测试结果强弱项：键为 word:<级别> / grammar:<级别>。 */
@Entity(tableName = "quiz_buckets")
data class QuizBucketEntity(
    @PrimaryKey val bucketKey: String,
    val correct: Int,
    val total: Int,
)

@Entity(tableName = "study_sessions")
data class StudySessionEntity(
    @PrimaryKey val id: String,
    val startedAt: Long,
    val endedAt: Long,
    val durationSeconds: Int,
    val kind: String,
)

@Entity(tableName = "sentence_analyses")
data class SentenceAnalysisEntity(
    @PrimaryKey val sentence: String,
    val reference: String,
    val result: String,
    val createdAt: Long,
    val updatedAt: Long,
)

@Entity(tableName = "exam_records")
data class ExamRecordEntity(
    @PrimaryKey val id: String,
    val payloadJson: String,
    val finishedAt: Long,
)

/** 真题作答（独立表，用于备份与续做）。 */
@Entity(tableName = "exam_answers", primaryKeys = ["examId", "questionId"])
data class ExamAnswerEntity(
    val examId: String,
    val questionId: String,
    val selectedIndex: Int,
)

// ---------------------------------------------------------------------------
// DAO
// ---------------------------------------------------------------------------

@Dao
interface MetaDao {
    @Query("SELECT value FROM app_meta WHERE `key` = :key")
    suspend fun get(key: String): String?

    @Upsert
    suspend fun put(entity: AppMetaEntity)

    @Query("DELETE FROM app_meta")
    suspend fun clear()
}

@Dao
interface ContentDao {
    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertWords(words: List<VocabWordEntity>)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertWordCollections(collections: List<VocabCollectionEntity>)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertGrammarPoints(points: List<GrammarPointEntity>)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertGrammarCollections(collections: List<GrammarCollectionEntity>)

    @Query("SELECT * FROM vocab_words WHERE library = :library")
    suspend fun vocabWords(library: String): List<VocabWordEntity>

    @Query("SELECT * FROM vocab_collections WHERE library = :library")
    suspend fun vocabCollections(library: String): List<VocabCollectionEntity>

    @Query("SELECT * FROM grammar_points WHERE library = :library")
    suspend fun grammarPoints(library: String): List<GrammarPointEntity>

    @Query("SELECT * FROM grammar_collections WHERE library = :library")
    suspend fun grammarCollections(library: String): List<GrammarCollectionEntity>

    @Query("SELECT COUNT(*) FROM vocab_words WHERE library = :library")
    suspend fun wordCount(library: String): Int

    @Query("SELECT COUNT(*) FROM grammar_points WHERE library = :library")
    suspend fun grammarCount(library: String): Int

    @Query("SELECT * FROM vocab_words WHERE library = :library AND (w LIKE :q OR k LIKE :q OR m LIKE :q) LIMIT :limit")
    suspend fun searchWords(library: String, q: String, limit: Int): List<VocabWordEntity>

    @Query("DELETE FROM vocab_words")
    suspend fun clearWords()

    @Query("DELETE FROM vocab_collections")
    suspend fun clearVocabCollections()

    @Query("DELETE FROM grammar_points")
    suspend fun clearGrammarPoints()

    @Query("DELETE FROM grammar_collections")
    suspend fun clearGrammarCollections()
}

@Dao
interface WordStateDao {
    @Query("SELECT * FROM word_states")
    suspend fun all(): List<WordStateEntity>

    @Upsert
    suspend fun upsert(state: WordStateEntity)

    @Query("DELETE FROM word_states")
    suspend fun clear()

    @Query("UPDATE word_states SET hardness = 0 WHERE wordId = :wordId")
    suspend fun clearHardness(wordId: String)

    @Query("UPDATE word_states SET starredAt = NULL, meaningOverride = NULL WHERE wordId = :wordId")
    suspend fun clearStar(wordId: String)
}

@Dao
interface GrammarStateDao {
    @Query("SELECT * FROM grammar_states")
    suspend fun all(): List<GrammarStateEntity>

    @Upsert
    suspend fun upsert(state: GrammarStateEntity)

    @Query("UPDATE grammar_states SET mastered = 0 WHERE pointId = :pointId")
    suspend fun clearMastered(pointId: String)

    @Query("DELETE FROM grammar_states")
    suspend fun clear()

    @Query("UPDATE grammar_states SET starred = 0, starredAt = NULL, meaningOverride = NULL")
    suspend fun clearStars()
}

@Dao
interface PlanDao {
    @Query("SELECT * FROM word_plans")
    suspend fun wordPlans(): List<WordPlanEntity>

    @Upsert
    suspend fun upsertWordPlan(plan: WordPlanEntity)

    @Query("DELETE FROM word_plans WHERE planKey = :key")
    suspend fun deleteWordPlan(key: String)

    @Query("DELETE FROM word_plans")
    suspend fun clearWordPlans()

    @Query("SELECT * FROM grammar_plans")
    suspend fun grammarPlans(): List<GrammarPlanEntity>

    @Upsert
    suspend fun upsertGrammarPlan(plan: GrammarPlanEntity)

    @Query("DELETE FROM grammar_plans WHERE planKey = :key")
    suspend fun deleteGrammarPlan(key: String)

    @Query("DELETE FROM grammar_plans")
    suspend fun clearGrammarPlans()
}

@Dao
interface StudyDayDao {
    @Query("SELECT * FROM study_days")
    suspend fun all(): List<StudyDayEntity>

    @Upsert
    suspend fun upsert(record: StudyDayEntity)

    @Query("DELETE FROM study_days")
    suspend fun clear()

    @Query("SELECT * FROM study_days ORDER BY dayKey")
    fun observeAll(): Flow<List<StudyDayEntity>>
}

@Dao
interface MiscDao {
    @Query("SELECT * FROM wrong_book_entries ORDER BY addedAt DESC")
    suspend fun wrongBook(): List<WrongBookEntity>

    @Upsert
    suspend fun upsertWrong(entry: WrongBookEntity)

    @Query("DELETE FROM wrong_book_entries WHERE id = :id")
    suspend fun deleteWrong(id: String)

    @Query("DELETE FROM wrong_book_entries")
    suspend fun clearWrong()

    @Query("DELETE FROM wrong_book_entries WHERE isFavorite = 0 AND payloadJson LIKE '%\"source\":\"manual\"%' OR (isFavorite = 0 AND id LIKE 'manual:%')")
    suspend fun clearWrongOnly()

    @Query("DELETE FROM wrong_book_entries WHERE isFavorite = 0")
    suspend fun deleteNonFavorites()

    @Query("DELETE FROM wrong_book_entries WHERE isFavorite = 1")
    suspend fun deleteFavorites()

    @Query("SELECT * FROM notes")
    suspend fun notes(): List<NoteEntity>

    @Upsert
    suspend fun upsertNote(note: NoteEntity)

    @Query("DELETE FROM notes WHERE noteKey = :key")
    suspend fun deleteNote(key: String)

    @Query("DELETE FROM notes")
    suspend fun clearNotes()

    @Query("SELECT * FROM ai_explanations")
    suspend fun aiExplanations(): List<AIExplanationEntity>

    @Upsert
    suspend fun upsertAI(entity: AIExplanationEntity)

    @Query("SELECT * FROM quiz_buckets")
    suspend fun quizBuckets(): List<QuizBucketEntity>

    @Upsert
    suspend fun upsertBucket(bucket: QuizBucketEntity)

    @Query("SELECT * FROM study_sessions")
    suspend fun sessions(): List<StudySessionEntity>

    @Upsert
    suspend fun upsertSession(session: StudySessionEntity)

    @Query("DELETE FROM study_sessions")
    suspend fun clearSessions()

    @Query("SELECT * FROM sentence_analyses")
    suspend fun sentenceAnalyses(): List<SentenceAnalysisEntity>

    @Upsert
    suspend fun upsertSentenceAnalysis(entity: SentenceAnalysisEntity)

    @Query("DELETE FROM sentence_analyses WHERE sentence = :sentence")
    suspend fun deleteSentenceAnalysis(sentence: String)

    @Query("DELETE FROM sentence_analyses")
    suspend fun clearSentenceAnalyses()

    @Query("SELECT * FROM exam_records ORDER BY finishedAt DESC")
    suspend fun examRecords(): List<ExamRecordEntity>

    @Upsert
    suspend fun upsertExamRecord(record: ExamRecordEntity)

    @Query("DELETE FROM exam_records")
    suspend fun clearExamRecords()

    @Query("SELECT * FROM exam_answers")
    suspend fun examAnswers(): List<ExamAnswerEntity>

    @Upsert
    suspend fun upsertExamAnswer(answer: ExamAnswerEntity)
}

// ---------------------------------------------------------------------------
// Database
// ---------------------------------------------------------------------------

@Database(
    entities = [
        AppMetaEntity::class,
        VocabWordEntity::class,
        VocabCollectionEntity::class,
        GrammarPointEntity::class,
        GrammarCollectionEntity::class,
        WordStateEntity::class,
        GrammarStateEntity::class,
        WordPlanEntity::class,
        GrammarPlanEntity::class,
        StudyDayEntity::class,
        WrongBookEntity::class,
        NoteEntity::class,
        AIExplanationEntity::class,
        QuizBucketEntity::class,
        StudySessionEntity::class,
        SentenceAnalysisEntity::class,
        ExamRecordEntity::class,
        ExamAnswerEntity::class,
    ],
    version = 1,
    exportSchema = false,
)
abstract class AppDatabase : RoomDatabase() {
    abstract fun metaDao(): MetaDao
    abstract fun contentDao(): ContentDao
    abstract fun wordStateDao(): WordStateDao
    abstract fun grammarStateDao(): GrammarStateDao
    abstract fun planDao(): PlanDao
    abstract fun studyDayDao(): StudyDayDao
    abstract fun miscDao(): MiscDao

    companion object {
        fun build(context: Context): AppDatabase =
            Room.databaseBuilder(context.applicationContext, AppDatabase::class.java, "nihonlist.db")
                .fallbackToDestructiveMigration(dropAllTables = true)
                .build()
    }
}