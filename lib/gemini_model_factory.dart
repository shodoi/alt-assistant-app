import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;

import 'config.dart';

/// Creates a [GenerativeModel] configured with [AppConfig.modelName].
GenerativeModel createGenerativeModel({
  required String apiKey,
  http.Client? httpClient,
}) {
  return GenerativeModel(
    model: AppConfig.modelName,
    apiKey: apiKey,
    httpClient: httpClient,
  );
}
