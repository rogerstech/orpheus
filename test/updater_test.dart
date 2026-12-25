import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orpheus/services/updater.dart';

void main() {
  test('Windows update helper: waits, ends a lingering app, copies, always restarts, logs', () {
    final s = Updater.windowsHelper(
      work: r"C:\Users\Adam O'Neil\AppData\Local\Temp\orpheus-update",
      fresh: r"C:\Users\Adam O'Neil\AppData\Local\Temp\orpheus-update\new",
      appDir: r'D:\Portable Apps\Orpheus',
      exe: r'D:\Portable Apps\Orpheus\orpheus.exe',
      pid: 4321,
    );
    expect(s, contains("WaitForExit(15000)"));
    expect(s, contains('Stop-Process -Id 4321 -Force'));
    expect(s, contains(r"robocopy 'C:\Users\Adam O''Neil\AppData\Local\Temp\orpheus-update\new' 'D:\Portable Apps\Orpheus' /E"));
    expect(s, isNot(contains('/MIR')));
    expect(s, contains(r"Start-Process -FilePath 'D:\Portable Apps\Orpheus\orpheus.exe'"));
    expect(s, contains(r"update.log"));
    // optional: dump for a PowerShell syntax check (ORPHEUS_DUMP_HELPER=path)
    final dump = Platform.environment['ORPHEUS_DUMP_HELPER'];
    if (dump != null) File(dump).writeAsStringSync(s);
  });
}
