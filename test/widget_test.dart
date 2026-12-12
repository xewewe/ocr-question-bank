import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ocr_question_bank/core/ocr_service.dart';
import 'package:ocr_question_bank/core/question_repository.dart';
import 'package:ocr_question_bank/main.dart';

class FakeOcr implements OcrService {
  @override
  String get engineLabel => '测试 OCR';

  @override
  Future<void> initialize() async {}

  @override
  Future<OcrResult> recognizeFilePath(String path) async =>
      const OcrResult(text: '', lines: []);

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // 测试环境没有真实相机，模拟返回空列表。
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/camera'),
      (call) async => <Map<String, dynamic>>[],
    );
  });

  testWidgets('导入题目后可通过关键词与拼音搜索', (tester) async {
    final repo = QuestionRepository(storagePath: 'memory', persist: false);
    await repo.importFile(
      '语文.txt',
      Uint8List.fromList(
        utf8.encode('1. 天气预报说今天有雨\nA. 对\nB. 错\n答案：A\n'),
      ),
    );

    await tester.pumpWidget(
      QuestionBankApp(repository: repo, ocr: FakeOcr()),
    );
    expect(find.text('离线题库 · 拍照搜题'), findsOneWidget);
    expect(find.textContaining('天气预报说今天有雨'), findsWidgets);

    await tester.enterText(find.byType(TextField).first, 'tianqi');
    await tester.pump();
    expect(find.textContaining('天气预报说今天有雨'), findsWidgets);
  });
}
