# drift_sqlcipher_example

Banco [Drift](https://drift.simonbinder.eu/) criptografado com SQLCipher, do jeito que eu faria num app Flutter que guarda dado pessoal no aparelho.

Num projeto anterior eu implementei criptografia com SQLCipher sobre o Drift. Revendo o código depois, percebi três armadilhas que deixam um banco "criptografado só no nome", sem nenhum erro aparecer. Este exemplo existe para mostrar como evitá-las, com testes que provam.

## As armadilhas

1. **A biblioteca do SQLCipher sai do projeto (conflito de build, troca de dependência) e nada quebra.** O `PRAGMA key` no SQLite comum é ignorado em silêncio, e o banco passa a ser gravado em texto puro.
2. **A chave é aplicada numa conexão separada**, que é fechada logo depois, e o app abre outra conexão sem chave.
3. **A chave é derivada de algo que está no app** (nome do banco, data, id do aparelho). Quem tem o APK tem a chave.

## O que este exemplo faz

| Regra | Onde |
|---|---|
| SQLCipher via `hooks.user_defines` do `sqlite3` 3.x (binários prontos, sem `sqlcipher_flutter_libs`) | [`pubspec.yaml`](pubspec.yaml) |
| **Falha fechada:** sem SQLCipher, o banco não abre (`CipherUnavailableException`) | [`encrypted_connection.dart`](lib/src/database/encrypted_connection.dart) |
| Chave aplicada no `setup` do Drift, que roda em **cada** conexão | [`encrypted_connection.dart`](lib/src/database/encrypted_connection.dart) |
| Chave aleatória de 32 bytes (`Random.secure`), guardada só no cofre do aparelho | [`database_key_provider.dart`](lib/src/database/database_key_provider.dart) |
| Rotação de chave segura contra crash (`pending` → `rekey` → `commit`) | [`app_database.dart`](lib/src/database/app_database.dart) |

O cofre é um contrato (`SecretVault`). No app, a implementação fica sobre o `flutter_secure_storage` (Keystore/Keychain); nos testes, um fake em memória.

## Testes

```bash
dart pub get
dart run build_runner build
dart test
```

Os 7 testes cobrem: o SQLite carregado é o SQLCipher; a chave é aleatória e reaproveitada; os dados voltam depois de reabrir; **o arquivo no disco não contém o texto gravado**; sem a chave do cofre o banco não abre; a rotação preserva os dados e invalida a chave antiga; uma rotação interrompida depois do `rekey` é concluída na próxima abertura.

Para ver a falha fechada, troque `source: sqlcipher` por `source: sqlite3` no `pubspec.yaml` e rode `dart test`: os testes que abrem o banco falham com `CipherUnavailableException`, em vez de gravar em texto puro.

## No app Flutter

O mesmo `hooks.user_defines` vai no `pubspec.yaml` do app. O cofre:

```dart
class SecureStorageVault implements SecretVault {
  const SecureStorageVault(this._storage);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}
```

E o registro no módulo de injeção (aqui com `auto_injector`):

```dart
injector
  ..addInstance<SecretVault>(const SecureStorageVault(FlutterSecureStorage()))
  ..addSingleton<DatabaseKeyProvider>(DatabaseKeyProvider.new);
```

Na Web, o `sqlite3` tem um build com criptografia (`sqlite3mc.wasm`), mas a chave ficaria no navegador; para dado sensível na Web, prefiro não guardar no aparelho.
