import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const _portugueseAccents = <String, String>{
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a',
  'é': 'e', 'ê': 'e', 'í': 'i', 'ó': 'o', 'ô': 'o', 'õ': 'o',
  'ú': 'u', 'ü': 'u', 'ç': 'c',
};
final _precomposedAccent = RegExp('[${_portugueseAccents.keys.join()}]');
final _combiningLatinAccent = RegExp(r'[a-z][\u0300-\u036f]+');

String foldSearchText(String text) => text.toLowerCase()
    .replaceAllMapped(_precomposedAccent, (match) => _portugueseAccents[match[0]]!)
    .replaceAllMapped(_combiningLatinAccent, (match) => match[0]![0]);

class NoteRecord {
  final String id;
  final String title;
  final String content;
  final List<String> tags;
  final DateTime modifiedAt;

  NoteRecord(this.id, this.title, this.content, this.tags, this.modifiedAt);

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'tags': tags,
    'modified_at': modifiedAt.toUtc().toIso8601String(),
    'content': content,
  };
}

class Notebook {
  final Directory folder;
  static const int maxNoteBytes = 1000000;
  static const int maxNotes = 10000;
  static const int maxBackupBytes = 16000000;
  static final RegExp _idPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$');
  static final RegExp _linkPattern = RegExp(r'\[\[([A-Za-z0-9][A-Za-z0-9_-]{0,79})\]\]');
  // Do not silently treat the first 32 characters of an oversized tag as valid.
  static final RegExp _tagPattern = RegExp(
    r'(?:^|\s)#([A-Za-z0-9_-]{2,32})(?![A-Za-z0-9_-])',
  );

  Notebook(this.folder);

  String _validateId(String id) {
    if (!_idPattern.hasMatch(id)) {
      throw const FormatException('ID deve conter apenas letras, números, _ e -');
    }
    return id;
  }

  File _file(String id) {
    _validateId(id);
    return File(folder.path + Platform.pathSeparator + id + '.md');
  }

  void _checkFolder() => checkFolder(folder);

  /// Applies the same folder policy to the notebook and the legacy search.
  static void checkFolder(Directory folder) {
    // Reject links in every path component, not only at the selected leaf.
    // Otherwise a normal-looking child directory can escape through a
    // symlinked parent and read or write outside the chosen notebook folder.
    var current = folder.absolute;
    while (true) {
      final type = FileSystemEntity.typeSync(current.path, followLinks: false);
      if (type == FileSystemEntityType.link) {
        throw const FormatException('Pasta ou ancestral simbólico não permitido');
      }
      if (type == FileSystemEntityType.notFound) {
        throw const FileSystemException('Pasta de notas inexistente');
      }
      if (type != FileSystemEntityType.directory) {
        throw const FormatException('Caminho de notas não é uma pasta');
      }
      final parent = current.parent;
      if (parent.path == current.path) break;
      current = parent;
    }
  }

