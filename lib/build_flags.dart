import 'dart:io';

import 'package:finance_copilot/utils/logger.dart';

final _log = getLogger('BuildFlags');

/// Launch default of the chart-editor debug tooling (History tab).
///
/// Read from the **process environment** (not `--dart-define`) so the same
/// release binary can be flipped between modes by setting `DEBUG_CHARTS=1`
/// in the shell before launching:
///
/// ```bash
/// open build/macos/Build/Products/Release/FinanceCopilot.app                 # off
/// DEBUG_CHARTS=1 open build/macos/.../FinanceCopilot.app                     # on
/// ```
///
/// This is only the default. A choice stored in the app config
/// ([kDebugChartsKey], set from Settings) overrides it until it is reset.
/// Whatever gates on the editor watches `debugChartsProvider`, which resolves
/// both; nothing else reads this getter.
///
/// Off semantics:
///   - editor UI hidden (edit/delete/reorder/restore/export)
///   - dashboard charts are the ones in `assets/default_charts.json`
///
/// On semantics:
///   - full editor restored, working on an in-memory copy of those charts
///   - the export button surfaces next to the other editor buttons
///
/// Mobile note: `Platform.environment` works on macOS/Linux/Windows desktop.
/// On Android/iOS the var is not set per app, so the default is off there; the
/// Settings switch is how the editor is turned on.
bool get debugChartsEnabled {
  if (!_envHasKey) return false;
  final raw = Platform.environment['DEBUG_CHARTS']!;
  if (raw.isEmpty) return false;
  final lower = raw.toLowerCase();
  return lower != '0' && lower != 'false' && lower != 'no';
}

bool get _envHasKey => Platform.environment.containsKey('DEBUG_CHARTS');

/// AppConfigs key of the chart-editor choice the user stored. Absent means no
/// choice: the launch default ([debugChartsEnabled]) applies.
const kDebugChartsKey = 'DEBUG_CHARTS';

/// The choice stored under [kDebugChartsKey] — [stored], `'true'` or `'false'` —
/// or null when none is stored. A value that is neither is no choice either,
/// with a warning: a setting that stopped applying shows in the log instead of
/// silently becoming the default.
bool? parseStoredDebugCharts(String? stored) {
  switch (stored) {
    case null:
      return null;
    case 'true':
      return true;
    case 'false':
      return false;
    default:
      _log.warning('$kDebugChartsKey "$stored" is neither true nor false: the launch default applies');
      return null;
  }
}
