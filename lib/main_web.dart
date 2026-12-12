import 'dart:convert';
// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'core/question.dart';
import 'core/question_repository.dart';

/// 电脑端网页版入口：与手机 App 共用解析/索引/检索核心，
/// 但不需要摄像头与 OCR，可直接在 PC 浏览器导入并查看同一批题库文件。
void main() {
  runApp(const WebBankApp());
}

class WebBankApp extends StatefulWidget {
  const WebBankApp({super.key});

  @override
  State<WebBankApp> createState() => _WebBankAppState();
}

class _WebBankAppState extends State<WebBankApp> {
  final _repo = QuestionRepository(storagePath: 'question_bank.json');
  final _controller = TextEditingController();
  List<SearchResult> _results = [];
  String _message = '支持 xlsx / xlsm / csv / docx / txt / md（与手机端相同）';
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _repo.load();
    if (!mounted) return;
    setState(() {
      _ready = true;
      _results = _repo.questions
          .map(
            (q) => SearchResult(
              question: q,
              score: 0,
              snippet: q.stem,
              kind: MatchKind.keyword,
            ),
          )
          .toList();
    });
  }

  Future<void> _pick() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xlsm', 'csv', 'docx', 'txt', 'md'],
    );
    if (files.isEmpty) return;
    final reports = <String>[];
    for (final file in files) {
      final bytes = await file.readAsBytes();
      final report = await _repo.importFile(file.name, bytes);
      reports.add('${file.name}: ${report.message}（${report.count} 题）');
    }
    setState(() {
      _message = reports.join('\n');
      _results = _repo.search(_controller.text);
    });
  }

  Future<void> _export() async {
    final data = jsonEncode(
      _repo.questions.map((q) => q.toJson()).toList(),
    );
    // 网页端用 Blob 下载，方便手机端再导入同一份题库。
    _browserDownload(data);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '题库电脑端',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: Scaffold(
        appBar: AppBar(
          title: const Text('题库电脑端 · 导入与检索'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Text('${_repo.index.length} 题'),
              ),
            ),
          ],
        ),
        body: !_ready
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: _pick,
                          icon: const Icon(Icons.upload_file),
                          label: const Text('导入题库文件'),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton.icon(
                          onPressed: _export,
                          icon: const Icon(Icons.download),
                          label: const Text('导出 JSON'),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: TextField(
                            controller: _controller,
                            onChanged: (value) => setState(() {
                              _results = value.trim().isEmpty
                                  ? _repo.questions
                                      .map(
                                        (q) => SearchResult(
                                          question: q,
                                          score: 0,
                                          snippet: q.stem,
                                          kind: MatchKind.keyword,
                                        ),
                                      )
                                      .toList()
                                  : _repo.search(value);
                            }),
                            decoration: const InputDecoration(
                              hintText: '题干 / 关键词 / 拼音（tianqi / tq）',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.search),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(_message),
                  ),
                  Expanded(
                    child: _results.isEmpty
                        ? const Center(
                            child: Text('暂无题目，请先导入文件或输入关键词'))
                        : ListView.builder(
                            itemCount: _results.length,
                            itemBuilder: (context, index) =>
                                _WebResultCard(result: _results[index]),
                          ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _WebResultCard extends StatelessWidget {
  const _WebResultCard({required this.result});

  final SearchResult result;

  @override
  Widget build(BuildContext context) {
    final q = result.question;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              q.stem,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ...q.options.map((o) => Text(o)),
            if (q.answer.isNotEmpty)
              Text(
                '答案：${q.answer}',
                style: const TextStyle(
                  color: Colors.green,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (q.explanation.isNotEmpty) Text('解析：${q.explanation}'),
          ],
        ),
      ),
    );
  }
}

void _browserDownload(String data) {
  final blob = html.Blob([data]);
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.AnchorElement(href: url)
    ..download = 'question_bank.json'
    ..click();
  html.Url.revokeObjectUrl(url);
}
