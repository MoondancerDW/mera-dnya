/// Normalizes the text and checks the GTIN checksum. The scan format is
/// needed to distinguish an eight-digit UPC-E from an eight-digit EAN.
String? parseBarcode(String text, {bool upcE = false}) {
  var digits = text.trim();
  if (!RegExp(r'^[0-9]+$').hasMatch(digits)) return null;
  if (upcE) {
    if (digits.length != 8 || !'01'.contains(digits[0])) return null;
    final d = digits;
    digits = switch (d[6]) {
      '0' ||
      '1' ||
      '2' => '${d.substring(0, 3)}${d[6]}0000${d.substring(3, 6)}${d[7]}',
      '3' => '${d.substring(0, 4)}00000${d.substring(4, 6)}${d[7]}',
      '4' => '${d.substring(0, 5)}00000${d[5]}${d[7]}',
      _ => '${d.substring(0, 6)}0000${d[6]}${d[7]}',
    };
  }
  if (![8, 12, 13, 14].contains(digits.length)) return null;
  var sum = 0;
  for (var i = 0; i < digits.length; i++) {
    final distance = digits.length - 1 - i;
    sum += (digits.codeUnitAt(i) - 48) * (distance.isEven ? 1 : 3);
  }
  return sum % 10 == 0 ? digits : null;
}

/// GTIN-12 and the same code with a leading zero identify the same item.
String barcodeKey(String barcode) => barcode.padLeft(14, '0');
