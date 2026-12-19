// Cloudflare now and then challenges a client it lets through the rest of the
// time — requests from a datacenter network most of all: the same request
// asked again a moment later is answered. A plain request answered with a
// challenge is asked again (twice at most) before the session falls back to
// the WebView; every other answer is final, so that a refusal, a moved
// endpoint or a changed answer is never hidden behind tries.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/services/market/web_market_data_service.dart';

Map<String, dynamic> _swdaSearch() => jsonDecode(File('test/fixtures/instrument_search_swda.json').readAsStringSync()) as Map<String, dynamic>;

/// How the provider answers a request: with JSON, with a Cloudflare
/// challenge, or with a plain HTTP error of [status].
sealed class _Answer {
  const _Answer();
}

class _Json extends _Answer {
  const _Json();
}

class _Challenge extends _Answer {
  const _Challenge();
}

class _Status extends _Answer {
  final int status;
  const _Status(this.status);
}

/// A client answering its requests with [answers], in order (the last one
/// for every request after), recording them.
Dio _client(List<RequestOptions> requests, List<_Answer> answers) => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        requests.add(options);
        final answer = answers[requests.length - 1 < answers.length ? requests.length - 1 : answers.length - 1];
        switch (answer) {
          case _Json():
            handler.resolve(Response(requestOptions: options, statusCode: 200, data: _swdaSearch()));
          case _Challenge():
            handler.reject(
              DioException.badResponse(
                statusCode: 403,
                requestOptions: options,
                response: Response(
                  requestOptions: options,
                  statusCode: 403,
                  headers: Headers.fromMap({
                    'cf-mitigated': ['challenge'],
                    'content-type': ['text/html; charset=UTF-8'],
                  }),
                  data: '<!DOCTYPE html><html><head><title>Just a moment...</title></head></html>',
                ),
              ),
            );
          case _Status(:final status):
            handler.reject(
              DioException.badResponse(
                statusCode: status,
                requestOptions: options,
                response: Response(requestOptions: options, statusCode: status),
              ),
            );
        }
      },
    ),
  );

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  /// The service asking through [answers], with no pause between tries, and
  /// how many times it started the WebView's Cloudflare solve.
  (WebMarketDataService, List<RequestOptions>, int Function()) service(List<_Answer> answers) {
    final requests = <RequestOptions>[];
    var solves = 0;
    final svc = WebMarketDataService(
      db,
      dio: _client(requests, answers),
      solveHeadless: () async {
        solves++;
        return false;
      },
      challengeRetryPauses: const [Duration.zero, Duration.zero],
    );
    addTearDown(svc.dispose);
    return (svc, requests, () => solves);
  }

  test('challenged, then answered: the data come back without a WebView', () async {
    final (svc, requests, solves) = service(const [_Challenge(), _Challenge(), _Json()]);

    expect(await svc.search('SWDA'), isNotEmpty);
    expect(requests, hasLength(3), reason: 'asked again twice');
    expect(solves(), 0);
    expect(requests.map((r) => r.headers['User-Agent']).toSet(), {kProviderClientUserAgent}, reason: 'the same plain request every time');

    // The session still asks plainly: the challenge was not a refusal.
    expect(await svc.search('SWDA'), isNotEmpty);
    expect(requests, hasLength(4));
  });

  test('challenged on every try: after two more, the rest of the session goes through the WebView', () async {
    final (svc, requests, solves) = service(const [_Challenge()]);

    expect(await svc.search('SWDA'), isEmpty, reason: 'and the solve failed');
    expect(requests, hasLength(3), reason: 'the request, and two more tries');
    expect(solves(), 1);

    await svc.search('SWDA');
    expect(requests, hasLength(3), reason: 'no more plain requests this session');
  });

  for (final (what, answer) in [('a refusal with no challenge', 403), ('a moved endpoint', 404), ('a server error', 500)]) {
    test('$what is final: never asked again', () async {
      final (svc, requests, solves) = service([_Status(answer)]);

      expect(await svc.search('SWDA'), isEmpty);
      expect(requests, hasLength(1));
      expect(solves(), 1, reason: 'the session falls back to the WebView at once');
    });
  }

  test('isCloudflareChallenge: a 403 Cloudflare marks as a challenge, nothing else', () {
    final request = RequestOptions(path: '/');
    Response<Object?> response(int status, [Map<String, List<String>> headers = const {}]) =>
        Response(requestOptions: request, statusCode: status, headers: Headers.fromMap(headers));

    expect(
      WebMarketDataService.isCloudflareChallenge(
        response(403, {
          'cf-mitigated': ['challenge'],
        }),
      ),
      isTrue,
    );
    expect(WebMarketDataService.isCloudflareChallenge(response(403)), isFalse);
    expect(
      WebMarketDataService.isCloudflareChallenge(
        response(429, {
          'cf-mitigated': ['challenge'],
        }),
      ),
      isFalse,
    );
    expect(WebMarketDataService.isCloudflareChallenge(response(200)), isFalse);
    expect(WebMarketDataService.isCloudflareChallenge(null), isFalse);
  });

  test('the default pauses before asking a challenged request again', () {
    expect(WebMarketDataService.defaultChallengeRetryPauses, const [Duration(seconds: 1), Duration(seconds: 2)]);
  });
}
