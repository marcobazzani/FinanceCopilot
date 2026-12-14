// The composition sync asks the provider's pages with the identity the
// provider accepts from the plain client (a WebKit page, see
// kProviderClientUserAgent); the other sources keep theirs.
//
// Pinned bug: provider pages were asked as Chromium, which the provider
// refuses from a client without Chromium's TLS handshake: every fund page
// was refused, and the WebView fallback never returned a page on Windows.
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/market/composition_service.dart';
import 'package:finance_copilot/services/market/web_market_data_service.dart';

/// Answers every page with an empty document, recording each request.
class _Pages implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return ResponseBody.fromString(
      '<html></html>',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late AppDatabase db;
  late int broker;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    broker = await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Broker'));
  });
  tearDown(() => db.close());

  Future<void> holding(String isin) => db
      .into(db.assets)
      .insert(
        AssetsCompanion.insert(
          name: 'Holding',
          assetType: AssetType.stockEtf,
          valuationMethod: ValuationMethod.marketPrice,
          isin: Value(isin),
          intermediaryId: broker,
        ),
      );

  Future<List<RequestOptions>> sync() async {
    final provider = WebMarketDataService(
      db,
      jsFetchOverride: (url, domainId) async => {
        'instruments': [
          {
            'id': 1078584,
            'symbol': '0P0000CWZR',
            'exchange_short_name': 'Milan',
            'long_name': 'Fund',
            'type': 'fund',
            'link': '/funds/fund?cid=1078584',
          },
        ],
      },
    );
    addTearDown(provider.dispose);
    final pages = _Pages();
    await CompositionService(db, dio: Dio()..httpClientAdapter = pages, providerService: provider).syncCompositions();
    return pages.requests;
  }

  test("the provider's fund pages are asked as a WebKit page", () async {
    await holding('0P0000CWZR');

    final requests = await sync();

    final providerPages = requests.where((r) => r.uri.host == kProviderHost).toList();
    expect(providerPages, isNotEmpty);
    expect(providerPages.map((r) => r.headers['User-Agent']), everyElement(kProviderClientUserAgent));
  });

  test('the other sources are asked as before', () async {
    await holding('IE00B4L5Y983');

    final requests = await sync();

    final others = requests.where((r) => r.uri.host != kProviderHost).toList();
    expect(others, isNotEmpty);
    expect(others.map((r) => r.headers['User-Agent']), everyElement(isNot(kProviderClientUserAgent)));
  });
}
