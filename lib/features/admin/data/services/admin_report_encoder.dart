import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../models/admin_statistics.dart';

enum AdminReportFormat {
  xlsx(
    'Excel (.xlsx)',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  ),
  csv('CSV (.csv)', 'text/csv');

  const AdminReportFormat(this.label, this.mimeType);
  final String label;
  final String mimeType;
}

abstract final class AdminReportEncoder {
  static Uint8List encode(
    AdminReport report,
    AdminReportRange? range,
    DateTime generatedAt,
    AdminReportFormat format,
  ) {
    final rows = _rows(report, range, generatedAt);
    return switch (format) {
      AdminReportFormat.csv => _csv(rows),
      AdminReportFormat.xlsx => _xlsx(rows, report.headers.length),
    };
  }

  static List<List<Object>> _rows(
    AdminReport report,
    AdminReportRange? range,
    DateTime generatedAt,
  ) {
    final localTime = AdminReportRange.ecuadorTime(generatedAt);
    final time = localTime
        .toIso8601String()
        .substring(0, 16)
        .replaceFirst('T', ' ');
    return [
      ['AGRO+', report.title],
      ['Generado (Ecuador continental)', time],
      ['Período consultado', range?.label ?? 'Inventario actual'],
      ['Alcance', report.scope ?? ''],
      [],
      report.headers,
      ...report.rows,
      ?report.totals,
    ];
  }

  static Uint8List _csv(List<List<Object>> rows) {
    final content = rows.map((row) => row.map(_csvCell).join(',')).join('\r\n');
    return Uint8List.fromList([
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode('$content\r\n'),
    ]);
  }

  static final _formulaPrefix = RegExp(
    r'^[\s\u0085\u00A0\u200B-\u200F\u202A-\u202E\u2060-\u206F\uFEFF]*[=+\-@\t\r\n＝＋－＠]',
  );

  static String _csvCell(Object value) {
    if (value is int) return value.toString();
    final text = value.toString();
    final safe = _formulaPrefix.hasMatch(text) ? "'$text" : text;
    return '"${safe.replaceAll('"', '""')}"';
  }

  static Uint8List _xlsx(List<List<Object>> rows, int width) {
    final archive = Archive();
    final sheetRows = StringBuffer();
    for (final (index, row) in rows.indexed) {
      final rowNumber = index + 1;
      final style =
          rowNumber == 1 ||
              rowNumber == 6 ||
              (row.isNotEmpty && row.first == 'Total')
          ? ' s="1"'
          : '';
      sheetRows.write('<row r="$rowNumber">');
      for (final (column, value) in row.indexed) {
        final cell = '${String.fromCharCode(65 + column)}$rowNumber';
        if (value is int) {
          sheetRows.write('<c r="$cell"$style><v>$value</v></c>');
        } else {
          sheetRows.write(
            '<c r="$cell"$style t="inlineStr"><is><t '
            'xml:space="preserve">${_xmlText(value.toString())}</t></is></c>',
          );
        }
      }
      sheetRows.write('</row>');
    }

    final lastColumn = String.fromCharCode(64 + width);
    final mergeCells = width > 2
        ? '<mergeCells count="2"><mergeCell ref="B1:${lastColumn}1"/>'
              '<mergeCell ref="B4:${lastColumn}4"/></mergeCells>'
        : '';
    _add(archive, '[Content_Types].xml', '''
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
</Types>''');
    _add(archive, '_rels/.rels', '''
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="$_relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''');
    _add(archive, 'xl/workbook.xml', '''
<workbook xmlns="$_spreadsheet" xmlns:r="$_relationships">
<sheets><sheet name="Reporte AGRO+" sheetId="1" r:id="rId1"/></sheets>
</workbook>''');
    _add(archive, 'xl/_rels/workbook.xml.rels', '''
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="$_relationships/worksheet" Target="worksheets/sheet1.xml"/>
<Relationship Id="rId2" Type="$_relationships/styles" Target="styles.xml"/>
</Relationships>''');
    _add(archive, 'xl/styles.xml', '''
<styleSheet xmlns="$_spreadsheet">
<fonts count="2">
  <font><sz val="11"/><name val="Calibri"/></font>
  <font><b/><sz val="11"/><color rgb="FF1B5E20"/><name val="Calibri"/></font>
</fonts>
<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>
<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="2">
  <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
  <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>''');
    _add(archive, 'xl/worksheets/sheet1.xml', '''
<worksheet xmlns="$_spreadsheet">
<dimension ref="A1:$lastColumn${rows.length}"/>
<sheetViews><sheetView workbookViewId="0"><pane ySplit="6" topLeftCell="A7" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>
<cols><col min="1" max="1" width="38" customWidth="1"/><col min="2" max="$width" width="25" customWidth="1"/></cols>
<sheetData>$sheetRows</sheetData>
$mergeCells
</worksheet>''');
    return ZipEncoder().encodeBytes(archive);
  }

  static const _spreadsheet =
      'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const _relationships =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

  static final _illegalXmlCharacters = RegExp(
    r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]',
  );

  static String _xmlText(String value) => value
      .replaceAll(_illegalXmlCharacters, '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static void _add(Archive archive, String path, String contents) =>
      archive.addFile(ArchiveFile.string(path, contents));
}
