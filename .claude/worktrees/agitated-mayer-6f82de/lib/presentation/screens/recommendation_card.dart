import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../data/recommendation_engine.dart' show PurchaseSuggestion;
import 'store_helpers.dart';

class RecommendationCard extends StatelessWidget {
  final PurchaseSuggestion suggestion;
  final bool showAiArea;

  const RecommendationCard({
    super.key,
    required this.suggestion,
    required this.showAiArea,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    suggestion.productName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (suggestion.wasAdjusted)
                  const Chip(
                    avatar: Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 16,
                    ),
                    label: Text('Budget adjusted'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Suggested order: ${suggestion.effectiveQty} ${suggestion.unitName}',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Estimated cost ${peso(suggestion.effectiveCostCents)} · '
              'Stock ${suggestion.currentStock} · reorder at ${suggestion.warningLevel}',
            ),
            const SizedBox(height: 8),
            Text('Calculation: ${suggestion.basis}'),
            if (suggestion.hasInsufficientHistory) ...[
              const SizedBox(height: 4),
              const Text(
                'Limited sales history; treat this estimate with extra care.',
                style: TextStyle(color: AppTheme.accentOrange),
              ),
            ],
            if (showAiArea) ...[
              const Divider(height: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.auto_awesome_outlined, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      suggestion.aiExplanation ?? 'The stock and sales calculation is shown above. An AI explanation is unavailable right now.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

