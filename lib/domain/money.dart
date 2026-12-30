/// Currency values are integer minor units, with two decimal places.
int parseMoney(String input) {
  final value = input.trim();
  if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(value)) {
    throw const FormatException('Enter a positive amount with up to two decimals.');
  }
  final parts = value.split('.');
  return int.parse(parts[0]) * 100 +
      (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);
}

String money(int amount) {
  final n = amount.abs();
  return (amount < 0 ? '-' : '') + (n ~/ 100).toString() + '.' +
      (n % 100).toString().padLeft(2, '0');
}

class JournalLine {
  final String account;
  final int debit;
  final int credit;
  const JournalLine(this.account, this.debit, this.credit);
}

void validateJournal(List<JournalLine> lines) {
  if (lines.length < 2 || lines.any((l) => l.debit < 0 || l.credit < 0 ||
      (l.debit == 0) == (l.credit == 0))) {
    throw StateError('Invalid journal lines.');
  }
  if (lines.fold<int>(0, (sum, l) => sum + l.debit - l.credit) != 0) {
    throw StateError('Unbalanced journal.');
  }
}

class InvoiceLine {
  final String productId;
  final int quantity;
  final int unitPrice;
  const InvoiceLine(this.productId, this.quantity, this.unitPrice);
  int get total {
    if (quantity <= 0 || quantity > 100000 || unitPrice <= 0 || unitPrice > 99999999999) {
      throw StateError('Invalid quantity or price.');
    }
    return quantity * unitPrice;
  }
}
