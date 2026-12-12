import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ocr_question_bank/core/document_parser.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

ArchiveFile _textFile(String name, String content) {
  final bytes = utf8.encode(content);
  return ArchiveFile(name, bytes.length, bytes);
}

Uint8List _zipBytes(List<ArchiveFile> files) {
  final archive = Archive();
  for (final file in files) {
    archive.addFile(file);
  }
  return ZipEncoder().encodeBytes(archive);
}

const String _docxXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>1. 水的化学式是什么？</w:t></w:r></w:p>
    <w:p><w:r><w:t>A.H2O</w:t></w:r></w:p>
    <w:p><w:r><w:t>B.CO2</w:t></w:r></w:p>
    <w:p><w:r><w:t>C.O2</w:t></w:r></w:p>
    <w:p><w:r><w:t>答案：A</w:t></w:r></w:p>
    <w:p><w:r><w:t>解析：水由氢和氧组成</w:t></w:r></w:p>
    <w:p><w:r><w:t xml:space="preserve">2. 太阳从</w:t><w:tab/><w:t>哪边升起？</w:t></w:r></w:p>
    <w:p><w:r><w:t>A.东</w:t></w:r></w:p>
    <w:p><w:r><w:t>答案：A</w:t></w:r></w:p>
  </w:body>
</w:document>
''';

const String _workbookXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="题库" sheetId="1" r:id="rId1"/>
    <sheet name="第二张" sheetId="2" r:id="rId2"/>
  </sheets>
</workbook>
''';

const String _relsXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="/xl/worksheets/sheet2.xml"/>
</Relationships>
''';

const String _sharedStringsXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="9" uniqueCount="9">
  <si><t>题干</t></si>
  <si><t>选项A</t></si>
  <si><t>选项B</t></si>
  <si><t>选项C</t></si>
  <si><t>答案</t></si>
  <si><t>解析</t></si>
  <si><t>1+1等于几？</t></si>
  <si><t>A</t></si>
  <si><t>二进制加法</t></si>
</sst>
''';

const String _sheet1Xml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="s"><v>0</v></c>
      <c r="B1" t="s"><v>1</v></c>
      <c r="C1" t="s"><v>2</v></c>
      <c r="D1" t="s"><v>3</v></c>
      <c r="E1" t="s"><v>4</v></c>
      <c r="F1" t="s"><v>5</v></c>
    </row>
    <row r="2">
      <c r="A2" t="s"><v>6</v></c>
      <c r="B2" t="inlineStr"><is><t>2</t></is></c>
      <c r="C2"><v>3</v></c>
      <c r="E2" t="s"><v>7</v></c>
      <c r="F2" t="s"><v>8</v></c>
    </row>
  </sheetData>
</worksheet>
''';

const String _sheet2Xml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="inlineStr"><is><t>中国的首都是？</t></is></c>
      <c r="B1" t="inlineStr"><is><t>北京</t></is></c>
    </row>
  </sheetData>
</worksheet>
''';

Uint8List _minimalXlsx() => _zipBytes([
      _textFile('[Content_Types].xml', '''<?xml version="1.0"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
</Types>'''),
      _textFile('xl/workbook.xml', _workbookXml),
      _textFile('xl/_rels/workbook.xml.rels', _relsXml),
      _textFile('xl/sharedStrings.xml', _sharedStringsXml),
      _textFile('xl/worksheets/sheet1.xml', _sheet1Xml),
      _textFile('xl/worksheets/sheet2.xml', _sheet2Xml),
    ]);

Uint8List _minimalDocx() => _zipBytes([
      _textFile('word/document.xml', _docxXml),
    ]);

