"""验证端侧 OCR 引擎（PP-OCR / ONNX Runtime）对中文题目图片的识别能力。

该引擎与移动端 PaddleOCR/RapidOCR 使用同一批 ONNX 模型，
在手机上由 NNAPI/CoreML/QNN 执行 GPU/NPU 加速。
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from rapidocr_onnxruntime import RapidOCR

FONT = "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
TEXTS = [
    "天气预报说今天有雨，出门记得带伞",
    "下列哪一项是中国的首都？答案：北京",
]


def make_image(path: Path) -> None:
    img = Image.new("RGB", (1000, 240), "white")
    draw = ImageDraw.Draw(img)
    font = ImageFont.truetype(FONT, 34)
    for i, text in enumerate(TEXTS):
        draw.text((30, 30 + i * 80), text, fill="black", font=font)
    img.save(path)


def main() -> int:
    out = Path(__file__).parent / "sample_question.png"
    make_image(out)

    engine = RapidOCR()
    result, _ = engine(np.array(Image.open(out).convert("RGB")))
    lines = [item[1] for item in (result or [])]
    print("OCR 输出：")
    for line in lines:
        print("  ", line)

    joined = "".join(lines)
    ok1 = "天气预报" in joined and "有雨" in joined
    ok2 = "首都" in joined and "北京" in joined
    print(f"题目 1 识别: {'通过' if ok1 else '失败'}")
    print(f"题目 2 识别: {'通过' if ok2 else '失败'}")
    return 0 if (ok1 and ok2) else 1


if __name__ == "__main__":
    raise SystemExit(main())
