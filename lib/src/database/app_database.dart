import 'dart:developer';
import 'dart:io';

import 'package:drift/drift.dart';

import 'database_key_provider.dart';
import 'encrypted_connection.dart';

part 'app_database.g.dart';

/// Clientes cadastrados no aparelho: dado pessoal, por isso o banco é cifrado.
class Customers extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get document => text()();
}

@DriftDatabase(tables: [Customers])
class AppDatabase extends _$AppDatabase {
  AppDatabase._(super.executor, this._databaseName, this._keyProvider);

  final String _databaseName;
  final DatabaseKeyProvider _keyProvider;

  @override
  int get schemaVersion => 1;

  /// Abre o banco [databaseName] em [directory] com a chave do cofre.
  ///
  /// Se a chave atual não abre o arquivo e existe uma chave pendente, um
  /// `rekey` foi interrompido depois de trocar a chave: a pendente é a certa,
  /// e a rotação é concluída aqui.
  static Future<AppDatabase> open({
    required Directory directory,
    required String databaseName,
    required DatabaseKeyProvider keyProvider,
  }) async {
    final file = File('${directory.path}/$databaseName.db');
    var key = await keyProvider.currentKey(databaseName);

    if (!keyOpens(file, key)) {
      final pending = await keyProvider.pendingKey(databaseName);
      if (pending == null || !keyOpens(file, pending)) {
        throw StateError('Nenhuma chave do cofre abre $databaseName');
      }
      log('[AppDatabase] rotação interrompida em $databaseName; concluindo');
      await keyProvider.commitRotation(databaseName);
      key = pending;
    }

    return AppDatabase._(
      openEncryptedExecutor(file, key),
      databaseName,
      keyProvider,
    );
  }

  /// Troca a chave do banco sem perder dados.
  ///
  /// Ordem: guarda a nova chave como pendente → `PRAGMA rekey` → promove a
  /// pendente. Um crash em qualquer ponto deixa no cofre uma chave que abre o
  /// arquivo (ver [open]).
  Future<void> rotateKey() async {
    final next = await _keyProvider.beginRotation(_databaseName);
    await customStatement('PRAGMA rekey = "x\'$next\'";');
    await _keyProvider.commitRotation(_databaseName);
  }
}
