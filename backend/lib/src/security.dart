import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'database.dart';

class PasswordSecurity {
  static const int iterations = 120000;

  static String hash(String password) {
    final salt = _randomBytes(16);
    final digest = _pbkdf2(password, salt, iterations);
    return 'pbkdf2-sha256\$$iterations\$'
        '${base64UrlEncode(salt)}\$${base64UrlEncode(digest)}';
  }

  static bool verify(String password, String storedHash) {
    final parts = storedHash.split(r'$');
    if (parts.length != 4 || parts.first != 'pbkdf2-sha256') return false;
    final count = int.tryParse(parts[1]);
    if (count == null || count < 10000 || count > 1000000) return false;
    try {
      final salt = base64Url.decode(parts[2]);
      final expected = base64Url.decode(parts[3]);
      return _constantTimeEquals(expected, _pbkdf2(password, salt, count));
    } catch (_) {
      return false;
    }
  }

  static Uint8List _pbkdf2(String password, List<int> salt, int rounds) {
    final key = utf8.encode(password);
    final blockInput = Uint8List(salt.length + 4)
      ..setRange(0, salt.length, salt)
      ..[salt.length] = 0
      ..[salt.length + 1] = 0
      ..[salt.length + 2] = 0
      ..[salt.length + 3] = 1;

    final hmac = Hmac(sha256, key);
    var current = hmac.convert(blockInput).bytes;
    final result = Uint8List.fromList(current);
    for (var iteration = 1; iteration < rounds; iteration++) {
      current = hmac.convert(current).bytes;
      for (var index = 0; index < result.length; index++) {
        result[index] ^= current[index];
      }
    }
    return result;
  }

  static String newSessionToken() => base64UrlEncode(_randomBytes(32));

  static String hashSessionToken(String token) =>
      sha256.convert(utf8.encode(token)).toString();

  static String newDeliveryCode() =>
      (100000 + Random.secure().nextInt(900000)).toString();

  static String hashRegistrationCode(String email, String code) {
    const pepper = String.fromEnvironment(
      'FOOD_AID_LOCAL_OTP_PEPPER',
      defaultValue: 'local-demo-only-change-before-deploying',
    );
    return Hmac(
      sha256,
      utf8.encode(pepper),
    ).convert(utf8.encode('registration:$email:$code')).toString();
  }

  static String hashDeliveryCode(String donationId, String code) {
    const pepper = String.fromEnvironment(
      'FOOD_AID_LOCAL_OTP_PEPPER',
      defaultValue: 'local-demo-only-change-before-deploying',
    );
    return Hmac(
      sha256,
      utf8.encode(pepper),
    ).convert(utf8.encode('$donationId:$code')).toString();
  }

  static bool constantTimeStringEquals(String a, String b) =>
      _constantTimeEquals(utf8.encode(a), utf8.encode(b));

  static String createSession(FoodAidDatabase database, String userId) {
    final token = newSessionToken();
    final now = DateTime.now().toUtc();
    database.execute(
      'INSERT INTO sessions(token_hash, user_id, expires_at, created_at) VALUES (?, ?, ?, ?)',
      [
        hashSessionToken(token),
        userId,
        now.add(const Duration(days: 14)).toIso8601String(),
        now.toIso8601String(),
      ],
    );
    return token;
  }

  static Uint8List _randomBytes(int count) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(count, (_) => random.nextInt(256)),
    );
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var index = 0; index < a.length; index++) {
      difference |= a[index] ^ b[index];
    }
    return difference == 0;
  }
}
