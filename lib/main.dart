import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'home_page.dart';
import 'resilient_http_client.dart';
import 'settings_page.dart';

export 'home_page.dart';
export 'models/chat_message.dart';
export 'settings_page.dart';
export 'settings_repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AltTextGeneratorApp());
}

class AltTextGeneratorApp extends StatefulWidget {
  final http.Client? httpClient;

  @visibleForTesting
  final http.Client Function()? baseClientFactory;

  const AltTextGeneratorApp({
    super.key,
    this.httpClient,
    @visibleForTesting this.baseClientFactory,
  });

  @override
  State<AltTextGeneratorApp> createState() => _AltTextGeneratorAppState();
}

class _AltTextGeneratorAppState extends State<AltTextGeneratorApp> {
  late ManagedHttpClient _managedClient;

  @override
  void initState() {
    super.initState();
    _managedClient = _createManagedClient();
  }

  ManagedHttpClient _createManagedClient() {
    if (widget.httpClient != null) {
      return ManagedHttpClient(
        baseClient: widget.httpClient,
        ownsBaseClient: false,
      );
    }
    return ManagedHttpClient(
      baseClient: (widget.baseClientFactory ?? createBaseHttpClient)(),
      ownsBaseClient: true,
    );
  }

  @override
  void didUpdateWidget(covariant AltTextGeneratorApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.httpClient != widget.httpClient ||
        oldWidget.baseClientFactory != widget.baseClientFactory) {
      _managedClient.dispose();
      _managedClient = _createManagedClient();
    }
  }

  @override
  void dispose() {
    _managedClient.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Alt 生成くん',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      initialRoute: '/',
      routes: {
        '/': (context) => HomePage(managedHttpClient: _managedClient),
        '/settings': (context) =>
            SettingsPage(managedHttpClient: _managedClient),
      },
    );
  }
}
