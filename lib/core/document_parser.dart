import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart' as xml;

/// 表格的中间表示：每个工作表 -> 每一行 -> 每一个单元格的文本。
class ParsedTable {
  final List<String> sheetNames;
  final List<List<List<String>>> sheets;

  const ParsedTable({required this.sheetNames, required this.sheets});
}

/// 纯 Dart 文档解析入口，支持 xlsx/xlsm、csv、docx、txt 与 md。
class DocumentParser {
  static const List<String> supportedExtensions = [
    'xlsx',
    'xlsm',
    'csv',
    'docx',
    'txt',
    'md',
  ];

  static bool supports(String fileName) =>
      supportedExtensions.contains(_extension(fileName));

  /// 按扩展名分发，返回统一的原始题目列表。
  static List<Map<String, dynamic>> parse(String fileName, Uint8List bytes) {
    final ext = _extension(fileName);
    switch (ext) {
      case 'txt':
      case 'md':
        return parseText(_decode(bytes), source: fileName);
      case 'csv':
        final rows = _parseCsv(_decode(bytes));
        return questionsFromTable(
          ParsedTable(sheetNames: const <String>['CSV'], sheets: <List<List<String>>>[rows]),
          source: fileName,
        );
      case 'docx':
        return parseDocx(bytes, source: fileName);
      case 'xlsx':
      case 'xlsm':
        return questionsFromTable(parseXlsx(bytes), source: fileName);
      default:
        throw ArgumentError('Unsupported document format: "$ext"');
    }
  }

  /// 解析纯文本题库。
  static List<Map<String, dynamic>> parseText(String text, {String source = ''}) {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');

    final results = <Map<String, dynamic>>[];
    final pending = <String>[];
    var hasStructure = false;

    void flush() {
      if (pending.isEmpty) return;
      results.add(_questionFromBlock(pending, source: source));
      pending.clear();
    }

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        if (pending.isNotEmpty) {
          hasStructure = true;
          flush();
        }
        continue;
      }

      final numbered = _numberHeading.firstMatch(line);
      if (numbered != null) {
        hasStructure = true;
        flush();
        final rest = numbered.group(2)!.trim();
        if (rest.contains('|')) {
          final segments = rest.split('|').map((s) => s.trim()).toList();
          if (segments.length >= 2) {
            results.add(_withSource(_parsePipeSegments(segments), source));
          }
        } else if (rest.isNotEmpty) {
          pending.add(rest);
        }
        continue;
      }

      if (line.contains('|')) {
        final segments = line.split('|').map((s) => s.trim()).toList();
        if (segments.length >= 2) {
          hasStructure = true;
          flush();
          results.add(_withSource(_parsePipeSegments(segments), source));
          continue;
        }
      }