void main() {
  group('DocumentParser.supports / parse 分发', () {
    test('按扩展名判断支持的文件类型', () {
      expect(DocumentParser.supports('bank.XLSX'), isTrue);
      expect(DocumentParser.supports('bank.xlsm'), isTrue);
      expect(DocumentParser.supports('dir/bank.csv'), isTrue);
      expect(DocumentParser.supports('a.docx'), isTrue);
      expect(DocumentParser.supports('a.TXT'), isTrue);
      expect(DocumentParser.supports('a.md'), isTrue);
      expect(DocumentParser.supports('a.pdf'), isFalse);
      expect(DocumentParser.supportedExtensions,
          ['xlsx', 'xlsm', 'csv', 'docx', 'txt', 'md']);
    });

    test('未知格式抛出 ArgumentError', () {
      expect(() => DocumentParser.parse('a.pdf', Uint8List(0)),
          throwsArgumentError);
    });

    test('txt 与 csv 通过 parse 分发', () {
      final txt = DocumentParser.parse('a.txt', _bytes('苹果\n香蕉'));
      expect(txt.length, 2);
      expect(txt.first['stem'], '苹果');
      expect(txt.first['source'], 'a.txt');

      final csv = DocumentParser.parse(
          'a.csv', _bytes('题干,选项A,选项B,答案\n1+1=?,"2,3",4,A'));
      expect(csv.length, 1);
      expect(csv.single['stem'], '1+1=?');
      expect(csv.single['options'], ['2,3', '4']);
      expect(csv.single['answer'], 'A');
    });
  });

  group('parseText', () {
    test('题号分块、A./B. 选项、答案与解析', () {
      final questions = DocumentParser.parseText(
        '1. 下面哪个是偶数？\n'
        'A.1\n'
        'B.2\n'
        'C.3\n'
        'D.4\n'
        '答案：B\n'
        '解析：2 能被 2 整除\n'
        '\n'
        '2、中国的首都是？\n'
        'A.上海\n'
        'B.北京\n'
        '答案：B\n'
        '\n'
        '3) 判断题：地球是圆的\n'
        '答案：正确\n',
        source: 'paper.txt',
      );

      expect(questions.length, 3);
      expect(questions[0]['stem'], '下面哪个是偶数？');
      expect(questions[0]['options'], ['1', '2', '3', '4']);
      expect(questions[0]['answer'], 'B');
      expect(questions[0]['explanation'], '2 能被 2 整除');
      expect(questions[0]['tags'], isEmpty);
      expect(questions[0]['source'], 'paper.txt');

      expect(questions[1]['stem'], '中国的首都是？');
      expect(questions[1]['options'], ['上海', '北京']);
      expect(questions[1]['answer'], 'B');

      expect(questions[2]['stem'], '判断题：地球是圆的');
      expect(questions[2]['answer'], '正确');
      expect(questions[2]['options'], isEmpty);
    });

    test('管道格式在答案格式明显时拆出答案与解析', () {
      final question = DocumentParser.parseText(
              '1+1等于几？|2|3|4|5|A|二进制加法',
              source: 'pipe.txt')
          .single;
      expect(question['stem'], '1+1等于几？');
      expect(question['options'], ['2', '3', '4', '5']);
      expect(question['answer'], 'A');
      expect(question['explanation'], '二进制加法');
      expect(question['source'], 'pipe.txt');
    });

    test('管道格式倒数第二段不像答案时保守处理', () {
      final question =
          DocumentParser.parseText('说明文字|第一列|第二列').single;
      expect(question['stem'], '说明文字');
      expect(question['options'], ['第一列', '第二列']);
      expect(question['answer'], '');
      expect(question['explanation'], '');
    });

    test('没有任何结构标记时每行作为一道只有题干的题目', () {
      final questions = DocumentParser.parseText('苹果\n香蕉\n梨');
      expect(questions.length, 3);
      expect(questions.map((q) => q['stem']), ['苹果', '香蕉', '梨']);
      for (final question in questions) {
        expect(question['options'], isEmpty);
        expect(question['answer'], '');
        expect(question['explanation'], '');
        expect(question['tags'], isEmpty);
        expect(question['source'], '');
      }
    });

    test('支持标签行并保留空行分隔的题目块', () {
      final questions = DocumentParser.parseText(
          '1. 题一\nA.甲\n答案：A\n标签：数学,基础');
      expect(questions.single['tags'], ['数学', '基础']);
    });
  });

  group('parseDocx（内存构造 ZIP）', () {
    test('提取段落中的 w:t、tab 并交给 parseText', () {
      final questions =
          DocumentParser.parseDocx(_minimalDocx(), source: 'paper.docx');
      expect(questions.length, 2);
      expect(questions[0]['stem'], '水的化学式是什么？');
      expect(questions[0]['options'], ['H2O', 'CO2', 'O2']);
      expect(questions[0]['answer'], 'A');
      expect(questions[0]['explanation'], '水由氢和氧组成');
      expect(questions[0]['source'], 'paper.docx');

      expect(questions[1]['stem'], contains('太阳从'));
      expect(questions[1]['stem'], contains('哪边升起？'));
      expect(questions[1]['answer'], 'A');
    });

    test('parse 也能分发 docx', () {
      final questions = DocumentParser.parse('paper.docx', _minimalDocx());
      expect(questions.length, 2);
      expect(questions.first['source'], 'paper.docx');
    });
  });

  group('parseXlsx（内存构造 ZIP）', () {
    test('sharedStrings、inline string、数字与空单元格列对齐', () {
      final table = DocumentParser.parseXlsx(_minimalXlsx());
      expect(table.sheetNames, ['题库', '第二张']);
      expect(table.sheets.length, 2);

      expect(table.sheets[0][0],
          ['题干', '选项A', '选项B', '选项C', '答案', '解析']);
      expect(table.sheets[0][1],
          ['1+1等于几？', '2', '3', '', 'A', '二进制加法']);
      expect(table.sheets[1][0], ['中国的首都是？', '北京']);
    });

    test('表头映射与无表头时的首列/末列映射', () {
      final questions = DocumentParser.questionsFromTable(
          DocumentParser.parseXlsx(_minimalXlsx()),
          source: 'bank.xlsx');
      expect(questions.length, 2);

      expect(questions[0]['stem'], '1+1等于几？');
      expect(questions[0]['options'], ['2', '3']);
      expect(questions[0]['answer'], 'A');
      expect(questions[0]['explanation'], '二进制加法');
      expect(questions[0]['tags'], isEmpty);
      expect(questions[0]['source'], 'bank.xlsx');

      expect(questions[1]['stem'], '中国的首都是？');
      expect(questions[1]['answer'], '北京');
    });

    test('手工构造的无表头表格按第一列题干、中间选项、末列答案处理', () {
      const table = ParsedTable(
        sheetNames: ['Sheet1'],
        sheets: [
          [
            ['1+1=?', 'A.2', 'B.3', '答案：A'],
            ['2+2=?', 'B.4', 'A.5', 'B'],
          ],
        ],
      );
      final questions = DocumentParser.questionsFromTable(table);
      expect(questions.length, 2);
      expect(questions[0]['stem'], '1+1=?');
      expect(questions[0]['options'], ['2', '3']);
      expect(questions[0]['answer'], 'A');
      expect(questions[1]['stem'], '2+2=?');
      expect(questions[1]['options'], ['5', '4']);
      expect(questions[1]['answer'], 'B');
    });

    test('单元格里的管道分隔内容按管道格式解析', () {
      const table = ParsedTable(
        sheetNames: ['Sheet1'],
        sheets: [
          [
            ['题干|A|B|C|D|A|解析文本'],
          ],
        ],
      );
      final question = DocumentParser.questionsFromTable(table).single;
      expect(question['stem'], '题干');
      expect(question['options'], ['A', 'B', 'C', 'D']);
      expect(question['answer'], 'A');
      expect(question['explanation'], '解析文本');
    });
  });
}
