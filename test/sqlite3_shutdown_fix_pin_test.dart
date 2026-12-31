// Quitting the app aborted it on macOS: at shutdown the Dart VM runs the
// native finalizers of the database's statements, and sqlite3 before 3.9.2
// could finalize a statement a second time (it released the handle before it
// detached the finalizer), which macOS stops with "pointer being freed was not
// allocated" (a crash report on every affected quit, in sqlite3_finalize on a
// DartWorker thread). 3.9.2 detaches first. The constraint and the locked
// version both have to stay at or above it.
import 'dart:convert';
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

/// The version [package] is locked at in the text of a pubspec.lock, or null.
/// Read line by line: a checkout on Windows has CRLF line endings.
String? _lockedVersion(String lock, String package) {
  final lines = const LineSplitter().convert(lock);
  final start = lines.indexWhere((l) => l.trimRight() == '  $package:');
  if (start < 0) return null;
  for (final line in lines.skip(start + 1)) {
    if (!line.startsWith('    ')) return null; // the next package begins
    final match = RegExp(r'^    version: "([^"]+)"').firstMatch(line.trimRight());
    if (match != null) return match.group(1);
  }
  return null;
}

/// The lower bound of the caret constraint on [package] in the text of a
/// pubspec.yaml, or null.
String? _caretBound(String yaml, String package) {
  for (final line in const LineSplitter().convert(yaml)) {
    final match = RegExp('^  $package: \\^(\\S+)\\s*(?:#.*)?\$').firstMatch(line);
    if (match != null) return match.group(1);
  }
  return null;
}

void main() {
  const fixed = (3, 9, 2);

  test('the locked sqlite3 is one that detaches a statement\'s finalizer before releasing it', () {
    final locked = _lockedVersion(File('pubspec.lock').readAsStringSync(), 'sqlite3');
    expect(locked, isNotNull, reason: 'sqlite3 is in pubspec.lock');
    expect(
      _atLeast(_version(locked!), fixed),
      isTrue,
      reason: 'sqlite3 $locked can crash the app as it quits: 3.9.2 is the first that does not',
    );
  });

  test('the pubspec does not allow an older one', () {
    final bound = _caretBound(File('pubspec.yaml').readAsStringSync(), 'sqlite3');
    expect(bound, isNotNull, reason: 'sqlite3 is a dependency with a caret constraint');
    expect(_atLeast(_version(bound!), fixed), isTrue, reason: '^$bound lets pub resolve a sqlite3 older than 3.9.2');
  });

  group('reading the files, whatever their line endings', () {
    const lock = '''
packages:
  path:
    dependency: "direct main"
    description:
      name: path
      sha256: 0123
      url: "https://pub.dev"
    source: hosted
    version: "1.9.1"
  sqlite3:
    dependency: "direct main"
    description:
      name: sqlite3
      sha256: 4567
      url: "https://pub.dev"
    source: hosted
    version: "3.9.5"
  string_scanner:
    dependency: transitive
    description:
      name: string_scanner
      sha256: 89ab
      url: "https://pub.dev"
    source: hosted
    version: "1.4.1"
''';
    const yaml = '''
dependencies:
  drift: ^2.35.0
  sqlite3: ^3.9.2
  path: ^1.9.1
''';

    for (final (name, eol) in [('LF', '\n'), ('CRLF (a Windows checkout)', '\r\n')]) {
      test('with $name', () {
        final lockText = lock.replaceAll('\n', eol);
        expect(_lockedVersion(lockText, 'sqlite3'), '3.9.5');
        expect(_lockedVersion(lockText, 'path'), '1.9.1', reason: 'the entry before it');
        expect(_lockedVersion(lockText, 'string_scanner'), '1.4.1', reason: 'the last entry');
        expect(_lockedVersion(lockText, 'drift'), isNull, reason: 'not locked');
        expect(_caretBound(yaml.replaceAll('\n', eol), 'sqlite3'), '3.9.2');
        expect(_caretBound(yaml.replaceAll('\n', eol), 'drift'), '2.35.0');
        expect(_caretBound(yaml.replaceAll('\n', eol), 'dio'), isNull, reason: 'not a dependency');
      });
    }

    test('an entry without a version line does not borrow the next one\'s', () {
      const broken = 'packages:\n  sqlite3:\n    dependency: "direct main"\n  other:\n    version: "9.9.9"\n';
      expect(_lockedVersion(broken, 'sqlite3'), isNull);
    });

    test('a constraint that is not a caret one is not read as one', () {
      expect(_caretBound('dependencies:\n  sqlite3: any\n', 'sqlite3'), isNull);
      expect(_caretBound('dependencies:\n  sqlite3: ">=3.9.2 <4.0.0"\n', 'sqlite3'), isNull);
      expect(_caretBound('dependencies:\n  sqlite3_flutter_libs: ^0.5.0\n', 'sqlite3'), isNull);
    });

    test('a comment after the constraint does not hide it', () {
      expect(_caretBound('dependencies:\n  sqlite3: ^3.9.2  # the fixed one\n', 'sqlite3'), '3.9.2');
      expect(_caretBound('dependencies:\r\n  sqlite3: ^3.9.2 # the fixed one\r\n', 'sqlite3'), '3.9.2');
    });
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
