import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/features/sharing/share_actions.dart';
import 'package:apexbooks/ui/charts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('WhatsApp numbers get the India prefix', () {
    expect(waPhone('98765 43210'), '919876543210');
    expect(waPhone('+91-98765-43210'), '919876543210');
    expect(waPhone('09876543210'), '919876543210');
    expect(waPhone('12345'), '');
    expect(whatsAppUri(phone: '9876543210', message: 'Hi').toString(),
        'https://wa.me/919876543210?text=Hi');
  });

  test('chart axes use lakh and crore', () {
    expect(compactInr(950), '₹950');
    expect(compactInr(12500), '₹13K');
    expect(compactInr(250000), '₹2.5L');
    expect(compactInr(31000000), '₹3.1Cr');
  });

  test('light and dark themes build with Inter', () {
    expect(AppTheme.light().textTheme.bodyMedium?.fontFamily, 'Inter');
    expect(AppTheme.dark().colorScheme.brightness.name, 'dark');
  });
}
