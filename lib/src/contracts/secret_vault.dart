/// Cofre de segredos do aparelho.
///
/// No app Flutter, a implementação fica sobre o `flutter_secure_storage`
/// (Keystore no Android, Keychain no iOS/macOS). Nos testes, um fake em memória.
/// O banco nunca conhece a implementação: só este contrato.
abstract interface class SecretVault {
  /// Lê o segredo de [key], ou `null` se ainda não existe.
  Future<String?> read(String key);

  /// Grava (ou substitui) o segredo de [key].
  Future<void> write(String key, String value);

  /// Remove o segredo de [key]. Não falha se ele não existir.
  Future<void> delete(String key);
}
