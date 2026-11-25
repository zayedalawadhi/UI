import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/persona_preset.dart';

/// Database service responsible for managing SQLite connection,
/// schema lifecycle, version migrations, foreign key enforcement, and transactions.
class DatabaseService {
  DatabaseService({
    DatabaseFactory? databaseFactory,
    String? customDbPath,
    Database? existingDb,
  }) : _databaseFactory = databaseFactory,
       _customDbPath = customDbPath,
       _db = existingDb;

  static const String databaseName = 'ai_core.db';
  static const int schemaVersion = 5;

  final DatabaseFactory? _databaseFactory;
  final String? _customDbPath;
  Database? _db;
  Future<Database>? _initFuture;

  /// Singleton instance for application runtime.
  static final DatabaseService instance = DatabaseService();

  /// Gets the initialized [Database] instance, opening it if not already open.
  /// Uses a shared initialization future to guard against concurrent openDatabase races.
  Future<Database> get database async {
    if (_db != null && _db!.isOpen) {
      return _db!;
    }
    _initFuture ??= _initDatabase().then((db) {
      _db = db;
      return db;
    });
    return _initFuture!;
  }

  Future<Database> _initDatabase() async {
    final factory = _databaseFactory ?? databaseFactory;
    final String path;
    if (_customDbPath != null) {
      path = _customDbPath;
    } else {
      final databasesPath = await factory.getDatabasesPath();
      path = p.join(databasesPath, databaseName);
    }

    return await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: _onConfigure,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  /// Enforce SQLite foreign key constraints.
  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON;');
  }

  /// Create database tables and indexes on first initialization.
  Future<void> _onCreate(Database db, int version) async {
    await db.transaction((txn) async {
      // 1. Conversations table (includes Phase 5.2 system_instruction/preset_id, and Phase 6.0 hyperparameters)
      await txn.execute('''
        CREATE TABLE conversations (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          provider_id TEXT NOT NULL,
          model_id TEXT NOT NULL,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          system_instruction TEXT,
          preset_id TEXT,
          temperature REAL,
          top_p REAL,
          max_output_tokens INTEGER
        );
      ''');

      // 2. Messages table with CASCADE delete
      await txn.execute('''
        CREATE TABLE messages (
          id TEXT PRIMARY KEY,
          conversation_id TEXT NOT NULL,
          role TEXT NOT NULL,
          content TEXT NOT NULL,
          created_at TEXT NOT NULL,
          status TEXT NOT NULL,
          FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
        );
      ''');

      // 3. Persona presets table
      await txn.execute('''
        CREATE TABLE persona_presets (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          description TEXT NOT NULL,
          system_instruction TEXT NOT NULL,
          is_built_in INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
      ''');

      // 4. Message attachments table with CASCADE delete
      await txn.execute('''
        CREATE TABLE message_attachments (
          id TEXT PRIMARY KEY,
          message_id TEXT NOT NULL,
          file_name TEXT NOT NULL,
          mime_type TEXT NOT NULL,
          file_size INTEGER NOT NULL,
          local_path TEXT NOT NULL,
          created_at TEXT NOT NULL,
          FOREIGN KEY (message_id) REFERENCES messages(id) ON DELETE CASCADE
        );
      ''');

      // 5. Message token usages table with CASCADE delete
      await txn.execute('''
        CREATE TABLE message_token_usages (
          id TEXT PRIMARY KEY,
          message_id TEXT NOT NULL,
          conversation_id TEXT NOT NULL,
          provider_id TEXT NOT NULL,
          model_id TEXT NOT NULL,
          attempt_number INTEGER NOT NULL DEFAULT 1,
          is_active INTEGER NOT NULL DEFAULT 1,
          prompt_tokens INTEGER,
          completion_tokens INTEGER,
          total_tokens INTEGER,
          cached_prompt_tokens INTEGER,
          reasoning_tokens INTEGER,
          status TEXT NOT NULL,
          created_at TEXT NOT NULL,
          FOREIGN KEY (message_id) REFERENCES messages(id) ON DELETE CASCADE,
          FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE,
          UNIQUE(message_id, attempt_number)
        );
      ''');

      // 6. Performance Indexes
      await txn.execute(
        'CREATE INDEX idx_messages_conversation_id ON messages(conversation_id);',
      );
      await txn.execute(
        'CREATE INDEX idx_messages_conversation_created ON messages(conversation_id, created_at);',
      );
      await txn.execute(
        'CREATE INDEX idx_conversations_updated_at ON conversations(updated_at DESC);',
      );
      await txn.execute(
        'CREATE INDEX idx_presets_is_built_in ON persona_presets(is_built_in);',
      );
      await txn.execute(
        'CREATE INDEX idx_attachments_message_id ON message_attachments(message_id);',
      );
      await txn.execute(
        'CREATE INDEX idx_token_usages_message_id ON message_token_usages(message_id);',
      );
      await txn.execute(
        'CREATE INDEX idx_token_usages_conversation_id ON message_token_usages(conversation_id);',
      );
      await txn.execute(
        'CREATE INDEX idx_token_usages_active ON message_token_usages(conversation_id, is_active);',
      );

      // 7. Seed built-in presets idempotently
      await _seedBuiltInPresets(txn);
    });
  }

