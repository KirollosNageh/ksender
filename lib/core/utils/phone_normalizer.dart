import 'package:phone_numbers_parser/phone_numbers_parser.dart';

/// Why a phone number was rejected. [message] is shown in the import report.
enum PhoneError {
  empty('Phone number is missing'),
  unexpectedCharacters('Contains letters or separators such as / or ,'),
  missingCountryCode('Starts with 0: country code is missing'),
  tooShort('Too short'),
  tooLong('Too long'),
  invalidNumber('Not a valid phone number');

  const PhoneError(this.message);
  final String message;
}

/// The result of cleaning one phone number: either valid or rejected.
class PhoneParseResult {
  const PhoneParseResult._({this.normalized, this.countryIso, this.error});

  factory PhoneParseResult.valid(String normalized, String countryIso) =>
      PhoneParseResult._(normalized: normalized, countryIso: countryIso);

  factory PhoneParseResult.invalid(PhoneError error) =>
      PhoneParseResult._(error: error);

  /// Digits only, with country code, e.g. 201001234567. Null if invalid.
  final String? normalized;

  /// Two-letter country code, e.g. EG, SA, AE. Null if invalid.
  final String? countryIso;

  /// Null when the number is valid.
  final PhoneError? error;

  bool get isValid => error == null;

  /// For display only, e.g. +201001234567. Never use it to compare numbers.
  String get display => isValid ? '+$normalized' : '';
}

class PhoneNormalizer {
  /// [defaultCallingCode] is optional, e.g. '20' for Egypt. When set, a local
  /// number such as 01001234567 becomes 201001234567. Leave it null to reject
  /// numbers that have no country code.
  const PhoneNormalizer({this.defaultCallingCode});

  final String? defaultCallingCode;

  // Characters that may appear in a phone number besides digits.
  static final _allowed = RegExp(r'^[+\d\s\-().]*$');

  // Invisible marks that Arabic text often carries (direction marks, NBSP).
  static final _invisible =
      RegExp('[\u200E\u200F\u202A-\u202E\u2066-\u2069\u00A0\u200B\uFEFF]');

  // Excel sometimes turns long numbers into 2.01E11 or 201001234567.0
  static final _scientific = RegExp(r'^\d+(\.\d+)?[eE]\+?\d+$');
  static final _trailingDecimal = RegExp(r'^(\d+)\.0+$');

  PhoneParseResult parse(String? raw) {
    if (raw == null) return PhoneParseResult.invalid(PhoneError.empty);

    var text = _toAsciiDigits(raw).replaceAll(_invisible, ' ').trim();
    text = _fixExcelNumber(text);
    if (text.isEmpty) return PhoneParseResult.invalid(PhoneError.empty);

    if (!_allowed.hasMatch(text)) {
      return PhoneParseResult.invalid(PhoneError.unexpectedCharacters);
    }

    final hasPlus = text.contains('+');
    var digits = text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return PhoneParseResult.invalid(PhoneError.empty);

    if (!hasPlus) {
      if (digits.startsWith('00')) {
        digits = digits.substring(2); // 0020... means +20...
      } else if (digits.startsWith('0')) {
        final code = defaultCallingCode;
        if (code == null) {
          return PhoneParseResult.invalid(PhoneError.missingCountryCode);
        }
        digits = '$code${digits.substring(1)}';
      }
    }

    if (digits.length < 8) return PhoneParseResult.invalid(PhoneError.tooShort);
    if (digits.length > 15) return PhoneParseResult.invalid(PhoneError.tooLong);

    var parsed = _tryParse(digits);

    // A frequent typo: a trunk zero after the country code (+2001001234567).
    if (parsed != null && !parsed.isValid()) {
      final code = parsed.countryCode;
      final rest = digits.startsWith(code) ? digits.substring(code.length) : '';
      if (rest.startsWith('0')) {
        final retry = _tryParse('$code${rest.substring(1)}');
        if (retry != null && retry.isValid()) parsed = retry;
      }
    }

    if (parsed == null || !parsed.isValid()) {
      return PhoneParseResult.invalid(PhoneError.invalidNumber);
    }

    return PhoneParseResult.valid(
      '${parsed.countryCode}${parsed.nsn}',
      parsed.isoCode.name,
    );
  }

  PhoneNumber? _tryParse(String digits) {
    try {
      return PhoneNumber.parse('+$digits');
    } catch (_) {
      return null; // The library throws for an unknown country code.
    }
  }

  /// Arabic-Indic (٠-٩), Persian (۰-۹) and full-width (０-９) digits -> 0-9.
  static String _toAsciiDigits(String input) {
    final out = StringBuffer();
    for (final unit in input.runes) {
      if (unit >= 0x0660 && unit <= 0x0669) {
        out.writeCharCode(0x30 + unit - 0x0660);
      } else if (unit >= 0x06F0 && unit <= 0x06F9) {
        out.writeCharCode(0x30 + unit - 0x06F0);
      } else if (unit >= 0xFF10 && unit <= 0xFF19) {
        out.writeCharCode(0x30 + unit - 0xFF10);
      } else {
        out.writeCharCode(unit);
      }
    }
    return out.toString();
  }

  static String _fixExcelNumber(String s) {
    if (_scientific.hasMatch(s)) {
      final value = double.tryParse(s);
      if (value != null) return value.toStringAsFixed(0);
    }
    final m = _trailingDecimal.firstMatch(s);
    if (m != null) return m.group(1)!;
    return s;
  }

  /// 'EG' -> 🇪🇬. Handy for the contacts list later.
  static String flagEmoji(String? iso) {
    if (iso == null || iso.length != 2) return '';
    return iso
        .toUpperCase()
        .codeUnits
        .map((c) => String.fromCharCode(0x1F1E6 + c - 0x41))
        .join();
  }
}