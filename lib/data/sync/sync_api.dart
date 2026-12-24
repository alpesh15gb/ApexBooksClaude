import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Where the ApexBooks server is.
///
/// Builds can set it with `--dart-define=APEX_SERVER=https://example.com`.
/// Otherwise the web app on apexbooks.in talks to its own site, and every
/// other build (apexbooks.vercel.app, phone, desktop) talks to apexbooks.in.
String defaultServerUrl() {
  const defined = String.fromEnvironment('APEX_SERVER');
  if (defined.isNotEmpty) return defined;
  if (kIsWeb) {
    final host = Uri.base.host;
    if (host == 'apexbooks.in' || host == 'www.apexbooks.in' || host == 'localhost' || host == '127.0.0.1') {
      return Uri.base.origin;
    }
  }
  return 'https://apexbooks.in';
}

/// A short name for this device, kept on the server with each upload.
String deviceLabel() {
  if (kIsWeb) return 'Web browser';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'Android',
    TargetPlatform.iOS => 'iPhone or iPad',
    TargetPlatform.windows => 'Windows',
    TargetPlatform.macOS => 'Mac',
    TargetPlatform.linux => 'Linux',
    _ => 'Device',
  };
}

/// The server said no. [message] is written for people to read.
class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, [this.body = const {}]);
  final int status;
  final String code;
  final String message;
  final Map<String, dynamic> body;

  bool get signedOut => status == 401;

  @override
  String toString() => message;
}

/// The server couldn't be reached (no internet, or the server is down).
class OfflineException implements Exception {
  OfflineException([this.cause]);
  final Object? cause;

  @override
  String toString() => "Couldn't reach the ApexBooks server. Check your internet connection.";
}

class SyncUser {
  const SyncUser({required this.id, required this.email, this.name = ''});
  final String id;
  final String email;
  final String name;

  factory SyncUser.fromJson(Map<String, dynamic> j) =>
      SyncUser(id: j['id'] as String, email: j['email'] as String, name: (j['name'] as String?) ?? '');

  Map<String, dynamic> toJson() => {'id': id, 'email': email, 'name': name};
}

class RemoteCompany {
  const RemoteCompany({
    required this.id,
    required this.name,
    required this.gstin,
    required this.version,
    this.updatedBy = '',
    this.format = 1,
  });
  final String id;
  final String name;
  final String gstin;
  final int version;

  /// Format of the app's data in the books on the server.
  final int format;
  final String updatedBy;

  factory RemoteCompany.fromJson(Map<String, dynamic> j) => RemoteCompany(
    id: j['id'] as String,
    name: (j['name'] as String?) ?? '',
    gstin: (j['gstin'] as String?) ?? '',
    version: (j['version'] as num?)?.toInt() ?? 0,
    updatedBy: (j['updatedBy'] as String?) ?? '',
    format: (j['format'] as num?)?.toInt() ?? 1,
  );
}

/// An older copy of a company's books that the server still has.
class ServerCopy {
  const ServerCopy({
    required this.id,
    required this.version,
    required this.at,
    this.device = '',
    this.replaced = false,
    this.format = 1,
  });
  final int id;
  final int version;
  final DateTime at;

  /// The device that sent it.
  final String device;

  /// Set aside when two devices had changed the books and the user kept the
  /// other copy.
  final bool replaced;
  final int format;

  factory ServerCopy.fromJson(Map<String, dynamic> j) => ServerCopy(
    id: (j['id'] as num).toInt(),
    version: (j['version'] as num?)?.toInt() ?? 0,
    at: DateTime.parse(j['createdAt'] as String).toLocal(),
    device: (j['device'] as String?) ?? '',
    replaced: j['kind'] == 'conflict',
    format: (j['format'] as num?)?.toInt() ?? 1,
  );
}

/// The account's companies, and the ids of those deleted from it (so a
/// device still holding one removes it instead of uploading it again).
class CompanyList {
  const CompanyList(this.companies, [this.deleted = const {}]);
  final List<RemoteCompany> companies;
  final Set<String> deleted;
}

class SignInResult {
  const SignInResult(this.token, this.user);
  final String token;
  final SyncUser user;
}

class ServerConfig {
  const ServerConfig({required this.signup, required this.signupNeedsCode});
  final bool signup;
  final bool signupNeedsCode;
}

