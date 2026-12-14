import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/ui/widgets/category_panel.dart';

void main() {
  test('Kategorienamen werden lesbar', () {
    final names = [
      'DE - ²¹⁶⁰ᵖ DV ᴴᴰᴿ¹⁰/PLUS',
      'DE - FILME 1940/2024',
      'DE - FILME ⁴ᴷ ³⁸⁴⁰ᵖ',
      'DE - KINDER FILME',
      'DE - ANIME FILME',
    ];
    final prefix = commonCategoryPrefix(names);
    expect(prefix, 'DE');
    expect(names.map((n) => cleanCategoryName(n, prefix: prefix)).toList(), [
      '2160p DV HDR10/PLUS',
      'FILME 1940/2024',
      'FILME 4K 3840p',
      'KINDER FILME',
      'ANIME FILME',
    ]);
  });

  test('Gemischte Länder behalten ihr Kürzel', () {
    final names = ['DE - Sport', 'AT - Sport', 'CH - Sport', 'DE - News'];
    expect(commonCategoryPrefix(names), isNull);
    expect(cleanCategoryName('AT - Sport'), 'AT - Sport');
  });
}
