import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/books.dart';

/// Shows data as soon as it exists, keeping the previous value while a
/// dependency refreshes (no flashing spinners after every save).
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.builder});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    if (value.hasValue) return builder(value.requireValue);
    if (value.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Something went wrong:\n${value.error}', textAlign: TextAlign.center),
        ),
      );
    }
    return const Center(child: CircularProgressIndicator());
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 36,
              backgroundColor: cs.primaryContainer,
              child: Icon(icon, size: 36, color: cs.onPrimaryContainer),
            ),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant)),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(text,
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.2)),
            ),
            ?trailing,
          ],
        ),
      );
}

/// Balance with colour: green when the party owes us, red when we owe.
class BalanceText extends StatelessWidget {
  const BalanceText(this.balance, {super.key, this.style, this.showLabel = false});
  final double balance;
  final TextStyle? style;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final color = balance > 0.009
        ? AppColors.positive
        : balance < -0.009
            ? AppColors.negative
            : Theme.of(context).colorScheme.onSurfaceVariant;
    final label = balance > 0.009
        ? 'To collect'
        : balance < -0.009
            ? 'To pay'
            : 'Settled';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(inr(balance.abs()),
            style: (style ?? const TextStyle(fontWeight: FontWeight.w600)).copyWith(color: color)),
        if (showLabel)
          Text(label, style: TextStyle(fontSize: 11, color: color)),
      ],
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.color});
  final String label;
  final Color color;

  factory StatusPill.pay(PayStatus s) => switch (s) {
        PayStatus.paid => const StatusPill(label: 'Paid', color: AppColors.positive),
        PayStatus.partial => const StatusPill(label: 'Partial', color: AppColors.warning),
        PayStatus.unpaid => const StatusPill(label: 'Unpaid', color: AppColors.brand),
        PayStatus.overdue => const StatusPill(label: 'Overdue', color: AppColors.negative),
      };

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(label,
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
      );
}

class KeyValueRow extends StatelessWidget {
  const KeyValueRow(this.label, this.value,
      {super.key, this.bold = false, this.color, this.padding = const EdgeInsets.symmetric(vertical: 4)});
  final String label;
  final String value;
  final bool bold;
  final Color? color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        fontSize: bold ? 16 : 14,
        color: color);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}

/// Numeric text field that accepts decimals.
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    required this.label,
    this.prefix = '₹ ',
    this.onChanged,
    this.validator,
    this.autofocus = false,
    this.allowNegative = false,
    this.helper,
  });

  final TextEditingController controller;
  final String label;
  final String? prefix;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;
  final bool autofocus;
  final bool allowNegative;
  final String? helper;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        autofocus: autofocus,
        decoration: InputDecoration(labelText: label, prefixText: prefix, helperText: helper),
        keyboardType: TextInputType.numberWithOptions(decimal: true, signed: allowNegative),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(allowNegative ? r'[-0-9.,]' : r'[0-9.,]')),
        ],
        onChanged: onChanged,
        validator: validator,
      );
}

class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.allowClear = false,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool allowClear;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: value ?? DateTime.now(),
            firstDate: DateTime(2015),
            lastDate: DateTime(2100),
          );
          if (picked != null) onChanged(picked);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: allowClear && value != null
                ? IconButton(icon: const Icon(Icons.clear), onPressed: () => onChanged(null))
                : const Icon(Icons.calendar_today_outlined, size: 18),
          ),
          child: Text(value == null ? 'Not set' : dateFmt(value!)),
        ),
      );
}

Future<bool> confirmDialog(BuildContext context,
    {required String title, required String message, String confirm = 'Delete', bool destructive = true}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: AppColors.negative)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return ok ?? false;
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
}

/// Search box used at the top of lists.
class SearchBox extends StatelessWidget {
  const SearchBox({super.key, required this.hint, required this.onChanged, this.autofocus = false});
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextField(
        autofocus: autofocus,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)),
        ),
        onChanged: onChanged,
      );
}

/// Simple colored square icon used on tiles.
class TileIcon extends StatelessWidget {
  const TileIcon(this.icon, {super.key, this.color, this.size = 40});
  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: c, size: size * 0.55),
    );
  }
}

/// Initials avatar for parties.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar(this.name, {super.key, this.radius = 20});
  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    final initials = parts.isEmpty
        ? '?'
        : (parts.first[0] + (parts.length > 1 ? parts[1][0] : '')).toUpperCase();
    final palette = [
      const Color(0xFF1F4FD1), const Color(0xFF138A4B), const Color(0xFFB7791F),
      const Color(0xFF8E44AD), const Color(0xFFD03B3B), const Color(0xFF0E7C86),
    ];
    final color = palette[name.hashCode.abs() % palette.length];
    return CircleAvatar(
      radius: radius,
      backgroundColor: color.withValues(alpha: 0.15),
      child: Text(initials, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
    );
  }
}