/// The books another device uploaded, or a refusal because another device
/// uploaded first ([clashVersion]).
class UploadResult {
  const UploadResult.ok(RemoteCompany this.company) : clashVersion = null;
  const UploadResult.clash(int this.clashVersion) : company = null;
  final RemoteCompany? company;
  final int? clashVersion;
}

/// Talks to the ApexBooks server. Every call can throw [ApiException] or
/// [OfflineException].
abstract class SyncApi {
  Future<ServerConfig> config();
  Future<SignInResult> signUp({required String email, required String password, String name = '', String code = ''});
  Future<SignInResult> signIn({required String email, required String password});
  Future<void> signOut(String token);

  /// Sets a new password and signs the account out on every other device.
  /// Returns how many other sign-ins ended.
  Future<int> changePassword(String token, {required String current, required String password});

  /// Signs the account out on every device but this one.
  Future<int> signOutOthers(String token);
  Future<CompanyList> companies(String token);
  Future<RemoteCompany> company(String token, String id);
  Future<RemoteCompany> createCompany(String token, {required String name, required String gstin});

  /// Deletes the company and every copy of its books from the server.
  Future<void> deleteCompany(String token, String id);

  /// Null when the company has no books on the server yet.
  Future<(int, Uint8List)?> download(String token, String id);
  Future<UploadResult> upload(
    String token,
    String id, {
    required int base,
    required Uint8List data,
    required String name,
    required String gstin,
    required int format,
  });
  Future<void> uploadConflictCopy(String token, String id, Uint8List data, {required int format});

  /// The copies of a company's books the server keeps, newest first.
  Future<List<ServerCopy>> history(String token, String id);
  Future<Uint8List> oldCopy(String token, String id, int copyId);
}

class HttpSyncApi implements SyncApi {
  HttpSyncApi(String baseUrl, {http.Client? client, this.timeout = const Duration(seconds: 45)})
    : base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl,
      _client = client ?? http.Client();

  final String base;
  final http.Client _client;
  final Duration timeout;

  Uri _u(String path, [Map<String, String>? q]) => Uri.parse('$base/api$path').replace(queryParameters: q);

  Map<String, String> _headers(String? token, {bool json = false}) => {
    if (token != null) 'Authorization': 'Bearer $token',
    if (json) 'Content-Type': 'application/json',
    'X-Device': deviceLabel(),
  };

