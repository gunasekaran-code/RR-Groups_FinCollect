import 'dart:convert';
import 'dart:typed_data';
import 'package:intl/intl.dart';
import '../../models/account_ledger_model.dart';
import 'excel_saver_io.dart'
    if (dart.library.js_interop) 'excel_saver_web.dart' as saver;

/// Builds a valid `.xlsx` (OOXML SpreadsheetML) workbook from the filtered
/// Account Book entries and saves/downloads it on Web, Desktop, and Mobile.
Future<String?> exportAccountBookToExcel({
  required List<AccountLedgerEntry> entries,
  required String selectedTab,
  required Set<String> selectedModules,
  required Set<String> selectedCollectors,
  required Set<String> selectedTypes,
  required DateTime? fromDateTime,
  required DateTime? toDateTime,
  required String searchQuery,
}) async {
  final bytes = _buildXlsxBytes(
    entries: entries,
    selectedTab: selectedTab,
    selectedModules: selectedModules,
    selectedCollectors: selectedCollectors,
    selectedTypes: selectedTypes,
    fromDateTime: fromDateTime,
    toDateTime: toDateTime,
    searchQuery: searchQuery,
  );
  final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
  return saver.saveExcel('account_book_$stamp', bytes);
}

Uint8List _buildXlsxBytes({
  required List<AccountLedgerEntry> entries,
  required String selectedTab,
  required Set<String> selectedModules,
  required Set<String> selectedCollectors,
  required Set<String> selectedTypes,
  required DateTime? fromDateTime,
  required DateTime? toDateTime,
  required String searchQuery,
}) {
  final exportedAt = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());
  final dtFmt = DateFormat('dd MMM yyyy hh:mm a');
  final moduleText = selectedModules.isEmpty
      ? 'All'
      : selectedModules.map((m) => m.toUpperCase()).join(', ');
  final collectorText = selectedCollectors.isEmpty
      ? 'All'
      : (selectedCollectors.toList()..sort()).join(', ');
  final typeText = selectedTypes.isEmpty
      ? 'All'
      : selectedTypes.map(LedgerEntryType.labelFor).join(', ');
  final dateRangeText = (fromDateTime != null || toDateTime != null)
      ? '${fromDateTime != null ? dtFmt.format(fromDateTime) : '...'} → ${toDateTime != null ? dtFmt.format(toDateTime) : '...'}'
      : 'All Dates';
  final filterSummary = [
    'Tab: $selectedTab',
    'Module: $moduleText',
    'Collector: $collectorText',
    if (selectedTypes.isNotEmpty) 'Type: $typeText',
    'Date & Time: $dateRangeText',
    if (searchQuery.trim().isNotEmpty) 'Search: ${searchQuery.trim()}',
    'Records: ${entries.length}',
    'Exported: $exportedAt',
  ].join('  |  ');

  double totalInflow = 0;
  double totalOutflow = 0;
  for (final tx in entries) {
    if (tx.isPositive) {
      totalInflow += tx.amount;
    } else {
      totalOutflow += tx.amount;
    }
  }
  final netTotal = totalInflow - totalOutflow;

  final sheet = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write(
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
    ..write('<cols>')
    ..write('<col min="1" max="1" width="22" customWidth="1"/>')
    ..write('<col min="2" max="2" width="38" customWidth="1"/>')
    ..write('<col min="3" max="3" width="22" customWidth="1"/>')
    ..write('<col min="4" max="4" width="12" customWidth="1"/>')
    ..write('<col min="5" max="5" width="20" customWidth="1"/>')
    ..write('<col min="6" max="6" width="18" customWidth="1"/>')
    ..write('<col min="7" max="7" width="22" customWidth="1"/>')
    ..write('<col min="8" max="8" width="44" customWidth="1"/>')
    ..write('<col min="9" max="9" width="16" customWidth="1"/>')
    ..write('</cols>')
    ..write('<sheetData>');

  // Row 1: Title
  sheet
    ..write('<row r="1">')
    ..write(_strCell('A1', 'RR Groups — Account Book', style: 5))
    ..write('</row>');

  // Row 2: Active filters summary
  sheet
    ..write('<row r="2">')
    ..write(_strCell('A2', filterSummary, style: 0))
    ..write('</row>');

  // Row 4: Table headers
  const headers = [
    'Date & Time',
    'Title & Reference',
    'Collector',
    'Module',
    'Category',
    'Section',
    'Type',
    'Notes',
    'Amount (₹)',
  ];
  sheet.write('<row r="4">');
  for (var c = 0; c < headers.length; c++) {
    sheet.write(_strCell('${_colLetter(c)}4', headers[c], style: 2));
  }
  sheet.write('</row>');

  // Data rows starting at row 5
  var rowNum = 5;
  for (final tx in entries) {
    final signedAmount = tx.isPositive ? tx.amount : -tx.amount;
    sheet
      ..write('<row r="$rowNum">')
      ..write(_strCell('A$rowNum', tx.displayDateTime, style: 7))
      ..write(_strCell('B$rowNum', tx.title, style: 7))
      ..write(_strCell('C$rowNum', tx.collector ?? '', style: 7))
      ..write(_strCell('D$rowNum', tx.moduleLabel, style: 7))
      ..write(_strCell('E$rowNum', tx.category, style: 7))
      ..write(_strCell('F$rowNum', tx.section, style: 7))
      ..write(_strCell('G$rowNum', tx.typeLabel, style: 7))
      ..write(_strCell('H$rowNum', tx.notes ?? '', style: 7))
      ..write(_numCell('I$rowNum', signedAmount, style: 3))
      ..write('</row>');
    rowNum++;
  }

  // Summary rows
  rowNum++;
  sheet
    ..write('<row r="$rowNum">')
    ..write(_strCell('H$rowNum', 'Total Inflow', style: 1))
    ..write(_numCell('I$rowNum', totalInflow, style: 3))
    ..write('</row>');
  rowNum++;
  sheet
    ..write('<row r="$rowNum">')
    ..write(_strCell('H$rowNum', 'Total Outflow', style: 1))
    ..write(_numCell('I$rowNum', -totalOutflow, style: 3))
    ..write('</row>');
  rowNum++;
  sheet
    ..write('<row r="$rowNum">')
    ..write(_strCell('H$rowNum', 'Net Filtered Total', style: 6))
    ..write(_numCell('I$rowNum', netTotal, style: 4))
    ..write('</row>');

  sheet.write('</sheetData></worksheet>');

  return _buildZipArchive({
    '[Content_Types].xml': utf8.encode(_contentTypesXml),
    '_rels/.rels': utf8.encode(_rootRelsXml),
    'xl/workbook.xml': utf8.encode(_workbookXml),
    'xl/_rels/workbook.xml.rels': utf8.encode(_workbookRelsXml),
    'xl/styles.xml': utf8.encode(_stylesXml),
    'xl/worksheets/sheet1.xml': utf8.encode(sheet.toString()),
  });
}

