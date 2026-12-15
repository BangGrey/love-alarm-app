import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _authScheme = 'io.lovealarm.app';
const _authHost = 'auth-callback';

final authLinkMessages = StreamController<String>.broadcast();

class AuthDeepLinkHandler {
  AuthDeepLinkHandler(this._client);

  final SupabaseClient _client;
  final AppLinks _appLinks = AppLinks();
  final Set<String> _handledLinks = {};

  Future<void> start() async {
    _appLinks.uriLinkStream.listen((uri) => unawaited(_handle(uri)));
    final initialUri = await _appLinks.getInitialLink();
    if (initialUri != null) await _handle(initialUri);
  }

  Future<void> _handle(Uri uri) async {
    if (uri.scheme != _authScheme || uri.host != _authHost) return;
    if (!_handledLinks.add(uri.toString())) return;

    try {
      final parameters = <String, String>{
        ...Uri.splitQueryString(uri.query),
        ...Uri.splitQueryString(uri.fragment),
      };

      final error = parameters['error_description'] ??
          parameters['error'] ??
          parameters['error_code'];
      if (error != null) {
        authLinkMessages.add('Verifikasi email gagal: $error');
        return;
      }

      final tokenHash = parameters['token_hash'];
      if (tokenHash != null && tokenHash.isNotEmpty) {
        await _client.auth.verifyOTP(
          tokenHash: tokenHash,
          type: _otpType(parameters['type']),
        );
      } else if (parameters['code'] != null) {
        await _client.auth.exchangeCodeForSession(parameters['code']!);
      } else if (parameters['access_token'] != null &&
          parameters['refresh_token'] != null) {
        await _client.auth.setSession(
          parameters['refresh_token']!,
          accessToken: parameters['access_token'],
        );
      } else {
        return;
      }

      authLinkMessages.add('Email berhasil diverifikasi. Akun siap digunakan.');
    } on AuthException catch (error) {
      authLinkMessages.add('Verifikasi email gagal: ${error.message}');
    } catch (error) {
      authLinkMessages.add('Tautan verifikasi tidak dapat diproses: $error');
    }
  }

  OtpType _otpType(String? value) => switch (value?.toLowerCase()) {
        'signup' => OtpType.signup,
        'invite' => OtpType.invite,
        'magiclink' || 'magic_link' => OtpType.magiclink,
        'recovery' => OtpType.recovery,
        'email_change' => OtpType.emailChange,
        _ => OtpType.email,
      };
}
