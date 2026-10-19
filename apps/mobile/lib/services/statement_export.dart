import 'dart:convert';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/dates.dart';
import '../core/money.dart';
import '../data/models.dart';
import 'file_saver.dart';

/// Builds member statements from server-provided ledger rows. It only formats;
/// running balances come from the server (`balanceAfter`).
///
/// Statements are in English with "Tk" because the bundled PDF fonts cannot
/// render Bangla script or the ৳ sign.
class StatementExporter {
  static String _amount(int paisa) => formatBdt(paisa, symbol: 'Tk');
  static String _plain(int paisa) {
    final sign = paisa < 0 ? '-' : '';
    final abs = paisa.abs();
    return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }

  static String _fileStem(Me me) {
    final d = toDhaka(DateTime.now());
    return 'statement_${me.memberNumber}_${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
  }

  static String _csvCell(String v) =>
      v.contains(RegExp(r'[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;

  static String buildCsv(List<LedgerEntry> rows) {
    final b = StringBuffer('﻿') // BOM so Excel reads UTF-8
      ..writeln('Date,Description,Account,Type,Payment method,Credit,Debit,Balance,Transaction,Reference');
    for (final e in rows) {
      b.writeln([
        formatDate(e.date, 'en'),
        e.description,
        e.accountNumber,
        e.type.wire,
        e.paymentMethod?.wire ?? '',
        e.side == LedgerSide.credit ? _plain(e.amount) : '',
        e.side == LedgerSide.debit ? _plain(e.amount) : '',
        _plain(e.balanceAfter),
        e.transactionRef,
        e.referenceId ?? '',
      ].map(_csvCell).join(','));
    }
    return b.toString();
  }

  static Future<List<int>> buildPdf({
    required Me me,
    required OrgInfo org,
    required List<LedgerEntry> rows,
    String? filterDescription,
  }) async {
    final doc = pw.Document(title: 'Member statement ${me.memberNumber}', author: org.name);
    final generated = formatDateTime(DateTime.now(), 'en');

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      header: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(org.name, style: const pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        if (org.address != null) pw.Text(org.address!, style: const pw.TextStyle(fontSize: 9)),
        if (org.registrationNumber != null)
          pw.Text('Reg. no: ${org.registrationNumber}', style: const pw.TextStyle(fontSize: 9)),
        pw.SizedBox(height: 8),
        pw.Text('Member Statement', style: const pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        pw.Divider(),
      ]),
      footer: (ctx) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Generated $generated (Asia/Dhaka)', style: const pw.TextStyle(fontSize: 8)),
        pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
      ]),
      build: (ctx) => [
        pw.Table(columnWidths: const {0: pw.FixedColumnWidth(120)}, children: [
          _kv('Member', '${me.name} (${me.memberNumber})'),
          _kv('Phone', me.phone),
          _kv('Accounts', '${me.summary.totalAccounts} (${me.summary.activeAccounts} active)'),
          _kv('Total deposited', _amount(me.summary.totalDeposited)),
          _kv('Current balance', _amount(me.summary.currentBalance)),
          if (filterDescription != null) _kv('Filter', filterDescription),
        ]),
        pw.SizedBox(height: 14),
        pw.TableHelper.fromTextArray(
          headers: ['Date', 'Description', 'Account', 'Credit', 'Debit', 'Balance'],
          data: [
            for (final e in rows)
              [
                formatDate(e.date, 'en'),
                e.description,
                e.accountNumber,
                e.side == LedgerSide.credit ? _amount(e.amount) : '-',
                e.side == LedgerSide.debit ? _amount(e.amount) : '-',
                _amount(e.balanceAfter),
              ],
          ],
          headerStyle: const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 8.5),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
          cellAlignments: {
            3: pw.Alignment.centerRight,
            4: pw.Alignment.centerRight,
            5: pw.Alignment.centerRight,
          },
        ),
        if (rows.isEmpty) pw.Padding(padding: const pw.EdgeInsets.all(12), child: pw.Text('No transactions.')),
      ],
    ));
    return doc.save();
  }

  static pw.TableRow _kv(String k, String v) => pw.TableRow(children: [
        pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2), child: pw.Text(k)),
        pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2), child: pw.Text(v)),
      ]);

  static Future<void> shareCsv(Me me, List<LedgerEntry> rows) async {
    await saveFile('${_fileStem(me)}.csv', utf8.encode(buildCsv(rows)), 'text/csv',
        subject: 'Statement ${me.memberNumber}');
  }

  static Future<void> sharePdf(Me me, OrgInfo org, List<LedgerEntry> rows, {String? filterDescription}) async {
    final bytes = await buildPdf(me: me, org: org, rows: rows, filterDescription: filterDescription);
    await saveFile('${_fileStem(me)}.pdf', bytes, 'application/pdf', subject: 'Statement ${me.memberNumber}');
  }
}
