import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/sorta_models.dart';

abstract interface class PlasticClassifier {
  bool get isConfigured;

  Future<List<PlasticDetection>> classify(String imagePath);
}

class PlasticClassifierUnavailableException implements Exception {
  const PlasticClassifierUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

class UnconfiguredPlasticClassifier implements PlasticClassifier {
  const UnconfiguredPlasticClassifier();

  @override
  bool get isConfigured => false;

  @override
  Future<List<PlasticDetection>> classify(String _) async {
    throw const PlasticClassifierUnavailableException(
      'Plastic recognition is unavailable until a licensed model is installed.',
    );
  }
}

class HuggingFacePlasticClassifier implements PlasticClassifier {
  const HuggingFacePlasticClassifier();

  static const _host = 'kalkidanalayu-plastic-classification.hf.space';
  static const _minimumScore = 0.6;
  static const _requestTimeout = Duration(seconds: 60);
  static const _inferenceTimeout = Duration(minutes: 3);

  static final _scorePattern = RegExp(
    r'([^\n:]+):\s*([0-9]+(?:\.[0-9]+)?)\s*%',
  );

  @override
  bool get isConfigured => true;

  @override
  Future<List<PlasticDetection>> classify(String imagePath) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final imageBytes = await File(imagePath).readAsBytes();
      final request = await client
          .postUrl(Uri.https(_host, 'gradio_api/call/predict'))
          .timeout(_requestTimeout);
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'data': [
            {
              'url': 'data:image/jpeg;base64,${base64Encode(imageBytes)}',
              'orig_name': 'scan.jpg',
              'size': imageBytes.length,
              'mime_type': 'image/jpeg',
              'is_stream': false,
              'meta': {'_type': 'gradio.FileData'},
            },
          ],
        }),
      );

      final response = await request.close().timeout(_requestTimeout);
      final responseBody = await utf8.decoder
          .bind(response)
          .join()
          .timeout(_requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const PlasticClassifierUnavailableException(
          'The free model service is unavailable. Try again later.',
        );
      }

      final submission = jsonDecode(responseBody);
      if (submission is! Map || submission['event_id'] is! String) {
        throw const PlasticClassifierUnavailableException(
          'The free model returned an unexpected response.',
        );
      }

      final output = await _waitForResult(
        client,
        submission['event_id'] as String,
      );
      final detection = parsePrediction(output);
      return detection == null ? const [] : [detection];
    } on PlasticClassifierUnavailableException {
      rethrow;
    } on TimeoutException {
      throw const PlasticClassifierUnavailableException(
        'The free model is taking too long or is asleep. Try again later.',
      );
    } on IOException {
      throw const PlasticClassifierUnavailableException(
        'Could not reach the free model service. Check your internet connection and try again.',
      );
    } on FormatException {
      throw const PlasticClassifierUnavailableException(
        'The free model returned an unreadable response.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<Object?> _waitForResult(HttpClient client, String eventId) async {
    final request = await client
        .getUrl(Uri.https(_host, 'gradio_api/call/predict/$eventId'))
        .timeout(_requestTimeout);
    request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
    final response = await request.close().timeout(_requestTimeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await utf8.decoder.bind(response).join().timeout(_requestTimeout);
      throw const PlasticClassifierUnavailableException(
        'The free model could not return a prediction. Try again later.',
      );
    }

    String? event;
    await for (final line
        in utf8.decoder
            .bind(response)
            .transform(const LineSplitter())
            .timeout(_inferenceTimeout)) {
      if (line.startsWith('event: ')) {
        event = line.substring('event: '.length);
      } else if (line.startsWith('data: ')) {
        final data = jsonDecode(line.substring('data: '.length));
        if (event == 'error') {
          throw const PlasticClassifierUnavailableException(
            'The free model failed to classify this image.',
          );
        }
        if (event == 'complete') {
          final outputs = data is Map ? data['data'] : null;
          if (outputs is List && outputs.isNotEmpty) {
            return outputs.first;
          }
          throw const PlasticClassifierUnavailableException(
            'The free model returned no prediction.',
          );
        }
      }
    }

    throw const PlasticClassifierUnavailableException(
      'The free model connection closed before returning a prediction.',
    );
  }

  static PlasticDetection? parsePrediction(Object? output) {
    final scores = <String, double>{};

    void parseTextScores(String text) {
      for (final match in _scorePattern.allMatches(text)) {
        final label = match.group(1)?.trim();
        final score = double.tryParse(match.group(2) ?? '');
        if (label != null &&
            label.isNotEmpty &&
            score != null &&
            score >= 0 &&
            score <= 100) {
          scores[label] = score / 100;
        }
      }
    }

    if (output is String) {
      parseTextScores(output);
    } else if (output is Map) {
      final label = output['label'];
      if (label is String) parseTextScores(label);

      final confidences = output['confidences'];
      if (confidences is List) {
        for (final confidence in confidences) {
          if (confidence is Map && confidence['label'] is String) {
            final score = _normalizeScore(confidence['confidence']);
            if (score != null) {
              scores[(confidence['label'] as String).trim()] = score;
            }
          }
        }
      } else {
        for (final entry in output.entries) {
          if (entry.key is String) {
            final score = _normalizeScore(entry.value);
            if (score != null) scores[(entry.key as String).trim()] = score;
          }
        }
      }
    }

    if (scores.isEmpty) {
      throw const PlasticClassifierUnavailableException(
        'The free model returned no readable class scores.',
      );
    }

    final topScore = scores.entries.reduce(
      (a, b) => a.value >= b.value ? a : b,
    );
    if (topScore.value < _minimumScore) return null;

    return PlasticDetection(
      object: 'Plastic item',
      material: topScore.key,
      count: 1,
      confidence: topScore.value,
    );
  }

  static double? _normalizeScore(Object? value) {
    final score = value is num
        ? value.toDouble()
        : value is String
        ? double.tryParse(value.replaceAll('%', '').trim())
        : null;
    if (score == null || !score.isFinite || score < 0 || score > 100) {
      return null;
    }
    return score > 1 ? score / 100 : score;
  }
}
