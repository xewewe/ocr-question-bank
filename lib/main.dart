import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'core/ocr_service.dart';
import 'core/question.dart';
import 'core/question_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationDocumentsDirectory();
  final repository = QuestionRepository(
    storagePath: '${dir.path}/question_bank.json',
  );
  await repository.load();
  final ocr = PaddleOcrService();
  try {
    await ocr.initialize();
  } catch (e) {
    debugPrint('OCR 模型初始化失败：$e');
  }
  runApp(QuestionBankApp(repository: repository, ocr: ocr));
}

class QuestionBankApp extends StatefulWidget {
  const QuestionBankApp({
    super.key,
    required this.repository,
    required this.ocr,
  });

  final QuestionRepository repository;
  final OcrService ocr;

  @override
  State<QuestionBankApp> createState() => _QuestionBankAppState();
}

class _QuestionBankAppState extends State<QuestionBankApp> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '拍照搜题题库',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: Scaffold(
        appBar: AppBar(
          title: const Text('离线题库 · 拍照搜题'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Text(
                  '${widget.repository.index.length} 题',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (index) => setState(() => _tab = index),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.search),
              label: '搜题',
            ),
            NavigationDestination(
              icon: Icon(Icons.camera_alt),
              label: '拍照',
            ),
            NavigationDestination(
              icon: Icon(Icons.upload_file),
              label: '导入',
            ),
          ],
        ),
        body: IndexedStack(
          index: _tab,
          children: [
            SearchTab(repository: widget.repository),
            CameraTab(
              repository: widget.repository,
              ocr: widget.ocr,
              engineLabel: widget.ocr.engineLabel,
            ),
            ImportTab(repository: widget.repository),
          ],
        ),
      ),
    );
  }
}

class SearchTab extends StatefulWidget {
  const SearchTab({super.key, required this.repository});

  final QuestionRepository repository;

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  final _controller = TextEditingController();
  List<SearchResult> _results = [];
  bool _searched = false;

  @override
  void initState() {
    super.initState();
    _refresh('');
  }

  void _refresh(String query) {
    setState(() {
      _results = query.trim().isEmpty
          ? widget.repository.questions
              .map(
                (q) => SearchResult(
                  question: q,
                  score: 0,
                  snippet: q.stem,
                  kind: MatchKind.keyword,
                ),
              )
              .toList()
          : widget.repository.search(query);
      _searched = query.trim().isNotEmpty;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _controller,
            onChanged: _refresh,
            decoration: InputDecoration(
              hintText: '输入题干、关键词或拼音，如 tianqi',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _controller.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _controller.clear();
                        _refresh('');
                      },
                    ),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(
            _searched
                ? '找到 ${_results.length} 道相关题目'
                : '题库全部题目（共 ${widget.repository.index.length} 道）',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        Expanded(
          child: _results.isEmpty
              ? const Center(child: Text('暂无题目，请先到「导入」页添加文件'))
              : ListView.builder(
                  itemCount: _results.length,
                  itemBuilder: (context, index) =>
                      ResultCard(result: _results[index]),
                ),
        ),
      ],
    );
  }
}

class CameraTab extends StatefulWidget {
  const CameraTab({
    super.key,
    required this.repository,
    required this.ocr,
    required this.engineLabel,
  });

  final QuestionRepository repository;
  final OcrService ocr;
  final String engineLabel;

  @override
  State<CameraTab> createState() => _CameraTabState();
}

