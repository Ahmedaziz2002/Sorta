import 'package:flutter_test/flutter_test.dart';
import 'package:sorta_mobile/services/plastic_classifier.dart';

void main() {
  test(
    'unconfigured classifier is unavailable and returns no fake result',
    () async {
      const classifier = UnconfiguredPlasticClassifier();

      expect(classifier.isConfigured, isFalse);
      await expectLater(
        classifier.classify('unused.jpg'),
        throwsA(isA<PlasticClassifierUnavailableException>()),
      );
    },
  );

  test('hosted prediction selects its highest class score', () {
    final detection = HuggingFacePlasticClassifier.parsePrediction(
      'HDPE: 31.5%\nPET: 68.5%\nPP: 0.0%',
    )!;

    expect(detection.material, 'PET');
    expect(detection.confidence, closeTo(0.685, 0.0001));
    expect(detection.count, 1);
  });

  test('hosted Label output map selects the highest confidence', () {
    final detection = HuggingFacePlasticClassifier.parsePrediction({
      'label': 'PET',
      'confidences': [
        {'label': 'HDPE', 'confidence': 0.4},
        {'label': 'PET', 'confidence': 0.6},
      ],
    })!;

    expect(detection.material, 'PET');
    expect(detection.confidence, 0.6);
  });

  test(
    'hosted prediction rejects low scores and the model has no unknown class',
    () {
      final detection = HuggingFacePlasticClassifier.parsePrediction({
        'label': 'HDPE: 29.64%\nLDPA: 7.37%\nPET: 19.95%\nPP: 43.04%',
        'confidences': null,
      });

      expect(detection, isNull);
    },
  );

  test('hosted prediction rejects responses without class scores', () {
    expect(
      () => HuggingFacePlasticClassifier.parsePrediction('No prediction'),
      throwsA(isA<PlasticClassifierUnavailableException>()),
    );
  });
}
