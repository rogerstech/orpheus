import 'package:flutter_test/flutter_test.dart';
import 'package:orpheus/services/updater.dart';

void main() {
  test('version comparison', () {
    expect(Updater.isNewer('1.3.0', '1.2.0'), isTrue);
    expect(Updater.isNewer('1.2.10', '1.2.9'), isTrue);
    expect(Updater.isNewer('2.0', '1.9.9'), isTrue);
    expect(Updater.isNewer('1.2.0', '1.2.0'), isFalse);
    expect(Updater.isNewer('1.2.0', '1.3.0'), isFalse);
    expect(Updater.isNewer('1.3.0+7', '1.3.0'), isFalse); // build numbers don't count
  });
}