class _CameraTabState extends State<CameraTab> {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  bool _busy = false;
  bool _ocrBusy = false;
  bool _realtime = false;
  Timer? _realtimeTimer;
  String _recognized = '';
  String _message = '';
  List<SearchResult> _results = [];

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) return;
      final status = await Permission.camera.request();
      if (!status.isGranted) {
        if (mounted) setState(() => _message = '需要相机权限才能拍照搜题');
        return;
      }
      final controller = CameraController(
        _cameras.first,
        ResolutionPreset.ultraHigh,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      debugPrint(
        'camera=${_cameras.first.name} lens=${_cameras.first.lensDirection} '
        'preset=ultraHigh preview=${controller.value.previewSize?.width}x'
        '${controller.value.previewSize?.height} '
        'aspectRatio=${controller.value.aspectRatio}',
      );
      setState(() => _controller = controller);
    } catch (e) {
      if (mounted) setState(() => _message = '相机不可用：$e');
    }
  }

  /// 拍照 + OCR + 检索的统一入口，实时模式与手动拍照共用，避免并发调用原生 OCR。
  Future<void> _captureAndOcr() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _ocrBusy ||
        controller.value.isTakingPicture) {
      return;
    }
    _ocrBusy = true;
    try {
      final photo = await controller.takePicture();
      try {
        final codec = await ui.instantiateImageCodec(
          await File(photo.path).readAsBytes(),
        );
        final frame = await codec.getNextFrame();
        debugPrint('photo captured ${frame.image.width}x${frame.image.height}');
        frame.image.dispose();
        codec.dispose();
      } catch (e) {
        debugPrint('photo size read failed: $e');
      }
      await _runOcr(photo.path);
    } catch (e) {
      if (mounted) setState(() => _message = '拍照失败：$e');
    } finally {
      _ocrBusy = false;
    }
  }

  Future<void> _takePhoto() async {
    setState(() => _busy = true);
    await _captureAndOcr();
    if (mounted) setState(() => _busy = false);
  }

  void _toggleRealtime() {
    if (_realtime) {
      _realtimeTimer?.cancel();
      _realtimeTimer = null;
      setState(() => _realtime = false);
      return;
    }
    if (_controller == null || !_controller!.value.isInitialized) {
      if (mounted) setState(() => _message = '相机未就绪，无法开启实时搜题');
      return;
    }
    setState(() => _realtime = true);
    // 每 2.5 秒抓一帧识别；原生推理期间不会发起下一帧，避免内存堆积。
    _realtimeTimer = Timer.periodic(
      const Duration(milliseconds: 2500),
      (_) => _captureAndOcr(),
    );
  }

  Future<void> _pickFromGallery() async {
    if (_ocrBusy) return;
    final picker = ImagePicker();
    final image = await picker.pickImage(source: ImageSource.gallery);
    if (image == null) return;
    _ocrBusy = true;
    setState(() => _busy = true);
    try {
      await _runOcr(image.path);
    } catch (e) {
      if (mounted) setState(() => _message = '选图失败：$e');
    } finally {
      _ocrBusy = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runOcr(String path) async {
    final result = await widget.ocr.recognizeFilePath(path);
    final results = widget.repository.searchOcr(result.text);
    if (!mounted) return;
    setState(() {
      _recognized = result.text;
      _results = results;
      _message = result.isEmpty
          ? '未识别到文字，请对准题目重新拍摄'
          : '识别完成，找到 ${results.length} 道相关题目';
    });
  }

  @override
  void dispose() {
    _realtimeTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Widget _glassButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    Color? background,
  }) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: ElevatedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(
            label,
            style: const TextStyle(fontSize: 12),
            overflow: TextOverflow.ellipsis,
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: background ?? const Color(0x66000000),
            foregroundColor: Colors.white,
            shape: const StadiumBorder(),
            elevation: 0,
            padding: const EdgeInsets.symmetric(vertical: 8),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    return Stack(
      fit: StackFit.expand,
      children: [
        // 相机预览铺满可用区域，内部按摄像头比例等比显示。
        if (ready)
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final portrait = MediaQuery.of(context).orientation ==
                    Orientation.portrait;
                final aspect = portrait
                    ? 1 / controller.value.aspectRatio
                    : controller.value.aspectRatio;
                var width = constraints.maxWidth;
                var height = width / aspect;
                if (height > constraints.maxHeight) {
                  height = constraints.maxHeight;
                  width = height * aspect;
                }
                return Center(
                  child: ClipRect(
                    child: SizedBox(
                      width: width,
                      height: height,
                      child: CameraPreview(controller),
                    ),
                  ),
                );
              },
            ),
          )
        else
          Container(
            color: Colors.black87,
            alignment: Alignment.center,
            child: Text(
              _message.isEmpty ? '当前设备无可用相机' : _message,
              style: const TextStyle(color: Colors.white),
            ),
          ),

        // 顶部半透明状态条
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            color: const Color(0x66000000),
            padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              widget.engineLabel,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        ),

        // 识别文本 / 提示，透明浮层
        if (_recognized.isNotEmpty || _message.isNotEmpty)
          Positioned(
            top: 42,
            left: 12,
            right: 12,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0x66000000),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _recognized.isNotEmpty ? '识别：$_recognized' : _message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),

        // 识别到的题目：半透明卡片浮在画面上
        if (_results.isNotEmpty)
          Positioned(
            left: 12,
            right: 12,
            bottom: 64,
            height: 240,
            child: ListView.builder(
              itemCount: _results.length,
              itemBuilder: (context, index) => ResultCard(
                result: _results[index],
                translucent: true,
              ),
            ),
          ),

        // 底部透明按钮浮层
        Positioned(
          left: 8,
          right: 8,
          bottom: 8,
          child: Row(
            children: [
              _glassButton(
                icon: Icons.camera_alt,
                label: '拍照搜题',
                onPressed: _busy ? null : _takePhoto,
              ),
              _glassButton(
                icon: Icons.photo_library,
                label: '相册选图',
                onPressed: _busy ? null : _pickFromGallery,
              ),
              _glassButton(
                icon: _realtime ? Icons.stop : Icons.videocam,
                label: _realtime ? '停止实时' : '实时搜题',
                onPressed: _toggleRealtime,
                background: _realtime
                    ? const Color(0xCCB71C1C)
                    : const Color(0x66000000),
              ),
            ],
          ),
        ),
        if (_busy)
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LinearProgressIndicator(minHeight: 2),
          ),
      ],
    );
  }
}