String _colLetter(int index) {
  var n = index;
  final buf = StringBuffer();
  while (n >= 0) {
    buf.writeCharCode(65 + (n % 26));
    n = (n ~/ 26) - 1;
  }
  return buf.toString().split('').reversed.join();
}

String _xmlEscape(String input) {
  // Strip XML 1.0 disallowed control characters before escaping.
  final cleaned = input.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
  return cleaned
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

String _strCell(String ref, String value, {int style = 0}) {
  return '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">${_xmlEscape(value)}</t></is></c>';
}

String _numCell(String ref, double value, {int style = 3}) {
  return '<c r="$ref" s="$style"><v>${value.toStringAsFixed(2)}</v></c>';
}

const String _contentTypesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>''';

const String _rootRelsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''';

const String _workbookXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="Account Book" sheetId="1" r:id="rId1"/>
  </sheets>
</workbook>''';

const String _workbookRelsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''';

const String _stylesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="4">
    <font><sz val="11"/><name val="Calibri"/></font>
    <font><b/><sz val="11"/><name val="Calibri"/></font>
    <font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
    <font><b/><sz val="14"/><color rgb="FF1E293B"/><name val="Calibri"/></font>
  </fonts>
  <fills count="4">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF1E293B"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEF3C7"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color rgb="FFE2E8F0"/></left>
      <right style="thin"><color rgb="FFE2E8F0"/></right>
      <top style="thin"><color rgb="FFE2E8F0"/></top>
      <bottom style="thin"><color rgb="FFE2E8F0"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
  </cellStyleXfs>
  <cellXfs count="8">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>
    <xf numFmtId="0" fontId="2" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>
    <xf numFmtId="4" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>
    <xf numFmtId="4" fontId="1" fillId="3" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1"/>
    <xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>
    <xf numFmtId="0" fontId="1" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1"/>
  </cellXfs>
</styleSheet>''';

/// Minimal uncompressed (STORED) PKZIP archive writer so `.xlsx` works on every
/// Flutter target (Web + Native) with zero external dependencies.
Uint8List _buildZipArchive(Map<String, List<int>> files) {
  final out = BytesBuilder(copy: false);
  final centralDir = BytesBuilder(copy: false);
  var entryCount = 0;

  for (final entry in files.entries) {
    final nameBytes = utf8.encode(entry.key);
    final dataBytes = entry.value;
    final crc = _crc32(dataBytes);
    final localOffset = out.length;

    final localHeader = ByteData(30);
    localHeader.setUint32(0, 0x04034b50, Endian.little);
    localHeader.setUint16(4, 20, Endian.little);
    localHeader.setUint16(6, 0x0800, Endian.little);
    localHeader.setUint16(8, 0, Endian.little); // STORED
    localHeader.setUint16(10, 0, Endian.little);
    localHeader.setUint16(12, 0x5421, Endian.little);
    localHeader.setUint32(14, crc, Endian.little);
    localHeader.setUint32(18, dataBytes.length, Endian.little);
    localHeader.setUint32(22, dataBytes.length, Endian.little);
    localHeader.setUint16(26, nameBytes.length, Endian.little);
    localHeader.setUint16(28, 0, Endian.little);

    out.add(localHeader.buffer.asUint8List());
    out.add(nameBytes);
    out.add(dataBytes);

    final cdHeader = ByteData(46);
    cdHeader.setUint32(0, 0x02014b50, Endian.little);
    cdHeader.setUint16(4, 20, Endian.little);
    cdHeader.setUint16(6, 20, Endian.little);
    cdHeader.setUint16(8, 0x0800, Endian.little);
    cdHeader.setUint16(10, 0, Endian.little);
    cdHeader.setUint16(12, 0, Endian.little);
    cdHeader.setUint16(14, 0x5421, Endian.little);
    cdHeader.setUint32(16, crc, Endian.little);
    cdHeader.setUint32(20, dataBytes.length, Endian.little);
    cdHeader.setUint32(24, dataBytes.length, Endian.little);
    cdHeader.setUint16(28, nameBytes.length, Endian.little);
    cdHeader.setUint16(30, 0, Endian.little);
    cdHeader.setUint16(32, 0, Endian.little);
    cdHeader.setUint16(34, 0, Endian.little);
    cdHeader.setUint16(36, 0, Endian.little);
    cdHeader.setUint32(38, 0, Endian.little);
    cdHeader.setUint32(42, localOffset, Endian.little);

    centralDir.add(cdHeader.buffer.asUint8List());
    centralDir.add(nameBytes);
    entryCount++;
  }

  final cdOffset = out.length;
  final cdBytes = centralDir.takeBytes();
  out.add(cdBytes);

  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(4, 0, Endian.little);
  eocd.setUint16(6, 0, Endian.little);
  eocd.setUint16(8, entryCount, Endian.little);
  eocd.setUint16(10, entryCount, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, cdOffset, Endian.little);
  eocd.setUint16(20, 0, Endian.little);
  out.add(eocd.buffer.asUint8List());

  return out.takeBytes();
}

final List<int> _crc32Table = List<int>.generate(256, (i) {
  var c = i;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? ((c >>> 1) ^ 0xEDB88320) : (c >>> 1);
  }
  return c;
});

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc = _crc32Table[(crc ^ b) & 0xFF] ^ (crc >>> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
