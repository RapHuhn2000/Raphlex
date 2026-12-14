import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/features/update/update_service.dart';

void main() {
  AppVersion v(String s) => AppVersion.tryParse(s)!;

  test('Versionen vergleichen', () {
    expect(v('v1.2.0') > v('1.1.9'), isTrue);
    expect(v('1.0.0') > v('1.0.0-beta.2'), isTrue);
    expect(v('1.0.0-beta.10') > v('1.0.0-beta.2'), isTrue);
    expect(v('1.0.0') > v('0.0.0-ci.42'), isTrue);
    expect(v('1.0.0+5').compareTo(v('1.0.0')), 0);
    expect(AppVersion.tryParse('abc'), isNull);
  });

  test('Release-JSON', () {
    final r = ReleaseInfo.fromJson({
      'tag_name': 'v1.0.0',
      'html_url': 'https://github.com/RapHuhn2000/Raphlex/releases/tag/v1.0.0',
      'body': 'Neu',
      'assets': [
        {
          'name': 'Raphlex-1.0.0-android-arm64-v8a.apk',
          'browser_download_url': 'https://example.invalid/a.apk',
          'size': 10,
        },
      ],
    })!;
    expect(r.version.toString(), '1.0.0');
    expect(r.assets.single.name, endsWith('arm64-v8a.apk'));
  });
}
