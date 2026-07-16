# Database Module Organization

This module organizes all database operations by concern and technology.

## Structure

```
database/
├── abstract/
│   └── database_interface.dart       # Interface defining all DB operations
├── sqlite/
│   └── sqlite_database.dart          # Local SQLite implementation
├── firebase/
│   └── firebase_database.dart        # Cloud Firestore implementation
├── database_manager.dart             # Unified manager (SQLite + Firebase)
├── index.dart                        # Barrel export for clean imports
└── README.md                         # This file
```

## Design Principles

### 1. **Separation of Concerns**
- **SQLite**: Local, offline-first persistence
- **Firebase**: Optional cloud sync (app works without it)
- **Manager**: Orchestrates both systems with intelligent fallbacks

### 2. **Database Interface Pattern**
- `DatabaseInterface` defines the contract all implementations follow
- Allows swapping implementations or adding new ones (e.g., local MongoDB)
- Single interface for consistent API across storage technologies

### 3. **Dual-Source Architecture**
- All user data stored locally first in SQLite
- Automatically synced to Firebase when online
- Works completely offline - no data loss
- Firebase provides backup and cross-device sync

### 4. **Entity Organization**
Operations grouped by domain entity:
- **Users**: Authentication, profiles, metadata
- **Hardware Devices**: BLE device tracking
- **Exercises**: Exercise library and categories
- **Workouts**: Session and set tracking
- **Stats**: Progress metrics (weight, body composition)
- **Preferences**: User settings and customization

## Usage

### Simple Usage (Use Manager)
```dart
import 'package:liftright/database/index.dart';

final dbManager = DatabaseManager();
await dbManager.initialize();

// Create user (automatically syncs to Firebase if available)
final userId = await dbManager.createUser({
  'email': 'user@example.com',
  'password_hash': hashedPassword,
  'name': 'John Doe',
});

// Get user (from local SQLite)
final user = await dbManager.getUserById(userId);

// Record stats (saves locally, syncs to Firebase)
await dbManager.recordUserStats(userId, {
  'weight_kg': 80.5,
  'body_fat_percentage': 18.0,
});
```

### Direct Technology Access (If Needed)
```dart
// Access SQLite directly
final user = await dbManager.sqlite.getUserById(1);

// Access Firebase directly
final profile = await dbManager.firebase.getUserProfile(uid);

// Check connectivity
if (dbManager.firebaseEnabled && dbManager.isOnline) {
  await dbManager.syncWorkoutsToFirebase(userId, firebaseUid);
}
```

## Data Flow

### Write Operations (User Data)
```
User Action
    ↓
DatabaseManager
    ├→ SQLiteDatabase (immediate, always)
    └→ FirebaseDatabase (when online + enabled)
```

### Read Operations
```
DatabaseManager
    ├→ SQLiteDatabase (primary source)
    └→ FirebaseDatabase (optional cloud backup)
```

### Sync Operations
```
Unsynced Local Data
    ↓
DatabaseManager.syncWorkoutsToFirebase()
    ├→ Fetch from SQLite
    ├→ Send to Firebase
    └→ Mark as synced in SQLite
```

## Offline-First Benefits

1. **Works Everywhere**: No internet required
2. **Fast**: Local SQLite operations are instant
3. **Reliable**: Data persisted locally, no cloud dependency
4. **Sync Optional**: Firebase is purely optional enhancement
5. **Conflict-Free**: Local-first approach avoids merge conflicts

## Adding New Operations

1. **Add to Interface** (`database_interface.dart`)
   ```dart
   Future<bool> myOperation(int userId, Map<String, dynamic> data);
   ```

2. **Implement in SQLiteDatabase**
   ```dart
   @override
   Future<bool> myOperation(int userId, Map<String, dynamic> data) async {
     // SQLite implementation
   }
   ```

3. **Implement in FirebaseDatabase**
   ```dart
   Future<bool> myOperation(String uid, Map<String, dynamic> data) async {
     // Firebase implementation
   }
   ```

4. **Add to DatabaseManager**
   ```dart
   Future<bool> myOperation(int userId, Map<String, dynamic> data) async {
     final result = await _sqliteDb.myOperation(userId, data);
     if (_firebaseDb.isInitialized && _firebaseDb.isOnline) {
       await _firebaseDb.myOperation(firebaseUid, data);
     }
     return result;
   }
   ```

## Migration from Old Code

### Before
```dart
import 'database_helper.dart';
final db = DatabaseHelper();
```

### After
```dart
import 'database/index.dart';
final db = DatabaseManager();
```

The `DatabaseManager` provides the same methods but with automatic Firebase sync.

## Testing

```dart
// Test with SQLite only
final db = SqliteDatabase();
await db.initialize();

// Test with Firebase mock
final firebase = FirebaseDatabase();
// Firebase handles initialization errors gracefully
```

## Performance Considerations

- **SQLite**: Synchronous operations are fast (< 100ms)
- **Firebase**: Network dependent (100ms - 5s typically)
- **Manager**: Optimized for local-first - users feel instant response
- **Sync**: Happens in background, doesn't block UI

## Security

- Passwords hashed before storage (auth_service handles this)
- User data scoped by user_id (multi-user isolation)
- Firebase rules enforce user-level access control
- Sensitive data never logged (debugPrint checks skipped in release builds)

## Debugging

Check debug logs for operation status:
```
[SQLiteDatabase] User created: 42
[Firebase] ✅ Initialized successfully
[DatabaseManager] Synced 3 workouts to Firebase
```

## Future Enhancements

1. **Query Builder**: Support complex queries
2. **Indexes**: Add database indexes for performance
3. **Migration Manager**: Handle schema upgrades
4. **Encryption**: Encrypt sensitive data at rest
5. **Replication**: Lightweight sync protocol for bandwidth
