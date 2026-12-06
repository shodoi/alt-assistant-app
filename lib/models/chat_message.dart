/// Sender role for a message in the alt-text conversation.
enum ChatRole {
  user,
  model,
}

/// A single chat message displayed in the conversation list.
class ChatMessage {
  final ChatRole role;
  final String text;

  const ChatMessage({
    required this.role,
    required this.text,
  });
}
