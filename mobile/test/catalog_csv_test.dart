import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/catalog_csv.dart';

void main() {
  test('parses quoted commas and escaped quotes into API rows', () {
    final rows = parseCatalogCsv(
      'name,description\r\n'
      '"Soup, daily","The chef said ""fresh"""\r\n',
    );

    expect(rows, [
      {'name': 'Soup, daily', 'description': 'The chef said "fresh"'},
    ]);
  });

  test('rejects malformed or incomplete CSV before sending it to the API', () {
    expect(() => parseCatalogCsv('name,price\nSoup'), throwsFormatException);
    expect(() => parseCatalogCsv('name\n"unclosed'), throwsFormatException);
  });
}