  bool _existsRegular(File file) {
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type == FileSystemEntityType.link) {
      throw const FormatException('Links simbólicos não são permitidos');
    }
    if (type == FileSystemEntityType.notFound) return false;
    if (type != FileSystemEntityType.file) {
      throw const FormatException('Caminho não é um arquivo regular');
    }
    return true;
  }

  void _validateContent(String content) {
    // UTF-8 would silently replace isolated UTF-16 surrogates.
    if (content.runes.any((rune) => rune >= 0xD800 && rune <= 0xDFFF)) {
      throw const FormatException('Conteúdo da nota contém Unicode inválido');
    }
    if (utf8.encode(content).length > maxNoteBytes) {
      throw const FormatException('Nota maior que 1 MB');
    }
    if (content.contains('\u0000')) {
      throw const FormatException('Conteúdo contém byte NUL');
    }
  }

  List<String> extractTags(String content) {
    final tags = <String>{};
    for (final match in _tagPattern.allMatches(content)) {
      tags.add(match.group(1)!.toLowerCase());
    }
    final sorted = tags.toList()..sort();
    return sorted;
  }

  String titleFor(String id, String content) {
    for (final line in const LineSplitter().convert(content)) {
      final title = line.replaceFirst(RegExp(r'^#{1,6}\s+'), '').trim();
      if (title.isNotEmpty) return title.length <= 120
          ? title : String.fromCharCodes(title.runes.take(120));
    }
    return id;
  }

  /// Read a Markdown input for storage, not for display.
  static String readMarkdownSource(File file) {
    _checkSource(file);
    try {
      return _readMarkdown(file, preserveBom: true);
    } on FileSystemException {
      throw const FileSystemException('Não foi possível ler o Markdown');
    }
  }

  /// The backup is a separate explicit source, not a notebook entry.
  static String readBackupSource(File file) {
    _checkSource(file);
    final Uint8List bytes;
    try {
      bytes = _readBounded(file, maxBackupBytes, 'Backup JSON maior que 16 MB');
    } on FileSystemException {
      throw const FileSystemException('Não foi possível ler o backup');
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw const FormatException('Backup JSON inválido');
    }
  }

  static void _checkSource(File file) {
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const FormatException('Fonte deve ser arquivo regular sem link simbólico');
    }
  }

  static Uint8List _readBounded(File file, int maxBytes, String message) {
    final reader = file.openSync();
    final contentBytes = BytesBuilder(copy: false);
    try {
      while (true) {
        final block = reader.readSync(8192);
        if (block.isEmpty) break;
        if (contentBytes.length + block.length > maxBytes) {
          throw FormatException(message);
        }
        contentBytes.add(block);
      }
    } finally {
      reader.closeSync();
    }
    return contentBytes.takeBytes();
  }

  static String _readMarkdown(File file, {required bool preserveBom}) {
    final bytes = _readBounded(file, maxNoteBytes, 'Nota maior que 1 MB');
    final content = utf8.decode(bytes);
    // Dart consumes a leading BOM; stored and backed-up Markdown must keep it.
    if (preserveBom && bytes.length >= 3 &&
        bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      return '\uFEFF' + content;
    }
    return content;
  }

  String _readNoteContent(File file, {bool preserveBom = false}) {
    if (!_existsRegular(file)) {
      throw const FileSystemException('Nota não encontrada');
    }
    final content = _readMarkdown(file, preserveBom: preserveBom);
    _validateContent(content);
    return content;
  }

  NoteRecord _record(File file) {
    final content = _readNoteContent(file);
    final id = _fileId(file);
    return NoteRecord(
      id, titleFor(id, content), content, extractTags(content),
      file.lastModifiedSync().toUtc(),
    );
  }

  NoteRecord read(String id) {
    _checkFolder();
    return _record(_file(id));
  }

  /// Read a single note for byte-faithful Markdown export.
  String readMarkdown(String id) {
    _checkFolder();
    return _readNoteContent(_file(id), preserveBom: true);
  }

  String _fileId(File file) =>
      file.uri.pathSegments.last.replaceFirst(RegExp(r'\.md$'), '');

  /// Inventory valid note filenames without opening their contents.
  Map<String, File> _noteFiles() {
    _checkFolder();
    final files = <String, File>{};
    for (final entry in folder.listSync(followLinks: false)) {
      if (entry is! File || !entry.path.endsWith('.md')) continue;
      final id = _fileId(entry);
      if (!_idPattern.hasMatch(id)) continue;
      files[id] = entry;
      if (files.length > maxNotes) {
        throw const FormatException('Limite de 10000 notas excedido');
      }
    }
    return files;
  }

  List<NoteRecord> list() {
    final notes = _noteFiles().values.map(_record).toList();
    notes.sort((a, b) => a.id.compareTo(b.id));
    return notes;
  }

  /// List a page by ID without reading contents outside the requested page.
  List<NoteRecord> listPage({int offset = 0, int limit = 100}) {
    _validatePage(offset, limit);
    final files = _noteFiles();
    final ids = files.keys.toList()..sort();
    if (offset >= ids.length) return [];
    return ids.skip(offset).take(limit).map((id) => _record(files[id]!)).toList();
  }

  static void _validatePage(int offset, int limit) {
    if (offset < 0 || limit < 1 || limit > 1000) {
      throw const FormatException('Paginação inválida');
    }
  }

  /// Reserve the notebook before checking mutable state. Exclusive file
  /// creation is a single filesystem operation: competing CLI writers fail
  /// without modifying notes, rather than both observing the same old state.
  T _withWriteLock<T>(T Function() action) {
    _checkFolder();
    final marker = File(folder.path + Platform.pathSeparator + '.caderno-offline.lock');
    try {
      marker.createSync(exclusive: true);
    } on FileSystemException {
      // Do not open, truncate or delete an existing lock, including links.
      throw const FileSystemException('Caderno ocupado ou bloqueio indisponível; tente novamente');
    }
    try {
      return action();
    } finally {
      marker.deleteSync();
    }
  }

  void _writeAtomic(File destination, String content) {
    _validateContent(content);
    // Reserve an unpredictable directory on the same filesystem. A plain
    // timestamp filename could collide, or open an already-existing link.
    final staging = folder.createTempSync('.caderno-write-');
    try {
      final temp = File(staging.path + Platform.pathSeparator + 'nota.md');
      temp.writeAsStringSync(content, encoding: utf8, flush: true);
      // The temporary folder is private; restrict the file before publishing
      // it so replacement cannot silently broaden earlier Unix permissions.
      if (Platform.isLinux || Platform.isMacOS) {
        final ProcessResult result;
        try {
          result = Process.runSync('chmod', ['600', temp.absolute.path]);
        } on ProcessException {
          throw const FileSystemException('Não foi possível restringir permissões da nota');
        }
        if (result.exitCode != 0 || temp.statSync().mode & 0x1ff != 0x180) {
          throw const FileSystemException('Não foi possível restringir permissões da nota');
        }
      }
      temp.renameSync(destination.path);
    } finally {
      staging.deleteSync(recursive: true);
    }
  }

  NoteRecord create(String id, String content) => _withWriteLock(() {
    final file = _file(id);
    if (_existsRegular(file)) throw const FormatException('Nota já existe');
    if (_noteFiles().length >= maxNotes) {
      throw const FormatException('Limite de notas atingido');
    }
    _writeAtomic(file, content);
    return read(id);
  });

  NoteRecord update(String id, String content) => _withWriteLock(() {
    final file = _file(id);
    if (!_existsRegular(file)) {
      throw const FileSystemException('Nota não encontrada');
    }
    _writeAtomic(file, content);
    return read(id);
  });

  void delete(String id) => _withWriteLock(() {
    final file = _file(id);
    if (!_existsRegular(file)) {
      throw const FileSystemException('Nota não encontrada');
    }
    file.deleteSync();
  });

  List<NoteRecord> search(
    String query, {String? tag, int offset = 0, int limit = 100}
  ) {
    _validatePage(offset, limit);
    final matches = _searchPredicate(query, tag);
    final files = _noteFiles();
    final ids = files.keys.toList()..sort();
    final page = <NoteRecord>[];
    var remainingOffset = offset;
    // Keep only the requested page, while still validating every note as before.
    for (final id in ids) {
      final note = _record(files[id]!);
      if (page.length == limit) continue;
      if (!matches(note)) continue;
      if (remainingOffset > 0) {
        remainingOffset--;
      } else {
        page.add(note);
      }
    }
    return page;
  }

  bool Function(NoteRecord) _searchPredicate(String query, String? tag) {
    final term = foldSearchText(query.trim());
    final selectedTag = tag?.trim().toLowerCase();
    if (term.isEmpty && (selectedTag == null || selectedTag.isEmpty)) {
      throw const FormatException('Informe termo ou tag');
    }
    return (note) =>
        (selectedTag == null || selectedTag.isEmpty || note.tags.contains(selectedTag)) &&
        (term.isEmpty || foldSearchText(note.content).contains(term));
  }

  /// Count the entire matching set without retaining or returning note data.
  /// Every note is validated, even when nothing matches.
  int countMatches(String query, {String? tag}) {
    final matches = _searchPredicate(query, tag);
    var count = 0;
    for (final file in _noteFiles().values) {
      if (matches(_record(file))) count++;
    }
    return count;
  }

  /// Reports unique outgoing simple [[id]] links in first-mention order.
  /// Only the source is read; a target is classified by its filesystem type.
  List<({String id, bool exists})> outgoingLinks(String id) {
    _checkFolder();
    final source = _readNoteContent(_file(id));
    final targets = _linkPattern.allMatches(source)
        .map((match) => match.group(1)!).toSet();
    return [
      for (final target in targets)
        (id: target, exists: FileSystemEntity.typeSync(
          _file(target).path, followLinks: false,
        ) == FileSystemEntityType.file),
    ];
  }

  bool _hasBacklink(NoteRecord note, String id) =>
      _linkPattern.allMatches(note.content).any((match) => match.group(1) == id);

  /// Counts distinct source notes without returning or retaining their contents.
  int countBacklinks(String id) {
    _checkFolder();
    _validateId(id);
    read(id);
    var count = 0;
    for (final entry in _noteFiles().entries) {
      if (entry.key == id) continue;
      if (_hasBacklink(_record(entry.value), id)) count++;
    }
    return count;
  }

  /// List notes linking to an existing note via [[id]] syntax.
  ///
  /// This deliberately recognizes only simple note IDs, not arbitrary paths.
  List<NoteRecord> backlinks(String id, {int offset = 0, int? limit}) {
    _checkFolder();
    _validateId(id);
    _validatePage(offset, limit ?? 100);
    read(id); // A backlink target must exist.
    final files = _noteFiles();
    final ids = files.keys.toList()..sort();
    final sources = <NoteRecord>[];
    var remainingOffset = offset;
    for (final sourceId in ids) {
      if (sourceId == id) continue;
      // Continue validating notes even after the requested page is full.
      final note = _record(files[sourceId]!);
      if (limit != null && sources.length == limit) continue;
      if (!_hasBacklink(note, id)) {
        continue;
      }
      if (remainingOffset > 0) {
        remainingOffset--;
      } else {
        sources.add(note);
      }
    }
    return sources;
  }

  /// Aggregate simple links without exposing note IDs or contents.
  /// Each source/target pair is counted once, including self and broken links.
  Map<String, int> linkOverview() {
    final files = _noteFiles();
    final linked = <String>{};
    var existing = 0;
    var self = 0;
    var missing = 0;
    for (final entry in files.entries) {
      final targets = _linkPattern.allMatches(_readNoteContent(entry.value))
          .map((match) => match.group(1)!).toSet();
      for (final target in targets) {
        if (target == entry.key) {
          self++;
        } else if (files.containsKey(target)) {
          existing++;
          linked.add(entry.key);
          linked.add(target);
        } else {
          missing++;
        }
      }
    }
    return {
      'notes': files.length,
      'linkedNotes': linked.length,
      'isolatedNotes': files.length - linked.length,
      'existingLinks': existing,
      'selfLinks': self,
      'missingLinks': missing,
    };
  }

  /// Counts distinct broken source/target pairs, without returning note data.
  Map<String, int> missingLinkSummary() {
    final files = _noteFiles();
    var affected = 0;
    var references = 0;
    for (final file in files.values) {
      final missing = _linkPattern.allMatches(_readNoteContent(file))
          .map((match) => match.group(1)!)
          .where((target) => !files.containsKey(target))
          .toSet()
          .length;
      if (missing > 0) affected++;
      references += missing;
    }
    return {
      'notesScanned': files.length,
      'notesWithMissingLinks': affected,
      'missingReferences': references,
    };
  }

  Map<String, Object> stats({bool summaryOnly = false}) {
    final files = _noteFiles();
    final tags = <String, int>{};
    var bytes = 0;
    var notesWithTags = 0;
    for (final file in files.values) {
      // Count the same bytes that can be restored from a backup, including BOM.
      final stored = _readNoteContent(file, preserveBom: true);
      bytes += utf8.encode(stored).length;
      final content = stored.startsWith('\uFEFF') ? stored.substring(1) : stored;
      final noteTags = extractTags(content);
      if (noteTags.isNotEmpty) notesWithTags++;
      for (final tag in noteTags) {
        tags[tag] = (tags[tag] ?? 0) + 1;
      }
    }
    if (summaryOnly) {
      return {
        'notes': files.length, 'bytes': bytes,
        'distinctTags': tags.length, 'notesWithTags': notesWithTags,
      };
    }
    final orderedTags = Map.fromEntries(
      tags.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
    return {'notes': files.length, 'bytes': bytes, 'tags': orderedTags};
  }

  /// Export the same versioned format for the entire notebook or an explicit
  /// selection. Inventory names first, then open only the chosen notes.
  String exportJson({List<String>? selectedIds}) {
    final files = _noteFiles();
    final List<String> ids;
    if (selectedIds == null) {
      ids = files.keys.toList();
    } else {
      if (selectedIds.isEmpty || selectedIds.length > maxNotes) {
        throw const FormatException('Informe de 1 a 10000 IDs de notas');
      }
      final unique = <String>{};
      for (final id in selectedIds) {
        _validateId(id);
        if (!unique.add(id)) {
          throw const FormatException('ID repetido na seleção');
        }
        if (!files.containsKey(id)) {
          throw const FormatException('Nota selecionada ausente ou não regular');
        }
      }
      ids = unique.toList();
    }
    ids.sort();
    // Build the same versioned JSON one entry at a time. Count actual
    // serialized UTF-8 bytes, not just Markdown bytes (escaping can expand).
    // Budget one byte for the CLI's final newline; never emit partial JSON.
    final output = StringBuffer();
    var bytes = 0;
    void append(String part) {
      bytes += utf8.encode(part).length;
      if (bytes >= maxBackupBytes) {
        throw const FormatException('Backup JSON maior que 16 MB');
      }
      output.write(part);
    }
    append('{\n  "version": 1,\n  "notes": [');
    for (var i = 0; i < ids.length; i++) {
      final id = ids[i];
      final entry = const JsonEncoder.withIndent('  ').convert({
        'id': id,
        'content': _readNoteContent(files[id]!, preserveBom: true),
      });
      append(i == 0 ? '\n' : ',\n');
      for (final (index, line) in entry.split('\n').indexed) {
        if (index != 0) append('\n');
        append('    $line');
      }
    }
    append(ids.isEmpty ? ']\n}' : '\n  ]\n}');
    return output.toString();
  }

  bool _matchesBackup(File file, String content) {
    final expected = utf8.encode(content);
    if (file.lengthSync() != expected.length) return false;
    final reader = file.openSync();
    try {
      final actual = reader.readSync(expected.length + 1);
      if (actual.length != expected.length) return false;
      for (var i = 0; i < actual.length; i++) {
        if (actual[i] != expected[i]) return false;
      }
      return true;
    } finally {
      reader.closeSync();
    }
  }

  /// JSON decoding alone silently keeps the last of duplicate object keys.
  /// Scan the already validated JSON, keeping one key set per object. Strings
  /// are skipped as units, so punctuation inside a note is not structural.
  static void _rejectDuplicateJsonKeys(String source) {
    final containers = <Set<String>?>[];
    bool whitespace(int code) =>
        code == 0x20 || code == 0x09 || code == 0x0a || code == 0x0d;
    for (var i = 0; i < source.length; i++) {
      final code = source.codeUnitAt(i);
      if (code == 0x7b) {
        containers.add(<String>{}); // {
      } else if (code == 0x5b) {
        containers.add(null); // [
      } else if (code == 0x7d || code == 0x5d) {
        containers.removeLast();
      } else if (code == 0x22) {
        final start = i;
        i++;
        while (source.codeUnitAt(i) != 0x22) {
          if (source.codeUnitAt(i) == 0x5c) i++; // escaped character
          i++;
        }
        var next = i + 1;
        while (next < source.length && whitespace(source.codeUnitAt(next))) {
          next++;
        }
        if (next < source.length && source.codeUnitAt(next) == 0x3a) {
          final key = jsonDecode(source.substring(start, i + 1)) as String;
          if (!containers.last!.add(key)) {
            throw const FormatException('Backup JSON contém campo repetido');
          }
        }
      }
    }
  }

  (Map<String, String>, int, int, bool, int) _inspectImport(
    String source, {required bool skipIdentical}
  ) {
    _checkFolder();
    if (source.length > maxBackupBytes ||
        utf8.encode(source).length > maxBackupBytes) {
      throw const FormatException('Backup JSON maior que 16 MB');
    }
    final jsonSource = source.startsWith('\uFEFF') ? source.substring(1) : source;
    final Object? data;
    try {
      data = jsonDecode(jsonSource);
    } on FormatException {
      // The decoder's exception contains a source excerpt; a backup may
      // hold private notes. Never propagate the original exception.
      throw const FormatException('Backup JSON inválido');
    }
    _rejectDuplicateJsonKeys(jsonSource);
    if (data is! Map || data['version'] != 1 || data['notes'] is! List) {
      throw const FormatException('Backup JSON inválido');
    }
    final incoming = <String, String>{};
    for (final item in data['notes'] as List) {
      if (item is! Map || item['id'] is! String || item['content'] is! String) {
        throw const FormatException('Nota do backup inválida');
      }
      final id = _validateId(item['id'] as String);
      final content = item['content'] as String;
      _validateContent(content);
      if (incoming.containsKey(id)) {
        throw const FormatException('ID duplicado no backup');
      }
      incoming[id] = content;
    }
    final existing = _noteFiles();
    // With overwrite enabled, collisions replace notes but new IDs still
    // count toward the hard cap. Validate capacity before writing any file.
    final newNotes = incoming.keys.where((id) => !existing.containsKey(id)).length;
    final withinCapacity = existing.length + newNotes <= maxNotes;
    var conflicts = 0;
    final identical = <String>[];
    for (final entry in incoming.entries) {
      final file = _file(entry.key);
      if (!_existsRegular(file)) continue;
      if (skipIdentical && _matchesBackup(file, entry.value)) {
        identical.add(entry.key);
      } else {
        conflicts++;
      }
    }
    for (final id in identical) {
      incoming.remove(id);
    }
    return (incoming, newNotes, conflicts, withinCapacity, identical.length);
  }

  /// Validate a backup without changing the notebook or disclosing note content.
  Map<String, Object> previewImportJson(String source, {bool skipIdentical = false}) {
    final (incoming, newNotes, conflicts, withinCapacity, skipped) =
        _inspectImport(source, skipIdentical: skipIdentical);
    return {
      'total_notes': incoming.length + skipped,
      'new_notes': newNotes,
      'conflicts': conflicts,
      'within_capacity': withinCapacity,
      'can_import': withinCapacity && conflicts == 0,
      if (skipIdentical) 'identical_skipped': skipped,
    };
  }

  int importJson(
    String source, {bool overwrite = false, bool skipIdentical = false}
  ) => _withWriteLock(() {
    if (overwrite && skipIdentical) {
      throw const FormatException('Não combine sobrescrita com notas idênticas ignoradas');
    }
    final (incoming, _, conflicts, withinCapacity, _) =
        _inspectImport(source, skipIdentical: skipIdentical);
    if (!withinCapacity) {
      throw const FormatException('Backup excede limite de notas');
    }
    if (conflicts > 0 && !overwrite) {
      throw const FormatException('Backup conflita com nota existente');
    }
    for (final entry in incoming.entries) {
      _writeAtomic(_file(entry.key), entry.value);
    }
    return incoming.length;
  });
}
