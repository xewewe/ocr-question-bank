# 离线题库 · 拍照搜题（Flutter）

导入 Excel / Word / TXT 等题库文件，用手机摄像头拍照识别题目后在本地题库中搜索。
全部解析、索引、OCR 与检索均在设备端完成，不上传任何数据。
**OCR 使用随包自带的 PaddleOCR v6 ONNX 模型，不依赖 Google Play 服务、不需要谷歌账号、不需要网络。**

## 功能

- **导入**：`.xlsx` / `.xlsm` / `.csv` / `.docx` / `.txt` / `.md`，纯 Dart 解析，无服务端。
- **搜题**：中文关键词、全拼（`tianqi`）、拼音首字母（`tq`）、BM25 排序、OCR 错字模糊容错；题库无 50 题上限，已实测 5000 题，单次查询 <40ms。
- **拍照**：摄像头取景或相册选图 → PaddleOCR v6 端侧识别（模型随包，完全离线）→ 逐行检索 → 高亮命中题目。
- **实时搜题**：点「实时搜题」后每 2.5 秒抓一帧并 OCR 检索，按钮变红显示「停止实时」；推理期间不会并发调用，避免内存堆积。
- **预览比例**：按设备方向匹配 `CameraController` 的 `AspectRatio`（实测 1920×1080 / 16:9），高度超限时缩窄宽度而非压缩高度，不再拉伸。
- **透明浮层 UI**：拍照页按钮与识别到的题目卡片均为半透明浮层，直接显示在相机画面上。
- **识别优化**：`ResolutionPreset.ultraHigh`（预览 1920×1080）；OCR 检测用 `detLimitType='min'` 保留原图分辨率（上限 3200），`detLimitSideLen=1536`。实测一整段 4 行中文题目全部正确识别（det 2.6s + rec 1.0s）。
- **持久化**：题库保存为应用文档目录下的 JSON，重启后自动重建索引。
- **去重**：按「来源 + 题干」指纹去重，重复导入不会重复计数。

## 目录结构

```
lib/core/
  document_parser.dart     # xlsx/docx/txt/csv/md 纯 Dart 解析 + 题目结构化
  question.dart            # 题目模型与结果模型
  tokenizer.dart           # 中文单字/二元组 + 拼音/首字母检索词
  search_index.dart        # 倒排索引 + BM25 + 模糊召回
  question_repository.dart # 导入、持久化、检索编排
  ocr_service.dart         # OCR 抽象 + PaddleOCR v6 端侧实现（无 Google Play）
lib/main.dart              # 三页 UI：搜题 / 拍照 / 导入
test/                      # 解析、检索、持久化、真实文件、Widget 测试
tools/verify_ocr.py        # 在 PC 上验证 PP-OCR/RapidOCR（ONNX）识别中文题目图
sample/bank.csv, bank.txt  # 可直接导入的示例题库
```

## 题库文件格式

### Excel（推荐表头）

| 题干 | 选项A | 选项B | 选项C | 选项D | 答案 | 解析 | 标签 |
|---|---|---|---|---|---|---|---|
| 天气预报说今天有雨 | 对 | 错 | | | A | 气象台发布预警 | 生活常识 |

表头可在前 5 行内任意位置；无表头时按「首列题干 / 中间列选项 / 末列答案」处理。

### TXT / Word

```
1. 天气预报说今天有雨
A. 对
B. 错
答案：A
解析：气象台发布了降雨预警

2. 下列哪一项是中国的首都？
A. 北京
B. 上海
答案：A
```

也支持单行管道格式：`题干|A|B|C|D|答案|解析`。

## 构建与验证

国内镜像（本项目验证环境使用）：

```bash
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
export FLUTTER_SUPPRESS_ANALYTICS=true
flutter pub get
flutter analyze          # No issues found
flutter test             # 全部通过
flutter build apk --debug
```

`android/gradle/wrapper/gradle-wrapper.properties` 中的 Gradle 发行版已改用腾讯云镜像。

本机实际验证结果：

- `flutter analyze`：No issues found
- `flutter test`：32 项全部通过（含真实 csv/txt 导入、中文/拼音/模糊检索、5000 题容量、Widget 交互）
- `dart run tools/benchmark_5000.dart`：5000 题建索引约 1.6 秒，各查询 6–35ms
- `tools/verify_ocr.py`：两道中文题目图片全部识别正确
- Android x86_64 模拟器：安装成功；5000 题加载正常；拼音检索 UI 正常；300 次随机事件无崩溃，内存稳定（PSS ~550MB）
- 真机（小米 arm64）：手动拍照与实时搜题均成功调用 PaddleOCR，连续 16 秒执行 6 次 OCR 无退出；预览比例 16:9 正常

> release 构建已关闭 `isMinifyEnabled` / `isShrinkResources`：R8 会裁剪 ONNX Runtime 的 JNI 反射类，导致真机点拍照时静默退出（无 Dart 崩溃日志）。关闭后可正常使用。

把 `app-release.apk` 安装到手机即可；可先导入 `sample/` 下的示例文件。

## 电脑端网页版（与手机共用题库）

```bash
flutter build web --target lib/main_web.dart --no-wasm-dry-run
cd build/web && python3 -m http.server 8765
# 浏览器打开 http://127.0.0.1:8765/
```

网页版支持导入同样的 xlsx/docx/txt/csv/md，检索逻辑与手机端完全一致；
网页端可「导出 JSON」；手机端题库保存在应用数据目录的 `question_bank.json`，格式与网页版一致。
已实测网页版加载 5000 题库正常显示。

OCR 引擎验证（PC 上，需 Python venv + rapidocr_onnxruntime）：

```bash
python3 -m venv /tmp/opencode/venv
/tmp/opencode/venv/bin/pip install rapidocr_onnxruntime
/tmp/opencode/venv/bin/python tools/verify_ocr.py
```

## OCR 与硬件说明

- 当前使用 `paddle_ocr_native` 插件：PP-OCRv6 检测/识别 ONNX 模型随 APK 安装，**全程离线、无 Google Play 依赖、无网络权限**。
- 推理由 ONNX Runtime 多线程 CPU 执行（默认 4 线程）。该插件未暴露 NNAPI/Core ML 执行后端，因此不会自动把算子卸载到 NPU/GPU；若后续需要 NPU 加速，需替换成带 NNAPI/QNN 执行提供程序的原生推理层。功能在任何机型上均可运行，不依赖特定硬件。
- Android 仅打包 `arm64-v8a`，最低 API 26；iOS 需真机（最低 iOS 16），插件不支持模拟器。
- `tools/verify_ocr.py` 在 PC 上用同源 ONNX 模型验证中文识别效果。

## 已知限制 / 后续可选项

- 手写体识别准确率有限，当前面向印刷体（插件另提供 `PaddleOcrConfig.handwrittenRows()` 手写调优预设）。
- 旧版 `.xls` / `.doc` 未支持；可先另存为 `.xlsx` / `.docx`。
- 拼音按单字默认读音生成，多音字词组（如「首都 shou du」）的拼音检索可能不准；中文关键词检索不受影响。
- 模型约 29MB，APK 体积较大。
