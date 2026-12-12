/// 题库中的一道题。
class Question {
  final String id;
  final String stem;
  final List<String> options;
  final String answer;
  final String explanation;
  final List<String> tags;
  final String source;

  const Question({
    required this.id,
    required this.stem,
    this.options = const [],
    this.answer = '',
    this.explanation = '',
    this.tags = const [],
    this.source = '',
  });

  /// 参与检索的全部文本。
  String get searchableText => [
        stem,
        ...options,
        answer,
        explanation,
        ...tags,
        source,
      ].where((s) => s.trim().isNotEmpty).join(' ');

  Map<String, dynamic> toJson() => {
        'id': id,
        'stem': stem,
        'options': options,
        'answer': answer,
        'explanation': explanation,
        'tags': tags,
        'source': source,
      };

  factory Question.fromJson(Map<String, dynamic> json) => Question(
        id: json['id'] as String? ?? '',
        stem: json['stem'] as String? ?? '',
        options: (json['options'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        answer: json['answer'] as String? ?? '',
        explanation: json['explanation'] as String? ?? '',
        tags: (json['tags'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        source: json['source'] as String? ?? '',
      );

  Question copyWith({
    String? id,
    String? stem,
    List<String>? options,
    String? answer,
    String? explanation,
    List<String>? tags,
    String? source,
  }) =>
      Question(
        id: id ?? this.id,
        stem: stem ?? this.stem,
        options: options ?? this.options,
        answer: answer ?? this.answer,
        explanation: explanation ?? this.explanation,
        tags: tags ?? this.tags,
        source: source ?? this.source,
      );

  @override
  String toString() => 'Question($id: $stem)';
}

/// 一次检索的结果，附带得分与命中片段，便于 UI 高亮。
class SearchResult {
  final Question question;
  final double score;
  final String snippet;
  final MatchKind kind;

  const SearchResult({
    required this.question,
    required this.score,
    required this.snippet,
    required this.kind,
  });
}

enum MatchKind { keyword, pinyin, fuzzy }
