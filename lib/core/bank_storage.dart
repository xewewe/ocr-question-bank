// 条件导入：有 dart:io（手机/桌面）时用文件实现，网页端用 localStorage。
import 'bank_storage_web.dart' if (dart.library.io) 'bank_storage_io.dart'
    as impl;

/// 题库持久化抽象：移动端/桌面端写文件，网页端写 localStorage。
abstract class BankStorage {
  factory BankStorage(String path) => impl.createBankStorage(path);

  Future<String?> read();

  Future<void> write(String content);
}
