part of 'assets_screen.dart';

class _AssetTile extends ConsumerWidget {
  final Asset asset;
  final AssetStats? stats;
  final double? convertedInvested;
  final double? marketValue;
  final bool hasNoMarketData;

  /// The asset's own return figures; null until they are known.
  final PillarPerformanceSnapshot? performance;
  final String baseCurrency;
  final String locale;
  final VoidCallback onTap;
  final AppStrings strings;
  final List<Intermediary> intermediaries;
  final void Function(int newIntermediaryId) onMove;

  const _AssetTile({
    required this.asset,
    required this.stats,
    this.convertedInvested,
    this.marketValue,
    this.hasNoMarketData = false,
    this.performance,
    required this.baseCurrency,
    required this.locale,
    required this.onTap,
    required this.strings,
    required this.intermediaries,
    required this.onMove,
  });

  /// The return line is for a position still held whose value the tile shows
  /// as known: a closed one has no money left in to measure a return against,
  /// and one without a market price (flagged "No market data") is valued at its
  /// buy price by the history, which would read as a return of exactly 0. An
  /// asset without a price, an exchange rate or a whole cost basis has no
  /// figures at all — the marks beside its value already say why.
  bool get _showsPerformance =>
      asset.isActive && marketValue != null && !hasNoMarketData && (stats?.totalQuantity ?? 0) != 0 && (performance?.hasFigures ?? false);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final amtFormat = fmt.amountFormat(locale);
    final qtyFormat = fmt.qtyFormat(locale);
    final dateFormat = fmt.monthYearFormat(locale);
    // Until the values have loaded, a missing one is not yet missing data.
    final valuesLoaded = ref.watch(assetMarketValuesProvider.select((v) => v.hasValue));
    // Converted to null: a buy has no rate to base for its day, so the cost
    // basis — and any gain against it — is unknown, and marked as such.
    final costBasisUnknown = ref.watch(
      convertedAssetStatsProvider.select((v) => v.value?.containsKey(asset.id) == true && v.value![asset.id] == null),
    );

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            const SizedBox(width: 28), // indent under group header
            // Asset icon
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: asset.isActive ? theme.colorScheme.primaryContainer : Colors.grey.shade200,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.pie_chart,
                size: 20,
                color: asset.isActive ? theme.colorScheme.onPrimaryContainer : Colors.grey,
              ),
            ),
            const SizedBox(width: 12),
            // Info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Name + ticker
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          asset.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: asset.isActive ? null : Colors.grey,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (asset.ticker != null) ...[
                        const SizedBox(width: 6),
                        Text(
                          asset.ticker!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  // Stats line
                  _buildStatsLine(context, dateFormat),
                  if (_showsPerformance) ...[
                    const SizedBox(height: 2),
                    PerformanceSummary(
                      s: strings,
                      locale: locale,
                      currency: currencySymbol(baseCurrency),
                      snapshot: performance,
                      style: _mutedStyle(theme),
                    ),
                  ],
                ],
              ),
            ),
            // Right side: market value, gain/loss, invested
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (marketValue != null) ...[
                  PrivacyText(
                    '${amtFormat.format(marketValue!)} ${currencySymbol(baseCurrency)}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: asset.isActive ? null : Colors.grey,
                    ),
                  ),
                  if (hasNoMarketData) ...[
                    const SizedBox(height: 2),
                    _buildNoMarketDataBadge(theme),
                  ] else if (convertedInvested != null && convertedInvested! > 0) ...[
                    const SizedBox(height: 2),
                    _buildGainLoss(theme, amtFormat),
                  ] else if (costBasisUnknown) ...[
                    const SizedBox(height: 2),
                    _buildCostBasisUnknownMark(theme),
                  ],
                ] else if (stats != null && (stats!.totalQuantity != 0 || stats!.totalInvested > 0)) ...[
                  // A position without a price or exchange rate has no known
                  // value: a dash, never the cost basis (it read as the market
                  // value in this slot) and no gain against it.
                  Text(
                    '—',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: asset.isActive ? null : Colors.grey,
                    ),
                  ),
                  if (asset.isActive && valuesLoaded) ...[
                    const SizedBox(height: 2),
                    _buildNoMarketDataBadge(theme),
                  ],
                ] else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      asset.currency,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (stats != null && stats!.totalQuantity != 0) ...[
                  const SizedBox(height: 2),
                  // `price x quantity`: the unit price is public market data and
                  // stays readable; only the quantity is masked, because with a
                  // public price it is what reveals the size of the position.
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (marketValue != null)
                        Text.rich(
                          TextSpan(
                            children: [
                              _unitPriceSpan(
                                amtFormat.format(marketValue! / stats!.totalQuantity),
                                theme.textTheme.labelSmall?.copyWith(color: Colors.grey),
                              ),
                              if (asset.currency != baseCurrency)
                                TextSpan(
                                  text: ' ${asset.currency}→${currencySymbol(baseCurrency)}',
                                  style: theme.textTheme.labelSmall?.copyWith(color: Colors.grey.shade400, fontSize: 10),
                                ),
                              TextSpan(
                                text: '  ×  ',
                                style: theme.textTheme.labelSmall?.copyWith(color: Colors.grey.shade400),
                              ),
                            ],
                          ),
                        ),
                      PrivacyText(
                        qtyFormat.format(stats!.totalQuantity),
                        style: theme.textTheme.labelSmall?.copyWith(color: Colors.grey),
                      ),
                    ],
                  ),
                ],
                if (!asset.isActive) ...[
                  const SizedBox(height: 2),
                  Text(strings.inactive, style: theme.textTheme.labelSmall?.copyWith(color: Colors.grey)),
                ],
              ],
            ),
            const SizedBox(width: 4),
            // Every asset has an intermediary: the menu offers no Unassigned.
            IntermediaryMoveMenu(intermediaries: intermediaries, current: asset.intermediaryId, onMove: (id) => onMove(id!)),
          ],
        ),
      ),
    );
  }

  /// The unit price of the `price × quantity` line. A manually valued asset
  /// has no public price: its unit price is its own revaluation per unit —
  /// position size — so it is masked like the quantity, unless its units are
  /// the money put in (a growth index then).
  InlineSpan _unitPriceSpan(String price, TextStyle? style) =>
      unitPriceIsPrivate(asset.valuationMethod, unitsAreMoney: stats?.unitsAreMoney ?? false)
      ? privacyFigureSpan(price, style: style)
      : TextSpan(text: price, style: style);

  /// Why the value is missing: no price or exchange rate.
  Widget _buildNoMarketDataBadge(ThemeData theme) => _mark(
    theme,
    icon: Icons.error_outline,
    label: strings.noMarketData,
    tooltip: strings.noMarketData,
    color: theme.colorScheme.error,
    bold: true,
  );

  /// In place of the gain when the cost basis is unknown: no gain is shown
  /// against part of what the position cost, and this says why.
  Widget _buildCostBasisUnknownMark(ThemeData theme) => _mark(
    theme,
    icon: Icons.info_outline,
    label: strings.costBasisUnknown,
    tooltip: strings.costBasisUnknownHint,
    color: theme.colorScheme.onSurfaceVariant,
  );

  /// A mark under the value: [label] after a small [icon], both in [color],
  /// explained by [tooltip].
  static Widget _mark(
    ThemeData theme, {
    required IconData icon,
    required String label,
    required String tooltip,
    required Color color,
    bool bold = false,
  }) => Tooltip(
    message: tooltip,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(color: color, fontWeight: bold ? FontWeight.w600 : null, fontSize: 11),
        ),
      ],
    ),
  );

  Widget _buildGainLoss(ThemeData theme, NumberFormat amtFormat) {
    final invested = convertedInvested!;
    final gain = marketValue! - invested;
    final pct = (gain / invested) * 100;
    final isPositive = gain >= 0;
    final color = isPositive ? Colors.green : Colors.red;
    final arrow = isPositive ? '\u25B2' : '\u25BC'; // ▲ ▼
    final style = theme.textTheme.labelSmall?.copyWith(
      color: color,
      fontWeight: FontWeight.w600,
      fontSize: 11,
    );
    // The gain in currency is position size (masked); the direction arrow and
    // the percentage describe shape and stay readable — the whole point of
    // privacy mode is that you can still see you are up 12% without showing
    // how much money that is.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$arrow ', style: style),
        PrivacyText(amtFormat.format(gain.abs()), style: style),
        Text(' (${NumberFormat('0.0', locale).format(pct.abs())}%)', style: style),
      ],
    );
  }

  /// The muted small text of the lines under the name.
  static TextStyle? _mutedStyle(ThemeData theme) => theme.textTheme.bodySmall?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
    fontSize: 12,
  );

  Widget _buildStatsLine(BuildContext context, DateFormat dateFormat) {
    final style = _mutedStyle(Theme.of(context));

    if (stats == null || stats!.eventCount == 0) {
      return Text(strings.noEventsYetShort, style: style);
    }

    final parts = <InlineSpan>[];

    // Event count
    parts.add(
      TextSpan(
        text: strings.nEvents(stats!.eventCount),
        style: style,
      ),
    );

    // Date range
    if (stats!.firstDate != null) {
      parts.add(
        TextSpan(
          text: '  ·  ${strings.sinceDate(dateFormat.format(stats!.firstDate!))}',
          style: style,
        ),
      );
    }
    if (stats!.lastDate != null) {
      parts.add(
        TextSpan(
          text: '  ·  ${strings.lastDate(dateFormat.format(stats!.lastDate!))}',
          style: style,
        ),
      );
    }

    return RichText(
      text: TextSpan(children: parts),
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
    );
  }
}

/// Pure helper extracted for testability.
///
/// Given the full set of search [results] returned for the user's query and
/// the [picked] result, return every other result describing the same
/// instrument (same description) whose exchange we know how to map to an
/// internal code. Falls back to `[picked]` when no siblings exist so the
/// caller always has at least one listing to render.
List<ProviderSearchResult> exchangeListingsFor(
  List<ProviderSearchResult> results,
  ProviderSearchResult picked,
) {
  final siblings = results.where((x) => x.description.isNotEmpty && x.description == picked.description && isKnownExchange(x.exchange)).toList();
  return siblings.isNotEmpty ? siblings : [picked];
}

// ──────────────────────────────────────────────
// Create Asset Dialog — two-step search flow
// ──────────────────────────────────────────────
