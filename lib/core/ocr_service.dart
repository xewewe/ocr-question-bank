import 'package:paddle_ocr_native/paddle_ocr_native.dart' as paddle;

/// OCR 识别结果（保留行信息，便于逐行检索）。
class OcrResult {
  final String text;
  final List<String> lines;

  const OcrResult({required this.text, required this.lines});

  bool get isEmpty => text.trim().isEmpty;
}

/// 端侧 OCR 抽象，UI 不依赖具体引擎。
abstract class OcrService {
  String get engineLabel;

  /// 加载模型。必须在 recognize 之前调用一次。
  Future<void> initialize();

  Future<OcrResult> recognizeFilePath(String path);

  Future<void> dispose();
}

/// PP-OCRv6 端侧文字识别（ONNX Runtime + OpenCV）。
///
/// - 模型随 App 一起安装，完全离线，不依赖 Google Play 服务或任何云端接口；
/// - 检测 + 方向分类 + 识别全流程在本地完成；
/// - 推理由 ONNX Runtime 多线程 CPU 执行，不上传任何图像；
/// - 输入法/相机权限由宿主 App 声明，插件本身不需要网络权限。
class PaddleOcrService implements OcrService {
  final paddle.PaddleOcr _ocr = paddle.PaddleOcr();

  @override
  String get engineLabel => '端侧 OCR（PaddleOCR v6 · 离线无需 Google Play）';

  @override
  Future<void> initialize() => _ocr.init(
        // 'min' 不会把大照片缩小（旧 'max' 会把 4624x3472 压到 1536x1152，
        // 小字丢失导致只能识别几个字）；保留原始分辨率到 3200 以内。
        config: const paddle.PaddleOcrConfig(
          detLimitSideLen: 1536,
          detLimitType: 'min',
          detMaxSideLimit: 3200,
          detBoxThresh: 0.5,
        ),
        engine: const paddle.EngineConfig(numThreads: 4),
      );

  @override
  Future<OcrResult> recognizeFilePath(String path) async {
    final run = await _ocr.recognize(path);
    final regions = run.results.toList()
      ..sort((a, b) {
        final top = a.boundingBox.top.compareTo(b.boundingBox.top);
        return top != 0 ? top : a.boundingBox.left.compareTo(b.boundingBox.left);
      });
    final lines = regions
        .map((region) => region.text.trim())
        .where((text) => text.isNotEmpty)
        .toList();
    return OcrResult(text: lines.join('\n'), lines: lines);
  }

  @override
  Future<void> dispose() => _ocr.dispose();
}
