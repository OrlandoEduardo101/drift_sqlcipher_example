import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart';

/// O SQLite carregado não é o SQLCipher: o banco seria gravado em texto puro.
class CipherUnavailableException implements Exception {
  const CipherUnavailableException();

  @override
  String toString() =>
      'CipherUnavailableException: o SQLite carregado não tem SQLCipher. '
      'Confira `hooks.user_defines.sqlite3.source: sqlcipher` no pubspec.';
}

/// Aplica a chave na conexão e confere se ela abre o arquivo.
///
/// Três regras que evitam o "criptografado só no nome":
/// 1. **Falha fechada:** se `PRAGMA cipher_version` vier vazio, o SQLite não é o
///    SQLCipher e o `PRAGMA key` seria ignorado em silêncio. Melhor não abrir.
/// 2. **A chave vai na mesma conexão que o app usa** (o `setup` do Drift roda
///    em cada conexão aberta). Aplicar a chave numa conexão separada e fechar
///    não criptografa nada.
/// 3. **A chave é conferida na hora:** ler o `sqlite_master` falha com
///    `SQLITE_NOTADB` quando a chave está errada.
void applyKey(Database database, String hexKey) {
  if (database.select('PRAGMA cipher_version;').isEmpty) {
    throw const CipherUnavailableException();
  }
  // Chave bruta de 32 bytes em hex: o SQLCipher pula a derivação PBKDF2,
  // que só faz sentido quando a chave é uma senha digitada.
  database.execute('PRAGMA key = "x\'$hexKey\'";');
  database.select('SELECT count(*) FROM sqlite_master;');
}

/// `true` se [hexKey] abre o banco em [file] (ou se o arquivo ainda não existe).
bool keyOpens(File file, String hexKey) {
  if (!file.existsSync()) return true;
  final database = sqlite3.open(file.path);
  try {
    applyKey(database, hexKey);
    return true;
  } on SqliteException catch (e) {
    if (e.resultCode == SqlError.SQLITE_NOTADB) return false;
    rethrow;
  } finally {
    database.close();
  }
}

/// Conexão do Drift com a chave aplicada no `setup`.
QueryExecutor openEncryptedExecutor(File file, String hexKey) =>
    NativeDatabase(file, setup: (database) => applyKey(database, hexKey));
