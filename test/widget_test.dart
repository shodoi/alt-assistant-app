import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

import 'package:my_alt_generator/config.dart';
import 'package:my_alt_generator/main.dart';

import 'test_helpers.dart';

const List<int> _transparent1x1Png = <int>[
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
  0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0,
  0, 0, 10, 73, 68, 65, 84, 120, 156, 99, 0, 1, 0, 0, 5, 0, 1,
  13, 10, 45, 180, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
];

// Minimal valid 1x1 JPEG bytes (SOI + APP0 + ... + EOI).
const List<int> _minimalJpeg = <int>[
  0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01,
  0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xFF, 0xDB, 0x00, 0x43,
  0x00, 0x08, 0x06, 0x06, 0x07, 0x06, 0x05, 0x08, 0x07, 0x07, 0x07, 0x09,
  0x09, 0x08, 0x0A, 0x0C, 0x14, 0x0D, 0x0C, 0x0B, 0x0B, 0x0C, 0x19, 0x12,
  0x13, 0x0F, 0x14, 0x1D, 0x1A, 0x1F, 0x1E, 0x1D, 0x1A, 0x1C, 0x1C, 0x20,
  0x24, 0x2E, 0x27, 0x20, 0x22, 0x2C, 0x23, 0x1C, 0x1C, 0x28, 0x37, 0x29,
  0x2C, 0x30, 0x31, 0x34, 0x34, 0x34, 0x1F, 0x27, 0x39, 0x3D, 0x38, 0x32,
  0x3C, 0x2E, 0x33, 0x34, 0x32, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x01,
  0x00, 0x01, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xC4, 0x00, 0x1F, 0x00, 0x00,
  0x01, 0x05, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
  0x09, 0x0A, 0x0B, 0xFF, 0xC4, 0x00, 0xB5, 0x10, 0x00, 0x02, 0x01, 0x03,
  0x03, 0x02, 0x04, 0x03, 0x05, 0x05, 0x04, 0x04, 0x00, 0x00, 0x01, 0x7D,
  0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06,
  0x13, 0x51, 0x61, 0x07, 0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xA1, 0x08,
  0x23, 0x42, 0xB1, 0xC1, 0x15, 0x52, 0xD1, 0xF0, 0x24, 0x33, 0x62, 0x72,
  0x82, 0x09, 0x0A, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x25, 0x26, 0x27, 0x28,
  0x29, 0x2A, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x43, 0x44, 0x45,
  0x46, 0x47, 0x48, 0x49, 0x4A, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59,
  0x5A, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6A, 0x73, 0x74, 0x75,
  0x76, 0x77, 0x78, 0x79, 0x7A, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89,
  0x8A, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9A, 0xA2, 0xA3,
  0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6,
  0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9,
  0xCA, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA, 0xE1, 0xE2,
  0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xF1, 0xF2, 0xF3, 0xF4,
  0xF5, 0xF6, 0xF7, 0xF8, 0xF9, 0xFA, 0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01,
  0x00, 0x00, 0x3F, 0x00, 0xFB, 0xD5, 0xDB, 0x20, 0xA8, 0xF1, 0x45, 0x00,
  0x14, 0x50, 0x01, 0x45, 0x00, 0xFF, 0xD9,
];

// Minimal valid 1x1 WebP (RIFF...WEBP VP8L) bytes.
const List<int> _minimalWebp = <int>[
  0x52, 0x49, 0x46, 0x46, 0x1E, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
  0x56, 0x50, 0x38, 0x4C, 0x11, 0x00, 0x00, 0x00, 0x2F, 0x00, 0x00, 0x00,
  0x00, 0x07, 0xD0, 0xFF, 0xFE, 0xF7, 0xBF, 0xFF, 0x81, 0x88, 0xE8, 0x7F,
  0x00, 0x00,
];

// Minimal valid 1x1 GIF89a bytes.
const List<int> _minimalGif = <int>[
  0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00, 0x80, 0x00,
  0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0x21, 0xF9, 0x04, 0x01, 0x00,
  0x00, 0x00, 0x00, 0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00,
  0x00, 0x02, 0x01, 0x44, 0x00, 0x3B,
];

// Minimal valid 1x1 BMP bytes (unrecognized source format normalized to image/webp).
const List<int> _minimalUnknownBmp = <int>[
  0x42, 0x4D, 0x3A, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x36, 0x00,
  0x00, 0x00, 0x28, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x00,
  0x00, 0x00, 0x01, 0x00, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00,
];

File _createTempSampleImage({
  List<int> bytes = _transparent1x1Png,
  String filename = 'sample.png',
}) {
  final tempDir = Directory.systemTemp.createTempSync('alt_test_');
  addTearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });
  return File('${tempDir.path}/$filename')..writeAsBytesSync(bytes);
}

List<MethodCall> _mockImagePickerChannel(File imageFile) {
  const imagePickerChannel = MethodChannel('plugins.flutter.io/image_picker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  messenger.setMockMethodCallHandler(imagePickerChannel, (call) async {
    calls.add(call);
    if (call.method == 'pickImage') {
      return imageFile.path;
    }
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(imagePickerChannel, null);
  });

  return calls;
}

