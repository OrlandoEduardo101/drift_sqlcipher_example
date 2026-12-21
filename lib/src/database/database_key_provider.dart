import 'dart:math';

import '../contracts/secret_vault.dart';

/// Gera e guarda a chave de cada banco criptografado.
///
/// A chave é **aleatória** (32 bytes de `Random.secure`) e vive só no
/// [SecretVault]. Derivar a chave de algo que está no próprio app (nome do
/// banco, id do aparelho, data) não protege nada: quem tem o APK tem a chave.
///
/// A troca de chave usa duas posições no cofre (`current` e `pending`) para
/// que um crash no meio da rotação nunca deixe o banco com uma chave perdida.
class DatabaseKeyProvider {
  DatabaseKeyProvider(this._vault, {Random? random})
    : _random = random ?? Random.secure();

  static const int _keyLengthBytes = 32;

  final SecretVault _vault;
  final Random _random;

  /// Chave atual de [databaseName]; cria e guarda uma nova no primeiro uso.
  Future<String> currentKey(String databaseName) async {
    final stored = await _vault.read(_currentSlot(databaseName));
    if (stored != null) return stored;

    final created = _generateHexKey();
    await _vault.write(_currentSlot(databaseName), created);
    return created;
  }

  /// Chave de uma rotação que começou e não terminou, se houver.
  Future<String?> pendingKey(String databaseName) =>
      _vault.read(_pendingSlot(databaseName));

  /// Passo 1 da rotação: gera a nova chave e a guarda **antes** do `rekey`.
  Future<String> beginRotation(String databaseName) async {
    final next = _generateHexKey();
    await _vault.write(_pendingSlot(databaseName), next);
    return next;
  }

  /// Passo 3 da rotação: depois do `rekey`, a pendente vira a atual.
  Future<void> commitRotation(String databaseName) async {
    final pending = await pendingKey(databaseName);
    if (pending == null) return;
    await _vault.write(_currentSlot(databaseName), pending);
    await _vault.delete(_pendingSlot(databaseName));
  }

  String _generateHexKey() => List.generate(
    _keyLengthBytes,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  String _currentSlot(String databaseName) => 'db_key.$databaseName.current';
  String _pendingSlot(String databaseName) => 'db_key.$databaseName.pending';
}
