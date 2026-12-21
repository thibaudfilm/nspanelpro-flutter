import '../l10n/strings.dart';

// How Ardoise writes numbers, the French way: a decimal comma, the real
// minus sign (U+2212), and no "−0" - a value that rounds to zero is 0.

const _minus = '\u2212';

/// `−2°`, `19,6°`; `–` (an en dash) when there is no number.
String degrees(num? v, {int decimals = 0}) {
  if (v == null || !v.isFinite) return '–';
  return '${_number(v, decimals)}°';
}

/// `65 %`, with the no-break space French puts before the sign.
String percent(int p) => '${_number(p, 0)}\u00a0%';

/// `08:05`: 24 hours, both fields two digits.
String clockText(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// The date line under the clock, starting with a capital:
/// `Mardi 15 décembre`.
String dateLine(Strings t, DateTime d) {
  final s = t.longDate(d);
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

String _two(int n) => n.toString().padLeft(2, '0');

String _number(num v, int decimals) {
  var s = v.toStringAsFixed(decimals);
  if (s.startsWith('-')) {
    s = s.substring(1);
    // -0.4 rounds to "-0": nothing negative is left to show
    if (s.contains(RegExp('[1-9]'))) s = '$_minus$s';
  }
  return s.replaceAll('.', ',');
}