class ImportTab extends StatefulWidget {
  const ImportTab({super.key, required this.repository});

  final QuestionRepository repository;

  @override
  State<ImportTab> createState() => _ImportTabState();
}

class _ImportTabState extends State<ImportTab> {
  String _message = '支持 xlsx / xlsm / csv / docx / txt / md';
  bool _busy = false;

  Future<void> _pickFiles() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xlsm', 'csv', 'docx', 'txt', 'md'],
    );
    if (files.isEmpty) return;
    setState(() => _busy = true);
    final reports = <String>[];
    try {
      for (final file in files) {
        final bytes = await file.readAsBytes();
        final report = await widget.repository.importFile(file.name, bytes);
        reports.add('${report.fileName}: ${report.message}（${report.count} 题）');
      }
    } catch (e) {
      reports.add('导入出错：$e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = reports.join('\n');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(
            onPressed: _busy ? null : _pickFiles,
            icon: const Icon(Icons.upload_file),
            label: const Text('选择题库文件'),
          ),
          if (_busy) const LinearProgressIndicator(),
          const SizedBox(height: 16),
          Text(_message),
          const SizedBox(height: 16),
          Text(
            'Excel 表头示例：题干 | 选项A | 选项B | 选项C | 选项D | 答案 | 解析 | 标签',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Text(
            'TXT/Word 示例：\n1. 题干文字\nA. 选项一\nB. 选项二\n答案：A\n解析：说明文字',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class ResultCard extends StatelessWidget {
  const ResultCard({
    super.key,
    required this.result,
    this.translucent = false,
  });

  final SearchResult result;

  /// true 时作为相机画面上的半透明浮层显示。
  final bool translucent;

  @override
  Widget build(BuildContext context) {
    final q = result.question;
    final kindLabel = switch (result.kind) {
      MatchKind.keyword => '关键词',
      MatchKind.pinyin => '拼音',
      MatchKind.fuzzy => '模糊匹配',
    };
    final textStyle = translucent
        ? const TextStyle(color: Colors.white, fontSize: 13)
        : null;
    final titleStyle = translucent
        ? const TextStyle(
            color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)
        : Theme.of(context).textTheme.titleMedium;
    return Card(
      color: translucent ? const Color(0x99000000) : null,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Chip(
                  label: Text(kindLabel, style: textStyle),
                  backgroundColor:
                      translucent ? const Color(0x66000000) : null,
                  visualDensity: VisualDensity.compact,
                ),
                const Spacer(),
                Text(q.source, style: textStyle),
              ],
            ),
            Text(q.stem, style: titleStyle),
            if (q.options.isNotEmpty) ...[
              const SizedBox(height: 2),
              ...q.options.map(
                (o) => Text(
                  o,
                  style: textStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            if (q.answer.isNotEmpty)
              Text(
                '答案：${q.answer}',
                style: translucent
                    ? const TextStyle(
                        color: Colors.greenAccent,
                        fontWeight: FontWeight.w600)
                    : const TextStyle(
                        color: Colors.green, fontWeight: FontWeight.w600),
              ),
            if (q.explanation.isNotEmpty)
              Text(
                '解析：${q.explanation}',
                style: textStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
    );
  }
}
