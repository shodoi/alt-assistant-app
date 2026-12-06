import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_alt_generator/image_normalizer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.example.my_alt_generator/image_normalizer');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('passes path, default maxDimension 1536, and quality 80 and returns bytes', () async {
    MethodCall? capturedCall;
    final expected = Uint8List.fromList([0x52, 0x49, 0x46, 0x46]);
    messenger.setMockMethodCallHandler(channel, (call) async {
      capturedCall = call;
      return expected;
    });

    final result = await ImageNormalizer.normalizeToWebp('/tmp/picked.jpg');

    expect(capturedCall, isNotNull);
    expect(capturedCall!.method, 'normalizeToWebp');
    expect(capturedCall!.arguments, <String, Object>{
      'path': '/tmp/picked.jpg',
      'maxDimension': 1536,
      'quality': 80,
    });
    expect(result, expected);
  });

  test('throws FormatException when platform returns null or empty bytes', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    await expectLater(
      ImageNormalizer.normalizeToWebp('/tmp/null.jpg'),
      throwsA(isA<FormatException>()),
    );

    messenger.setMockMethodCallHandler(channel, (_) async => Uint8List(0));
    await expectLater(
      ImageNormalizer.normalizeToWebp('/tmp/empty.jpg'),
      throwsA(isA<FormatException>()),
    );
  });
}
