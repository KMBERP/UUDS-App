import 'dart:io';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/models.dart';
import '../utils/inspector_roster.dart';

/// The fixed set of part locations used by the app. Keep this list as the
/// single source of truth — both fresh installs (onCreate) and existing
/// installs (onUpgrade migration) seed from it.
const List<String> kDefaultPartLocations = [
  'LAV 3UE',
  'LAV 3UF',
  'LAV 3UG',
  'LAV 3UH',
  'LAV 5ML',
  'LAV 5MJ',
  'LAV 5MI',
  'LAV 5MK',
  'LAV 1UB',
  'LAV 1MC',
  'LAV 2MM',
  'LAV 1MA',
  'LAV 3MH',
  'LAV 1MB',
  'LAV 3MG',
  'LAV 1UA',
];

class DBHelper {
  DBHelper._();
  static final DBHelper instance = DBHelper._();
  Database? _db;
  String? _dbPath;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<String> get dbFilePath async {
    await database;
    return _dbPath!;
  }

  Future<void> close() async {
    if (_db != null) {
      await _db!.close();
      _db = null;
    }
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'uuds_parts.db');
    _dbPath = path;
    return openDatabase(
      path,
      version: 10,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE employees(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT UNIQUE NOT NULL,
            idNumber TEXT DEFAULT ''
          )
        ''');
        await db.execute('''
          CREATE TABLE aircraft(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            regNo TEXT UNIQUE NOT NULL
          )
        ''');
        // Each row belongs to exactly one aircraft (aircraftId), so adding,
        // renaming, or removing a location while working on one aircraft
        // can never affect any other aircraft's list.
        await db.execute('''
          CREATE TABLE part_locations(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            aircraftId INTEGER NOT NULL,
            name TEXT NOT NULL,
            UNIQUE(aircraftId, name)
          )
        ''');
        await db.execute('''
          CREATE TABLE settings(
            key TEXT PRIMARY KEY,
            value TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE photos(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            employeeName TEXT NOT NULL,
            aircraftReg TEXT NOT NULL,
            inspectionType TEXT NOT NULL,
            partLocation TEXT NOT NULL,
            filePath TEXT NOT NULL,
            timestamp TEXT NOT NULL,
            remarks TEXT DEFAULT '',
            tagPartNo TEXT DEFAULT '',
            tagDescription TEXT DEFAULT '',
            tagLocation TEXT DEFAULT '',
            tagQty TEXT DEFAULT '',
            isTag INTEGER DEFAULT 0
          )
        ''');
        // Note: part_locations is no longer seeded here - there's no
        // aircraft to attach a location to yet. Each aircraft gets its own
        // copy of kDefaultPartLocations the moment it's added; see
        // addAircraft() below.
        for (final entry in InspectorRoster.seed) {
          await db.insert('employees', {'name': entry.$1, 'idNumber': entry.$2},
              conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute("ALTER TABLE photos ADD COLUMN remarks TEXT DEFAULT ''");
        }
        if (oldVersion < 3) {
          await db.execute("ALTER TABLE photos ADD COLUMN tagPartNo TEXT DEFAULT ''");
          await db.execute("ALTER TABLE photos ADD COLUMN tagDescription TEXT DEFAULT ''");
          await db.execute("ALTER TABLE photos ADD COLUMN tagLocation TEXT DEFAULT ''");
        }
        if (oldVersion < 4) {
          await db.execute("ALTER TABLE employees ADD COLUMN idNumber TEXT DEFAULT ''");
          await db.execute("ALTER TABLE photos ADD COLUMN tagQty TEXT DEFAULT ''");
          for (final entry in InspectorRoster.seed) {
            await db.insert('employees', {'name': entry.$1, 'idNumber': entry.$2},
                conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
        if (oldVersion < 5) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS settings(
              key TEXT PRIMARY KEY,
              value TEXT
            )
          ''');
          // Replace the old part-locations list with the new fixed set.
          await db.delete('part_locations');
          for (final loc in kDefaultPartLocations) {
            await db.insert('part_locations', {'name': loc},
                conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
        if (oldVersion < 6) {
          // Part locations used to be one single shared table: editing,
          // renaming, or deleting a location while working on one aircraft
          // silently changed the list for every other aircraft too, because
          // they were all reading and writing the exact same rows. Give
          // each aircraft its own independent set of locations instead.
          final aircraftRows = await db.query('aircraft');
          final oldLocationRows = await db.query('part_locations');

          await db.execute('''
            CREATE TABLE part_locations_new(
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              aircraftId INTEGER NOT NULL,
              name TEXT NOT NULL,
              UNIQUE(aircraftId, name)
            )
          ''');

          // Every aircraft that already existed keeps a full copy of
          // whatever was in the old shared list, so nobody loses a location
          // they were already using - it just becomes independently
          // editable per aircraft from here on.
          for (final ac in aircraftRows) {
            final aircraftId = ac['id'] as int;
            final namesToSeed = oldLocationRows.isNotEmpty
                ? oldLocationRows.map((r) => r['name'] as String)
                : kDefaultPartLocations;
            for (final name in namesToSeed) {
              await db.insert('part_locations_new', {'aircraftId': aircraftId, 'name': name},
                  conflictAlgorithm: ConflictAlgorithm.ignore);
            }
          }

          await db.execute('DROP TABLE part_locations');
          await db.execute('ALTER TABLE part_locations_new RENAME TO part_locations');

          // Paresh Abraham has left / should no longer appear as a
          // selectable inspector. Past photos already recorded under his
          // name are left untouched (they're just historical text, not a
          // reference to this row), only the active roster entry goes.
          await db.delete('employees', where: 'UPPER(TRIM(name)) = ?', whereArgs: ['PARESH ABRAHAM']);
        }
        if (oldVersion < 7) {
          // Location name correction: "LAV 1 MC" (stray space) -> "LAV 1MC".
          // Updated both in the per-aircraft location picker list and on
          // any photo already recorded against the old name, so it doesn't
          // end up looking like two different locations in Gallery/Reports.
          await db.update(
            'part_locations',
            {'name': 'LAV 1MC'},
            where: 'name = ?',
            whereArgs: ['LAV 1 MC'],
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          await db.update(
            'photos',
            {'partLocation': 'LAV 1MC'},
            where: 'partLocation = ?',
            whereArgs: ['LAV 1 MC'],
          );
          await db.update(
            'photos',
            {'tagLocation': 'LAV 1MC'},
            where: 'tagLocation = ?',
            whereArgs: ['LAV 1 MC'],
          );
        }
        if (oldVersion < 8) {
          // Version 8: Add dedicated isTag column to separate part photos (0) from part tags (1)
          await db.execute("ALTER TABLE photos ADD COLUMN isTag INTEGER DEFAULT 0");
        }
        if (oldVersion < 9) {
          // Version 9: Clean legacy OCR artifacts from existing photo tags
          final rows = await db.query('photos', where: 'isTag = 1 OR tagPartNo != ""');
          for (final row in rows) {
            final id = row['id'] as int?;
            if (id == null) continue;
            var pNo = (row['tagPartNo'] as String? ?? '').trim();
            var desc = (row['tagDescription'] as String? ?? '').trim();

            pNo = pNo.replaceAll(
              RegExp(r'[,.\s\-]+(?:S[\/\s]*I?N[O0]|SOALNO|S[\.,]?NO|SERIAL)(?:[\s\:\.\-].*)?$', caseSensitive: false),
              '',
            ).trim();
            pNo = pNo.replaceAll(RegExp(r'^[,.\s\-#:]+|[,.\s\-#:]+$'), '').trim();

            if (desc.isNotEmpty) {
              final upper = desc.toUpperCase();
              if (upper.contains('STOW') || upper.contains('3TOL') || upper.contains('RUST') || upper.contains('BUST')) {
                desc = 'BUSTLE STOWAGE';
              } else if (upper.contains('FOLD') || upper.contains('TABL')) {
                desc = 'FOLDABLE TABLE';
              } else if (upper.contains('SLID') || upper.contains('SLDG')) {
                desc = 'SLIDING DOOR';
              } else if (upper.contains('DOOR') || upper.contains('D.QQ.R') || upper.contains('QQQ')) {
                desc = 'DOOR';
              } else if (upper.endsWith('ANEL') || upper.contains('PANEL') || upper.contains('PANL')) {
                desc = 'ACCESS PANEL';
              } else if (upper.contains('SEAT')) {
                desc = 'PASSENGER SEAT';
              } else if (upper.contains('BAR') || upper.contains('FWD')) {
                desc = 'FORWARD BAR';
              } else if (upper.contains('Æ') || upper.startsWith('AC REGN') || upper.startsWith('A6-')) {
                desc = '';
              }
            }

            await db.update('photos', {
              'tagPartNo': pNo.toUpperCase(),
              'tagDescription': desc.toUpperCase(),
            }, where: 'id = ?', whereArgs: [id]);
          }
        }
        if (oldVersion < 10) {
          // Version 10: Sanitize any existing part_locations with illegal filesystem characters (/ \ : * ? " < > |)
          final locRows = await db.query('part_locations');
          final illegalPattern = RegExp(r'[\\/:*?"<>|]');
          for (final row in locRows) {
            final id = row['id'] as int?;
            final oldName = row['name'] as String? ?? '';
            final aircraftId = row['aircraftId'] as int?;
            if (id == null || !oldName.contains(illegalPattern)) continue;

            final cleanName = oldName.replaceAll(illegalPattern, '-').replaceAll(RegExp(r'\s+'), ' ').trim();
            if (cleanName.isNotEmpty) {
              await db.update('part_locations', {'name': cleanName}, where: 'id = ?', whereArgs: [id]);
              if (aircraftId != null) {
                final acRows = await db.query('aircraft', where: 'id = ?', whereArgs: [aircraftId]);
                if (acRows.isNotEmpty) {
                  final regNo = acRows.first['regNo'] as String;
                  await db.update('photos', {'partLocation': cleanName},
                      where: 'aircraftReg = ? AND partLocation = ?', whereArgs: [regNo, oldName]);
                }
              }
            }
          }
        }
      },
    );
  }

  // ---------- Settings (small key/value store, e.g. last-used inspector) ----------
  Future<String?> getSetting(String key) async {
    final db = await database;
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ---------- Employees ----------
  Future<List<Employee>> getEmployees() async {
    final db = await database;
    final rows = await db.query('employees', orderBy: 'name ASC');
    return rows.map((e) => Employee.fromMap(e)).toList();
  }

  Future<Employee> addEmployee(String name, {String idNumber = ''}) async {
    final db = await database;
    final id = await db.insert('employees', {'name': name.trim(), 'idNumber': idNumber.trim()},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    if (id == 0) {
      final existing = await db.query('employees', where: 'name = ?', whereArgs: [name.trim()]);
      return Employee.fromMap(existing.first);
    }
    return Employee(id: id, name: name.trim(), idNumber: idNumber.trim());
  }

  Future<void> updateEmployee(int id, String newName, {String? idNumber}) async {
    final db = await database;
    final values = <String, dynamic>{'name': newName.trim()};
    if (idNumber != null) values['idNumber'] = idNumber.trim();
    await db.update('employees', values, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteEmployee(int id) async {
    final db = await database;
    await db.delete('employees', where: 'id = ?', whereArgs: [id]);
  }

  /// Finds an employee by staff ID digits, tolerating leading zeros
  /// (e.g. "71" matches an ID stored as "071").
  Future<Employee?> getEmployeeByIdInput(String input) async {
    final digits = input.trim();
    if (digits.isEmpty) return null;
    final db = await database;
    final exact = await db.query('employees', where: 'idNumber = ?', whereArgs: [digits]);
    if (exact.isNotEmpty) return Employee.fromMap(exact.first);

    final n = int.tryParse(digits);
    if (n == null) return null;
    final all = await db.query('employees', where: "idNumber != ''");
    for (final row in all) {
      final key = int.tryParse(row['idNumber'] as String);
      if (key != null && key == n) return Employee.fromMap(row);
    }
    return null;
  }

  /// Returns employees whose staff ID starts with [prefix] (e.g. "4" matches
  /// "4", "47", "476"...), for use in a live suggestions dropdown while the
  /// user is typing an ID. Empty/blank prefixes return no suggestions.
  Future<List<Employee>> getEmployeesByIdPrefix(String prefix) async {
    final p = prefix.trim();
    if (p.isEmpty) return [];
    final db = await database;
    final rows = await db.query(
      'employees',
      where: "idNumber != '' AND idNumber LIKE ?",
      whereArgs: ['$p%'],
      orderBy: 'idNumber ASC',
      limit: 8,
    );
    return rows.map((e) => Employee.fromMap(e)).toList();
  }

  // ---------- Aircraft ----------
  Future<List<Aircraft>> getAircraft() async {
    final db = await database;
    final rows = await db.query('aircraft', orderBy: 'regNo ASC');
    return rows.map((e) => Aircraft.fromMap(e)).toList();
  }

  Future<Aircraft> addAircraft(String regNo) async {
    final db = await database;
    final id = await db.insert('aircraft', {'regNo': regNo.trim()},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    if (id == 0) {
      final existing = await db.query('aircraft', where: 'regNo = ?', whereArgs: [regNo.trim()]);
      return Aircraft.fromMap(existing.first);
    }
    // Brand new aircraft: give it its own copy of the standard location
    // list to start from. From this point on, edits/additions/deletions
    // only ever touch this aircraft's own rows.
    for (final loc in kDefaultPartLocations) {
      await db.insert('part_locations', {'aircraftId': id, 'name': loc},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    return Aircraft(id: id, regNo: regNo.trim());
  }

  Future<void> updateAircraft(int id, String newRegNo) async {
    final db = await database;
    await db.update('aircraft', {'regNo': newRegNo.trim()}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteAircraft(int id) async {
    final db = await database;
    await db.delete('aircraft', where: 'id = ?', whereArgs: [id]);
    await db.delete('part_locations', where: 'aircraftId = ?', whereArgs: [id]);
  }

  // ---------- Part Locations (each row belongs to one aircraft) ----------
  Future<void> sanitizeExistingPartLocations() async {
    final db = await database;
    final illegalPattern = RegExp(r'[\\/:*?"<>|]');
    final locRows = await db.query('part_locations');
    for (final row in locRows) {
      final id = row['id'] as int?;
      final oldName = row['name'] as String? ?? '';
      final aircraftId = row['aircraftId'] as int?;
      if (id == null || !oldName.contains(illegalPattern)) continue;

      final cleanName = oldName.replaceAll(illegalPattern, '-').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleanName.isNotEmpty) {
        await db.update('part_locations', {'name': cleanName}, where: 'id = ?', whereArgs: [id]);
        if (aircraftId != null) {
          final acRows = await db.query('aircraft', where: 'id = ?', whereArgs: [aircraftId]);
          if (acRows.isNotEmpty) {
            final regNo = acRows.first['regNo'] as String;
            await db.update('photos', {'partLocation': cleanName},
                where: 'aircraftReg = ? AND partLocation = ?', whereArgs: [regNo, oldName]);
          }
        }
      }
    }
  }

  Future<List<PartLocation>> getPartLocations(int aircraftId) async {
    final db = await database;
    await sanitizeExistingPartLocations();
    final rows = await db.query('part_locations',
        where: 'aircraftId = ?', whereArgs: [aircraftId], orderBy: 'name ASC');
    return rows.map((e) => PartLocation.fromMap(e)).toList();
  }

  /// Distinct location names used across every aircraft combined - for
  /// cross-aircraft filter UIs (like the backup selection dialog) that
  /// aren't about editing any one aircraft's own location list.
  Future<List<String>> getAllDistinctPartLocationNames() async {
    final db = await database;
    final rows = await db.query('part_locations', distinct: true, columns: ['name'], orderBy: 'name ASC');
    return rows.map((e) => e['name'] as String).toList();
  }

  Future<PartLocation> addPartLocation(int aircraftId, String name) async {
    final db = await database;
    final cleanName = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-').replaceAll(RegExp(r'\s+'), ' ').trim();
    final id = await db.insert('part_locations', {'aircraftId': aircraftId, 'name': cleanName},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    if (id == 0) {
      final existing = await db.query('part_locations',
          where: 'aircraftId = ? AND name = ?', whereArgs: [aircraftId, cleanName]);
      return PartLocation.fromMap(existing.first);
    }
    return PartLocation(id: id, aircraftId: aircraftId, name: cleanName);
  }

  Future<void> updatePartLocation(int id, String newName) async {
    final db = await database;
    final cleanName = newName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-').replaceAll(RegExp(r'\s+'), ' ').trim();
    final oldLocRows = await db.query('part_locations', where: 'id = ?', whereArgs: [id]);
    if (oldLocRows.isNotEmpty) {
      final oldName = oldLocRows.first['name'] as String;
      final aircraftId = oldLocRows.first['aircraftId'] as int?;
      if (aircraftId != null) {
        final acRows = await db.query('aircraft', where: 'id = ?', whereArgs: [aircraftId]);
        if (acRows.isNotEmpty) {
          final regNo = acRows.first['regNo'] as String;
          await db.update('photos', {'partLocation': cleanName},
              where: 'aircraftReg = ? AND partLocation = ?', whereArgs: [regNo, oldName]);
        }
      }
    }
    await db.update('part_locations', {'name': cleanName}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deletePartLocation(int id) async {
    final db = await database;
    await db.delete('part_locations', where: 'id = ?', whereArgs: [id]);
  }

  // ---------- Photos ----------
  Future<int> addPhoto(InspectionPhoto p) async {
    final db = await database;
    return db.insert('photos', p.toMap()..remove('id'));
  }

  Future<List<InspectionPhoto>> getPhotos({
    String? aircraftReg,
    String? inspectionType,
    String? partLocation,
    String? fromDate,
    String? toDate,
    int? isTag,
  }) async {
    final db = await database;
    final where = <String>[];
    final args = <dynamic>[];
    if (aircraftReg != null) {
      where.add('aircraftReg = ?');
      args.add(aircraftReg);
    }
    if (inspectionType != null) {
      where.add('inspectionType = ?');
      args.add(inspectionType);
    }
    if (partLocation != null) {
      where.add('partLocation = ?');
      args.add(partLocation);
    }
    if (fromDate != null) {
      where.add('timestamp >= ?');
      args.add(fromDate);
    }
    if (toDate != null) {
      where.add('timestamp <= ?');
      args.add(toDate);
    }
    if (isTag != null) {
      where.add('isTag = ?');
      args.add(isTag);
    }
    final rows = await db.query(
      'photos',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: 'timestamp DESC',
    );
    return rows.map((e) => InspectionPhoto.fromMap(e)).toList();
  }

  Future<void> deletePhoto(int id) async {
    final db = await database;
    await db.delete('photos', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updatePhotoTagFields(
    int id,
    String partNo,
    String description,
    String location,
    String qty,
  ) async {
    final db = await database;
    await db.update(
      'photos',
      {'tagPartNo': partNo, 'tagDescription': description, 'tagLocation': location, 'tagQty': qty},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> markPhotoAsTag(
    int id, {
    String partNo = '',
    String description = '',
    String location = '',
    String qty = '1',
  }) async {
    final db = await database;
    await db.update(
      'photos',
      {
        'isTag': 1,
        'tagPartNo': partNo,
        'tagDescription': description,
        'tagLocation': location,
        'tagQty': qty,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Cleans legacy OCR misreads and trailing S/NO suffixes across existing tags
  Future<int> cleanExistingTagOcrData() async {
    final db = await database;
    final rows = await db.query('photos', where: 'isTag = 1 OR tagPartNo != ""');
    int cleanedCount = 0;
    for (final row in rows) {
      final id = row['id'] as int?;
      if (id == null) continue;
      var pNo = (row['tagPartNo'] as String? ?? '').trim();
      var desc = (row['tagDescription'] as String? ?? '').trim();

      final origPNo = pNo;
      final origDesc = desc;

      pNo = pNo.replaceAll(
        RegExp(r'[,.\s\-]+(?:S[\/\s]*I?N[O0]|SOALNO|S[\.,]?NO|SERIAL)(?:[\s\:\.\-].*)?$', caseSensitive: false),
        '',
      ).trim();
      pNo = pNo.replaceAll(RegExp(r'^[,.\s\-#:]+|[,.\s\-#:]+$'), '').trim();

      // Only clean genuine OCR noise, never overwrite valid multi-word descriptions
      if (desc.isNotEmpty) {
        final upper = desc.toUpperCase();
        if (upper.contains('3TOL') || upper.contains('TOLA') || upper.contains('RIPNON')) {
          desc = 'BUSTLE STOWAGE';
        } else if (upper.contains('D.QQ.R') || upper.contains('D00R') || upper.contains('QQQ')) {
          desc = 'DOOR';
        } else if (upper.contains('Æ') || upper.startsWith('AC REGN') || upper.startsWith('A6-')) {
          desc = '';
        }
      }

      if (pNo != origPNo || desc != origDesc) {
        await db.update('photos', {
          'tagPartNo': pNo.toUpperCase(),
          'tagDescription': desc.toUpperCase(),
        }, where: 'id = ?', whereArgs: [id]);
        cleanedCount++;
      }
    }
    return cleanedCount;
  }

  // ---------- Photo Path Repair / Sync ----------
  Future<void> updatePhotoFilePath(String oldPath, String newPath) async {
    final db = await database;
    await db.update('photos', {'filePath': newPath}, where: 'filePath = ?', whereArgs: [oldPath]);
  }

  /// Repairs photo rows whose `filePath` no longer exists (e.g. after private
  /// working copy was purged) by checking if the file exists under [publicRootPath].
  Future<int> repairMissingPhotoPaths(String publicRootPath) async {
    final db = await database;
    final rows = await db.query('photos', columns: ['id', 'filePath']);
    int repaired = 0;
    for (final row in rows) {
      final id = row['id'] as int?;
      final fp = row['filePath'] as String? ?? '';
      if (id == null || fp.isEmpty) continue;
      if (File(fp).existsSync()) continue;

      final marker = '/UUDS/';
      final idx = fp.indexOf(marker);
      if (idx != -1) {
        final rel = fp.substring(idx + marker.length);
        final candidate = '$publicRootPath/$rel';
        if (File(candidate).existsSync()) {
          await db.update('photos', {'filePath': candidate}, where: 'id = ?', whereArgs: [id]);
          repaired++;
        }
      }
    }
    return repaired;
  }

  // ---------- Stats (for Home dashboard) ----------
  Future<Map<String, int>> getStats() async {
    final db = await database;
    final aircraftCount = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM aircraft')) ??
        0;
    final totalPhotos =
        Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM photos')) ?? 0;
    final todayPrefix = DateTime.now().toIso8601String().substring(0, 10);
    final todayPhotos = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM photos WHERE timestamp LIKE ?',
          ['$todayPrefix%'],
        )) ??
        0;
    final todayReceiving = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM photos WHERE timestamp LIKE ? AND inspectionType = ?',
          ['$todayPrefix%', 'Receiving'],
        )) ??
        0;
    final todayDispatch = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM photos WHERE timestamp LIKE ? AND inspectionType = ?',
          ['$todayPrefix%', 'Dispatch'],
        )) ??
        0;
    return {
      'aircraft': aircraftCount,
      'totalPhotos': totalPhotos,
      'todayPhotos': todayPhotos,
      'todayReceiving': todayReceiving,
      'todayDispatch': todayDispatch,
    };
  }

  /// Returns per-aircraft counts for the Aircraft selection screen:
  /// `regNo -> {'locations': N, 'pics': M}` (pics filtered by [inspectionType]).
  Future<Map<String, Map<String, int>>> getAircraftCounts(String inspectionType) async {
    final db = await database;
    final result = <String, Map<String, int>>{};

    final locRows = await db.rawQuery('''
      SELECT a.regNo AS regNo, COUNT(pl.id) AS locCount
      FROM aircraft a
      LEFT JOIN part_locations pl ON pl.aircraftId = a.id
      GROUP BY a.id, a.regNo
    ''');
    for (final r in locRows) {
      final reg = r['regNo'] as String? ?? '';
      if (reg.isEmpty) continue;
      result[reg] = {
        'locations': (r['locCount'] as int?) ?? 0,
        'pics': 0,
      };
    }

    final photoRows = await db.rawQuery('''
      SELECT aircraftReg, COUNT(*) AS picCount
      FROM photos
      WHERE inspectionType = ?
      GROUP BY aircraftReg
    ''', [inspectionType]);
    for (final r in photoRows) {
      final reg = r['aircraftReg'] as String? ?? '';
      if (reg.isEmpty) continue;
      final entry = result.putIfAbsent(reg, () => {'locations': 0, 'pics': 0});
      entry['pics'] = (r['picCount'] as int?) ?? 0;
    }

    return result;
  }

  /// Returns per-location counts for [aircraftReg] and [inspectionType]:
  /// `partLocation -> {'pics': M, 'tags': T}`.
  Future<Map<String, Map<String, int>>> getLocationCounts(
    String aircraftReg,
    String inspectionType,
  ) async {
    final db = await database;
    final result = <String, Map<String, int>>{};
    final rows = await db.rawQuery('''
      SELECT partLocation,
             COUNT(*) AS picCount,
             SUM(CASE WHEN isTag = 1 OR TRIM(tagPartNo) != '' THEN 1 ELSE 0 END) AS tagCount
      FROM photos
      WHERE aircraftReg = ? AND inspectionType = ?
      GROUP BY partLocation
    ''', [aircraftReg, inspectionType]);

    for (final r in rows) {
      final loc = r['partLocation'] as String? ?? '';
      if (loc.isEmpty) continue;
      result[loc] = {
        'pics': (r['picCount'] as int?) ?? 0,
        'tags': (r['tagCount'] as int?) ?? 0,
      };
    }
    return result;
  }
}