  /// Handles schema migrations for future database versions.
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.transaction((txn) async {
        // Add columns to existing conversations table
        await txn.execute(
          'ALTER TABLE conversations ADD COLUMN system_instruction TEXT;',
        );
        await txn.execute(
          'ALTER TABLE conversations ADD COLUMN preset_id TEXT;',
        );

        // Create persona_presets table
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS persona_presets (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            description TEXT NOT NULL,
            system_instruction TEXT NOT NULL,
            is_built_in INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
          );
        ''');

        await txn.execute(
          'CREATE INDEX IF NOT EXISTS idx_presets_is_built_in ON persona_presets(is_built_in);',
        );

        // Seed built-ins idempotently
        await _seedBuiltInPresets(txn);
      });
    }

    if (oldVersion < 3) {
      await db.transaction((txn) async {
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS message_attachments (
            id TEXT PRIMARY KEY,
            message_id TEXT NOT NULL,
            file_name TEXT NOT NULL,
            mime_type TEXT NOT NULL,
            file_size INTEGER NOT NULL,
            local_path TEXT NOT NULL,
            created_at TEXT NOT NULL,
            FOREIGN KEY (message_id) REFERENCES messages(id) ON DELETE CASCADE
          );
        ''');

        await txn.execute(
          'CREATE INDEX IF NOT EXISTS idx_attachments_message_id ON message_attachments(message_id);',
        );
      });
    }

    if (oldVersion < 4) {
      await db.transaction((txn) async {
        await txn.execute(
          'ALTER TABLE conversations ADD COLUMN temperature REAL;',
        );
        await txn.execute('ALTER TABLE conversations ADD COLUMN top_p REAL;');
        await txn.execute(
          'ALTER TABLE conversations ADD COLUMN max_output_tokens INTEGER;',
        );
      });
    }

    if (oldVersion < 5) {
      await db.transaction((txn) async {
        await txn.execute('''
          CREATE TABLE IF NOT EXISTS message_token_usages (
            id TEXT PRIMARY KEY,
            message_id TEXT NOT NULL,
            conversation_id TEXT NOT NULL,
            provider_id TEXT NOT NULL,
            model_id TEXT NOT NULL,
            attempt_number INTEGER NOT NULL DEFAULT 1,
            is_active INTEGER NOT NULL DEFAULT 1,
            prompt_tokens INTEGER,
            completion_tokens INTEGER,
            total_tokens INTEGER,
            cached_prompt_tokens INTEGER,
            reasoning_tokens INTEGER,
            status TEXT NOT NULL,
            created_at TEXT NOT NULL,
            FOREIGN KEY (message_id) REFERENCES messages(id) ON DELETE CASCADE,
            FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE,
            UNIQUE(message_id, attempt_number)
          );
        ''');

        await txn.execute(
          'CREATE INDEX IF NOT EXISTS idx_token_usages_message_id ON message_token_usages(message_id);',
        );
        await txn.execute(
          'CREATE INDEX IF NOT EXISTS idx_token_usages_conversation_id ON message_token_usages(conversation_id);',
        );
        await txn.execute(
          'CREATE INDEX IF NOT EXISTS idx_token_usages_active ON message_token_usages(conversation_id, is_active);',
        );
      });
    }
  }

  /// Idempotently inserts default built-in persona presets using INSERT OR IGNORE.
  static Future<void> _seedBuiltInPresets(DatabaseExecutor db) async {
    for (final preset in PersonaPreset.builtInPresets) {
      await db.insert(
        'persona_presets',
        preset.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  /// Executes [action] inside an atomic database transaction.
  Future<T> transaction<T>(Future<T> Function(Transaction txn) action) async {
    final db = await database;
    return await db.transaction(action);
  }

  /// Closes the database connection.
  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
      _db = null;
    }
    _initFuture = null;
  }
}
