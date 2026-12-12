import 'dart:math' as math;

import 'package:pinyin/pinyin.dart';

import 'question.dart';
import 'tokenizer.dart';

/// 端侧倒排索引 + BM25 排序，并带拼音召回和 OCR 错字模糊容错。
class SearchIndex {
  static const double _k1 = 1.5;
  static const double _b = 0.75;

  final Map<String, Map<String, int>> _postings = {};
  final Map<String, int> _docLengths = {};
  final Map<String, String> _docTexts = {};
  final Map<String, Question> _docs = {};
  int _totalLength = 0;

  int get length => _docs.length;

  bool contains(String id) => _docs.containsKey(id);

  Question? operator [](String id) => _docs[id];

  Iterable<Question> get questions => _docs.values;

  void clear() {
    _postings.clear();
    _docLengths.clear();
    _docTexts.clear();
    _docs.clear();
    _totalLength = 0;
  }

  void add(Question question) {
    if (question.id.isEmpty) {
      throw ArgumentError.value(question.id, 'id', '题目 id 不能为空');
    }
    if (_docs.containsKey(question.id)) remove(question.id);

    final tokens = SearchTokenizer.tokenize(question.searchableText);
    _docLengths[question.id] = tokens.length;
    _totalLength += tokens.length;
    _docTexts[question.id] = SearchTokenizer.compact(question.searchableText);
    _docs[question.id] = question;

    for (final token in tokens) {
      final posting = _postings.putIfAbsent(token, () => {});
      posting[question.id] = (posting[question.id] ?? 0) + 1;
    }
  }

  void addAll(Iterable<Question> questions) {
    for (final q in questions) {
      add(q);
    }
  }

  void remove(String id) {
    final length = _docLengths.remove(id);
    if (length == null) return;
    _totalLength -= length;
    _docTexts.remove(id);
    _docs.remove(id);
    final empty = <String>[];
    for (final entry in _postings.entries) {
      entry.value.remove(id);
      if (entry.value.isEmpty) empty.add(entry.key);
    }
    for (final key in empty) {
      _postings.remove(key);
    }
  }

  /// 关键词/拼音检索。
  List<SearchResult> search(String query, {int limit = 20, bool fuzzy = true}) {
    final trimmed = query.trim();
    if (trimmed.isEmpty || _docs.isEmpty) return const [];

    final queryTokens = SearchTokenizer.tokenize(trimmed);
    final n = _docs.length;
    final avgLength = _totalLength / n;
    final scores = <String, double>{};
    final kinds = <String, MatchKind>{};

    for (final token in queryTokens) {
      final posting = _postings[token];
      if (posting == null) continue;
      final df = posting.length;
      final idf = math.log(1 + (n - df + 0.5) / (df + 0.5));
      final weight = SearchTokenizer.weight(token);
      final isPinyin = token.startsWith('p') ||
          token.startsWith('s') ||
          token.startsWith('x');

      for (final entry in posting.entries) {
        final id = entry.key;
        final tf = entry.value;
        final docLength = _docLengths[id] ?? 1;
        final tfPart = (tf * (_k1 + 1)) /
            (tf + _k1 * (1 - _b + _b * docLength / avgLength));
        scores[id] = (scores[id] ?? 0) + weight * idf * tfPart;
        kinds.putIfAbsent(
          id,
          () => isPinyin ? MatchKind.pinyin : MatchKind.keyword,
        );
      }
    }

    // 原句出现给强加权，保证「整句搜题干」一定排在前面。
    final compactQuery = SearchTokenizer.compact(trimmed);
    if (compactQuery.length >= 2) {
      for (final entry in _docTexts.entries) {
        if (entry.value.contains(compactQuery)) {
          scores[entry.key] = (scores[entry.key] ?? 0) + 12.0;
          kinds[entry.key] = MatchKind.keyword;
        }
      }
    }

    // 只有完全没有倒排命中时（典型场景：OCR 把字全认错）才做昂贵的模糊召回。
    // 高频词（如所有题都含"天气"）BM25 的 idf 接近 0，不能据此误判为"命中太弱"。
    if (fuzzy && scores.isEmpty) {
      final queryBigrams = SearchTokenizer.bigrams(trimmed);
      final queryPinyinBigrams = SearchTokenizer.bigrams(
        _pinyinOf(trimmed),
      );
      if (queryBigrams.isNotEmpty || queryPinyinBigrams.isNotEmpty) {
        for (final entry in _docTexts.entries) {
          final id = entry.key;
          final docBigrams = SearchTokenizer.bigrams(entry.value);
          final docPinyinBigrams = SearchTokenizer.bigrams(_pinyinOf(entry.value));
          final zh = _overlap(queryBigrams, docBigrams);
          final py = _overlap(queryPinyinBigrams, docPinyinBigrams);
          final similarity = math.max(zh, py * 0.9);
          if (similarity >= 0.5 &&
              queryBigrams.intersection(docBigrams).length >= 2) {
            scores[id] = (scores[id] ?? 0) + similarity * 8;
            kinds[id] = MatchKind.fuzzy;
          }
        }
      }
    }

    final sorted = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.take(limit).map((entry) {
      final question = _docs[entry.key]!;
      return SearchResult(
        question: question,
        score: entry.value,
        snippet: _snippet(question, compactQuery),
        kind: kinds[entry.key] ?? MatchKind.keyword,
      );
    }).toList();
  }

  /// OCR 输出常是多行碎片：逐行检索后合并去重，避免整段文本稀释得分。
  List<SearchResult> searchOcrText(
    String rawText, {
    int limit = 20,
    bool fuzzy = true,
  }) {
    final fragments = rawText
        .split(RegExp(r'[\n\r，。！？；：、,!?;:\s]+'))
        .map((s) => s.trim())
        .where((s) => s.length >= 2)
        .toList();
    if (fragments.isEmpty) return const [];

    final merged = <String, SearchResult>{};
    for (final fragment in fragments) {
      for (final result in search(fragment, limit: limit * 2, fuzzy: fuzzy)) {
        final id = result.question.id;
        final existing = merged[id];
        if (existing == null || result.score > existing.score) {
          merged[id] = result;
        }
      }
    }
    final results = merged.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return results.take(limit).toList();
  }

  static double _overlap(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final intersection = a.intersection(b).length;
    return intersection / math.min(a.length, b.length);
  }

  static String _pinyinOf(String text) {
    final normalized = SearchTokenizer.normalize(text).replaceAll(' ', '');
    final buffer = StringBuffer();
    for (final rune in normalized.runes) {
      final ch = String.fromCharCode(rune);
      if ((rune >= 0x4E00 && rune <= 0x9FFF) ||
          (rune >= 0x3400 && rune <= 0x4DBF)) {
        final py = PinyinHelper.getPinyin(ch,
                separator: '', format: PinyinFormat.WITHOUT_TONE)
            .toLowerCase();
        buffer.write(RegExp(r'[a-z]+').hasMatch(py) ? py : ch);
      } else {
        buffer.write(ch);
      }
    }
    return buffer.toString();
  }

  static String _snippet(Question question, String compactQuery) {
    final stem = question.stem.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compactQuery.length >= 2 &&
        SearchTokenizer.compact(stem).contains(compactQuery)) {
      return stem.length > 120 ? '${stem.substring(0, 120)}…' : stem;
    }
    return stem.length > 80 ? '${stem.substring(0, 80)}…' : stem;
  }
}
