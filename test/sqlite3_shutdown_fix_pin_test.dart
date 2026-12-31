// Quitting the app aborted it on macOS: at shutdown the Dart VM runs the
// native finalizers of the database's statements, and sqlite3 before 3.9.2
// could finalize a statement a second time (it released the handle before it
// detached the finalizer), which macOS stops with "pointer being freed was not
// allocated" (a crash report on every affected quit, in sqlite3_finalize on a
// DartWorker thread). 3.9.2 detaches first. The constraint and the locked
// version both have to stay at or above it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

(int, int, int) _version(String text) {
  final parts = text.split('.').map((p) => int.parse(p.split(RegExp(r'[-+]')).first)).toList();
  return (parts[0], parts[1], parts[2]);
}

bool _atLeast((int, int, int) v, (int, int, int) min) => v.$1 != min.$1
    ? v.$1 > min.$1
    : v.$2 != min.$2
    ? v.$2 > min.$2
    : v.$3 >= min.$3;

void main() {
  const fixed = (3, 9, 2);

  test('the locked sqlite3 is one that detaches a statement\'s finalizer before releasing it', () {
    final lock = File('pubspec.lock').readAsStringSync();
    final entry = RegExp(r'^  sqlite3:\n(?:    .*\n)*?    version: "([^"]+)"', multiLine: true).firstMatch(lock);
    expect(entry, isNotNull, reason: 'sqlite3 is in pubspec.lock');
    final locked = _version(entry!.group(1)!);
    expect(_atLeast(locked, fixed), isTrue, reason: 'sqlite3 ${entry.group(1)} can crash the app as it quits: 3.9.2 is the first that does not');
  });

  test('the pubspec does not allow an older one', () {
    final spec = File('pubspec.yaml').readAsStringSync();
    final constraint = RegExp(r'^  sqlite3: \^(\S+)', multiLine: true).firstMatch(spec);
    expect(constraint, isNotNull, reason: 'sqlite3 is a dependency with a caret constraint');
    expect(
      _atLeast(_version(constraint!.group(1)!), fixed),
      isTrue,
      reason: '^${constraint.group(1)} lets pub resolve a sqlite3 older than 3.9.2',
    );
  });

  test('the comparison knows its versions', () {
    expect(_atLeast((3, 9, 2), fixed), isTrue);
    expect(_atLeast((3, 9, 5), fixed), isTrue);
    expect(_atLeast((3, 10, 0), fixed), isTrue);
    expect(_atLeast((4, 0, 0), fixed), isTrue);
    expect(_atLeast((3, 9, 1), fixed), isFalse);
    expect(_atLeast((3, 6, 0), fixed), isFalse);
    expect(_atLeast((2, 99, 99), fixed), isFalse);
    expect(_version('3.9.5'), (3, 9, 5));
    expect(_version('3.9.5+1'), (3, 9, 5));
  });
}
