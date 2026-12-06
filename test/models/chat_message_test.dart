import 'package:flutter_test/flutter_test.dart';
import 'package:my_alt_generator/models/chat_message.dart';

void main() {
  test('ChatRole exposes user and model roles', () {
    expect(ChatRole.values, containsAll([ChatRole.user, ChatRole.model]));
    expect(ChatRole.values.length, 2);
  });

  test('ChatMessage stores typed ChatRole and text', () {
    const userMessage = ChatMessage(role: ChatRole.user, text: 'hello');
    const modelMessage = ChatMessage(role: ChatRole.model, text: 'world');

    expect(userMessage.role, ChatRole.user);
    expect(userMessage.text, 'hello');
    expect(modelMessage.role, ChatRole.model);
    expect(modelMessage.text, 'world');
  });
}
