import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'config.dart';
import 'error_classifier.dart';
import 'gemini_files_client.dart';
import 'gemini_model_factory.dart';
import 'image_normalizer.dart';
import 'models/chat_message.dart';
import 'resilient_http_client.dart';
import 'settings_repository.dart';

class HomePage extends StatefulWidget {
  final http.Client? httpClient;
  final ManagedHttpClient? managedHttpClient;
  final SettingsRepository settingsRepository;

  const HomePage({
    super.key,
    this.httpClient,
    this.managedHttpClient,
    this.settingsRepository = const SettingsRepository(),
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _picker = ImagePicker();
  final _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  late final ScopedHttpClient _http;
  late final GeminiFilesClient _filesClient;

  Uint8List? _imageBytes;
  UploadedGeminiFile? _uploadedFile;
  List<ChatMessage> _messages = [];
  bool _isLoading = false;
  bool _isPickingImage = false;
  bool _hasInitialGeneration = false;
  ChatSession? _chatSession;
  List<Content>? _historyBeforeLastTurn;
  GenerativeModel? _model;
  String _statusMessage = '';
  String? _currentApiKey;
  int _operationId = 0;

  String? _customPrompt;

  bool get _isCustomPromptActive =>
      _customPrompt != null && _customPrompt!.isNotEmpty;

  bool get _canSendMessage =>
      _imageBytes != null &&
      !_isLoading &&
      (_chatSession != null || _hasInitialGeneration);

  @override
  void initState() {
    super.initState();
    _http = ScopedHttpClient(
      managedClient: widget.managedHttpClient,
      httpClient: widget.httpClient,
    );
    _filesClient = GeminiFilesClient(httpClient: _http.client);
    _loadSettingsAndSyncClient();
  }

  void _scheduleFileDelete(UploadedGeminiFile file) {
    final future = _filesClient.deleteFileBestEffort(file);
    _http.trackCleanupTask(future);
    unawaited(future);
  }

  void _discardUploadedFile() {
    final uploaded = _uploadedFile;
    _uploadedFile = null;
    if (uploaded == null) return;
    _scheduleFileDelete(uploaded);
  }

  /// Synchronizes [_currentApiKey] with [apiKey] and discards any cached
  /// [_uploadedFile] and [_chatSession] bound to a different API key.
  ///
  /// Returns `true` if an API key change or uploaded-file key mismatch occurred.
  bool _reconcileApiKey(String apiKey) {
    final keyChanged = _currentApiKey != null && _currentApiKey != apiKey;
    final uploadedFileMismatch =
        _uploadedFile != null && _uploadedFile!.apiKey != apiKey;
    _currentApiKey = apiKey;

    if (!keyChanged && !uploadedFileMismatch) {
      return false;
    }

    _discardUploadedFile();
    _chatSession = null;
    _historyBeforeLastTurn = null;
    return true;
  }

  Future<void> _openSettingsAndSync() async {
    await Navigator.pushNamed(context, '/settings');
    if (!mounted) return;
    await _loadSettingsAndSyncClient(redirectIfMissing: false);
  }

  Future<void> _loadSettingsAndSyncClient({
    bool redirectIfMissing = true,
  }) async {
    final key = await widget.settingsRepository.readApiKey();
    final customPrompt = await widget.settingsRepository.readCustomPrompt();
    if (!mounted) return;

    if (key == null) {
      if (redirectIfMissing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(_openSettingsAndSync());
          }
        });
      } else {
        setState(() {
          _customPrompt = customPrompt;
        });
      }
      return;
    }

    final apiKeyChanged = _reconcileApiKey(key);
    if (apiKeyChanged) {
      _operationId++;
      _http.cancelActiveRequests();
    }

