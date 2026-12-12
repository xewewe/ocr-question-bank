import 'package:pinyin/pinyin.dart';

/// 检索分词器：把中文按字/二元组的切分，并同步生成拼音与拼音首字母，
/// 让「天气」「tianqi」「tq」都能命中同一道题。
class SearchTokenizer {
  static final RegExp _cjkRun = RegExp(r'[\u4e00-\u9fff\u3400-\u4dbf]+');
  static final RegExp _wordRun = RegExp(r'[a-z0-9]+');
  static final RegExp _latinLetters = RegExp(r'[a-z]+');

  /// 归一化：全角转半角、转小写、只保留中英文数字。
  static String normalize(String input) {
    final buffer = StringBuffer();
    for (final rune in input.toLowerCase().runes) {
      var code = rune;
      if (code >= 0xFF01 && code <= 0xFF5E) {
        code -= 0xFEE0;
      } else if (code == 0x3000) {
        code = 0x20;
      }
      if ((code >= 0x4E00 && code <= 0x9FFF) ||
          (code >= 0x3400 && code <= 0x4DBF) ||
          (code >= 0x61 && code <= 0x7A) ||
          (code >= 0x30 && code <= 0x39)) {
        buffer.writeCharCode(code);
      } else {
        buffer.write(' ');
      }
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// 生成带类型前缀的检索词。
  static List<String> tokenize(String input) {
    final text = normalize(input);
    final tokens = <String>{};

    for (final match in _cjkRun.allMatches(text)) {
      final run = match.group(0)!;
      final chars = run.split('');
      final pinyins = <String>[];
      for (final ch in chars) {
        var py = PinyinHelper.getPinyin(ch,
                separator: '', format: PinyinFormat.WITHOUT_TONE)
            .toLowerCase();
        if (!_latinLetters.hasMatch(py)) py = '';
        pinyins.add(py);
      }
      final shorts = pinyins.map((p) => p.isEmpty ? '' : p[0]).toList();

      for (var i = 0; i < chars.length; i++) {
        tokens.add('c:${chars[i]}');
        if (pinyins[i].isNotEmpty) tokens.add('p1:${pinyins[i]}');
        if (i + 1 < chars.length) {
          tokens.add('b:${chars[i]}${chars[i + 1]}');
          if (pinyins[i].isNotEmpty && pinyins[i + 1].isNotEmpty) {
            tokens.add('p2:${pinyins[i]}${pinyins[i + 1]}');
            tokens.add('s2:${shorts[i]}${shorts[i + 1]}');
          }
        }
      }
      if (chars.length <= 24) {
        final allPy = pinyins.join();
        final allShort = shorts.join();
        if (allPy.isNotEmpty) tokens.add('pa:$allPy');
        if (allShort.isNotEmpty) tokens.add('sa:$allShort');
      }
    }

    for (final match in _wordRun.allMatches(text)) {
      final word = match.group(0)!;
      tokens.add('w:$word');
      // 用户可能直接输入拼音（tianqi / shoudu / tq），
      // 因此英文串同时映射成拼音全拼、拼音组与首字母缩写检索词。
      if (word.length >= 2 && word.length <= 16) {
        tokens.add('p2:$word');
        tokens.add('pa:$word');
        if (word.length <= 8) tokens.add('s2:$word');
      }
      if (word.length >= 3 && word.length <= 16) {
        for (var n = 2; n <= word.length; n++) {
          tokens.add('x:${word.substring(0, n)}');
        }
      }
    }
    return tokens.toList();
  }

  /// 不同检索词的权重，单字和前缀的区分度低，二元/拼音组权重高。
  static double weight(String token) {
    if (token.startsWith('b:') ||
        token.startsWith('p2:') ||
        token.startsWith('w:')) {
      return 1.0;
    }
    if (token.startsWith('pa:') || token.startsWith('sa:')) return 0.9;
    if (token.startsWith('s2:') || token.startsWith('x:')) return 0.55;
    if (token.startsWith('c:')) return 0.3;
    return 0.45;
  }

  /// 用于模糊相似度的压缩文本（不可读，仅用于 n-gram 比较）。
  static String compact(String input) => normalize(input).replaceAll(' ', '');

  /// 字符二元组集合，用于 OCR 错字容错。
  static Set<String> bigrams(String input) {
    final s = compact(input);
    final out = <String>{};
    for (var i = 0; i + 1 < s.length; i++) {
      out.add(s.substring(i, i + 2));
    }
    if (s.length == 1) out.add(s);
    return out;
  }
}
