import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ocr_question_bank/core/question_repository.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('qbank_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  String bankPath() => '${tempDir.path}/bank.json';

  Uint8List txt(String content) => Uint8List.fromList(utf8.encode(content));

  test('导入 TXT 题库并可搜索', () async {
    final repo = QuestionRepository(storagePath: bankPath());
    final report = await repo.importFile(
      '语文.txt',
      txt('1. 天气预报说今天有雨\nA. 对\nB. 错\n答案：A\n\n'
          '2. 光合作用需要阳光和水\n答案：正确\n'),
    );
    expect(report.count, 2);
    expect(repo.index.length, 2);
    expect(repo.search('天气').first.question.stem, contains('天气预报'));
    expect(repo.search('tianqi').first.question.stem, contains('天气预报'));
  });

  test('持久化后重新加载', () async {
    final first = QuestionRepository(storagePath: bankPath());
    await first.importFile(
      '地理.txt',
      txt('1. 中国的首都是北京\n答案：北京\n'),
    );

    final second = QuestionRepository(storagePath: bankPath());
    await second.load();
    expect(second.index.length, 1);
    expect(second.search('首都').first.question.answer, '北京');
  });

  test('重复导入同一文件不会重复计数', () async {
    final repo = QuestionRepository(storagePath: bankPath());
    final content = txt('1. 水的化学式是 H2O\n答案：H2O\n');
    final first = await repo.importFile('化学.txt', content);
    final second = await repo.importFile('化学.txt', content);
    expect(first.count, 1);
    expect(second.count, 0);
    expect(repo.index.length, 1);
  });

  test('真实示例文件端到端导入与检索', () async {
    final repo = QuestionRepository(storagePath: bankPath());
    final csv = await File('sample/bank.csv').readAsBytes();
    final txt = await File('sample/bank.txt').readAsBytes();
    final csvReport = await repo.importFile('bank.csv', csv);
    final txtReport = await repo.importFile('bank.txt', txt);
    expect(csvReport.count, 4);
    expect(txtReport.count, 3);
    expect(repo.index.length, 7); // 来源不同视为不同题目
    expect(repo.search('首都').first.question.answer, 'A');
    expect(repo.search('guanghe').first.question.stem, contains('光合作用'));
  });

  test('不支持的格式给出提示', () async {
    final repo = QuestionRepository(storagePath: bankPath());
    final report = await repo.importFile('test.pdf', txt('x'));
    expect(report.count, 0);
    expect(report.message, contains('不支持'));
  });
}
