import 'package:flutter/material.dart';

const phoneGreen = Color(0xFF197644);

class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, required this.icon, this.color});

  final String label;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = color ?? theme.colorScheme.outline;
    return Chip(
      avatar: Icon(icon, size: 16, color: tone),
      label: Text(label),
      backgroundColor: Color.alphaBlend(
        tone.withValues(alpha: .12),
        theme.colorScheme.surface,
      ),
      side: BorderSide.none,
      labelStyle: theme.textTheme.labelMedium,
    );
  }
}

class RoundAction extends StatelessWidget {
  const RoundAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          tooltip: label,
          isSelected: selected,
          style: IconButton.styleFrom(
            minimumSize: Size.square(color == null ? 56 : 72),
            backgroundColor: color,
            foregroundColor: color == scheme.error
                ? scheme.onError
                : color == null
                ? null
                : Colors.white,
          ),
          onPressed: onPressed,
          icon: Icon(icon),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class PhoneKeypad extends StatelessWidget {
  const PhoneKeypad({super.key, required this.onDigit});

  final ValueChanged<String> onDigit;

  static const _digits = '123456789*0#';
  static const _letters = [
    '',
    'ABC',
    'DEF',
    'GHI',
    'JKL',
    'MNO',
    'PQRS',
    'TUV',
    'WXYZ',
    '',
    '',
    '',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        for (var row = 0; row < 4; row++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var index = row * 3; index < row * 3 + 3; index++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Material(
                      color: theme.colorScheme.surfaceContainerHighest,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => onDigit(_digits[index]),
                        child: SizedBox.square(
                          dimension: 64,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                _digits[index],
                                style: theme.textTheme.headlineSmall,
                              ),
                              if (_letters[index].isNotEmpty)
                                Text(
                                  _letters[index],
                                  style: theme.textTheme.labelSmall,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
