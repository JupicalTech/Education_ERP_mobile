import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'fee_model.dart';
import 'indian_currency.dart';

class ReceiptPdfService {
  static final _dateFmt = DateFormat('dd MMM yyyy');

  static Future<Uint8List> buildPdf(FeeReceipt receipt) async {
    final doc = pw.Document();

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // School Header
              pw.Container(
                padding: const pw.EdgeInsets.only(bottom: 12),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    bottom: pw.BorderSide(color: PdfColors.grey400, width: 1),
                  ),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text(
                      receipt.schoolName.toUpperCase(),
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (receipt.schoolAddress.isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 3),
                        child: pw.Text(
                          receipt.schoolAddress,
                          style: const pw.TextStyle(
                            fontSize: 10,
                            color: PdfColors.grey700,
                          ),
                          textAlign: pw.TextAlign.center,
                        ),
                      ),
                    if (receipt.schoolPhone.isNotEmpty ||
                        receipt.schoolEmail.isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 2),
                        child: pw.Text(
                          [
                            if (receipt.schoolPhone.isNotEmpty)
                              'Ph: ${receipt.schoolPhone}',
                            if (receipt.schoolEmail.isNotEmpty)
                              receipt.schoolEmail,
                          ].join('  |  '),
                          style: const pw.TextStyle(
                            fontSize: 9,
                            color: PdfColors.grey700,
                          ),
                        ),
                      ),
                    pw.SizedBox(height: 8),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: pw.BoxDecoration(
                        color: receipt.status == PaymentStatus.cancelled
                            ? PdfColors.red50
                            : PdfColors.blueGrey50,
                        borderRadius: pw.BorderRadius.circular(4),
                      ),
                      child: pw.Text(
                        receipt.status == PaymentStatus.cancelled
                            ? 'FEE RECEIPT (CANCELLED)'
                            : 'FEE RECEIPT',
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.bold,
                          color: receipt.status == PaymentStatus.cancelled
                              ? PdfColors.red800
                              : PdfColors.blueGrey900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 14),

              // Receipt & Student Meta
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        _metaRow('Student Name', receipt.studentName),
                        _metaRow('Admission No', receipt.admissionNumber),
                        _metaRow('Class / Section', receipt.classSection),
                        if (receipt.guardianName.isNotEmpty)
                          _metaRow('Parent / Guardian', receipt.guardianName),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 24),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        _metaRow('Receipt No', receipt.receiptNo),
                        _metaRow(
                          'Payment Date',
                          _dateFmt.format(receipt.paymentDate),
                        ),
                        _metaRow('Academic Year', receipt.academicYearName),
                        _metaRow('Payment Mode', receipt.mode.label),
                      ],
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 16),

              // Line Items Table
              pw.TableHelper.fromTextArray(
                headerStyle: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 10,
                  color: PdfColors.white,
                ),
                headerDecoration: const pw.BoxDecoration(
                  color: PdfColors.blueGrey800,
                ),
                cellStyle: const pw.TextStyle(fontSize: 10),
                cellPadding: const pw.EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
                columnWidths: {
                  0: const pw.FlexColumnWidth(3),
                  1: const pw.FlexColumnWidth(2),
                  2: const pw.FlexColumnWidth(1.5),
                  3: const pw.FlexColumnWidth(1.5),
                },
                cellAlignments: {
                  0: pw.Alignment.centerLeft,
                  1: pw.Alignment.centerLeft,
                  2: pw.Alignment.centerRight,
                  3: pw.Alignment.centerRight,
                },
                headers: const ['Fee Head', 'Period', 'Fee (INR)', 'Fine (INR)'],
                data: receipt.items
                    .map(
                      (i) => [
                        i.feeHeadName,
                        i.periodLabel,
                        formatInr(i.amountApplied),
                        i.fineCharged > 0 ? formatInr(i.fineCharged) : '-',
                      ],
                    )
                    .toList(),
              ),
              pw.SizedBox(height: 12),

              // Totals
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    if (receipt.fineAmount > 0)
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text(
                            'Late Fine Included',
                            style: const pw.TextStyle(fontSize: 10),
                          ),
                          pw.Text(
                            formatInr(receipt.fineAmount),
                            style: const pw.TextStyle(fontSize: 10),
                          ),
                        ],
                      ),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'Total Paid',
                          style: pw.TextStyle(
                            fontSize: 13,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Text(
                          formatInr(receipt.totalAmount),
                          style: pw.TextStyle(
                            fontSize: 13,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'In Words: ${amountToIndianWords(receipt.totalAmount)}',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        fontStyle: pw.FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 12),

              // Payment details
              if (receipt.referenceNo != null &&
                  receipt.referenceNo!.isNotEmpty)
                _metaRow('Reference / Txn No', receipt.referenceNo!),
              if (receipt.chequeBank != null && receipt.chequeBank!.isNotEmpty)
                _metaRow(
                  'Cheque Bank / Date',
                  '${receipt.chequeBank} ${receipt.chequeDate != null ? "(${_dateFmt.format(receipt.chequeDate!)})" : ""}',
                ),
              if (receipt.collectorName.isNotEmpty)
                _metaRow('Collected By', receipt.collectorName),
              if (receipt.cancelReason != null &&
                  receipt.cancelReason!.isNotEmpty)
                _metaRow('Cancellation Reason', receipt.cancelReason!),

              pw.Spacer(),
              pw.Divider(color: PdfColors.grey400),
              pw.Text(
                receipt.receiptFooter,
                style: const pw.TextStyle(
                  fontSize: 9,
                  color: PdfColors.grey700,
                ),
                textAlign: pw.TextAlign.center,
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  static pw.Widget _metaRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 96,
            child: pw.Text(
              '$label:',
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.grey800,
              ),
            ),
          ),
          pw.Expanded(
            child: pw.Text(value, style: const pw.TextStyle(fontSize: 9.5)),
          ),
        ],
      ),
    );
  }

  static Future<void> printReceipt(FeeReceipt receipt) async {
    await Printing.layoutPdf(
      name: '${receipt.receiptNo.replaceAll('/', '_')}.pdf',
      onLayout: (_) => buildPdf(receipt),
    );
  }

  static Future<void> shareReceipt(FeeReceipt receipt) async {
    final bytes = await buildPdf(receipt);
    await Printing.sharePdf(
      bytes: bytes,
      filename: '${receipt.receiptNo.replaceAll('/', '_')}.pdf',
    );
  }
}
