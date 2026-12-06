import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_alt_generator/settings_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const repository = SettingsRepository();

  test('exposes canonical storage keys', () {
    expect(SettingsRepository.apiKeyStorageKey, 'gemini_api_key');
    expect(
      SettingsRepository.customPromptStorageKey,
      'custom_initial_prompt',
    );
  });

  test('reads and writes API key using canonical key', () async {
    FlutterSecureStorage.setMockInitialValues({});
    expect(await repository.readApiKey(), isNull);

    await repository.writeApiKey('secret-key-1');
    expect(await repository.readApiKey(), 'secret-key-1');
  });

  test('reads, writes, and deletes custom initial prompt using canonical key',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    expect(await repository.readCustomPrompt(), isNull);

    await repository.writeCustomPrompt('短いAltテキスト');
    expect(await repository.readCustomPrompt(), '短いAltテキスト');

    await repository.deleteCustomPrompt();
    expect(await repository.readCustomPrompt(), isNull);
  });
}
