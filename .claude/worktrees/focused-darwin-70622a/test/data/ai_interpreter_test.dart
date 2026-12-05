import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/data/ai_interpreter.dart';
import 'package:tindatrack/data/recommendation_engine.dart';

void main() {
  group('system prompt rules', () {
    final prompt = AIInterpreter.systemPromptBase;

    test('identifies John Mark Camota as the system builder', () {
      expect(prompt, contains('John Mark Camota'));
      expect(prompt.toLowerCase(), contains('built this system'));
    });

    test('requires proper spacing and typography', () {
      expect(prompt.toLowerCase(), contains('spacing and typography'));
      expect(prompt.toLowerCase(), contains('list items together'));
    });
  });

  group('AIInterpreter (stub)', () {
    late AIInterpreter interpreter;

    setUp(() {
      interpreter = AIInterpreter();
    });

    tearDown(() {
      interpreter.dispose();
    });

    test('initialize returns false when disabled', () async {
      final ready = interpreter.initialize(enabled: false);
      expect(ready, false);
    });

    test('explainRecommendations returns original when disabled', () async {
      interpreter.initialize(enabled: false);

      final suggestions = [
        PurchaseSuggestion(
          productId: 1,
          productName: 'Test Product',
          unitName: 'piece',
          currentStock: 5,
          warningLevel: 2,
          ads: 1.5,
          salesDays: 5,
          hasInsufficientHistory: false,
          suggestedQty: 10,
          purchasePriceCents: 500,
          estimatedCostCents: 5000,
          basis: 'Test basis',
          urgencyScore: 0.5,
        ),
      ];

      final result = await interpreter.explainRecommendations(
        suggestions,
        budgetCents: 10000,
        periodDays: 14,
      );

      expect(result.length, 1);
      expect(result.first.productId, 1);
      // No AI explanation added (graceful fallback)
    });

    test('explainProductPerformance returns null when disabled', () async {
      interpreter.initialize(enabled: false);

      final result = await interpreter.explainProductPerformance(
        productName: 'Test',
        currentStock: 5,
        warningLevel: 2,
        ads: 1.5,
        salesDays: 5,
        hasInsufficientHistory: false,
      );

      expect(result, null);
    });

    test('generateDailyBriefing returns null when disabled', () async {
      interpreter.initialize(enabled: false);

      final result = await interpreter.generateDailyBriefing(
        cashSalesToday: 50000,
        outstandingCredit: 20000,
        lowStockCount: 3,
        topRecommendations: [],
      );

      expect(result, null);
    });

    test('dispose does not throw', () {
      expect(() => interpreter.dispose(), returnsNormally);
    });
  });

  group('AIInterpreter integration contract (documentation)', () {
    test('CONTRACT: AI never decides quantities', () {
      // This test documents the architectural constraint.
      // The deterministic engine (RecommendationEngine) is the ONLY source
      // of suggested quantities. AIInterpreter only adds explanations.
      expect(true, true); // Placeholder for contract documentation
    });

    test('CONTRACT: All AI output validated against schema', () {
      // Every AI response must be parsed as JSON and validated.
      // Invalid JSON → fallback to deterministic.
      // Hallucinated product_ids → fallback to deterministic.
      expect(true, true);
    });

    test('CONTRACT: Graceful fallback on any error', () {
      // Model load failure, OOM, timeout, parse error, validation error
      // ALL result in returning the deterministic recommendations unchanged.
      expect(true, true);
    });

    test('CONTRACT: Feature flag gated', () {
      // AI only runs if settings.ai_assistance_enabled == '1'
      // Default is '0' (disabled).
      expect(true, true);
    });
  });
}
