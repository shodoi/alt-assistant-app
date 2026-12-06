import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists and reads application settings backed by [FlutterSecureStorage].
class SettingsRepository {
  static const String apiKeyStorageKey = 'gemini_api_key';
  static const String customPromptStorageKey = 'custom_initial_prompt';

  final FlutterSecureStorage _storage;

  const SettingsRepository({
    FlutterSecureStorage storage = const FlutterSecureStorage(),
  }) : _storage = storage;

  Future<String?> readApiKey() => _storage.read(key: apiKeyStorageKey);

  Future<void> writeApiKey(String apiKey) =>
      _storage.write(key: apiKeyStorageKey, value: apiKey);

  Future<String?> readCustomPrompt() =>
      _storage.read(key: customPromptStorageKey);

  Future<void> writeCustomPrompt(String prompt) =>
      _storage.write(key: customPromptStorageKey, value: prompt);

  Future<void> deleteCustomPrompt() =>
      _storage.delete(key: customPromptStorageKey);
}