    setState(() {
      _customPrompt = customPrompt;
      if (apiKeyChanged) {
        _isLoading = false;
        _statusMessage = '';
      }
    });
    _initModel(key);
  }

  /// Reads stored credentials for an active request [opId], checks staleness,
  /// and reconciles any API key change. Returns `null` if cancelled, stale, or
  /// missing an API key.
  Future<({String apiKey, String? customPrompt})?> _prepareActiveRequest({
    required int opId,
    bool includeCustomPrompt = false,
    bool redirectIfMissing = false,
  }) async {
    final key = await widget.settingsRepository.readApiKey();
    if (!mounted || _operationId != opId || _imageBytes == null) {
      return null;
    }
    if (key == null) {
      if (redirectIfMissing) {
        _clearLoadingIfCurrent(opId);
        await _openSettingsAndSync();
      }
      return null;
    }

    final customPrompt = includeCustomPrompt
        ? await widget.settingsRepository.readCustomPrompt()
        : null;
    if (!mounted || _operationId != opId || _imageBytes == null) {
      return null;
    }

    _reconcileApiKey(key);
    return (apiKey: key, customPrompt: customPrompt);
  }

  void _initModel(String apiKey) {
    _model = createGenerativeModel(
      apiKey: apiKey,
      httpClient: _http.client,
    );
  }

  Future<void> _pickImage() async {
    if (_isPickingImage) return;
    _isPickingImage = true;

    final XFile? pickedFile;
    try {
      final ImageSource? source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library),
                title: const Text('ライブラリから選択'),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera),
                title: const Text('カメラで撮影'),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
            ],
          ),
        ),
      );

      if (source == null || !mounted) return;

      try {
        pickedFile = await _picker.pickImage(source: source);
      } catch (e) {
        if (!mounted) return;
        debugPrint('Error picking image: $e');
        _showSnackBar(_pickerErrorMessage(e));
        return;
      }
    } finally {
      _isPickingImage = false;
    }

    if (pickedFile == null || !mounted) return;

    final opId = ++_operationId;
    _http.cancelActiveRequests();
    setState(() {
      _isLoading = true;
      _statusMessage = '画像を準備中...';
    });

    try {
      final webpBytes = await ImageNormalizer.normalizeToWebp(pickedFile.path);
      if (!mounted || _operationId != opId) return;
      _discardUploadedFile();
      setState(() {
        _imageBytes = webpBytes;
        _messages = [];
        _chatSession = null;
        _historyBeforeLastTurn = null;
        _hasInitialGeneration = false;
        _isLoading = false;
        _statusMessage = '';
      });
    } catch (e) {
      if (!mounted || _operationId != opId) return;
      debugPrint('Error normalizing image: $e');
      if (_hasUnansweredInitialGeneration()) {
        setState(() {
          _messages = [];
          _chatSession = null;
          _hasInitialGeneration = false;
        });
      }
      _showSnackBar('画像の読み込みに失敗しました。別の画像をお試しください。');
    } finally {
      _clearLoadingIfCurrent(opId);
    }
  }

  bool _hasUnansweredInitialGeneration() =>
      _messages.length == 1 &&
      _messages.single.role == ChatRole.user &&
      _messages.single.isInitialGeneration;

  String _pickerErrorMessage(Object error) {
    if (error is PlatformException) {
      switch (error.code) {
        case 'already_active':
          return '画像選択がすでに進行中です。完了してから再度お試しください。';
        case 'camera_access_denied':
          return 'カメラへのアクセス権限がありません。設定から権限を許可してください。';
        case 'photo_access_denied':
          return '写真ライブラリへのアクセス権限がありません。設定から権限を許可してください。';
      }
    }
    return '画像の選択に失敗しました。もう一度お試しください。';
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Uploads [_imageBytes] to the Gemini Files API if not already cached for
  /// [apiKey]. Returns `null` if cancelled or stale, and rethrows errors so
  /// callers never fall back to inline Base64 data.
  Future<UploadedGeminiFile?> _ensureImageUploaded({
    required int opId,
    required String apiKey,
  }) async {
    final existing = _uploadedFile;
    if (existing != null && existing.apiKey == apiKey) {
      return existing;
    }
    if (existing != null) {
      _discardUploadedFile();
    }

    final bytes = _imageBytes;
    if (bytes == null) return null;

    final uploaded = await _filesClient.uploadImage(
      bytes: bytes,
      mimeType: 'image/webp',
      apiKey: apiKey,
    );

    if (!mounted || _operationId != opId) {
      _scheduleFileDelete(uploaded);
      return null;
    }

    _uploadedFile = uploaded;
    return uploaded;
  }

  void _clearLoadingIfCurrent(int opId) {
    if (!mounted || _operationId != opId) return;
    if (_isLoading || _statusMessage.isNotEmpty) {
      setState(() {
        _isLoading = false;
        _statusMessage = '';
      });
    }
  }

  void _handleChatError({
    required int opId,
    required Object error,
    required String apiKey,
    required String errorLogPrefix,
  }) {
    if (!mounted || _operationId != opId) return;
    final classified = classifyError(
      error,
      secretApiKey: apiKey,
      httpStatusCode: _http.lastResponseStatusCode,
    );
    debugPrint(
      '$errorLogPrefix: ${maskSecrets(error.toString(), secretApiKey: apiKey)}',
    );
    setState(() {
      _messages.add(ChatMessage(role: ChatRole.model, text: classified.format()));
      _isLoading = false;
      _statusMessage = '';
    });
  }

  /// Ensures the current image is uploaded for [apiKey], reporting any
  /// non-cancel error to the chat log and updating [_statusMessage] once
  /// ready. Returns `null` if cancelled, stale, or failed.
  Future<UploadedGeminiFile?> _prepareUploadedFile({
    required int opId,
    required String apiKey,
    required bool needsUpload,
    required String nextStatusMessage,
    required String errorLogPrefix,
  }) async {
    UploadedGeminiFile? uploaded;
    try {
      uploaded = await _ensureImageUploaded(opId: opId, apiKey: apiKey);
    } on RequestCancelledException {
      _clearLoadingIfCurrent(opId);
      return null;
    } catch (e) {
      _handleChatError(
        opId: opId,
        error: e,
        apiKey: apiKey,
        errorLogPrefix: errorLogPrefix,
      );
      return null;
    }

    if (uploaded == null || !mounted || _operationId != opId) {
      _clearLoadingIfCurrent(opId);
      return null;
    }

    if (needsUpload) {
      setState(() {
        _statusMessage = nextStatusMessage;
      });
    }
    return uploaded;
  }

  /// Sends [content] via [session] with abort-aware timeout, classified
  /// error handling, and state updates, committing [_chatSession] only on
  /// success.
  Future<void> _sendChatRequest({
    required int opId,
    required String apiKey,
    required ChatSession session,
    required Content content,
    required String errorLogPrefix,
    VoidCallback? onSuccess,
  }) async {
    try {
      final response = await session.sendMessage(content);

      if (mounted && _operationId == opId) {
        final cleanedText = _cleanAiText(response.text ?? '応答がありません');
        setState(() {
          _chatSession = session;
          _messages.add(ChatMessage(role: ChatRole.model, text: cleanedText));
          _isLoading = false;
          _statusMessage = '';
        });
        onSuccess?.call();
      }
    } on RequestCancelledException {
      _clearLoadingIfCurrent(opId);
    } catch (e) {
      _handleChatError(
        opId: opId,
        error: e,
        apiKey: apiKey,
        errorLogPrefix: errorLogPrefix,
      );
    }
  }

  Future<void> _generateAltText() async {
    if (_isLoading || _imageBytes == null) return;

    final opId = ++_operationId;
    setState(() {
      _isLoading = true;
      _statusMessage = '';
    });

    try {
      final prepared = await _prepareActiveRequest(
        opId: opId,
        includeCustomPrompt: true,
        redirectIfMissing: true,
      );
      if (prepared == null) return;
      final key = prepared.apiKey;
      final customPrompt = prepared.customPrompt;

      final isCustom = customPrompt != null && customPrompt.isNotEmpty;
      final prompt = isCustom ? customPrompt : AppConfig.initialPromptDefault;
      final userMessage =
          isCustom ? 'カスタム指示を実行中...' : '画像の代替テキストを生成中...';
      final needsUpload = _uploadedFile == null;

      setState(() {
        _customPrompt = customPrompt;
        _statusMessage = needsUpload ? '画像をアップロード中...' : '代替テキストを生成中...';
        _messages.add(
          ChatMessage(
            role: ChatRole.user,
            text: userMessage,
            isInitialGeneration: true,
          ),
        );
      });

      final uploaded = await _prepareUploadedFile(
        opId: opId,
        apiKey: key,
        needsUpload: needsUpload,
        nextStatusMessage: '代替テキストを生成中...',
        errorLogPrefix: 'Error uploading image',
      );
      if (uploaded == null) return;

      _initModel(key);
      final session = _model!.startChat();
      _historyBeforeLastTurn = null;
      _hasInitialGeneration = true;

      await _sendChatRequest(
        opId: opId,
        apiKey: key,
        session: session,
        content: Content.multi([
          TextPart(prompt),
          FilePart(uploaded.uri),
        ]),
        errorLogPrefix: 'Error generating alt text',
      );
    } finally {
      _clearLoadingIfCurrent(opId);
    }
  }

  Future<void> _sendMessage({String? overrideText}) async {
    final userMessage = overrideText ?? _textController.text;
    if (userMessage.isEmpty || !_canSendMessage) return;

    final opId = ++_operationId;
    setState(() {
      _isLoading = true;
      _statusMessage = '';
    });

    try {
      final prepared = await _prepareActiveRequest(opId: opId);
      if (prepared == null) return;
      final key = prepared.apiKey;

      final needsUpload = _chatSession == null && _uploadedFile == null;

      setState(() {
        _messages.add(ChatMessage(role: ChatRole.user, text: userMessage));
        _statusMessage = needsUpload ? '画像をアップロード中...' : '回答を生成中...';
        if (overrideText == null) {
          _textController.clear();
        }
      });

      _scrollToBottom();

      final ChatSession session;
      final Content contentToSend;
      if (_chatSession == null) {
        final uploaded = await _prepareUploadedFile(
          opId: opId,
          apiKey: key,
          needsUpload: needsUpload,
          nextStatusMessage: '回答を生成中...',
          errorLogPrefix: 'Error uploading image for chat',
        );
        if (uploaded == null) return;

        _initModel(key);
        session = _model!.startChat();
        _historyBeforeLastTurn = null;
        contentToSend = Content.multi([
          TextPart(userMessage),
          FilePart(uploaded.uri),
        ]);
      } else {
        session = _chatSession!;
        _historyBeforeLastTurn = session.history.toList();
        contentToSend = Content.text(userMessage);
      }

      await _sendChatRequest(
        opId: opId,
        apiKey: key,
        session: session,
        content: contentToSend,
        errorLogPrefix: 'Error during send',
        onSuccess: _scrollToBottom,
      );
    } finally {
      _clearLoadingIfCurrent(opId);
    }
  }

  void _regenerateLatestResponse() {
    if (_isLoading || _messages.isEmpty) return;

    int lastUserIndex = -1;
    for (int i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].role == ChatRole.user) {
        lastUserIndex = i;
        break;
      }
    }

    if (lastUserIndex == -1) return;

    final lastUserMsg = _messages[lastUserIndex];

    setState(() {
      _messages.removeRange(lastUserIndex, _messages.length);
    });

    if (lastUserMsg.isInitialGeneration) {
      _generateAltText();
    } else {
      if (_model != null &&
          _historyBeforeLastTurn != null &&
          _historyBeforeLastTurn!.isNotEmpty) {
        // Pass a defensive copy because startChat mutates the list it receives.
        _chatSession = _model!.startChat(
          history: List<Content>.from(_historyBeforeLastTurn!),
        );
      } else {
        _chatSession = null;
      }
      _sendMessage(overrideText: lastUserMsg.text);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _cleanAiText(String text) {
    return text.replaceAll('**', '');
  }

  void _resetState() {
    _operationId++;
    _http.cancelActiveRequests();
    _discardUploadedFile();
    setState(() {
      _imageBytes = null;
      _messages = [];
      _chatSession = null;
      _historyBeforeLastTurn = null;
      _hasInitialGeneration = false;
      _textController.clear();
      _isLoading = false;
      _statusMessage = '';
    });
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    _showSnackBar('クリップボードにコピーしました');
  }

  @override
  void dispose() {
    _operationId++;
    _discardUploadedFile();
    _http.dispose();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lastUserIndex = _messages.lastIndexWhere(
      (m) => m.role == ChatRole.user,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Alt 生成くん'),
        actions: [
          if (_imageBytes != null || _messages.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _resetState,
              tooltip: 'リセット',
            ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: _openSettingsAndSync,
            tooltip: '設定',
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_imageBytes != null) ...[
              _ImagePreview(
                imageBytes: _imageBytes!,
                onTap: () => _openFullScreenPreview(context, _imageBytes!),
              ),
              if (_messages.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: ElevatedButton.icon(
                    onPressed: _isLoading ? null : _generateAltText,
                    icon: const Icon(Icons.auto_awesome),
                    label: Text(_isCustomPromptActive ? '指示を実行' : '代替テキストを生成'),
                  ),
                ),
            ] else
              _EmptyImagePicker(onTap: _pickImage),
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final msg = _messages[index];
                  return _ChatMessageBubble(
                    message: msg,
                    showRegenerate: index == lastUserIndex && !_isLoading,
                    onRegenerate: _regenerateLatestResponse,
                    onCopy: () => _copyToClipboard(msg.text),
                  );
                },
              ),
            ),
            if (_isLoading)
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Column(
                  children: [
                    Text(
                      _statusMessage,
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 4),
                    const LinearProgressIndicator(),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.add_photo_alternate),
                    onPressed: _pickImage,
                    tooltip: '画像を選択',
                  ),
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      maxLength: AppConfig.maxPromptLength,
                      decoration: const InputDecoration(
                        hintText: '追加の指示を入力...',
                        border: OutlineInputBorder(),
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        counterText: '',
                      ),
                      onSubmitted:
                          _canSendMessage ? (_) => _sendMessage() : null,
                      enabled: _canSendMessage,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: _canSendMessage ? () => _sendMessage() : null,
                    tooltip: '送信',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openFullScreenPreview(BuildContext context, Uint8List imageBytes) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (pageContext) => Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    onTap: () => Navigator.pop(pageContext),
                    behavior: HitTestBehavior.opaque,
                    child: InteractiveViewer(
                      child: Center(
                        child: Hero(
                          tag: 'selectedImage',
                          child: Image.memory(
                            imageBytes,
                            fit: BoxFit.contain,
                            semanticLabel: '選択された画像の拡大プレビュー',
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton(
                    onPressed: () => Navigator.pop(pageContext),
                    tooltip: '閉じる',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.close),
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

class _ImagePreview extends StatelessWidget {
  final Uint8List imageBytes;
  final VoidCallback onTap;

  const _ImagePreview({
    required this.imageBytes,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Stack(
        children: [
          Container(
            height: 200,
            width: double.infinity,
            color: Colors.grey[200],
            child: Hero(
              tag: 'selectedImage',
              child: Image.memory(
                imageBytes,
                fit: BoxFit.contain,
                semanticLabel: '選択された画像',
              ),
            ),
          ),
          Positioned(
            right: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.zoom_in,
                color: Colors.white,
                size: 24,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyImagePicker extends StatelessWidget {
  final VoidCallback onTap;

  const _EmptyImagePicker({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 200,
        width: double.infinity,
        color: Colors.grey[200],
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_a_photo, size: 50, color: Colors.grey),
            SizedBox(height: 8),
            Text(
              'タップして画像を選択',
              style: TextStyle(
                color: Colors.grey,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatMessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool showRegenerate;
  final VoidCallback onRegenerate;
  final VoidCallback onCopy;

  const _ChatMessageBubble({
    required this.message,
    required this.showRegenerate,
    required this.onRegenerate,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == ChatRole.user;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        padding: isUser
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
            : const EdgeInsets.fromLTRB(12, 12, 12, 4),
        decoration: BoxDecoration(
          color: isUser ? Colors.blue[100] : Colors.green[100],
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isUser)
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(child: SelectableText(message.text)),
                  if (showRegenerate)
                    IconButton(
                      onPressed: onRegenerate,
                      tooltip: '回答を再生成',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: const Icon(
                        Icons.refresh,
                        size: 20,
                        color: Colors.blue,
                      ),
                    ),
                ],
              )
            else
              SelectableText(message.text),
            if (!isUser)
              TextButton.icon(
                onPressed: onCopy,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  foregroundColor: Colors.black87,
                  textStyle: const TextStyle(fontSize: 12),
                ),
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('コピー'),
              ),
          ],
        ),
      ),
    );
  }
}
