List<Map<String, String?>> parseCatalogCsv(String source) {
  final rows = <List<String>>[];
  final row = <String>[];
  final field = StringBuffer();
  var quoted = false;

  for (var index = 0; index < source.length; index++) {
    final character = source[index];
    if (character == '"') {
      if (quoted && index + 1 < source.length && source[index + 1] == '"') {
        field.write('"');
        index++;
      } else {
        quoted = !quoted;
      }
    } else if (character == ',' && !quoted) {
      row.add(field.toString().trim());
      field.clear();
    } else if ((character == '\n' || character == '\r') && !quoted) {
      if (character == '\r' &&
          index + 1 < source.length &&
          source[index + 1] == '\n') {
        index++;
      }
      row.add(field.toString().trim());
      field.clear();
      if (row.any((value) => value.isNotEmpty)) rows.add(List.of(row));
      row.clear();
    } else {
      field.write(character);
    }
  }

  if (quoted) throw const FormatException('The CSV has an unclosed quote.');
  row.add(field.toString().trim());
  if (row.any((value) => value.isNotEmpty)) rows.add(row);
  if (rows.length < 2) {
    throw const FormatException('Add a header row and at least one data row.');
  }

  final headers = rows.first;
  headers[0] = headers[0].replaceFirst('\uFEFF', '');
  if (headers.any((header) => header.isEmpty) ||
      headers.toSet().length != headers.length) {
    throw const FormatException('CSV column names must be present and unique.');
  }

  return [
    for (final values in rows.skip(1))
      if (values.length == headers.length)
        {
          for (var index = 0; index < headers.length; index++)
            headers[index]: values[index].isEmpty ? null : values[index],
        }
      else
        throw const FormatException(
          'Every CSV data row must match the header column count.',
        ),
  ];
}
