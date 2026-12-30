import 'package:flutter_test/flutter_test.dart';
import 'package:bizentra/domain/money.dart';

void main(){
  test('exact currency arithmetic',(){
    expect(parseMoney('0.10')+parseMoney('0.20'),30);
    expect(money(-12345),'-123.45');
    expect(()=>parseMoney('1.234'),throwsFormatException);
    expect(()=>parseMoney('-1'),throwsFormatException);
  });
  test('journal invariant',(){
    validateJournal(const [JournalLine('Cash',100,0),JournalLine('Sales',0,100)]);
    expect(()=>validateJournal(const [JournalLine('Cash',100,0),JournalLine('Sales',0,99)]),throwsStateError);
    expect(()=>validateJournal(const [JournalLine('Cash',100,100),JournalLine('Sales',0,100)]),throwsStateError);
  });
  test('invoice rejects invalid quantity',(){
    expect(const InvoiceLine('p',3,125).total,375);
    expect(()=>const InvoiceLine('p',0,125).total,throwsStateError);
  });
}
