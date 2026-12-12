import 'dart:io';

import 'bank_storage.dart';

class _FileBankStorage implements BankStorage {
  _FileBankStorage(this._path);

  final String _path;

  @override
  Future<String?> read() async {
    final file = File(_path);
    if (!file.existsSync()) return null;
    return file.readAsString();
  }

  @override
  Future<void> write(String content) async {
    final file = File(_path);
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }
}

BankStorage createBankStorage(String path) => _FileBankStorage(path);
