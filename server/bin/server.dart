import 'dart:convert';
import 'dart:io';

import 'package:googleapis_auth/auth_io.dart';

Future<void> main() async {
  final project = Platform.environment['GOOGLE_CLOUD_PROJECT'];
  final location = Platform.environment['GOOGLE_CLOUD_LOCATION'] ?? 'us-central1';
  final model = Platform.environment['VERTEX_MODEL'] ?? 'gemini-2.5-flash';
  final port = int.tryParse(Platform.environment['PORT'] ?? '8081') ?? 8081;

  if (project == null || project.isEmpty) {
    stderr.writeln(
      'GOOGLE_CLOUD_PROJECT is required. '
      'Run gcloud auth application-default login first.',
    );
    exitCode = 1;
    return;
  }

  final authClient = await clientViaApplicationDefaultCredentials(
    scopes: ['https://www.googleapis.com/auth/cloud-platform'],
  );
  final httpClient = authClient;
  final endpoint = Uri.parse(
    'https://$location-aiplatform.googleapis.com/v1/'
    'projects/$project/locations/$location/publishers/google/'
    'models/$model:generateContent',
  );

  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  stdout.writeln('Civic AI ADC server listening on port $port');

  await for (final request in server) {
    _setCorsHeaders(request.response);
    if (request.method == 'OPTIONS') {
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
      continue;
    }
    if (request.method != 'POST' || request.uri.path != '/chat') {
      request.response.statusCode = HttpStatus.notFound;
      request.response.write(jsonEncode({'error': 'Not found'}));
      await request.response.close();
      continue;
    }

    try {
      final body = await utf8.decoder.bind(request).join();
      final payload = jsonDecode(body);
      if (payload is! Map<String, dynamic>) {
        throw const FormatException('Expected a JSON object.');
      }
      final prompt = payload['prompt'];
      if (prompt is! String || prompt.trim().isEmpty) {
        throw const FormatException('prompt must be a non-empty string.');
      }

      final response = await httpClient.post(
        endpoint,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'system_instruction': {
            'parts': [
              {
                'text':
                    'You are Civic AI Nepal. Give concise, neutral civic '
                    'guidance. Never invent laws, offices, phone numbers, '
                    'addresses or procedures. Direct uncertain or '
                    'location-specific questions to official sources.',
              },
            ],
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': prompt.trim()},
              ],
            },
          ],
          'generationConfig': {
            'temperature': 0.3,
            'maxOutputTokens': 700,
          },
        }),
      );

      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Vertex AI returned ${response.statusCode}: ${response.body}',
        );
      }

      final result = jsonDecode(response.body);
      if (result is! Map<String, dynamic>) {
        throw const FormatException('Vertex AI returned invalid JSON.');
      }
      final candidates = result['candidates'];
      if (candidates is! List || candidates.isEmpty) {
        throw const FormatException('Vertex AI returned no answer.');
      }
      final candidate = candidates.first;
      if (candidate is! Map<String, dynamic>) {
        throw const FormatException('Vertex AI returned an invalid answer.');
      }
      final content = candidate['content'];
      if (content is! Map<String, dynamic>) {
        throw const FormatException('Vertex AI returned an invalid answer.');
      }
      final parts = content['parts'];
      if (parts is! List) {
        throw const FormatException('Vertex AI returned an invalid answer.');
      }
      final text = parts
          .whereType<Map<String, dynamic>>()
          .map((part) => part['text'])
          .whereType<String>()
          .join();
      if (text.isEmpty) {
        throw const FormatException('Vertex AI returned an empty answer.');
      }

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'text': text}));
    } catch (error) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'error': error.toString()}));
    } finally {
      await request.response.close();
    }
  }
}

void _setCorsHeaders(HttpResponse response) {
  response.headers.set('Access-Control-Allow-Origin', '*');
  response.headers.set('Access-Control-Allow-Methods', 'POST, OPTIONS');
  response.headers.set('Access-Control-Allow-Headers', 'Content-Type');
}
