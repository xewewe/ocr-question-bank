import 'dart:convert';
import 'dart:typed_data';

import 'bank_storage.dart';
import 'document_parser.dart';
import 'question.dart';
import 'search_index.dart';
import 'tokenizer.dart';

class ImportReport {
  final String fileName;
  final int count;
  final String message;

  const ImportReport({
    required this.fileName,
    required this.count,
    required this.message,
  });
}

/// 题库的导入、持久化与检索编排。全部在本地完成，不上传任何数据。
class QuestionRepository {
  QuestionRepository._(this.storagePath, this.persist, this._storage);

  factory QuestionRepository({
    required String storagePath,
    bool persist = true,
  }) =>
      QuestionRepository._(storagePath, persist, BankStorage(storagePath));

  final String storagePath;
  final BankStorage _storage;

  /// 关闭持久化时全部数据只留在内存，便于 Widget 测试（测试环境无文件系统）。
  final bool persist;
  final SearchIndex index = SearchIndex();
  final Set<String> _fingerprints = {};

  Future<void> load() async {
    if (!persist) return;
    try {
      final raw = await _storage.read();
      if (raw == null) return;
      final decoded = jsonDecode(raw) as List<dynamic>;
      final questions = decoded
          .whereType<Map<String, dynamic>>()
          .map(Question.fromJson)
          .toList();
      index.clear();
      _fingerprints.clear();
      for (final q in questions) {
        _insert(q);
      }
    } catch (_) {
      // 索引文件损坏时不阻断启动，用户可重新导入。
    }
  }

  Future<void> save() async {
    if (!persist) return;
    final data = jsonEncode(index.questions.map((q) => q.toJson()).toList());
    await _storage.write(data);
  }

  Future<ImportReport> importFile(String fileName, Uint8List bytes) async {
    if (!DocumentParser.supports(fileName)) {
      return ImportReport(
        fileName: fileName,
        count: 0,
        message: '不支持的格式（仅 xlsx/xlsm/csv/docx/txt/md）',
      );
    }

    final raw = DocumentParser.parse(fileName, bytes);
    var added = 0;
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      final stem = (item['stem'] as String? ?? '').trim();
      if (stem.isEmpty) continue;
      final question = Question(
        id: '$fileName#${index.length + added + 1}',
        stem: stem,
        options: (item['options'] as List<dynamic>? ?? const [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        answer: (item['answer'] as String? ?? '').trim(),
        explanation: (item['explanation'] as String? ?? '').trim(),
        tags: (item['tags'] as List<dynamic>? ?? const [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        source: (item['source'] as String? ?? fileName).trim(),
      );
      if (_insert(question)) added++;
    }
    if (added > 0 && persist) await save();
    return ImportReport(
      fileName: fileName,
      count: added,
      message: added == 0 ? '未发现新题目（可能重复或为空）' : '导入成功',
    );
  }

  bool _insert(Question question) {
    final fingerprint =
        '${question.source}|${SearchTokenizer.compact(question.stem)}';
    if (_fingerprints.contains(fingerprint)) return false;
    _fingerprints.add(fingerprint);
    index.add(question);
    return true;
  }

  List<SearchResult> search(String query, {int limit = 20}) =>
      index.search(query, limit: limit);

  List<SearchResult> searchOcr(String rawText, {int limit = 20}) =>
      index.searchOcrText(rawText, limit: limit);

  List<Question> get questions => index.questions.toList();
}