      pending.add(line);
      if (_optionLine.hasMatch(line) ||
          _answerLine.hasMatch(line) ||
          _explanationLine.hasMatch(line) ||
          _tagLine.hasMatch(line)) {
        hasStructure = true;
      }
    }
    flush();

    // 没有任何结构标记时，每一行都是一个只有题干的题目。
    if (!hasStructure) {
      return lines
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .map((l) => _question(stem: l, options: const <String>[], answer: '',
              explanation: '', tags: const <String>[], source: source))
          .toList();
    }
    return results;
  }

  /// 解析真正的 XLSX（ZIP 包内的 SpreadsheetML）。
  static ParsedTable parseXlsx(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final sharedStrings = _readSharedStrings(archive);

    final workbookFile = _findFile(archive, 'xl/workbook.xml');
    if (workbookFile == null) {
      return const ParsedTable(sheetNames: <String>[], sheets: <List<List<String>>>[]);
    }
    final workbook = xml.XmlDocument.parse(_decode(workbookFile.content));
    final rels = _readRelationships(archive);

    final sheetNames = <String>[];
    final sheetPaths = <String>[];
    for (final sheetElement
        in workbook.findAllElements('sheet', namespaceUri: '*')) {
      final index = sheetNames.length + 1;
      sheetNames.add(_attribute(sheetElement, 'name') ?? 'Sheet$index');
      final rid = _relationshipId(sheetElement);
      final target = rid == null ? null : rels[rid];
      sheetPaths.add(target == null
          ? 'xl/worksheets/sheet$index.xml'
          : _resolveSheetPath(target));
    }

    final sheets = <List<List<String>>>[];
    for (var i = 0; i < sheetPaths.length; i++) {
      var file = _findFile(archive, sheetPaths[i]);
      file ??= _findFile(archive, 'xl/worksheets/sheet${i + 1}.xml');
      if (file == null) {
        sheets.add(<List<String>>[]);
        continue;
      }
      sheets.add(_parseWorksheet(_decode(file.content), sharedStrings));
    }
    return ParsedTable(sheetNames: sheetNames, sheets: sheets);
  }

  /// 把表格转换成题目列表。
  static List<Map<String, dynamic>> questionsFromTable(
    ParsedTable table, {
    String source = '',
  }) {
    final result = <Map<String, dynamic>>[];
    for (final sheet in table.sheets) {
      final rows = sheet
          .where((row) => row.any((cell) => cell.trim().isNotEmpty))
          .toList(growable: false);
      if (rows.isEmpty) continue;

      final header = _detectHeader(rows);
      final start = header == null ? 0 : header.rowIndex + 1;
      for (var i = start; i < rows.length; i++) {
        final question = _questionFromRow(rows[i], header, source: source);
        final isEmpty = (question['stem'] as String).isEmpty &&
            (question['options'] as List<String>).isEmpty &&
            (question['answer'] as String).isEmpty &&
            (question['explanation'] as String).isEmpty;
        if (!isEmpty) result.add(question);
      }
    }
    return result;
  }

  /// 解析 docx：合并所有段落（含表格中的段落）的文本，再走 parseText。
  static List<Map<String, dynamic>> parseDocx(
    Uint8List bytes, {
    String source = '',
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);
    var file = _findFile(archive, 'word/document.xml');
    file ??= _findFile(archive, 'document.xml');
    if (file == null) return <Map<String, dynamic>>[];

    final document = xml.XmlDocument.parse(_decode(file.content));
    final paragraphs = <String>[];
    for (final paragraph in document.findAllElements('p', namespaceUri: '*')) {
      final buffer = StringBuffer();
      for (final node in paragraph.descendants) {
        if (node is! xml.XmlElement) continue;
        final local = node.name.local;
        if (local == 't') {
          buffer.write(node.innerText);
        } else if (local == 'tab') {
          buffer.write(' ');
        } else if (local == 'br') {
          buffer.write('\n');
        }
      }
      paragraphs.add(buffer.toString());
    }
    return parseText(paragraphs.join('\n'), source: source);
  }

  // ---------------------------------------------------------------------------
  // 文本 / 管道格式
  // ---------------------------------------------------------------------------

  static final RegExp _numberHeading = RegExp(r'^\s*(\d{1,4})\s*[.．、)）]\s*(.*)$');
  static final RegExp _optionLine = RegExp(r'^\s*([A-Fa-f])\s*[.．、:：)）]\s*(.*)$');
  static final RegExp _answerLine =
      RegExp(r'^\s*(?:正确答案|答案|answer)\s*[:：]\s*(.*)$', caseSensitive: false);
  static final RegExp _explanationLine =
      RegExp(r'^\s*(?:解析|解释|explanation)\s*[:：]\s*(.*)$',
          caseSensitive: false);
  static final RegExp _tagLine =
      RegExp(r'^\s*(?:标签|tags?|keywords?)\s*[:：]\s*(.*)$',
          caseSensitive: false);

  static Map<String, dynamic> _questionFromBlock(
    List<String> block, {
    required String source,
  }) {
    final stemParts = <String>[];
    final options = <String>[];
    final tags = <String>[];
    var answer = '';
    var explanation = '';

    for (final line in block) {
      final option = _optionLine.firstMatch(line);
      if (option != null) {
        options.add(option.group(2)!.trim());
        continue;
      }
      final answerMatch = _answerLine.firstMatch(line);
      if (answerMatch != null) {
        answer = answerMatch.group(1)!.trim();
        continue;
      }
      final explanationMatch = _explanationLine.firstMatch(line);
      if (explanationMatch != null) {
        explanation = explanationMatch.group(1)!.trim();
        continue;
      }
      final tagMatch = _tagLine.firstMatch(line);
      if (tagMatch != null) {
        tags.addAll(_splitTags(tagMatch.group(1)!));
        continue;
      }
      stemParts.add(line);
    }

    return _question(
      stem: stemParts.join('\n'),
      options: options,
      answer: answer,
      explanation: explanation,
      tags: tags,
      source: source,
    );
  }

  /// 管道格式：题干|A|B|C|D|答案|解析（字段数可变）。
  static Map<String, dynamic> _parsePipeSegments(List<String> segments) {
    String stem;
    final options = <String>[];
    var answer = '';
    var explanation = '';

    if (segments.length >= 3 && _looksLikeAnswer(segments[segments.length - 2])) {
      stem = segments.first;
      options.addAll(segments.sublist(1, segments.length - 2));
      answer = segments[segments.length - 2].trim();
      explanation = segments.last.trim();
    } else {
      // 倒数第二段不像答案时保守处理：只拆题干与选项，不臆造答案/解析。
      stem = segments.first;
      options.addAll(segments.sublist(1));
    }
    return <String, dynamic>{
      'stem': stem.trim(),
      'options': options,
      'answer': answer,
      'explanation': explanation,
      'tags': <String>[],
    };
  }

  static Map<String, dynamic> _withSource(
      Map<String, dynamic> question, String source) {
    final result = Map<String, dynamic>.from(question);
    result['source'] = source;
    return result;
  }

  static bool _looksLikeAnswer(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return false;
    final upper = text.toUpperCase();
    if (RegExp(r'^[A-F]$').hasMatch(upper)) return true;
    if (RegExp(r'^[A-F](?:[,\s、，/]+[A-F])+$').hasMatch(upper)) return true;
    const answers = <String>{
      '正确', '错误', '对', '错', '是', '否', '√', '×', 'TRUE', 'FALSE', 'T', 'F', 'YES', 'NO',
    };
    if (answers.contains(upper) || answers.contains(text)) return true;
    if (RegExp(r'^选[A-F]$').hasMatch(upper)) return true;
    return false;
  }

  static List<String> _splitTags(String raw) => raw
      .split(RegExp(r'[,，、;；\s]+'))
      .map((tag) => tag.trim())
      .where((tag) => tag.isNotEmpty)
      .toList();

  // ---------------------------------------------------------------------------
  // XLSX
  // ---------------------------------------------------------------------------

  static List<String> _readSharedStrings(Archive archive) {
    final file = _findFile(archive, 'xl/sharedStrings.xml');
    if (file == null) return const <String>[];
    final document = xml.XmlDocument.parse(_decode(file.content));
    final strings = <String>[];
    for (final si in document.findAllElements('si', namespaceUri: '*')) {
      strings.add(si
          .findAllElements('t', namespaceUri: '*')
          .map((t) => t.innerText)
          .join());
    }
    return strings;
  }

  static Map<String, String> _readRelationships(Archive archive) {
    final file = _findFile(archive, 'xl/_rels/workbook.xml.rels');
    if (file == null) return <String, String>{};
    final document = xml.XmlDocument.parse(_decode(file.content));
    final relations = <String, String>{};
    for (final relation
        in document.findAllElements('Relationship', namespaceUri: '*')) {
      final id = _attribute(relation, 'Id') ?? _attribute(relation, 'id');
      final target =
          _attribute(relation, 'Target') ?? _attribute(relation, 'target');
      if (id != null && target != null) relations[id] = target;
    }
    return relations;
  }

  static List<List<String>> _parseWorksheet(
      String sheetXml, List<String> sharedStrings) {
    final document = xml.XmlDocument.parse(sheetXml);
    final sheetDataElements =
        document.findAllElements('sheetData', namespaceUri: '*');
    final sheetData = _first(sheetDataElements);
    if (sheetData == null) return <List<String>>[];

    final rows = <List<String>>[];
    for (final rowElement in sheetData.findElements('row', namespaceUri: '*')) {
      final values = <String>[];
      var nextColumn = 0;
      for (final cell in rowElement.findElements('c', namespaceUri: '*')) {
        final reference = _attribute(cell, 'r') ?? '';
        var column = reference.isEmpty ? -1 : _columnIndex(reference);
        if (column < 0) column = nextColumn;
        while (values.length <= column) {
          values.add('');
        }
        values[column] = _cellText(cell, sharedStrings);
        nextColumn = column + 1;
      }
      rows.add(values);
    }
    return rows;
  }

  static String _cellText(xml.XmlElement cell, List<String> sharedStrings) {
    final type = _attribute(cell, 't') ?? '';
    if (type == 's') {
      final index = int.tryParse(_childText(cell, 'v').trim());
      if (index != null && index >= 0 && index < sharedStrings.length) {
        return sharedStrings[index];
      }
      return '';
    }
    if (type == 'inlineStr') {
      final inline = _first(cell.findElements('is', namespaceUri: '*'));
      if (inline == null) return '';
      return inline
          .findAllElements('t', namespaceUri: '*')
          .map((t) => t.innerText)
          .join();
    }
    final cached = _childText(cell, 'v');
    if (cached.isNotEmpty) return cached;
    final inline = _first(cell.findElements('is', namespaceUri: '*'));
    if (inline != null) {
      return inline
          .findAllElements('t', namespaceUri: '*')
          .map((t) => t.innerText)
          .join();
    }
    return _childText(cell, 't');
  }

  static String _childText(xml.XmlElement parent, String name) {
    final element = _first(parent.findElements(name, namespaceUri: '*'));
    return element?.innerText ?? '';
  }

  static xml.XmlElement? _first(Iterable<xml.XmlElement> elements) {
    final iterator = elements.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }

  static int _columnIndex(String reference) {
    var index = 0;
    for (final unit in reference.codeUnits) {
      if (unit >= 65 && unit <= 90) {
        index = index * 26 + (unit - 64);
      } else if (unit >= 97 && unit <= 122) {
        index = index * 26 + (unit - 96);
      } else {
        break;
      }
    }
    return index - 1;
  }

  static String _resolveSheetPath(String target) {
    var path = target.trim().replaceAll('\\', '/');
    while (path.startsWith('/')) {
      path = path.substring(1);
    }
    while (path.startsWith('../')) {
      path = path.substring(3);
    }
    if (path.startsWith('xl/')) return path;
    return 'xl/$path';
  }

  static String? _relationshipId(xml.XmlElement element) {
    for (final attribute in element.attributes) {
      if (attribute.name.local == 'id' &&
          (attribute.name.prefix == 'r' ||
              attribute.value.startsWith('rId'))) {
        return attribute.value;
      }
    }
    return null;
  }

  static String? _attribute(xml.XmlElement element, String localName) {
    for (final attribute in element.attributes) {
      if (attribute.name.local == localName) return attribute.value;
    }
    return null;
  }

  static ArchiveFile? _findFile(Archive archive, String path) {
    final direct = archive.findFile(path);
    if (direct != null) return direct;
    for (final file in archive.files) {
      if (file.name.toLowerCase() == path.toLowerCase()) return file;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // 表格 -> 题目
  // ---------------------------------------------------------------------------

  static _TableHeader? _detectHeader(List<List<String>> rows) {
    final limit = rows.length < 5 ? rows.length : 5;
    for (var rowIndex = 0; rowIndex < limit; rowIndex++) {
      final row = rows[rowIndex];
      int? stemColumn;
      int? answerColumn;
      int? explanationColumn;
      int? tagsColumn;
      final optionColumns = <int, int>{};
      var recognized = 0;

      for (var column = 0; column < row.length; column++) {
        final text = row[column].trim();
        if (text.isEmpty) continue;
        final lower = text.toLowerCase().replaceAll(RegExp(r'\s+'), '');

        if (_containsAny(lower, const <String>['解析', '解释', 'explanation'])) {
          explanationColumn ??= column;
          recognized++;
          continue;
        }
        if (_containsAny(lower, const <String>['标签', 'tag'])) {
          tagsColumn ??= column;
          recognized++;
          continue;
        }
        final letterIndex = _headerOptionIndex(lower);
        if (letterIndex != null ||
            _containsAny(lower, const <String>['选项', 'option'])) {
          optionColumns[column] = letterIndex ?? optionColumns.length;
          recognized++;
          continue;
        }
        if (_containsAny(lower, const <String>['答案', 'answer'])) {
          answerColumn ??= column;
          recognized++;
          continue;
        }
        if (_containsAny(
            lower, const <String>['题干', '题目', '问题', 'question', 'stem'])) {
          stemColumn ??= column;
          recognized++;
          continue;
        }
      }

      if (recognized >= 2 &&
          (stemColumn != null || answerColumn != null || optionColumns.isNotEmpty)) {
        return _TableHeader(
          rowIndex: rowIndex,
          stemColumn: stemColumn,
          answerColumn: answerColumn,
          explanationColumn: explanationColumn,
          tagsColumn: tagsColumn,
          optionColumns: optionColumns,
        );
      }
    }
    return null;
  }

  static bool _containsAny(String lower, List<String> keywords) {
    for (final keyword in keywords) {
      if (lower.contains(keyword)) return true;
    }
    return false;
  }

  static int? _headerOptionIndex(String lower) {
    final matched = RegExp(r'(?:选项|option)([a-f]|[1-6]|[一二三四五六])$')
        .firstMatch(lower);
    if (matched != null) return _letterOrNumberIndex(matched.group(1)!);
    if (RegExp(r'^[a-f]$').hasMatch(lower)) {
      return lower.codeUnitAt(0) - 97;
    }
    return null;
  }

  static int? _letterOrNumberIndex(String token) {
    final digits = int.tryParse(token);
    if (digits != null) return digits - 1;
    final unit = token.codeUnitAt(0);
    if (unit >= 97 && unit <= 102) return unit - 97;
    const chinese = <String>['一', '二', '三', '四', '五', '六'];
    final index = chinese.indexOf(token);
    return index < 0 ? null : index;
  }

  static Map<String, dynamic> _questionFromRow(
    List<String> cells,
    _TableHeader? header, {
    required String source,
  }) {
    String cellAt(int column) =>
        column >= 0 && column < cells.length ? cells[column].trim() : '';

    // 单元格内直接写了管道分隔的完整题目时，优先按管道解析。
    final pipeQuestions = <Map<String, dynamic>>[];
    for (final cell in cells) {
      final text = cell.trim();
      if (!text.contains('|')) continue;
      final segments = text.split('|').map((s) => s.trim()).toList();
      if (segments.length >= 2) pipeQuestions.add(_parsePipeSegments(segments));
    }
    if (pipeQuestions.isNotEmpty) {
      final stem = pipeQuestions
          .map((q) => q['stem'] as String)
          .where((s) => s.isNotEmpty)
          .join('\n');
      final options = <String>[];
      var answer = '';
      var explanation = '';
      final tags = <String>[];
      for (final question in pipeQuestions) {
        options.addAll(question['options'] as List<String>);
        if (answer.isEmpty) answer = question['answer'] as String;
        if (explanation.isEmpty) {
          explanation = question['explanation'] as String;
        }
        tags.addAll(question['tags'] as List<String>);
      }
      return _question(
        stem: stem,
        options: options,
        answer: answer,
        explanation: explanation,
        tags: tags,
        source: source,
      );
    }

    var stem = '';
    var answer = '';
    var explanation = '';
    final tags = <String>[];
    final options = <int, String>{};

    if (header != null) {
      stem = header.stemColumn == null ? cellAt(0) : cellAt(header.stemColumn!);
      if (stem.isEmpty && header.stemColumn == null) {
        for (var column = 0; column < cells.length; column++) {
          if (header.optionColumns.containsKey(column) ||
              column == header.answerColumn ||
              column == header.explanationColumn ||
              column == header.tagsColumn) {
            continue;
          }
          if (cellAt(column).isNotEmpty) {
            stem = cellAt(column);
            break;
          }
        }
      }
      for (final entry in header.optionColumns.entries) {
        final value = cellAt(entry.key);
        if (value.isEmpty) continue;
        final option = _parseOptionCell(value, entry.value);
        options[option.index] = option.text;
      }
      if (header.answerColumn != null) {
        answer = _stripLabel(cellAt(header.answerColumn!),
            const <String>['正确答案', '答案', 'answer']);
      }
      if (header.explanationColumn != null) {
        explanation = _stripLabel(cellAt(header.explanationColumn!),
            const <String>['解析', '解释', 'explanation']);
      }
      if (header.tagsColumn != null) tags.addAll(_splitTags(cellAt(header.tagsColumn!)));
    } else {
      var lastColumn = -1;
      for (var column = 0; column < cells.length; column++) {
        if (cellAt(column).isNotEmpty) lastColumn = column;
      }
      stem = cellAt(0);
      if (lastColumn >= 1) {
        answer = _stripLabel(cellAt(lastColumn),
            const <String>['正确答案', '答案', 'answer']);
      }
      for (var column = 1; column < lastColumn; column++) {
        final value = cellAt(column);
        if (value.isEmpty) continue;
        final option = _parseOptionCell(value, column - 1);
        options[option.index] = option.text;
      }
    }

    return _question(
      stem: stem,
      options: _optionList(options),
      answer: answer,
      explanation: explanation,
      tags: tags,
      source: source,
    );
  }

  static _OptionValue _parseOptionCell(String cell, int fallbackIndex) {
    final matched = _optionLine.firstMatch(cell.trim());
    if (matched != null) {
      final index = matched.group(1)!.toUpperCase().codeUnitAt(0) - 65;
      return _OptionValue(index, matched.group(2)!.trim());
    }
    return _OptionValue(fallbackIndex, cell.trim());
  }

  static List<String> _optionList(Map<int, String> options) {
    if (options.isEmpty) return const <String>[];
    var maxIndex = 0;
    for (final index in options.keys) {
      if (index > maxIndex) maxIndex = index;
    }
    return List<String>.generate(maxIndex + 1, (i) => options[i] ?? '');
  }

  static String _stripLabel(String text, List<String> labels) {
    for (final label in labels) {
      final pattern = RegExp(
          '^\\s*${RegExp.escape(label)}\\s*[:：]\\s*',
          caseSensitive: false);
      final matched = pattern.firstMatch(text);
      if (matched != null) return text.substring(matched.end).trim();
    }
    return text;
  }

  // ---------------------------------------------------------------------------
  // 通用工具
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> _question({
    required String stem,
    required List<String> options,
    required String answer,
    required String explanation,
    required List<String> tags,
    required String source,
  }) =>
      <String, dynamic>{
        'stem': stem,
        'options': List<String>.from(options),
        'answer': answer,
        'explanation': explanation,
        'tags': List<String>.from(tags),
        'source': source,
      };

  static String _extension(String fileName) {
    final name = fileName.replaceAll('\\', '/').split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  static String _decode(List<int> bytes) =>
      utf8.decode(bytes, allowMalformed: true);

  static List<List<String>> _parseCsv(String text) {
    final rows = <List<String>>[];
    final row = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;
    final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

    for (final line in lines) {
      if (line.trim().isEmpty && row.isEmpty && buffer.isEmpty) continue;
      for (var i = 0; i < line.length; i++) {
        final character = line[i];
        if (character == '"') {
          if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
            buffer.write('"');
            i++;
          } else {
            inQuotes = !inQuotes;
          }
        } else if ((character == ',' || character == '\t') && !inQuotes) {
          row.add(buffer.toString().trim());
          buffer.clear();
        } else {
          buffer.write(character);
        }
      }
      row.add(buffer.toString().trim());
      buffer.clear();
      rows.add(List<String>.from(row));
      row.clear();
    }
    return rows;
  }
}

class _TableHeader {
  final int rowIndex;
  final int? stemColumn;
  final int? answerColumn;
  final int? explanationColumn;
  final int? tagsColumn;
  final Map<int, int> optionColumns;

  const _TableHeader({
    required this.rowIndex,
    this.stemColumn,
    this.answerColumn,
    this.explanationColumn,
    this.tagsColumn,
    required this.optionColumns,
  });
}

class _OptionValue {
  final int index;
  final String text;

  const _OptionValue(this.index, this.text);
}
