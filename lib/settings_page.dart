import 'package:flutter/material.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'error_classifier.dart';
import 'gemini_model_factory.dart';
import 'resilient_http_client.dart';
import 'settings_repository.dart';

class SettingsPage extends StatefulWidget {
  final http.Client? httpClient;
  final ManagedHttpClient? managedHttpClient;
  final SettingsRepository settingsRepository;

  const SettingsPage({
    super.key,
    this.httpClient,
    this.managedHttpClient,
    this.settingsRepository = const SettingsRepository(),
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _apiKeyController = TextEditingController();
  final _promptController = TextEditingController();
  late final ScopedHttpClient _http;

  bool _isLoading = true;
  bool _isVerifying = false;
  bool _obscureApiKey = true;

  @override
  void initState() {
    super.initState();
    _http = ScopedHttpClient(
      managedClient: widget.managedHttpClient,
      httpClient: widget.httpClient,
    );
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    setState(() => _isLoading = true);
    final key = await widget.settingsRepository.readApiKey();
    final customPrompt = await widget.settingsRepository.readCustomPrompt();

    if (mounted) {
      setState(() {
        if (key != null) _apiKeyController.text = key;
        if (customPrompt != null) {
          _promptController.text = customPrompt;
        }
        _isLoading = false;
      });
    }
  }

  Future<void> _saveApiKey() async {
    final newKey = _apiKeyController.text.trim();
    if (newKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('API キーを入力してください')),
      );
      return;
    }

    setState(() {
      _isVerifying = true;
    });

    try {
      final model = createGenerativeModel(
        apiKey: newKey,
        httpClient: _http.client,
      );
      await model.generateContent([Content.text('test')]);

      await widget.settingsRepository.writeApiKey(newKey);

      if (mounted) {
        FocusScope.of(context).unfocus();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('API キーを確認し、保存しました'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } on RequestCancelledException {
      // Cancelled on dispose; do not surface an error snackbar.
    } catch (e) {
      final classified = classifyError(
        e,
        secretApiKey: newKey,
        httpStatusCode: _http.lastResponseStatusCode,
      );
      debugPrint(
        'Error verifying API key: '
        '${maskSecrets(e.toString(), secretApiKey: newKey)}',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(classified.format()),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isVerifying = false;
        });
      }
    }
  }

  Future<void> _resetCustomPrompt() async {
    await widget.settingsRepository.deleteCustomPrompt();
    if (!mounted) return;
    setState(() {
      _promptController.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('デフォルトに戻しました'),
      ),
    );
  }

  @override
  void dispose() {
    _http.dispose();
    _apiKeyController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('設定'),
        centerTitle: true,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: colorScheme.surfaceTint,
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // --- API Key Section ---
                      Card(
                        elevation: 2,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.key,
                                    color: Colors.teal.shade600,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'API キー',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.teal.shade700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _apiKeyController,
                                decoration: InputDecoration(
                                  labelText: 'Gemini API キー',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  helperText: 'Gemini API キーを入力してください',
                                  prefixIcon:
                                      const Icon(Icons.vpn_key_outlined),
                                  suffixIcon: IconButton(
                                    constraints: const BoxConstraints(
                                      minWidth: 48,
                                      minHeight: 48,
                                    ),
                                    icon: Icon(
                                      _obscureApiKey
                                          ? Icons.visibility
                                          : Icons.visibility_off,
                                    ),
                                    tooltip: _obscureApiKey
                                        ? 'API キーを表示'
                                        : 'API キーを隠す',
                                    onPressed: () {
                                      setState(() {
                                        _obscureApiKey = !_obscureApiKey;
                                      });
                                    },
                                  ),
                                ),
                                autofillHints: const [AutofillHints.password],
                                obscureText: _obscureApiKey,
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: _isVerifying ? null : _saveApiKey,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.teal.shade600,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  icon: _isVerifying
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(Icons.save),
                                  label: Text(
                                    _isVerifying ? '検証中...' : 'API キーを保存',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // --- Model Info Section ---
                      Card(
                        elevation: 2,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.smart_toy_outlined,
                                    color: Colors.deepPurple.shade600,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '使用モデル',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.deepPurple.shade700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerLow,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.deepPurple.shade200,
                                  ),
                                ),
                                child: Text(
                                  AppConfig.modelName,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.deepPurple.shade700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // --- Custom Prompt Section ---
                      Card(
                        elevation: 2,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.edit_note,
                                    color: Colors.amber.shade800,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'カスタム初期プロンプト',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.amber.shade900,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '標準設定: ${AppConfig.initialPromptDefault}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _promptController,
                                maxLines: 4,
                                maxLength: AppConfig.maxPromptLength,
                                decoration: InputDecoration(
                                  hintText: 'ここにカスタムプロンプトを入力...',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: () async {
                                        final text =
                                            _promptController.text.trim();
                                        if (text.length >
                                            AppConfig.maxPromptLength) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            const SnackBar(
                                              content: Text('プロンプトが長すぎます'),
                                            ),
                                          );
                                          return;
                                        }

                                        await widget.settingsRepository
                                            .writeCustomPrompt(text);
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            const SnackBar(
                                              content: Text('プロンプトを保存しました'),
                                            ),
                                          );
                                        }
                                      },
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.amber.shade800,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                      ),
                                      icon: const Icon(Icons.save, size: 18),
                                      label: const Text('プロンプトを保存'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    onPressed: _resetCustomPrompt,
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 10,
                                        horizontal: 16,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    child: const Text('リセット'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
