import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/features/live/channel_logos.dart';

void main() {
  test('Dateiname → Schlüssel', () {
    expect(ChannelLogoIndex.keyForFile('das-erste-de.png'), 'daserste');
    expect(ChannelLogoIndex.keyForFile('pro-7-de.png'), 'pro7');
    expect(ChannelLogoIndex.keyForFile('bbc-one-uk.png'), 'bbcone');
  });

  test('Sendernamen finden Ersatzlogo', () {
    final index = ChannelLogoIndex.fromListing({
      'germany': ['das-erste-de.png', 'zdf-de.png', 'rtl-de.png', 'mosaic.png', 'sport1-de.png'],
      'austria': ['zdf-at.png', 'orf-1-at.png'],
    });
    expect(index.lookup('DE: Das Erste HD'), endsWith('/germany/das-erste-de.png'));
    expect(index.lookup('[DE] ZDF FHD'), endsWith('/germany/zdf-de.png'));
    expect(index.lookup('RTL Deutschland'), endsWith('/germany/rtl-de.png'));
    expect(index.lookup('AT | ORF 1'), endsWith('/austria/orf-1-at.png'));
    expect(index.lookup('Unbekannter Sender'), isNull);
    expect(index.length, 5);
  });
}
