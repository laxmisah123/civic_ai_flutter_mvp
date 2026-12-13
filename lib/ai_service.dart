import 'dart:convert';

import 'package:http/http.dart' as http;

const _geminiApiKey = String.fromEnvironment('GEMINI_API_KEY');
const _geminiModel = String.fromEnvironment(
  'GEMINI_MODEL',
  defaultValue: 'gemini-2.5-flash',
);
const _chatgptApiKey = String.fromEnvironment('OPENAI_API_KEY');
const _chatgptModel = String.fromEnvironment(
  'OPENAI_MODEL',
  defaultValue: 'gpt-4o-mini',
);
const _antigravityApiKey = String.fromEnvironment('ANTIGRAVITY_API_KEY');
const _antigravityBaseUrl = String.fromEnvironment('ANTIGRAVITY_BASE_URL');
const _antigravityModel = String.fromEnvironment('ANTIGRAVITY_MODEL');
const _hydrogenApiKey = String.fromEnvironment('HYDROGEN_API_KEY');
const _hydrogenBaseUrl = String.fromEnvironment('HYDROGEN_BASE_URL');
const _hydrogenModel = String.fromEnvironment('HYDROGEN_MODEL');

enum AiProvider {
  gemini,
  chatgpt,
  antigravity,
  hydrogen;

  String get label {
    return switch (this) {
      AiProvider.gemini => 'Gemini',
      AiProvider.chatgpt => 'ChatGPT',
      AiProvider.antigravity => 'Antigravity',
      AiProvider.hydrogen => 'Hydrogen',
    };
  }

  String get apiKey {
    return switch (this) {
      AiProvider.gemini => _geminiApiKey,
      AiProvider.chatgpt => _chatgptApiKey,
      AiProvider.antigravity => _antigravityApiKey,
      AiProvider.hydrogen => _hydrogenApiKey,
    };
  }

  String get model {
    return switch (this) {
      AiProvider.gemini => _geminiModel,
      AiProvider.chatgpt => _chatgptModel,
      AiProvider.antigravity => _antigravityModel,
      AiProvider.hydrogen => _hydrogenModel,
    };
  }

  String get baseUrl {
    return switch (this) {
      AiProvider.antigravity => _antigravityBaseUrl,
      AiProvider.hydrogen => _hydrogenBaseUrl,
      _ => '',
    };
  }

  bool get requiresBaseUrl =>
      this == AiProvider.antigravity || this == AiProvider.hydrogen;

  bool get isConfigured =>
      apiKey.isNotEmpty &&
      model.isNotEmpty &&
      (!requiresBaseUrl || baseUrl.isNotEmpty);

  String get configurationHint {
    return switch (this) {
      AiProvider.gemini =>
        'Pass --dart-define=GEMINI_API_KEY=YOUR_KEY',
      AiProvider.chatgpt =>
        'Pass --dart-define=OPENAI_API_KEY=YOUR_KEY',
      AiProvider.antigravity =>
        'Set ANTIGRAVITY_API_KEY, ANTIGRAVITY_BASE_URL and '
            'ANTIGRAVITY_MODEL with --dart-define.',
      AiProvider.hydrogen =>
        'Set HYDROGEN_API_KEY, HYDROGEN_BASE_URL and HYDROGEN_MODEL '
            'with --dart-define.',
    };
  }
}

class AiService {
  AiService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _systemPrompt =
      'You are Civic AI Nepal, a careful civic information assistant. '
      'Give clear, concise, neutral guidance about civic services in Nepal. '
      'Do not invent phone numbers, offices, laws, deadlines, addresses, or '
      'procedures. If information is uncertain or location-specific, say so '
      'and direct the user to verify it with the relevant official municipality, '
      'ward office, or government source. For immediate danger, tell the user '
      'to contact local emergency services.';

  Future<String> ask(AiProvider provider, String prompt) async {
    if (!provider.isConfigured) {
      return '${provider.label} is not configured. ${provider.configurationHint}';
    }

    return switch (provider) {
      AiProvider.gemini => _askGemini(prompt),
      _ => _askOpenAiCompatible(provider, prompt),
    };
  }

  Future<String> _askGemini(String prompt) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/'
      '${AiProvider.gemini.model}:generateContent'
      '?key=${AiProvider.gemini.apiKey}',
    );
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'system_instruction': {
              'parts': [
                {'text': _systemPrompt},
              ],
            },
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {'text': prompt},
                ],
              },
            ],
            'generationConfig': {
              'temperature': 0.3,
              'maxOutputTokens': 700,
            },
          }),
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode != 200) {
      throw Exception(
        'Gemini returned ${response.statusCode}. Check the API key and quota.',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = data['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw const FormatException('Gemini returned no answer.');
    }
    final candidate = candidates.first;
    if (candidate is! Map<String, dynamic>) {
      throw const FormatException('Gemini returned an invalid answer.');
    }
    final content = candidate['content'];
    if (content is! Map<String, dynamic>) {
      throw const FormatException('Gemini returned an invalid answer.');
    }
    final parts = content['parts'];
    if (parts is! List) {
      throw const FormatException('Gemini returned an invalid answer.');
    }
    final text = parts
        .whereType<Map<String, dynamic>>()
        .map((part) => part['text'])
        .whereType<String>()
        .join();
    if (text.isEmpty) {
      throw const FormatException('Gemini returned an empty answer.');
    }
    return text;
  }

  Future<String> _askOpenAiCompatible(
    AiProvider provider,
    String prompt,
  ) async {
    final endpoint = provider == AiProvider.chatgpt
        ? 'https://api.openai.com/v1/chat/completions'
        : _chatCompletionsEndpoint(provider.baseUrl);
    final response = await _client
        .post(
          Uri.parse(endpoint),
          headers: {
            'Authorization': 'Bearer ${provider.apiKey}',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': provider.model,
            'messages': [
              {'role': 'system', 'content': _systemPrompt},
              {'role': 'user', 'content': prompt},
            ],
            'temperature': 0.3,
            'max_tokens': 700,
          }),
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode != 200) {
      throw Exception(
        '${provider.label} returned ${response.statusCode}. '
        'Check the API key, endpoint and model.',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) {
      throw FormatException('${provider.label} returned no answer.');
    }
    final choice = choices.first;
    if (choice is! Map<String, dynamic>) {
      throw FormatException('${provider.label} returned an invalid answer.');
    }
    final message = choice['message'];
    if (message is! Map<String, dynamic>) {
      throw FormatException('${provider.label} returned an invalid answer.');
    }
    final text = message['content'];
    if (text is! String || text.isEmpty) {
      throw FormatException('${provider.label} returned an empty answer.');
    }
    return text;
  }

  String _chatCompletionsEndpoint(String baseUrl) {
    final normalized = baseUrl.replaceFirst(RegExp(r'/+$'), '');
    final endpoint = normalized.endsWith('/chat/completions')
        ? normalized
        : '$normalized/chat/completions';
    final uri = Uri.parse(endpoint);
    if (!uri.isScheme('http') && !uri.isScheme('https')) {
      throw const FormatException('The custom AI endpoint is invalid.');
    }
    return endpoint;
  }

  void close() => _client.close();
}