List<MethodCall> _mockImageNormalizerChannel({
  Future<Uint8List?> Function(MethodCall call)? handler,
  List<int> outputBytes = _minimalWebp,
}) {
  const normalizerChannel = MethodChannel(
    'com.example.my_alt_generator/image_normalizer',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  messenger.setMockMethodCallHandler(normalizerChannel, (call) async {
    calls.add(call);
    if (handler != null) {
      return handler(call);
    }
    return Uint8List.fromList(outputBytes);
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(normalizerChannel, null);
  });

  return calls;
}

Future<void> _selectImageSourceAndWait(
  WidgetTester tester,
  String optionLabel,
) async {
  await tester.tap(find.text(optionLabel));
  await tester.pumpAndSettle();
  for (int i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _selectTestImage(
  WidgetTester tester, {
  List<int> bytes = _transparent1x1Png,
  String filename = 'sample.png',
  bool useBottomIcon = false,
  bool mockNormalizer = true,
  List<int> normalizedBytes = _minimalWebp,
}) async {
  final imageFile = _createTempSampleImage(bytes: bytes, filename: filename);
  _mockImagePickerChannel(imageFile);
  if (mockNormalizer) {
    _mockImageNormalizerChannel(outputBytes: normalizedBytes);
  }

  if (useBottomIcon) {
    await tester.tap(find.byIcon(Icons.add_photo_alternate));
  } else {
    await tester.tap(find.text('タップして画像を選択'));
  }
  await tester.pumpAndSettle();

  await _selectImageSourceAndWait(tester, 'ライブラリから選択');
}

http.Response _filesUploadSuccessResponse({
  String name = 'files/test-file-1',
  String mimeType = 'image/webp',
}) {
  return http.Response(
    jsonEncode({
      'file': {
        'name': name,
        'uri': 'https://generativelanguage.googleapis.com/v1beta/$name',
        'mimeType': mimeType,
      },
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}

http.Response _geminiSuccessResponse(String text) {
  return http.Response(
    jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': text}
            ],
            'role': 'model',
          },
        }
      ],
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}

bool _isUploadRequest(http.BaseRequest request) =>
    request.method == 'POST' && request.url.path == '/upload/v1beta/files';

bool _isGenerateRequest(http.BaseRequest request) =>
    request.method == 'POST' &&
    request.url.path.endsWith('/models/gemini-4-hydrogen:generateContent');

bool _isDeleteRequest(http.BaseRequest request) =>
    request.method == 'DELETE' && request.url.path.startsWith('/v1beta/files/');

void _setMockStorage([
  Map<String, String> values = const {'gemini_api_key': 'test-key'},
]) {
  FlutterSecureStorage.setMockInitialValues(Map<String, String>.from(values));
}

Future<void> _pumpHomeWithSelectedImage(
  WidgetTester tester, {
  required http.Client httpClient,
  Map<String, String> storageValues = const {'gemini_api_key': 'test-key'},
  List<int> imageBytes = _transparent1x1Png,
  String filename = 'sample.png',
}) async {
  _setMockStorage(storageValues);
  await tester.pumpWidget(AltTextGeneratorApp(httpClient: httpClient));
  await tester.pumpAndSettle();
  await _selectTestImage(tester, bytes: imageBytes, filename: filename);
}

class _DelayedDeleteSettingsRepository extends SettingsRepository {
  final Completer<void> deleteCompleter;

  const _DelayedDeleteSettingsRepository(this.deleteCompleter);

  @override
  Future<void> deleteCustomPrompt() => deleteCompleter.future;
}

void main() {
  testWidgets('App title smoke test', (WidgetTester tester) async {
    _setMockStorage();
    await tester.pumpWidget(const AltTextGeneratorApp());

    expect(find.text('Alt 生成くん'), findsOneWidget);
  });

  testWidgets(
      'SettingsPage hides model priority UI and shows gemini-4-hydrogen read-only',
      (WidgetTester tester) async {
    _setMockStorage();

    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pumpAndSettle();

    expect(find.text('モデル優先順位'), findsNothing);
    expect(find.text('ドラッグ＆ドロップで並べ替え'), findsNothing);
    expect(find.text('モデル順を保存'), findsNothing);
    expect(find.text('デフォルトに戻す'), findsNothing);
    expect(find.text('gemini-4-hydrogen'), findsOneWidget);
  });

  testWidgets(
      'SettingsPage validates API key once against gemini-4-hydrogen and ignores legacy model_order',
      (WidgetTester tester) async {
    _setMockStorage(const {'model_order': '["gemini-3.1-pro"]'});

    final requestedUris = <Uri>[];
    final mockClient = MockClient((request) async {
      requestedUris.add(request.url);
      return _geminiSuccessResponse('ok');
    });

    await tester.pumpWidget(AltTextGeneratorApp(httpClient: mockClient));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Gemini API キー'),
      'new-test-key',
    );
    await tester.tap(find.text('API キーを保存'));
    await tester.pumpAndSettle();

    expect(requestedUris, hasLength(1));
    expect(
      requestedUris.single.path,
      endsWith('/models/gemini-4-hydrogen:generateContent'),
    );
    expect(find.text('API キーを確認し、保存しました'), findsOneWidget);
  });

  testWidgets(
      'SettingsPage Save API Key does not implicitly save whitespace-only or unsaved custom prompt',
      (WidgetTester tester) async {
    _setMockStorage(const {});
    final mockClient = MockClient((request) async {
      return _geminiSuccessResponse('ok');
    });
    const repository = SettingsRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          httpClient: mockClient,
          settingsRepository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Gemini API キー'),
      'valid-api-key',
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.hintText == 'ここにカスタムプロンプトを入力...',
      ),
      '   ',
    );
    await tester.ensureVisible(find.text('API キーを保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('API キーを保存'));
    await tester.pumpAndSettle();

    expect(find.text('API キーを確認し、保存しました'), findsOneWidget);
    expect(await repository.readApiKey(), 'valid-api-key');
    expect(await repository.readCustomPrompt(), isNull);
  });

  testWidgets(
      'SettingsPage Save API Key preserves existing custom prompt when prompt field has unsaved edits',
      (WidgetTester tester) async {
    _setMockStorage(const {
      'gemini_api_key': 'old-key',
      'custom_initial_prompt': '保存済みプロンプト',
    });
    final mockClient = MockClient((request) async {
      return _geminiSuccessResponse('ok');
    });
    const repository = SettingsRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          httpClient: mockClient,
          settingsRepository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Gemini API キー'),
      'updated-api-key',
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.hintText == 'ここにカスタムプロンプトを入力...',
      ),
      '未保存の編集プロンプト',
    );
    await tester.ensureVisible(find.text('API キーを保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('API キーを保存'));
    await tester.pumpAndSettle();

    expect(find.text('API キーを確認し、保存しました'), findsOneWidget);
    expect(await repository.readApiKey(), 'updated-api-key');
    expect(await repository.readCustomPrompt(), '保存済みプロンプト');
  });

  testWidgets(
      'SettingsPage custom prompt reset does not call setState if disposed during async delete',
      (WidgetTester tester) async {
    _setMockStorage(const {
      'gemini_api_key': 'test-key',
      'custom_initial_prompt': '保存済みプロンプト',
    });
    final deleteCompleter = Completer<void>();
    final repository = _DelayedDeleteSettingsRepository(deleteCompleter);

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(settingsRepository: repository),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('リセット'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('リセット'));
    await tester.pump();

    // Dispose SettingsPage while deleteCustomPrompt() is still pending.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    deleteCompleter.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'HomePage _generateAltText syncs _customPrompt so user message, button state, and sent prompt always match',
      (WidgetTester tester) async {
    final generateBodies = <String>[];
    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse();
      }
      if (_isDeleteRequest(request)) {
        return http.Response('{}', 200);
      }
      if (_isGenerateRequest(request)) {
        generateBodies.add(request.body);
        return _geminiSuccessResponse('生成されたAlt ${generateBodies.length}');
      }
      return http.Response('{}', 200);
    });

    // 1. Start with no custom prompt -> button shows default label.
    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    expect(find.text('代替テキストを生成'), findsOneWidget);

    // 2. Custom prompt is written to storage before tapping generate.
    _setMockStorage(const {
      'gemini_api_key': 'test-key',
      'custom_initial_prompt': '10文字以内で説明して',
    });
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    expect(generateBodies, hasLength(1));
    expect(generateBodies[0], contains('10文字以内で説明して'));
    expect(find.text('カスタム指示を実行中...'), findsOneWidget);
    expect(find.text('画像の代替テキストを生成中...'), findsNothing);

    // Reset and re-pick image to verify _customPrompt cache synced to custom prompt.
    await tester.tap(find.byTooltip('リセット'));
    await tester.pumpAndSettle();
    await _selectTestImage(tester);
    expect(find.text('指示を実行'), findsOneWidget);
    expect(find.text('代替テキストを生成'), findsNothing);

    // 3. Custom prompt is removed from storage before generating again.
    _setMockStorage(const {'gemini_api_key': 'test-key'});
    await tester.tap(find.text('指示を実行'));
    await tester.pumpAndSettle();

    expect(generateBodies, hasLength(2));
    expect(generateBodies[1], contains(AppConfig.initialPromptDefault));
    expect(generateBodies[1], isNot(contains('10文字以内で説明して')));
    expect(find.text('画像の代替テキストを生成中...'), findsOneWidget);
    expect(find.text('カスタム指示を実行中...'), findsNothing);

    // 4. Resetting and picking a new image reflects the synced null _customPrompt cache.
    await tester.tap(find.byTooltip('リセット'));
    await tester.pumpAndSettle();
    await _selectTestImage(tester);
    expect(find.text('代替テキストを生成'), findsOneWidget);
    expect(find.text('指示を実行'), findsNothing);
  });

  testWidgets(
      'HomePage uploads raw binary via Files API once, shows 2-stage loading, and sends FilePart without inlineData',
      (WidgetTester tester) async {
    final requests = <http.Request>[];
    final uploadCompleter = Completer<http.Response>();
    final generateCompleter = Completer<http.Response>();

    final mockClient = MockClient((request) {
      requests.add(request);
      if (_isUploadRequest(request)) {
        return uploadCompleter.future;
      }
      return generateCompleter.future;
    });

    await _pumpHomeWithSelectedImage(
      tester,
      httpClient: mockClient,
      storageValues: const {
        'gemini_api_key': 'test-key',
        'model_order': '["gemini-3.1-pro"]',
      },
    );

    await tester.tap(find.text('代替テキストを生成'));
    await tester.pump();
    await tester.pump();

    // Stage 1: Uploading via Files API
    expect(find.text('画像をアップロード中...'), findsOneWidget);
    expect(find.textContaining('gemini'), findsNothing);

    uploadCompleter.complete(_filesUploadSuccessResponse());
    await tester.pump();
    await tester.pump();

    // Stage 2: Generating Alt Text
    expect(find.text('代替テキストを生成中...'), findsOneWidget);
    expect(find.textContaining('gemini'), findsNothing);
    expect(find.textContaining('モデルを選択中'), findsNothing);
    expect(find.textContaining('試行中'), findsNothing);

    generateCompleter.complete(_geminiSuccessResponse('青い空の画像'));
    await tester.pumpAndSettle();

    expect(requests, hasLength(2));
    final uploadReq = requests[0];
    expect(_isUploadRequest(uploadReq), isTrue);
    expect(uploadReq.url.queryParameters['uploadType'], 'media');
    expect(uploadReq.headers['x-goog-api-key'], 'test-key');
    expect(uploadReq.headers['content-type'], 'image/webp');
    expect(uploadReq.bodyBytes, _minimalWebp);

    final generateReq = requests[1];
    expect(_isGenerateRequest(generateReq), isTrue);
    expect(generateReq.body, contains('file_uri'));
    expect(
      generateReq.body,
      contains('https://generativelanguage.googleapis.com/v1beta/files/test-file-1'),
    );
    expect(generateReq.body, isNot(contains('inlineData')));
    expect(find.text('青い空の画像'), findsOneWidget);
  });

  testWidgets(
      'HomePage normalizes JPEG source image and uploads as image/webp without sending raw JPEG bytes',
      (WidgetTester tester) async {
    http.Request? uploadReq;
    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        uploadReq = request;
        return _filesUploadSuccessResponse(mimeType: 'image/webp');
      }
      return _geminiSuccessResponse('JPEG画像の説明');
    });

    await _pumpHomeWithSelectedImage(
      tester,
      httpClient: mockClient,
      imageBytes: _minimalJpeg,
      filename: 'photo.jpg',
    );
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    expect(uploadReq, isNotNull);
    expect(uploadReq!.headers['content-type'], 'image/webp');
    expect(uploadReq!.bodyBytes, _minimalWebp);
    expect(find.text('JPEG画像の説明'), findsOneWidget);
  });

  testWidgets(
      'HomePage fails immediately without retry on HTTP 500 and reuses cached file_uri on regenerate',
      (WidgetTester tester) async {
    final requests = <http.Request>[];
    var generateAttempts = 0;
    final regenerateCompleter = Completer<http.Response>();

    final mockClient = MockClient((request) async {
      requests.add(request);
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse(name: 'files/cached-1');
      }
      if (_isGenerateRequest(request)) {
        generateAttempts++;
        if (generateAttempts == 1) {
          return http.Response('Server Error', 500);
        }
        return regenerateCompleter.future;
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    // 1 upload + 1 generate (NO retry on HTTP 500)
    expect(requests.where(_isUploadRequest), hasLength(1));
    expect(requests.where(_isGenerateRequest), hasLength(1));
    expect(find.textContaining('（詳細: HTTP 500）'), findsOneWidget);

    // Regenerate reuses cached file_uri without re-uploading
    await tester.tap(find.byTooltip('回答を再生成'));
    await tester.pump();
    await tester.pump();
    expect(find.text('代替テキストを生成中...'), findsOneWidget);
    expect(find.text('画像をアップロード中...'), findsNothing);

    regenerateCompleter.complete(_geminiSuccessResponse('再生成されたAltテキスト'));
    await tester.pumpAndSettle();

    expect(requests.where(_isUploadRequest), hasLength(1));
    expect(requests.where(_isGenerateRequest), hasLength(2));
    expect(find.text('再生成されたAltテキスト'), findsOneWidget);
  });

  testWidgets(
      'HomePage does NOT fall back to inline Base64 when Files API upload fails',
      (WidgetTester tester) async {
    final requests = <http.Request>[];
    final mockClient = MockClient((request) async {
      requests.add(request);
      if (_isUploadRequest(request)) {
        return http.Response('Internal Error', 500);
      }
      return _geminiSuccessResponse('should not be called');
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    expect(requests, hasLength(1));
    expect(_isUploadRequest(requests.single), isTrue);
    expect(requests.where(_isGenerateRequest), isEmpty);
    expect(find.textContaining('（詳細: HTTP 500）'), findsOneWidget);
  });

  testWidgets(
      'HomePage chat follow-up sends zero image re-upload and shows generic loading text',
      (WidgetTester tester) async {
    final requests = <http.Request>[];
    Completer<http.Response>? followUpCompleter;

    final mockClient = MockClient((request) {
      requests.add(request);
      if (_isUploadRequest(request)) {
        return Future.value(_filesUploadSuccessResponse());
      }
      if (_isDeleteRequest(request)) {
        return Future.value(http.Response('{}', 200));
      }
      if (requests.where(_isGenerateRequest).length == 1) {
        return Future.value(_geminiSuccessResponse('青い空の画像'));
      }
      followUpCompleter = Completer<http.Response>();
      return followUpCompleter!.future;
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'もっと短くして');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await tester.pump();

    expect(find.text('回答を生成中...'), findsOneWidget);
    expect(find.textContaining('gemini'), findsNothing);

    followUpCompleter!.complete(_geminiSuccessResponse('青空'));
    await tester.pumpAndSettle();

    expect(requests.where(_isUploadRequest), hasLength(1));
    final generateRequests = requests.where(_isGenerateRequest).toList();
    expect(generateRequests, hasLength(2));
    expect(generateRequests[1].body, isNot(contains('inlineData')));
    expect(generateRequests[1].body, contains('file_uri'));
    expect(find.text('青空'), findsOneWidget);
  });

  testWidgets(
      'HomePage chat follow-up shows classified error immediately without retry on HTTP 500',
      (WidgetTester tester) async {
    final requests = <http.Request>[];
    final mockClient = MockClient((request) async {
      requests.add(request);
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse();
      }
      if (requests.where(_isGenerateRequest).length == 1) {
        return _geminiSuccessResponse('青い空の画像');
      }
      return http.Response('Server Error', 500);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'もっと短くして');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(requests.where(_isUploadRequest), hasLength(1));
    expect(requests.where(_isGenerateRequest), hasLength(2));
    expect(find.textContaining('（詳細: HTTP 500）'), findsOneWidget);
  });

  testWidgets(
      'HomePage sends best-effort non-retried DELETE on reset, new image, and dispose without blocking or showing errors',
      (WidgetTester tester) async {
    final deleteRequests = <http.Request>[];
    var uploadIndex = 0;

    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        uploadIndex++;
        return _filesUploadSuccessResponse(name: 'files/img-$uploadIndex');
      }
      if (_isGenerateRequest(request)) {
        return _geminiSuccessResponse('結果 $uploadIndex');
      }
      if (_isDeleteRequest(request)) {
        deleteRequests.add(request);
        // Simulate offline failure on DELETE: must NOT retry and must NOT display error!
        throw const SocketException('offline during delete');
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    // 1. Reset triggers DELETE once (no retry, no error shown)
    await tester.tap(find.byTooltip('リセット'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    expect(deleteRequests, hasLength(1));
    expect(deleteRequests[0].url.path, '/v1beta/files/img-1');
    expect(deleteRequests[0].headers['x-goog-api-key'], 'test-key');
    expect(find.textContaining('エラー'), findsNothing);

    // 2. Pick image -> generate -> pick another image triggers DELETE for img-2
    await _selectTestImage(tester);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    await _selectTestImage(
      tester,
      bytes: _minimalJpeg,
      filename: 'second.jpg',
      useBottomIcon: true,
    );
    await tester.pump(const Duration(seconds: 3));

    expect(deleteRequests, hasLength(2));
    expect(deleteRequests[1].url.path, '/v1beta/files/img-2');
    expect(find.textContaining('エラー'), findsNothing);

    // 3. Generate img-3 -> dispose screen triggers DELETE for img-3
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));

    expect(deleteRequests, hasLength(3));
    expect(deleteRequests[2].url.path, '/v1beta/files/img-3');
  });

  testWidgets(
      'Changing API key in Settings discards cached file_uri, deletes old file, and re-uploads with new key',
      (WidgetTester tester) async {
    final uploadRequests = <http.Request>[];
    final deleteRequests = <http.Request>[];
    final generateRequests = <http.Request>[];

    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        uploadRequests.add(request);
        return _filesUploadSuccessResponse(
          name: 'files/key-file-${uploadRequests.length}',
        );
      }
      if (_isDeleteRequest(request)) {
        deleteRequests.add(request);
        return http.Response('{}', 200);
      }
      if (_isGenerateRequest(request)) {
        generateRequests.add(request);
        return _geminiSuccessResponse('応答 ${generateRequests.length}');
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(
      tester,
      httpClient: mockClient,
      storageValues: const {'gemini_api_key': 'old-api-key'},
    );
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    expect(uploadRequests, hasLength(1));
    expect(uploadRequests[0].headers['x-goog-api-key'], 'old-api-key');

    // Open Settings and save a new API key
    await tester.tap(find.byTooltip('設定'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Gemini API キー'),
      'new-api-key',
    );
    await tester.tap(find.text('API キーを保存'));
    await tester.pumpAndSettle();

    // Navigate back to HomePage and wait for the Settings SnackBar to dismiss
    await tester.pageBack();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Old uploaded file was deleted using old-api-key
    expect(deleteRequests, hasLength(1));
    expect(deleteRequests[0].url.path, '/v1beta/files/key-file-1');
    expect(deleteRequests[0].headers['x-goog-api-key'], 'old-api-key');

    // Follow-up chat re-uploads image under new-api-key and succeeds
    await tester.enterText(find.byType(TextField), 'もっと詳しく');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(uploadRequests, hasLength(2));
    expect(uploadRequests[1].headers['x-goog-api-key'], 'new-api-key');
    expect(generateRequests.last.headers['x-goog-api-key'], 'new-api-key');
    expect(
      generateRequests.last.body,
      contains('files/key-file-2'),
    );
  });

  testWidgets(
      '30s timeout aborts underlying request via abortTrigger and immediately releases ChatSession mutex for next follow-up',
      (WidgetTester tester) async {
    var generateCallCount = 0;
    late AbortObservingHttpClient transport;
    transport = AbortObservingHttpClient((request, bytes, abortTrigger) {
      if (_isUploadRequest(request)) {
        return Future.value(toStreamedResponse(_filesUploadSuccessResponse()));
      }
      if (_isGenerateRequest(request)) {
        generateCallCount++;
        if (generateCallCount == 1) {
          return Future.value(
            toStreamedResponse(_geminiSuccessResponse('初回Alt')),
          );
        }
        if (generateCallCount == 2) {
          // Hang until aborted at 30s
          final completer = Completer<http.StreamedResponse>();
          abortTrigger?.whenComplete(() {
            if (!completer.isCompleted) {
              completer.completeError(http.RequestAbortedException(request.url));
            }
          });
          return completer.future;
        }
        // Immediate follow-up retry succeeds
        return Future.value(
          toStreamedResponse(_geminiSuccessResponse('タイムアウト後の再試行成功')),
        );
      }
      return Future.value(toStreamedResponse(http.Response('{}', 200)));
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: transport);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    // Trigger hanging follow-up chat
    await tester.enterText(find.byType(TextField), '短くして');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await tester.pump();

    final hangingIndex = transport.requests.length - 1;
    expect(transport.abortCompletedFlags[hangingIndex], isFalse);

    // Advance FakeAsync by 30s -> abortTrigger completes and timeout error shows
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();

    expect(transport.abortCompletedFlags[hangingIndex], isTrue);
    expect(find.textContaining('タイムアウト'), findsOneWidget);
    expect(find.textContaining('（詳細: Timeout 30s）'), findsOneWidget);

    // Immediately send another follow-up -> ChatSession._mutex is NOT deadlocked
    await tester.enterText(find.byType(TextField), 'もう一度短くして');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(find.text('タイムアウト後の再試行成功'), findsOneWidget);
  });

  testWidgets(
      'Reset button aborts in-flight request via abortTrigger without adding an error message',
      (WidgetTester tester) async {
    late AbortObservingHttpClient transport;
    transport = AbortObservingHttpClient((request, bytes, abortTrigger) {
      final completer = Completer<http.StreamedResponse>();
      abortTrigger?.whenComplete(() {
        if (!completer.isCompleted) {
          completer.completeError(http.RequestAbortedException(request.url));
        }
      });
      return completer.future;
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: transport);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pump();
    await tester.pump();

    expect(transport.requests, hasLength(1));
    expect(transport.abortCompletedFlags.single, isFalse);

    await tester.tap(find.byTooltip('リセット'));
    await tester.pumpAndSettle();

    expect(transport.abortCompletedFlags.single, isTrue);
    expect(find.text('タップして画像を選択'), findsOneWidget);
    expect(find.textContaining('エラー'), findsNothing);
    expect(find.textContaining('タイムアウト'), findsNothing);
  });

  testWidgets(
      'SettingsPage API key verification times out and aborts at 30s',
      (WidgetTester tester) async {
    _setMockStorage(const {});
    final transport = AbortObservingHttpClient((request, bytes, abortTrigger) {
      final completer = Completer<http.StreamedResponse>();
      abortTrigger?.whenComplete(() {
        if (!completer.isCompleted) {
          completer.completeError(http.RequestAbortedException(request.url));
        }
      });
      return completer.future;
    });

    await tester.pumpWidget(AltTextGeneratorApp(httpClient: transport));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Gemini API キー'),
      'slow-key',
    );
    await tester.tap(find.text('API キーを保存'));
    await tester.pump();
    expect(find.text('検証中...'), findsOneWidget);

    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();

    expect(transport.abortCompletedFlags.single, isTrue);
    expect(find.text('API キーを保存'), findsOneWidget);
    expect(find.textContaining('（詳細: Timeout 30s）'), findsOneWidget);
  });

  testWidgets(
      'Transient HTTP 503 and SocketException automatically retry up to 2 times and succeed within 30s',
      (WidgetTester tester) async {
    var generateAttempts = 0;
    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse();
      }
      if (_isGenerateRequest(request)) {
        generateAttempts++;
        if (generateAttempts == 1) {
          throw const SocketException('transient drop');
        }
        if (generateAttempts == 2) {
          return http.Response('Service Unavailable', 503);
        }
        return _geminiSuccessResponse('リトライ後に成功したAlt');
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pump();
    // Advance past 0.5s + 1.5s retry delays
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(generateAttempts, 3);
    expect(find.text('リトライ後に成功したAlt'), findsOneWidget);
  });

  testWidgets(
      'SettingsPage classifies auth error without bracket truncation and masks API key secrets',
      (WidgetTester tester) async {
    _setMockStorage(const {});
    const secretKey = 'AIzaSySecretTestKeyDoNotExpose999';
    var attempts = 0;

    final mockClient = MockClient((request) async {
      attempts++;
      return http.Response(
        jsonEncode({
          'error': {
            'code': 400,
            'message': '[GoogleAuth] API key not valid: $secretKey',
            'details': [
              {'reason': 'API_KEY_INVALID'}
            ],
          },
        }),
        400,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(AltTextGeneratorApp(httpClient: mockClient));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Gemini API キー'),
      secretKey,
    );
    await tester.tap(find.text('API キーを保存'));
    await tester.pumpAndSettle();

    // Must NOT retry HTTP 400 / InvalidApiKey
    expect(attempts, 1);
    expect(find.textContaining('APIキーが無効'), findsOneWidget);
    expect(find.textContaining('（詳細: InvalidApiKey）'), findsOneWidget);
    // Secret key must NEVER appear in the snackbar error output
    final snackBarFinder = find.byType(SnackBar);
    expect(snackBarFinder, findsOneWidget);
    expect(
      find.descendant(
        of: snackBarFinder,
        matching: find.textContaining(secretKey),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: snackBarFinder,
        matching: find.textContaining('AIzaSy'),
      ),
      findsNothing,
    );
  });

  testWidgets('HomePage classifies SAFETY response with SAFETY detail label',
      (WidgetTester tester) async {
    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse();
      }
      return http.Response(
        jsonEncode({
          'promptFeedback': {
            'blockReason': 'SAFETY',
            'safetyRatings': <Object>[],
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    expect(find.textContaining('安全性ポリシー'), findsOneWidget);
    expect(find.textContaining('（詳細: SAFETY）'), findsOneWidget);
  });

  testWidgets(
      'HomePage classifies exhausted network error (SocketException) after 2 retries and masks secrets',
      (WidgetTester tester) async {
    const secretKey = 'AIzaSyHomeSecretKey987654321';
    var networkAttempts = 0;
    final networkClient = MockClient((request) async {
      networkAttempts++;
      throw const SocketException('Connection refused for key=$secretKey');
    });

    await _pumpHomeWithSelectedImage(
      tester,
      httpClient: networkClient,
      storageValues: const {'gemini_api_key': secretKey},
    );
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(networkAttempts, 3);
    expect(find.textContaining('通信エラー'), findsOneWidget);
    expect(find.textContaining('（詳細: SocketException）'), findsOneWidget);
    expect(find.textContaining(secretKey), findsNothing);
  });

  testWidgets(
      'HomePage classifies exhausted HTTP 503 after 2 retries and masks secrets',
      (WidgetTester tester) async {
    const secretKey = 'AIzaSyHomeSecretKey987654321';
    var busyAttempts = 0;
    final busyClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse();
      }
      if (_isDeleteRequest(request)) {
        return http.Response('{}', 200);
      }
      busyAttempts++;
      return http.Response('Service Unavailable $secretKey', 503);
    });

    await _pumpHomeWithSelectedImage(
      tester,
      httpClient: busyClient,
      storageValues: const {'gemini_api_key': secretKey},
    );
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(busyAttempts, 3);
    expect(find.textContaining('サーバーが混雑'), findsOneWidget);
    expect(find.textContaining('（詳細: HTTP 503）'), findsOneWidget);
    expect(find.textContaining(secretKey), findsNothing);
  });

  testWidgets(
      'HomePage classifies HTTP 400 as other without retry and masks secrets',
      (WidgetTester tester) async {
    const secretKey = 'AIzaSyHomeSecretKey987654321';
    var badRequestAttempts = 0;
    final badRequestClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse();
      }
      if (_isDeleteRequest(request)) {
        return http.Response('{}', 200);
      }
      badRequestAttempts++;
      return http.Response(
        jsonEncode({
          'error': {
            'code': 400,
            'message': 'Invalid argument for $secretKey',
          },
        }),
        400,
        headers: {'content-type': 'application/json'},
      );
    });

    await _pumpHomeWithSelectedImage(
      tester,
      httpClient: badRequestClient,
      storageValues: const {'gemini_api_key': secretKey},
    );
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    expect(badRequestAttempts, 1);
    expect(find.textContaining('予期しないエラー'), findsOneWidget);
    expect(find.textContaining('（詳細: HTTP 400）'), findsOneWidget);
    expect(find.textContaining(secretKey), findsNothing);
  });

  testWidgets(
      'HomePage picks raw image without picker resize, normalizes natively to 1536px / WebP quality 80, and uploads as image/webp',
      (WidgetTester tester) async {
    _setMockStorage();
    final imageFile = _createTempSampleImage(
      bytes: _minimalJpeg,
      filename: 'camera_raw.jpg',
    );
    final pickerCalls = _mockImagePickerChannel(imageFile);
    final normalizerCalls = _mockImageNormalizerChannel(
      outputBytes: _minimalWebp,
    );
    http.Request? uploadReq;
    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        uploadReq = request;
        return _filesUploadSuccessResponse(mimeType: 'image/webp');
      }
      return _geminiSuccessResponse('WebP正規化後の説明');
    });

    await tester.pumpWidget(AltTextGeneratorApp(httpClient: mockClient));
    await tester.pumpAndSettle();

    await tester.tap(find.text('タップして画像を選択'));
    await tester.pumpAndSettle();

    expect(find.text('ライブラリから選択'), findsOneWidget);
    expect(find.text('カメラで撮影'), findsOneWidget);
    expect(find.text('ファイルから選択'), findsNothing);

    await _selectImageSourceAndWait(tester, 'カメラで撮影');

    expect(pickerCalls, hasLength(1));
    expect(pickerCalls.single.method, 'pickImage');
    final pickerArgs = pickerCalls.single.arguments as Map;
    expect(pickerArgs['source'], ImageSource.camera.index);
    expect(pickerArgs['maxWidth'], isNull);
    expect(pickerArgs['maxHeight'], isNull);
    expect(pickerArgs['imageQuality'], isNull);

    expect(normalizerCalls, hasLength(1));
    expect(normalizerCalls.single.method, 'normalizeToWebp');
    final normalizerArgs = normalizerCalls.single.arguments as Map;
    expect(normalizerArgs['path'], imageFile.path);
    expect(normalizerArgs['maxDimension'], 1536);
    expect(normalizerArgs['quality'], 80);

    expect(find.text('代替テキストを生成'), findsOneWidget);

    final previewImage = tester.widget<Image>(
      find.ancestor(
        of: find.bySemanticsLabel('選択された画像'),
        matching: find.byType(Image),
      ),
    );
    expect((previewImage.image as MemoryImage).bytes, _minimalWebp);

    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    expect(uploadReq, isNotNull);
    expect(uploadReq!.headers['content-type'], 'image/webp');
    expect(uploadReq!.bodyBytes, _minimalWebp);
    expect(find.text('WebP正規化後の説明'), findsOneWidget);
  });

  testWidgets('HomePage has no history button or /history route',
      (WidgetTester tester) async {
    _setMockStorage();

    await tester.pumpWidget(const AltTextGeneratorApp());
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.history), findsNothing);
    expect(find.byTooltip('履歴'), findsNothing);
    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.routes?.containsKey('/history'), isFalse);
  });

  testWidgets(
      'HomePage renders chat messages as SelectableText and copies AI response to clipboard',
      (WidgetTester tester) async {
    String? copiedText;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copiedText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    var generateCount = 0;
    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse();
      }
      generateCount++;
      if (generateCount == 1) {
        return _geminiSuccessResponse('青い空の画像');
      }
      return _geminiSuccessResponse('青空');
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'もっと短くして');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(SelectableText, 'もっと短くして'), findsOneWidget);
    expect(find.widgetWithText(SelectableText, '青空'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(SelectableText, '画像の代替テキストを生成中...'),
      findsOneWidget,
    );
    expect(find.widgetWithText(SelectableText, '青い空の画像'), findsOneWidget);

    await tester.tap(find.text('コピー').first);
    await tester.pumpAndSettle();

    expect(copiedText, '青い空の画像');
    expect(find.text('クリップボードにコピーしました'), findsOneWidget);
  });

  testWidgets(
      'HomePage blocks follow-up chat before initial Alt generation has occurred',
      (WidgetTester tester) async {
    final requests = <http.Request>[];
    final mockClient = MockClient((request) async {
      requests.add(request);
      return _geminiSuccessResponse('should not run');
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);

    final textField = tester.widget<TextField>(find.byType(TextField));
    final sendButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.send),
    );
    expect(textField.enabled, isFalse);
    expect(sendButton.onPressed, isNull);

    // Even if text is entered programmatically or tapped, no request is sent.
    textField.controller?.text = '事前のチャット';
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(requests, isEmpty);
    expect(find.widgetWithText(SelectableText, '事前のチャット'), findsNothing);
    expect(find.text('代替テキストを生成'), findsOneWidget);
  });

  testWidgets(
      'Reset during storage read in _generateAltText does not leave _isLoading stuck',
      (WidgetTester tester) async {
    final requests = <http.Request>[];
    final mockClient = MockClient((request) async {
      requests.add(request);
      return _geminiSuccessResponse('should not run');
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);

    // Invoke generate and reset synchronously back-to-back so reset runs while
    // _generateAltText is suspended at await _secureStorage.read(...).
    final generateButton = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('代替テキストを生成'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    final resetButton = tester.widget<IconButton>(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.widgetWithIcon(IconButton, Icons.refresh),
      ),
    );
    generateButton.onPressed!();
    resetButton.onPressed!();

    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(requests, isEmpty);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('タップして画像を選択'), findsOneWidget);
  });

  testWidgets(
      'Concurrent _sendMessage calls and reset during storage read are handled safely',
      (WidgetTester tester) async {
    final generateCompleters = <Completer<http.Response>>[];
    var generateCount = 0;

    final mockClient = MockClient((request) {
      if (_isUploadRequest(request)) {
        return Future.value(_filesUploadSuccessResponse());
      }
      if (_isDeleteRequest(request)) {
        return Future.value(http.Response('{}', 200));
      }
      generateCount++;
      if (generateCount == 1) {
        return Future.value(_geminiSuccessResponse('初回Alt'));
      }
      final completer = Completer<http.Response>();
      generateCompleters.add(completer);
      return completer.future;
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    // 1. Rapid double-invocation before storage read resolves sends only once.
    await tester.enterText(find.byType(TextField), '1つ目の指示');
    final sendButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.send),
    );
    sendButton.onPressed!();
    sendButton.onPressed!();
    await tester.pump();
    await tester.pump();

    expect(generateCompleters, hasLength(1));
    expect(find.widgetWithText(SelectableText, '1つ目の指示'), findsOneWidget);

    // 2. While loading, TextField and Send button are disabled.
    final disabledField = tester.widget<TextField>(find.byType(TextField));
    final disabledSend = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.send),
    );
    expect(disabledField.enabled, isFalse);
    expect(disabledSend.onPressed, isNull);

    generateCompleters.single.complete(_geminiSuccessResponse('1つ目の回答'));
    await tester.pumpAndSettle();
    expect(find.text('1つ目の回答'), findsOneWidget);

    // 3. Reset during storage read in _sendMessage does not leave loading stuck.
    await tester.enterText(find.byType(TextField), 'キャンセルされる指示');
    final activeSend = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.send),
    );
    final resetButton = tester.widget<IconButton>(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.widgetWithIcon(IconButton, Icons.refresh),
      ),
    );
    activeSend.onPressed!();
    resetButton.onPressed!();
    await tester.pumpAndSettle();

    expect(generateCompleters, hasLength(1));
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('タップして画像を選択'), findsOneWidget);
  });

  testWidgets(
      'AltTextGeneratorApp waits for pending DELETE to complete before closing its owned base client on dispose',
      (WidgetTester tester) async {
    final deleteCompleter = Completer<http.StreamedResponse>();
    var deleteAbortedByClose = false;
    late AbortObservingHttpClient ownedTransport;
    ownedTransport = AbortObservingHttpClient((request, bytes, abortTrigger) {
      if (_isUploadRequest(request)) {
        return Future.value(
          toStreamedResponse(_filesUploadSuccessResponse(name: 'files/owned-1')),
        );
      }
      if (_isGenerateRequest(request)) {
        return Future.value(toStreamedResponse(_geminiSuccessResponse('Alt結果')));
      }
      if (_isDeleteRequest(request)) {
        unawaited(ownedTransport.onClosed.whenComplete(() {
          if (!deleteCompleter.isCompleted) {
            deleteAbortedByClose = true;
            deleteCompleter.completeError(
              http.ClientException('Base client closed prematurely', request.url),
            );
          }
        }));
        abortTrigger?.whenComplete(() {
          if (!deleteCompleter.isCompleted) {
            deleteCompleter.completeError(
              http.RequestAbortedException(request.url),
            );
          }
        });
        return deleteCompleter.future;
      }
      return Future.value(toStreamedResponse(http.Response('{}', 200)));
    });

    _setMockStorage();
    await tester.pumpWidget(
      AltTextGeneratorApp(baseClientFactory: () => ownedTransport),
    );
    await tester.pumpAndSettle();

    await _selectTestImage(tester);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    // Dispose the entire app (HomePage disposes first, then AltTextGeneratorApp).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    final deleteRequests = ownedTransport.requests.where(_isDeleteRequest).toList();
    expect(deleteRequests, hasLength(1));
    expect(deleteRequests.single.url.path, '/v1beta/files/owned-1');
    expect(deleteAbortedByClose, isFalse);
    expect(ownedTransport.isClosed, isFalse);

    // Complete DELETE -> owned base client closes cleanly afterwards.
    deleteCompleter.complete(toStreamedResponse(http.Response('{}', 200)));
    await tester.pump();

    expect(deleteAbortedByClose, isFalse);
    expect(ownedTransport.isClosed, isTrue);
  });

  testWidgets(
      'AltTextGeneratorApp safety timeout aborts hanging DELETE and closes owned base client on dispose',
      (WidgetTester tester) async {
    final deleteCompleter = Completer<http.StreamedResponse>();
    final ownedTransport = AbortObservingHttpClient((request, bytes, abortTrigger) {
      if (_isUploadRequest(request)) {
        return Future.value(
          toStreamedResponse(_filesUploadSuccessResponse(name: 'files/owned-hang')),
        );
      }
      if (_isGenerateRequest(request)) {
        return Future.value(toStreamedResponse(_geminiSuccessResponse('Alt結果')));
      }
      if (_isDeleteRequest(request)) {
        abortTrigger?.whenComplete(() {
          if (!deleteCompleter.isCompleted) {
            deleteCompleter.completeError(
              http.RequestAbortedException(request.url),
            );
          }
        });
        return deleteCompleter.future;
      }
      return Future.value(toStreamedResponse(http.Response('{}', 200)));
    });

    _setMockStorage();
    await tester.pumpWidget(
      AltTextGeneratorApp(baseClientFactory: () => ownedTransport),
    );
    await tester.pumpAndSettle();

    await _selectTestImage(tester);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
    expect(ownedTransport.isClosed, isFalse);

    await tester.pump(const Duration(seconds: 1));
    expect(ownedTransport.isClosed, isTrue);
    expect(ownedTransport.abortCompletedFlags.last, isTrue);
  });

  testWidgets(
      'HomePage normalizes PNG, WebP, GIF, and unrecognized source formats to image/webp on upload',
      (WidgetTester tester) async {
    final cases = <({
      String label,
      List<int> bytes,
      String filename,
    })>[
      (
        label: 'PNG',
        bytes: _transparent1x1Png,
        filename: 'sample.png',
      ),
      (
        label: 'WebP',
        bytes: _minimalWebp,
        filename: 'sample.webp',
      ),
      (
        label: 'GIF',
        bytes: _minimalGif,
        filename: 'sample.gif',
      ),
      (
        label: 'BMP',
        bytes: _minimalUnknownBmp,
        filename: 'sample.bmp',
      ),
    ];

    for (final testCase in cases) {
      http.Request? uploadReq;
      final mockClient = MockClient((request) async {
        if (_isUploadRequest(request)) {
          uploadReq = request;
          return _filesUploadSuccessResponse(mimeType: 'image/webp');
        }
        if (_isDeleteRequest(request)) {
          return http.Response('{}', 200);
        }
        return _geminiSuccessResponse('${testCase.label}の説明');
      });

      await _pumpHomeWithSelectedImage(
        tester,
        httpClient: mockClient,
        imageBytes: testCase.bytes,
        filename: testCase.filename,
      );
      await tester.tap(find.text('代替テキストを生成'));
      await tester.pumpAndSettle();

      expect(uploadReq, isNotNull, reason: testCase.label);
      expect(
        uploadReq!.headers['content-type'],
        'image/webp',
        reason: testCase.label,
      );
      expect(uploadReq!.bodyBytes, _minimalWebp, reason: testCase.label);
      expect(find.text('${testCase.label}の説明'), findsOneWidget);

      // Unmount before next iteration so state starts completely clean.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets(
      'Picking a new image while loading aborts the in-flight request via abortTrigger',
      (WidgetTester tester) async {
    final transport = AbortObservingHttpClient((request, bytes, abortTrigger) {
      final completer = Completer<http.StreamedResponse>();
      abortTrigger?.whenComplete(() {
        if (!completer.isCompleted) {
          completer.completeError(http.RequestAbortedException(request.url));
        }
      });
      return completer.future;
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: transport);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pump();
    await tester.pump();

    expect(transport.requests, hasLength(1));
    expect(transport.abortCompletedFlags.single, isFalse);

    // Pick a new image while loading (use fixed pumps because LinearProgressIndicator animates).
    final newFile = _createTempSampleImage(
      bytes: _minimalJpeg,
      filename: 'replacement.jpg',
    );
    _mockImagePickerChannel(newFile);

    await tester.tap(find.byIcon(Icons.add_photo_alternate));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('ライブラリから選択'));
    await tester.pump();
    for (int i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(transport.abortCompletedFlags.single, isTrue);
    expect(find.text('代替テキストを生成'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.textContaining('エラー'), findsNothing);
    expect(find.textContaining('タイムアウト'), findsNothing);
  });

  testWidgets(
      'Disposing HomePage while loading aborts the in-flight request via abortTrigger',
      (WidgetTester tester) async {
    final transport = AbortObservingHttpClient((request, bytes, abortTrigger) {
      final completer = Completer<http.StreamedResponse>();
      abortTrigger?.whenComplete(() {
        if (!completer.isCompleted) {
          completer.completeError(http.RequestAbortedException(request.url));
        }
      });
      return completer.future;
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: transport);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pump();
    await tester.pump();

    expect(transport.requests, hasLength(1));
    expect(transport.abortCompletedFlags.single, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(transport.abortCompletedFlags.single, isTrue);
  });

  testWidgets(
      'Disposing SettingsPage while verifying API key aborts the in-flight request via abortTrigger',
      (WidgetTester tester) async {
    _setMockStorage();
    final transport = AbortObservingHttpClient((request, bytes, abortTrigger) {
      final completer = Completer<http.StreamedResponse>();
      abortTrigger?.whenComplete(() {
        if (!completer.isCompleted) {
          completer.completeError(http.RequestAbortedException(request.url));
        }
      });
      return completer.future;
    });

    await tester.pumpWidget(AltTextGeneratorApp(httpClient: transport));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('設定'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Gemini API キー'),
      'key-being-verified',
    );
    await tester.tap(find.text('API キーを保存'));
    await tester.pump();

    expect(find.text('検証中...'), findsOneWidget);
    expect(transport.requests, hasLength(1));
    expect(transport.abortCompletedFlags.single, isFalse);

    // Navigate back (disposes SettingsPage) while verification request is in-flight.
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(transport.abortCompletedFlags.single, isTrue);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Alt 生成くん'), findsOneWidget);
  });

  Future<void> openGalleryPickerFor(
    WidgetTester tester,
    File file,
  ) async {
    _mockImagePickerChannel(file);
    await tester.tap(find.byIcon(Icons.add_photo_alternate));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('ライブラリから選択'));
    await tester.pump();
    await tester.pump();
  }

  testWidgets(
      'HomePage shows preparing status during normalization and ignores stale results on reset or re-pick',
      (WidgetTester tester) async {
    _setMockStorage();
    final completers = <Completer<Uint8List?>>[];
    _mockImageNormalizerChannel(
      handler: (_) {
        final completer = Completer<Uint8List?>();
        completers.add(completer);
        return completer.future;
      },
    );

    final firstFile = _createTempSampleImage(
      bytes: _minimalJpeg,
      filename: 'first.jpg',
    );
    _mockImagePickerChannel(firstFile);

    await tester.pumpWidget(const AltTextGeneratorApp());
    await tester.pumpAndSettle();

    // 1. Start normalizing first image -> shows preparing status.
    await tester.tap(find.text('タップして画像を選択'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ライブラリから選択'));
    await tester.pump();
    await tester.pump();

    expect(completers, hasLength(1));
    expect(find.text('画像を準備中...'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    // 2. While first normalization is pending, pick a second image.
    final secondFile = _createTempSampleImage(
      bytes: _transparent1x1Png,
      filename: 'second.png',
    );
    await openGalleryPickerFor(tester, secondFile);

    expect(completers, hasLength(2));

    // Complete second image first -> UI switches to second image ready state.
    completers[1].complete(Uint8List.fromList(_minimalWebp));
    await tester.pumpAndSettle();
    expect(find.text('代替テキストを生成'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    // Now fail stale first normalization -> must be ignored without SnackBar or state loss.
    completers[0].completeError(
      PlatformException(code: 'IMAGE_NORMALIZATION_FAILED', message: 'stale'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('代替テキストを生成'), findsOneWidget);

    // 3. Pick a third image while one is already shown, then tap reset while preparing.
    final thirdFile = _createTempSampleImage(
      bytes: _minimalJpeg,
      filename: 'third.jpg',
    );
    await openGalleryPickerFor(tester, thirdFile);

    expect(completers, hasLength(3));
    expect(find.text('画像を準備中...'), findsOneWidget);

    await tester.tap(find.byTooltip('リセット'));
    await tester.pumpAndSettle();
    expect(find.text('タップして画像を選択'), findsOneWidget);

    // Completing stale third normalization must NOT bring image back.
    completers[2].complete(Uint8List.fromList(_minimalWebp));
    await tester.pumpAndSettle();
    expect(find.text('タップして画像を選択'), findsOneWidget);
    expect(find.text('代替テキストを生成'), findsNothing);
  });

  testWidgets(
      'HomePage preserves previous image, chat, and uploaded file on normalization failure, and deletes old file only after next normalization succeeds',
      (WidgetTester tester) async {
    final uploadRequests = <http.Request>[];
    final deleteRequests = <http.Request>[];
    var generateCount = 0;

    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        uploadRequests.add(request);
        return _filesUploadSuccessResponse(name: 'files/img-keep-1');
      }
      if (_isDeleteRequest(request)) {
        deleteRequests.add(request);
        return http.Response('{}', 200);
      }
      if (_isGenerateRequest(request)) {
        generateCount++;
        if (generateCount == 1) {
          return _geminiSuccessResponse('1枚目の説明');
        }
        return _geminiSuccessResponse('1枚目の短縮版');
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    expect(uploadRequests, hasLength(1));
    expect(find.text('1枚目の説明'), findsOneWidget);

    // Pick a corrupt second image whose normalization hangs then fails.
    final failCompleter = Completer<Uint8List?>();
    _mockImageNormalizerChannel(handler: (_) => failCompleter.future);
    final corruptFile = _createTempSampleImage(
      bytes: const <int>[1, 2, 3, 4],
      filename: 'corrupt.jpg',
    );
    await openGalleryPickerFor(tester, corruptFile);

    expect(find.text('画像を準備中...'), findsOneWidget);
    expect(deleteRequests, isEmpty);

    failCompleter.completeError(
      PlatformException(
        code: 'IMAGE_NORMALIZATION_FAILED',
        message: 'corrupt image',
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      find.text('画像の読み込みに失敗しました。別の画像をお試しください。'),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(uploadRequests, hasLength(1));
    expect(deleteRequests, isEmpty);
    expect(find.text('1枚目の説明'), findsOneWidget);

    // Previous chat session still works without re-uploading.
    await tester.enterText(find.byType(TextField), 'もっと短く');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(uploadRequests, hasLength(1));
    expect(find.text('1枚目の短縮版'), findsOneWidget);

    // Wait for the SnackBar to dismiss before tapping the bottom photo icon.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Now pick a valid third image: DELETE must wait until normalization succeeds.
    final okCompleter = Completer<Uint8List?>();
    _mockImageNormalizerChannel(handler: (_) => okCompleter.future);
    final thirdFile = _createTempSampleImage(
      bytes: _minimalJpeg,
      filename: 'third.jpg',
    );
    await openGalleryPickerFor(tester, thirdFile);

    expect(find.text('画像を準備中...'), findsOneWidget);
    expect(deleteRequests, isEmpty);

    okCompleter.complete(Uint8List.fromList(_minimalWebp));
    await tester.pumpAndSettle();

    expect(deleteRequests, hasLength(1));
    expect(deleteRequests.single.url.path, '/v1beta/files/img-keep-1');
    expect(find.text('代替テキストを生成'), findsOneWidget);
    expect(find.text('1枚目の説明'), findsNothing);
  });

  testWidgets(
      'HomePage guards _pickImage against re-entrant calls while picker is active and recovers after cancel',
      (WidgetTester tester) async {
    _setMockStorage();
    _mockImageNormalizerChannel();

    final firstPickCompleter = Completer<String?>();
    final imageFile = _createTempSampleImage();
    final pickCalls = <MethodCall>[];

    const imagePickerChannel = MethodChannel('plugins.flutter.io/image_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(imagePickerChannel, (call) {
      pickCalls.add(call);
      if (call.method == 'pickImage') {
        if (pickCalls.length == 1) {
          return firstPickCompleter.future;
        }
        return Future.value(imageFile.path);
      }
      return Future.value(null);
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(imagePickerChannel, null);
    });

    await tester.pumpWidget(const AltTextGeneratorApp());
    await tester.pumpAndSettle();

    // Open picker and select gallery; native pickImage stays pending.
    await tester.tap(find.text('タップして画像を選択'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ライブラリから選択'));
    await tester.pumpAndSettle();

    expect(pickCalls, hasLength(1));
    expect(find.text('ライブラリから選択'), findsNothing);

    // Attempt re-entrant pick while native pickImage is still active.
    await tester.tap(find.byIcon(Icons.add_photo_alternate));
    await tester.pumpAndSettle();

    // Must not open another bottom sheet or invoke pickImage again.
    expect(find.text('ライブラリから選択'), findsNothing);
    expect(pickCalls, hasLength(1));

    // User cancels first pick -> guard resets so subsequent pick works.
    firstPickCompleter.complete(null);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_photo_alternate));
    await tester.pumpAndSettle();
    expect(find.text('ライブラリから選択'), findsOneWidget);

    await _selectImageSourceAndWait(tester, 'ライブラリから選択');
    expect(pickCalls, hasLength(2));
    expect(find.text('代替テキストを生成'), findsOneWidget);
  });

  testWidgets(
      'HomePage catches PlatformException from image picker, shows user-friendly SnackBar, preserves state, and recovers',
      (WidgetTester tester) async {
    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse(name: 'files/keep-picker-err');
      }
      if (_isGenerateRequest(request)) {
        return _geminiSuccessResponse('既存のAltテキスト');
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();
    expect(find.text('既存のAltテキスト'), findsOneWidget);

    final validFile = _createTempSampleImage(
      bytes: _minimalJpeg,
      filename: 'recovered.jpg',
    );
    var attempt = 0;

    const imagePickerChannel = MethodChannel('plugins.flutter.io/image_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(imagePickerChannel, (call) async {
      if (call.method != 'pickImage') return null;
      attempt++;
      if (attempt == 1) {
        throw PlatformException(
          code: 'camera_access_denied',
          message: 'The user did not allow camera access.',
        );
      }
      if (attempt == 2) {
        throw PlatformException(
          code: 'already_active',
          message: 'Image picker is already active',
        );
      }
      return validFile.path;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(imagePickerChannel, null);
    });

    // 1. Camera permission denied -> SnackBar shown, previous chat preserved.
    await tester.tap(find.byIcon(Icons.add_photo_alternate));
    await tester.pumpAndSettle();
    await tester.tap(find.text('カメラで撮影'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.textContaining('カメラ'), findsOneWidget);
    expect(find.text('既存のAltテキスト'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    // Dismiss SnackBar before tapping bottom icon again.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // 2. already_active PlatformException -> SnackBar shown, guard resets cleanly.
    await tester.tap(find.byIcon(Icons.add_photo_alternate));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ライブラリから選択'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('既存のAltテキスト'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // 3. Subsequent pick succeeds normally.
    await tester.tap(find.byIcon(Icons.add_photo_alternate));
    await tester.pumpAndSettle();
    await _selectImageSourceAndWait(tester, 'ライブラリから選択');

    expect(find.text('代替テキストを生成'), findsOneWidget);
    expect(find.text('既存のAltテキスト'), findsNothing);
  });

  testWidgets(
      'HomePage recovers from UI deadlock when picking a second image fails normalization during in-flight initial generation',
      (WidgetTester tester) async {
    final firstUploadCompleter = Completer<http.Response>();
    var uploadCount = 0;

    final mockClient = MockClient((request) {
      if (_isUploadRequest(request)) {
        uploadCount++;
        if (uploadCount == 1) {
          return firstUploadCompleter.future;
        }
        return Future.value(_filesUploadSuccessResponse(name: 'files/retry-1'));
      }
      if (_isGenerateRequest(request)) {
        return Future.value(_geminiSuccessResponse('復旧後のAltテキスト'));
      }
      return Future.value(http.Response('{}', 200));
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);

    // 1. Start initial generation on first image; upload stays in-flight.
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pump();
    await tester.pump();

    expect(uploadCount, 1);
    expect(find.text('画像をアップロード中...'), findsOneWidget);
    expect(find.text('画像の代替テキストを生成中...'), findsOneWidget);
    expect(find.text('代替テキストを生成'), findsNothing);

    // 2. Pick a corrupt second image whose normalization fails while initial upload is in flight.
    final failCompleter = Completer<Uint8List?>();
    _mockImageNormalizerChannel(handler: (_) => failCompleter.future);
    final corruptFile = _createTempSampleImage(
      bytes: const <int>[1, 2, 3, 4],
      filename: 'corrupt2.jpg',
    );
    await openGalleryPickerFor(tester, corruptFile);

    expect(find.text('画像を準備中...'), findsOneWidget);

    failCompleter.completeError(
      PlatformException(
        code: 'IMAGE_NORMALIZATION_FAILED',
        message: 'corrupt image',
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      find.text('画像の読み込みに失敗しました。別の画像をお試しください。'),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);

    // First image is preserved and UI is NOT deadlocked: generate button is back and enabled.
    expect(find.bySemanticsLabel('選択された画像'), findsOneWidget);
    expect(find.text('画像の代替テキストを生成中...'), findsNothing);
    expect(find.text('代替テキストを生成'), findsOneWidget);

    final generateButton = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('代替テキストを生成'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(generateButton.onPressed, isNotNull);

    // 3. User can regenerate alt text for the preserved first image and then send follow-ups.
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    expect(uploadCount, 2);
    expect(find.text('復旧後のAltテキスト'), findsOneWidget);
    final textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.enabled, isTrue);
  });

  testWidgets(
      'Regenerating a follow-up turn rewinds ChatSession history and does not duplicate the prior turn in API payload',
      (WidgetTester tester) async {
    final generateBodies = <Map<String, dynamic>>[];
    var generateCount = 0;

    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse(name: 'files/rewind-1');
      }
      if (_isGenerateRequest(request)) {
        generateCount++;
        generateBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return switch (generateCount) {
          1 => _geminiSuccessResponse('初回のAltテキスト'),
          2 => _geminiSuccessResponse('1回目の短縮回答'),
          3 => _geminiSuccessResponse('再生成された短縮回答'),
          4 => _geminiSuccessResponse('英語版の回答'),
          _ => _geminiSuccessResponse('再生成された英語版'),
        };
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);

    // Turn 1: Initial generation
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();
    expect(find.text('初回のAltテキスト'), findsOneWidget);

    // Turn 2: First follow-up
    await tester.enterText(find.byType(TextField), 'もっと短く');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('1回目の短縮回答'), findsOneWidget);

    // Regenerate Turn 2
    await tester.tap(find.byTooltip('回答を再生成'));
    await tester.pumpAndSettle();
    expect(find.text('1回目の短縮回答'), findsNothing);
    expect(find.text('再生成された短縮回答'), findsOneWidget);

    expect(generateBodies, hasLength(3));
    final regenTurn2Contents =
        generateBodies[2]['contents'] as List<dynamic>;
    expect(regenTurn2Contents, hasLength(3));
    expect(regenTurn2Contents[0]['role'], 'user');
    expect(regenTurn2Contents[1]['role'], 'model');
    expect(regenTurn2Contents[1]['parts'][0]['text'], '初回のAltテキスト');
    expect(regenTurn2Contents[2]['role'], 'user');
    expect(regenTurn2Contents[2]['parts'][0]['text'], 'もっと短く');

    // Turn 3: Second follow-up + regenerate Turn 3
    await tester.enterText(find.byType(TextField), '英語にして');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('英語版の回答'), findsOneWidget);

    await tester.tap(find.byTooltip('回答を再生成'));
    await tester.pumpAndSettle();
    expect(find.text('英語版の回答'), findsNothing);
    expect(find.text('再生成された英語版'), findsOneWidget);

    expect(generateBodies, hasLength(5));
    final regenTurn3Contents =
        generateBodies[4]['contents'] as List<dynamic>;
    expect(regenTurn3Contents, hasLength(5));
    expect(regenTurn3Contents[2]['parts'][0]['text'], 'もっと短く');
    expect(regenTurn3Contents[3]['parts'][0]['text'], '再生成された短縮回答');
    expect(regenTurn3Contents[4]['parts'][0]['text'], '英語にして');
  });

  testWidgets(
      'Regenerating a failed follow-up turn preserves prior session history without losing initial turn',
      (WidgetTester tester) async {
    final generateBodies = <Map<String, dynamic>>[];
    var generateCount = 0;

    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse(name: 'files/failed-followup-1');
      }
      if (_isGenerateRequest(request)) {
        generateCount++;
        generateBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        if (generateCount == 1) {
          return _geminiSuccessResponse('初回のAltテキスト');
        }
        if (generateCount == 2) {
          return http.Response('Server Error', 500);
        }
        return _geminiSuccessResponse('失敗後の再生成成功');
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'もっと短く');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.textContaining('（詳細: HTTP 500）'), findsOneWidget);

    await tester.tap(find.byTooltip('回答を再生成'));
    await tester.pumpAndSettle();

    expect(find.text('失敗後の再生成成功'), findsOneWidget);
    expect(generateBodies, hasLength(3));
    final retriedContents = generateBodies[2]['contents'] as List<dynamic>;
    expect(retriedContents, hasLength(3));
    expect(retriedContents[0]['role'], 'user');
    expect(retriedContents[1]['role'], 'model');
    expect(retriedContents[1]['parts'][0]['text'], '初回のAltテキスト');
    expect(retriedContents[2]['role'], 'user');
    expect(retriedContents[2]['parts'][0]['text'], 'もっと短く');
  });

  testWidgets(
      'Regenerating a follow-up preserves unsent draft text in the input field',
      (WidgetTester tester) async {
    final generateBodies = <Map<String, dynamic>>[];
    var generateCount = 0;
    final regenCompleter = Completer<http.Response>();

    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse(name: 'files/draft-1');
      }
      if (_isGenerateRequest(request)) {
        generateCount++;
        generateBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        if (generateCount == 1) {
          return _geminiSuccessResponse('初回のAltテキスト');
        }
        if (generateCount == 2) {
          return _geminiSuccessResponse('最初の短縮回答');
        }
        return regenCompleter.future;
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'もっと短く');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    // User types a draft in the input field before regenerating the previous turn
    await tester.enterText(find.byType(TextField), '書きかけの下書き');
    await tester.pump();

    await tester.tap(find.byTooltip('回答を再生成'));
    await tester.pump();
    await tester.pump();

    // Draft is preserved while loading
    final textFieldDuringLoad =
        tester.widget<TextField>(find.byType(TextField));
    expect(textFieldDuringLoad.controller?.text, '書きかけの下書き');

    regenCompleter.complete(_geminiSuccessResponse('再生成された短縮回答'));
    await tester.pumpAndSettle();

    // Draft is still preserved after regeneration finishes
    final textFieldAfter = tester.widget<TextField>(find.byType(TextField));
    expect(textFieldAfter.controller?.text, '書きかけの下書き');
    expect(find.text('再生成された短縮回答'), findsOneWidget);

    // Regenerated request sent the original follow-up prompt, not the draft
    final regenContents = generateBodies[2]['contents'] as List<dynamic>;
    expect(regenContents, hasLength(3));
    expect(regenContents[2]['parts'][0]['text'], 'もっと短く');
  });

  testWidgets(
      'Sending literal initial-status strings as follow-ups does not reset session on regeneration',
      (WidgetTester tester) async {
    final generateBodies = <Map<String, dynamic>>[];
    var generateCount = 0;

    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse(name: 'files/literal-1');
      }
      if (_isGenerateRequest(request)) {
        generateCount++;
        generateBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return switch (generateCount) {
          1 => _geminiSuccessResponse('初回のAltテキスト'),
          2 => _geminiSuccessResponse('特殊文言1の初回回答'),
          3 => _geminiSuccessResponse('特殊文言1の再生成回答'),
          4 => _geminiSuccessResponse('特殊文言2の初回回答'),
          _ => _geminiSuccessResponse('特殊文言2の再生成回答'),
        };
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();
    expect(find.text('初回のAltテキスト'), findsOneWidget);

    // Follow-up 1: exact literal '画像の代替テキストを生成中...'
    await tester.enterText(find.byType(TextField), '画像の代替テキストを生成中...');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('特殊文言1の初回回答'), findsOneWidget);

    await tester.tap(find.byTooltip('回答を再生成'));
    await tester.pumpAndSettle();

    expect(find.text('初回のAltテキスト'), findsOneWidget);
    expect(find.text('特殊文言1の再生成回答'), findsOneWidget);
    final regen1Contents = generateBodies[2]['contents'] as List<dynamic>;
    expect(regen1Contents, hasLength(3));
    expect(regen1Contents[1]['parts'][0]['text'], '初回のAltテキスト');
    expect(regen1Contents[2]['parts'][0]['text'], '画像の代替テキストを生成中...');

    // Follow-up 2: exact literal 'カスタム指示を実行中...'
    await tester.enterText(find.byType(TextField), 'カスタム指示を実行中...');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('特殊文言2の初回回答'), findsOneWidget);

    await tester.tap(find.byTooltip('回答を再生成'));
    await tester.pumpAndSettle();

    expect(find.text('特殊文言2の再生成回答'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(find.text('初回のAltテキスト'), findsOneWidget);
    expect(find.text('特殊文言1の再生成回答'), findsOneWidget);
    final regen2Contents = generateBodies[4]['contents'] as List<dynamic>;
    expect(regen2Contents, hasLength(5));
    expect(regen2Contents[3]['parts'][0]['text'], '特殊文言1の再生成回答');
    expect(regen2Contents[4]['parts'][0]['text'], 'カスタム指示を実行中...');
  });

  testWidgets(
      'Chat bubble regenerate and copy buttons have at least 48x48dp touch targets',
      (WidgetTester tester) async {
    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse();
      }
      return _geminiSuccessResponse('青い空の画像');
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    final regenerateTarget = find.byTooltip('回答を再生成');
    expect(regenerateTarget, findsOneWidget);
    final regenerateSize = tester.getSize(regenerateTarget);
    expect(regenerateSize.width, greaterThanOrEqualTo(48.0));
    expect(regenerateSize.height, greaterThanOrEqualTo(48.0));

    final copyTarget = find.ancestor(
      of: find.byIcon(Icons.copy),
      matching: find.byType(InkWell),
    );
    expect(copyTarget, findsOneWidget);
    final copySize = tester.getSize(copyTarget);
    expect(copySize.width, greaterThanOrEqualTo(48.0));
    expect(copySize.height, greaterThanOrEqualTo(48.0));
  });

  testWidgets(
      'Fullscreen image preview supports InteractiveViewer zoom and explicit close button',
      (WidgetTester tester) async {
    final mockClient = MockClient((request) async => http.Response('{}', 200));
    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);

    // Open fullscreen preview by tapping the preview image.
    await tester.tap(find.byIcon(Icons.zoom_in));
    await tester.pumpAndSettle();

    expect(find.byType(InteractiveViewer), findsOneWidget);
    final closeTooltip = find.byTooltip('閉じる');
    expect(closeTooltip, findsOneWidget);
    final closeSize = tester.getSize(closeTooltip);
    expect(closeSize.width, greaterThanOrEqualTo(48.0));
    expect(closeSize.height, greaterThanOrEqualTo(48.0));

    // Close using the explicit close button.
    await tester.tap(closeTooltip);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(find.text('代替テキストを生成'), findsOneWidget);

    // Re-open and verify tapping the preview still closes it.
    await tester.tap(find.byIcon(Icons.zoom_in));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);

    await tester.tap(find.byType(InteractiveViewer));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets(
      'SettingsPage API key field toggles visibility with accessible icon button',
      (WidgetTester tester) async {
    _setMockStorage();
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pumpAndSettle();

    final fieldFinder = find.widgetWithText(TextField, 'Gemini API キー');
    expect(fieldFinder, findsOneWidget);
    expect(tester.widget<TextField>(fieldFinder).obscureText, isTrue);
    expect(find.byTooltip('API キーを表示'), findsOneWidget);

    await tester.tap(find.byTooltip('API キーを表示'));
    await tester.pump();

    expect(tester.widget<TextField>(fieldFinder).obscureText, isFalse);
    expect(find.byTooltip('API キーを隠す'), findsOneWidget);

    await tester.tap(find.byTooltip('API キーを隠す'));
    await tester.pump();

    expect(tester.widget<TextField>(fieldFinder).obscureText, isTrue);
    expect(find.byTooltip('API キーを表示'), findsOneWidget);
  });

  testWidgets(
      'SettingsPage uses unified Japanese UI labels consistent with GLOSSARY',
      (WidgetTester tester) async {
    _setMockStorage();
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, '設定'), findsOneWidget);
    expect(find.text('API キー'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Gemini API キー'), findsOneWidget);
    expect(find.text('Gemini API キーを入力してください'), findsOneWidget);
    expect(find.text('API キーを保存'), findsOneWidget);
    expect(find.text('Settings'), findsNothing);
    expect(find.text('Save API Key'), findsNothing);
  });

  testWidgets(
      'Follow-up after failed initial generation includes FilePart without re-uploading',
      (WidgetTester tester) async {
    final uploadRequests = <http.Request>[];
    final generateRequests = <http.Request>[];
    var generateCount = 0;

    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        uploadRequests.add(request);
        return _filesUploadSuccessResponse(name: 'files/failed-init-1');
      }
      if (_isGenerateRequest(request)) {
        generateRequests.add(request);
        generateCount++;
        if (generateCount == 1) {
          return http.Response('Server Error', 500);
        }
        if (generateCount == 2) {
          return _geminiSuccessResponse('青い空');
        }
        return _geminiSuccessResponse('Blue sky');
      }
      return http.Response('{}', 200);
    });

    await _pumpHomeWithSelectedImage(tester, httpClient: mockClient);
    await tester.tap(find.text('代替テキストを生成'));
    await tester.pumpAndSettle();

    expect(find.textContaining('（詳細: HTTP 500）'), findsOneWidget);
    expect(uploadRequests, hasLength(1));
    expect(generateRequests, hasLength(1));

    // Send a follow-up instruction directly instead of tapping regenerate.
    await tester.enterText(find.byType(TextField), '10文字以内で説明して');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(uploadRequests, hasLength(1));
    expect(generateRequests, hasLength(2));
    expect(
      generateRequests[1].body,
      contains('https://generativelanguage.googleapis.com/v1beta/files/failed-init-1'),
    );
    expect(generateRequests[1].body, contains('10文字以内で説明して'));
    expect(find.text('青い空'), findsOneWidget);

    // Next follow-up continues the established session without re-uploading.
    await tester.enterText(find.byType(TextField), '英語にして');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(uploadRequests, hasLength(1));
    expect(generateRequests, hasLength(3));
    expect(find.text('Blue sky'), findsOneWidget);
  });

  testWidgets(
      'HomePage syncs API key and custom prompt after returning from initial /settings redirect',
      (WidgetTester tester) async {
    _setMockStorage(const {});
    final mockClient = MockClient((request) async {
      if (_isUploadRequest(request)) {
        return _filesUploadSuccessResponse();
      }
      return _geminiSuccessResponse('ok');
    });

    await tester.pumpWidget(AltTextGeneratorApp(httpClient: mockClient));
    await tester.pumpAndSettle();

    // Redirected to SettingsPage on launch when API key is missing.
    expect(find.widgetWithText(AppBar, '設定'), findsOneWidget);

    // Save both API key and custom prompt, then return to HomePage.
    await tester.enterText(
      find.widgetWithText(TextField, 'Gemini API キー'),
      'initial-api-key',
    );
    await tester.tap(find.text('API キーを保存'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.hintText == 'ここにカスタムプロンプトを入力...',
      ),
      '英語で説明して',
    );
    await tester.ensureVisible(find.text('プロンプトを保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('プロンプトを保存'));
    await tester.pumpAndSettle();
    expect(find.text('プロンプトを保存しました'), findsOneWidget);

    await tester.pageBack();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Returning from initial /settings redirect should have synced _customPrompt
    // without re-opening SettingsPage.
    expect(find.text('Alt 生成くん'), findsOneWidget);
    await _selectTestImage(tester);
    expect(find.text('指示を実行'), findsOneWidget);
    expect(find.text('代替テキストを生成'), findsNothing);
  });
}
