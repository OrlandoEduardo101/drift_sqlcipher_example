import 'dart:convert';
import 'dart:io';

import 'package:drift_sqlcipher_example/drift_sqlcipher_example.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

class InMemorySecretVault implements SecretVault {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

void main() {
  const databaseName = 'clientes';
  late Directory directory;
  late InMemorySecretVault vault;
  late DatabaseKeyProvider keyProvider;

  File databaseFile() => File('${directory.path}/$databaseName.db');

  Future<AppDatabase> openDatabase({DatabaseKeyProvider? provider}) =>
      AppDatabase.open(
        directory: directory,
        databaseName: databaseName,
        keyProvider: provider ?? keyProvider,
      );

  Future<void> insertCustomer(AppDatabase database) => database
      .into(database.customers)
      .insert(
        CustomersCompanion.insert(
          name: 'Maria Souza',
          document: '123.456.789-00',
        ),
      );

  setUp(() {
    directory = Directory.systemTemp.createTempSync('sqlcipher_test_');
    vault = InMemorySecretVault();
    keyProvider = DatabaseKeyProvider(vault);
  });

  tearDown(() => directory.deleteSync(recursive: true));

  test('o SQLite carregado é o SQLCipher', () {
    final database = sqlite3.openInMemory();
    addTearDown(database.close);
    expect(database.select('PRAGMA cipher_version;'), isNotEmpty);
  });

  test('a chave é aleatória, tem 32 bytes e é reaproveitada', () async {
    final first = await keyProvider.currentKey(databaseName);
    final second = await keyProvider.currentKey(databaseName);
    final otherDatabase = await keyProvider.currentKey('outro');

    expect(first, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(second, first);
    expect(otherDatabase, isNot(first));
  });

  test('grava e lê de volta depois de reabrir', () async {
    final database = await openDatabase();
    await insertCustomer(database);
    await database.close();

    final reopened = await openDatabase();
    addTearDown(reopened.close);
    final customers = await reopened.select(reopened.customers).get();

    expect(customers.single.name, 'Maria Souza');
  });

  test('o arquivo no disco não é legível', () async {
    final database = await openDatabase();
    await insertCustomer(database);
    await database.close();

    final bytes = databaseFile().readAsBytesSync();
    final header = latin1.decode(bytes.sublist(0, 15));
    final content = latin1.decode(bytes);

    expect(header, isNot('SQLite format 3'));
    expect(content, isNot(contains('Maria Souza')));
    expect(content, isNot(contains('123.456.789-00')));
  });

  test('sem a chave do cofre o banco não abre', () async {
    final database = await openDatabase();
    await insertCustomer(database);
    await database.close();

    final emptyVault = DatabaseKeyProvider(InMemorySecretVault());
    expect(() => openDatabase(provider: emptyVault), throwsStateError);
    expect(keyOpens(databaseFile(), 'ab' * 32), isFalse);
  });

  test('a rotação troca a chave sem perder dados', () async {
    final database = await openDatabase();
    await insertCustomer(database);
    final oldKey = await keyProvider.currentKey(databaseName);

    await database.rotateKey();
    await database.close();

    final newKey = await keyProvider.currentKey(databaseName);
    expect(newKey, isNot(oldKey));
    expect(keyOpens(databaseFile(), oldKey), isFalse);
    expect(await keyProvider.pendingKey(databaseName), isNull);

    final reopened = await openDatabase();
    addTearDown(reopened.close);
    expect(await reopened.select(reopened.customers).get(), hasLength(1));
  });

  test('rotação interrompida depois do rekey é concluída ao abrir', () async {
    final database = await openDatabase();
    await insertCustomer(database);

    // Simula um crash entre o rekey e o commit da rotação.
    final next = await keyProvider.beginRotation(databaseName);
    await database.customStatement('PRAGMA rekey = "x\'$next\'";');
    await database.close();

    final reopened = await openDatabase();
    addTearDown(reopened.close);

    expect(await reopened.select(reopened.customers).get(), hasLength(1));
    expect(await keyProvider.currentKey(databaseName), next);
    expect(await keyProvider.pendingKey(databaseName), isNull);
  });
}
