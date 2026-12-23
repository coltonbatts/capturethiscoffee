import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/yellow_band.dart';

/// Only a person can say whether an interrupted label came out.
class StudioPrintQuestion extends StatelessWidget {
  const StudioPrintQuestion({super.key, required this.onAnswer});

  final Future<void> Function() onAnswer;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Headline('Did your last label come out?',
              style: CaptureType.cardTitle),
          const SizedBox(height: 4),
          const Text(
              'Check the printer. Nothing prints until you press Print.'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                    onPressed: onAnswer, child: const Text('Yes')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                    onPressed: onAnswer, child: const Text('No')),
              ),
            ],
          ),
        ],
      );
}