  Future<http.Response> _send(Future<http.Response> Function() call) async {
    final http.Response r;
    try {
      r = await call().timeout(timeout);
    } on TimeoutException catch (e) {
      throw OfflineException(e);
    } on http.ClientException catch (e) {
      throw OfflineException(e);
    } catch (e) {
      // Socket errors on mobile and desktop.
      if (e.runtimeType.toString().contains('Socket') || e.runtimeType.toString().contains('Handshake')) {
        throw OfflineException(e);
      }
      rethrow;
    }
    if (r.statusCode >= 200 && r.statusCode < 300) return r;
    Map<String, dynamic> body = const {};
    try {
      final decoded = jsonDecode(utf8.decode(r.bodyBytes));
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {}
    // Another device uploaded first: the caller handles it.
    if (r.statusCode == 409 && body['error'] == 'version_clash') return r;
    if (body.isEmpty && (r.statusCode == 502 || r.statusCode == 503 || r.statusCode == 504 || r.statusCode == 404)) {
      // A proxy answered, not the server: treat it as unreachable.
      throw OfflineException('HTTP ${r.statusCode}');
    }
    throw ApiException(
      r.statusCode,
      (body['error'] as String?) ?? 'http_${r.statusCode}',
      (body['message'] as String?) ?? 'The server answered with an error (${r.statusCode}).',
      body,
    );
  }

  Map<String, dynamic> _json(http.Response r) => jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;

  @override
  Future<ServerConfig> config() async {
    final j = _json(await _send(() => _client.get(_u('/config'), headers: _headers(null))));
    return ServerConfig(signup: j['signup'] == true, signupNeedsCode: j['signupNeedsCode'] == true);
  }

  SignInResult _session(http.Response r) {
    final j = _json(r);
    return SignInResult(j['token'] as String, SyncUser.fromJson(j['user'] as Map<String, dynamic>));
  }

  @override
  Future<SignInResult> signUp({
    required String email,
    required String password,
    String name = '',
    String code = '',
  }) async => _session(
    await _send(
      () => _client.post(
        _u('/auth/signup'),
        headers: _headers(null, json: true),
        body: jsonEncode({'email': email, 'password': password, 'name': name, 'code': code}),
      ),
    ),
  );

  @override
  Future<SignInResult> signIn({required String email, required String password}) async => _session(
    await _send(
      () => _client.post(
        _u('/auth/login'),
        headers: _headers(null, json: true),
        body: jsonEncode({'email': email, 'password': password}),
      ),
    ),
  );

  @override
  Future<void> signOut(String token) async {
    await _send(() => _client.post(_u('/auth/logout'), headers: _headers(token)));
  }

  @override
  Future<int> changePassword(String token, {required String current, required String password}) async {
    final j = _json(await _send(() => _client.post(
          _u('/auth/password'),
          headers: _headers(token, json: true),
          body: jsonEncode({'current': current, 'password': password}),
        )));
    return (j['signedOut'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<int> signOutOthers(String token) async {
    final j = _json(await _send(() => _client.post(_u('/auth/logout-others'), headers: _headers(token))));
    return (j['signedOut'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<CompanyList> companies(String token) async {
    final j = _json(await _send(() => _client.get(_u('/companies'), headers: _headers(token))));
    return CompanyList(
      [for (final c in j['companies'] as List) RemoteCompany.fromJson(c as Map<String, dynamic>)],
      {for (final id in (j['deleted'] as List?) ?? const []) id as String},
    );
  }

  @override
  Future<void> deleteCompany(String token, String id) async {
    await _send(() => _client.delete(_u('/companies/$id'), headers: _headers(token)));
  }

  @override
  Future<RemoteCompany> company(String token, String id) async {
    final j = _json(await _send(() => _client.get(_u('/companies/$id'), headers: _headers(token))));
    return RemoteCompany.fromJson(j['company'] as Map<String, dynamic>);
  }

  @override
  Future<RemoteCompany> createCompany(String token, {required String name, required String gstin}) async {
    final j = _json(
      await _send(
        () => _client.post(
          _u('/companies'),
          headers: _headers(token, json: true),
          body: jsonEncode({'name': name, 'gstin': gstin}),
        ),
      ),
    );
    return RemoteCompany.fromJson(j['company'] as Map<String, dynamic>);
  }

  @override
  Future<(int, Uint8List)?> download(String token, String id) async {
    final r = await _send(() => _client.get(_u('/companies/$id/snapshot'), headers: _headers(token)));
    if (r.statusCode == 204) return null;
    return (int.parse(r.headers['x-version'] ?? '0'), r.bodyBytes);
  }

  @override
  Future<UploadResult> upload(
    String token,
    String id, {
    required int base,
    required Uint8List data,
    required String name,
    required String gstin,
    required int format,
  }) async {
    final r = await _send(
      () => _client.put(
        _u('/companies/$id/snapshot', {
          'base': '$base',
          'format': '$format',
          'name': name,
          'gstin': gstin,
        }),
        headers: {..._headers(token), 'Content-Type': 'application/octet-stream'},
        body: data,
      ),
    );
    final j = _json(r);
    if (r.statusCode == 409) return UploadResult.clash((j['version'] as num).toInt());
    return UploadResult.ok(RemoteCompany.fromJson(j['company'] as Map<String, dynamic>));
  }

  @override
  Future<void> uploadConflictCopy(String token, String id, Uint8List data, {required int format}) async {
    await _send(
      () => _client.post(
        _u('/companies/$id/conflict-copy', {'format': '$format'}),
        headers: {..._headers(token), 'Content-Type': 'application/octet-stream'},
        body: data,
      ),
    );
  }

  @override
  Future<List<ServerCopy>> history(String token, String id) async {
    final j = _json(await _send(() => _client.get(_u('/companies/$id/history'), headers: _headers(token))));
    return [for (final c in j['snapshots'] as List) ServerCopy.fromJson(c as Map<String, dynamic>)];
  }

  @override
  Future<Uint8List> oldCopy(String token, String id, int copyId) async =>
      (await _send(() => _client.get(_u('/companies/$id/history/$copyId'), headers: _headers(token)))).bodyBytes;
}
