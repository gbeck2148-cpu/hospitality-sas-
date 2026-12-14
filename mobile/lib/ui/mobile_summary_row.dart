import 'package:flutter/material.dart';

import 'mobile_theme.dart';

class MobileSummaryRow extends StatelessWidget {
  const MobileSummaryRow({
    super.key,
    required this.label,
    required this.value,
    this.padding = const EdgeInsets.symmetric(vertical: MobileSpacing.tight),
    this.labelStyle = const TextStyle(color: MobilePalette.mutedText),
  });

  final String label;
  final Widget value;
  final EdgeInsetsGeometry padding;
  final TextStyle labelStyle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final labelText = Text(label, style: labelStyle);

        if (constraints.maxWidth < MobileLayout.summaryRowStackBreakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              labelText,
              const SizedBox(height: MobileSpacing.xxs),
              value,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(flex: 2, child: labelText),
            const SizedBox(width: MobileSpacing.sm),
            Expanded(flex: 3, child: value),
          ],
        );
      },
    ),
  );
}
