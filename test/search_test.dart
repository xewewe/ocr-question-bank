import 'package:flutter_test/flutter_test.dart';
import 'package:ocr_question_bank/core/question.dart';
import 'package:ocr_question_bank/core/search_index.dart';
import 'package:ocr_question_bank/core/tokenizer.dart';

void main() {
  SearchIndex buildIndex() {
    final index = SearchIndex();
    index.addAll([
      const Question(
        id: '1',
        stem: '天气预报说今天有雨，出门记得带伞',
        options: ['A. 对', 'B. 错'],
        answer: 'A',
        explanation: '气象台发布了降雨预警',
        tags: ['生活常识'],
        source: '小学科学.xlsx',
      ),
      const Question(
        id: '2',
        stem: '下列哪一项是中国的首都？',
        options: ['A. 北京', 'B. 上海', 'C. 广州'],
        answer: 'A',
        explanation: '北京是中国的政治中心',
        tags: ['地理'],
        source: '地理题库.docx',
      ),
      const Question(
        id: '3',
        stem: '光合作用需要阳光和水',
        answer: '正确',
        tags: ['生物'],
        source: '生物题库.txt',
      ),
    ]);
    return index;
  }

  group('分词器', () {
    test('中文生成字、二元组与拼音', () {
      final tokens = SearchTokenizer.tokenize('天气');
      expect(tokens, contains('b:天气'));
      expect(tokens, contains('c:天'));
      expect(tokens, contains('p2:tianqi'));
      expect(tokens, contains('s2:tq'));
    });

    test('全角与大小写归一化', () {
      expect(SearchTokenizer.normalize('ＢＥＩＪＩＮＧ 北京'), 'beijing 北京');
      expect(SearchTokenizer.tokenize('BEIJING'), contains('w:beijing'));
    });
  });

  group('检索', () {
    test('中文关键词命中', () {
      final results = buildIndex().search('天气');
      expect(results.isNotEmpty, isTrue);
      expect(results.first.question.id, '1');
    });

    test('全拼音命中', () {
      final results = buildIndex().search('tianqi');
      expect(results.first.question.id, '1');
    });

    test('拼音首字母命中', () {
      final results = buildIndex().search('tq');
      expect(results.first.question.id, '1');
    });

    test('长词拼音命中另一道题', () {
      final results = buildIndex().search('beijing');
      expect(results.first.question.id, '2');
    });

    test('英文与中文混合命中', () {
      final results = buildIndex().search('北京 首都');
      expect(results.first.question.id, '2');
    });

    test('OCR 错字模糊容错', () {
      final results = buildIndex().search('天汽预报说今天有雨');
      expect(results.isNotEmpty, isTrue);
      expect(results.first.question.id, '1');
    });

    test('多段 OCR 文本逐行检索', () {
      final results = buildIndex().searchOcrText('天气预报说\n今天有雨');
      expect(results.first.question.id, '1');
    });

    test('空索引与空查询安全', () {
      expect(SearchIndex().search('天气'), isEmpty);
      expect(buildIndex().search(''), isEmpty);
    });

    test('5000 题容量下仍可正确检索', () {
      final index = SearchIndex();
      for (var i = 0; i < 5000; i++) {
        index.add(Question(
          id: 'q$i',
          stem: '第 $i 题：天气预报与光合作用练习题',
          options: ['A. 正确', 'B. 错误'],
          answer: i % 2 == 0 ? 'A' : 'B',
          tags: ['练习'],
          source: '模拟题库.csv',
        ));
      }
      expect(index.length, 5000);
      final results = index.search('天气', limit: 20);
      expect(results.length, 20);
      expect(index.search('tianqi').first.question.id, 'q0');
      expect(index.search('第 4999 题').first.question.id, 'q4999');
    });

    test('删除后不再命中', () {
      final index = buildIndex();
      index.remove('1');
      expect(index.search('天气'), isEmpty);
      expect(index.length, 2);
    });
  });
}
