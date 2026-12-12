// 用 5000 道题验证索引容量与检索耗时：
//   dart run tools/benchmark_5000.dart
import 'package:ocr_question_bank/core/question.dart';
import 'package:ocr_question_bank/core/search_index.dart';

void main() {
  final index = SearchIndex();
  final build = Stopwatch()..start();
  for (var i = 0; i < 5000; i++) {
    index.add(Question(
      id: 'q$i',
      stem: '第 $i 题：天气预报说今天有雨，光合作用需要阳光和水',
      options: const ['A. 对', 'B. 错'],
      answer: i.isEven ? 'A' : 'B',
      explanation: '气象台发布了降雨预警，植物利用光能合成有机物',
      tags: const ['模拟题'],
      source: '模拟题库.csv',
    ));
  }
  build.stop();

  final queries = ['天气', 'tianqi', 'tq', '光合作用', '第 4999 题', '天汽预报'];
  final timings = <String, int>{};
  for (final q in queries) {
    final sw = Stopwatch()..start();
    final results = index.search(q, limit: 20);
    sw.stop();
    timings[q] = sw.elapsedMilliseconds;
    if (results.isEmpty) throw StateError('查询 "$q" 没有结果');
  }

  print('题量: ${index.length}');
  print('建索引耗时: ${build.elapsedMilliseconds} ms');
  timings.forEach((q, ms) => print('查询 "$q": $ms ms'));
}
