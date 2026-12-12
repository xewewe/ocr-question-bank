// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

import 'bank_storage.dart';

class _LocalStorageBankStorage implements BankStorage {
  static const _key = 'ocr_question_bank_json';

  @override
  Future<String?> read() async => html.window.localStorage[_key];

  @override
  Future<void> write(String content) async {
    html.window.localStorage[_key] = content;
  }
}

BankStorage createBankStorage(String path) => _LocalStorageBankStorage();
