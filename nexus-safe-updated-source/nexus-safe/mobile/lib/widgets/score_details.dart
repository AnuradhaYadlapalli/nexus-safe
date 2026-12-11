import 'package:flutter/material.dart';

import '../models/models.dart';
import 'common.dart';

/// Explains a score: formula, weights, available factors, missing data.
class ScoreDetails extends StatelessWidget {
  const ScoreDetails({super.key, required this.score});

  final ScoreBreakdown score;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = score.score;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ScorePill(score: score, label: 'indicative'),
            const SizedBox(width: 12),
            Expanded(
              child: Text(score.label,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(score.summary, style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        Text(
          'Weight coverage ${score.confidence.round()}%. '
          'The score is the weighted mean of the factors that had data.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const Divider(height: 28),
        for (final factor in score.factors) FactorBar(factor: factor),
        if (score.missing.isNotEmpty) ...[
          Text('Missing information (not counted)',
              style: theme.textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final item in score.missing)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.remove_circle_outline,
                      size: 16, color: theme.colorScheme.outline),
                  const SizedBox(width: 6),
                  Expanded(
                    child:
                        Text(item, style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
        ],
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            value == null
                ? 'No score is shown because the available data is not enough. '
                    'Nexus Safe does not guess safety.'
                : score.disclaimer,
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
