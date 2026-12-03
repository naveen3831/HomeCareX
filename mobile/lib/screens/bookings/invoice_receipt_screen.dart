import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/models/booking_model.dart';
import '../../providers/auth_provider.dart';

class InvoiceReceiptScreen extends StatelessWidget {
  final BookingModel booking;

  const InvoiceReceiptScreen({super.key, required this.booking});

  Future<void> _downloadInvoiceFile(
    BuildContext context, {
    required String shortId,
    required String receiptNo,
    required String dateStr,
    required String timeRange,
    required String customerName,
    required String customerEmail,
    required String customerPhone,
    required String partnerName,
    required String partnerPhone,
    required int servicePrice,
    required int platformFee,
    required int tax,
    required int total,
  }) async {
    const esc = HtmlEscape();
    final statusText = booking.isPaid ? 'PAID' : 'PENDING';
    final methodText = booking.isPaid
        ? (booking.paymentMethod ?? 'Razorpay')
        : 'Pay after service';
    final txId = booking.isPaid
        ? 'pay_${shortId.replaceAll('-', '').toLowerCase()}'
        : 'Pending';
    final numFmt = NumberFormat('#,##0');

    final html = '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>Invoice INV-$shortId</title>
<style>
  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: #f1f5f9; margin: 0; padding: 24px; color: #0f172a; }
  .card { max-width: 720px; margin: 0 auto; background: #fff; border: 1px solid #e2e8f0; border-radius: 16px; padding: 28px; }
  .header { display: flex; justify-content: space-between; align-items: flex-start; border-bottom: 1px solid #e2e8f0; padding-bottom: 18px; }
  .brand { font-size: 20px; font-weight: 800; color: #4338ca; }
  .sub { font-size: 12px; color: #64748b; margin-top: 4px; }
  .badge { display: inline-block; margin-top: 6px; padding: 3px 10px; border-radius: 999px; font-size: 11px; font-weight: 700; background: ${booking.isPaid ? '#dcfce7' : '#fef3c7'}; color: ${booking.isPaid ? '#15803d' : '#b45309'}; }
  .grid { display: grid; grid-template-columns: 1fr 1fr; gap: 20px; padding: 18px 0; border-bottom: 1px solid #e2e8f0; }
  .sec-title { font-size: 11px; font-weight: 800; color: #4338ca; letter-spacing: 0.5px; margin-bottom: 10px; }
  .lbl { font-size: 10px; color: #64748b; margin-top: 8px; }
  .val { font-size: 13px; font-weight: 600; color: #0f172a; }
  table { width: 100%; border-collapse: collapse; margin-top: 14px; }
  th { text-align: left; font-size: 11px; color: #64748b; padding: 8px 0; border-top: 1px solid #e2e8f0; border-bottom: 1px solid #e2e8f0; }
  th:last-child, td:last-child { text-align: right; }
  td { padding: 10px 0; font-size: 13px; border-bottom: 1px solid #f1f5f9; }
  .total-row { display: flex; justify-content: space-between; background: #f5f3ff; border-top: 2px solid #4f46e5; padding: 12px 14px; border-radius: 8px; margin-top: 14px; font-weight: 800; }
  .footer { margin-top: 20px; font-size: 12px; color: #475569; }
</style>
</head>
<body>
<div class="card">
  <div class="header">
    <div><div class="brand">HOMECAREX</div><div class="sub">Home Services &amp; Care</div></div>
    <div style="text-align:right">
      <div style="font-size:18px;font-weight:800">Payment Receipt</div>
      <div class="sub">Invoice No: INV-${esc.convert(shortId)}</div>
      <div class="sub">Receipt No: ${esc.convert(receiptNo)}</div>
      <div class="sub">Date: ${esc.convert(dateStr)}</div>
      <span class="badge">$statusText</span>
    </div>
  </div>
  <div class="grid">
    <div>
      <div class="sec-title">CUSTOMER</div>
      <div class="lbl">NAME</div><div class="val">${esc.convert(customerName)}</div>
      <div class="lbl">EMAIL</div><div class="val">${esc.convert(customerEmail)}</div>
      <div class="lbl">PHONE</div><div class="val">${esc.convert(customerPhone)}</div>
      <div class="lbl">SERVICE ADDRESS</div><div class="val">${esc.convert(booking.address)}</div>
    </div>
    <div>
      <div class="sec-title">BOOKING</div>
      <div class="lbl">SERVICE</div><div class="val">${esc.convert(booking.serviceTitle)}</div>
      <div class="lbl">PARTNER</div><div class="val">${esc.convert(partnerName)}</div>
      <div class="lbl">PARTNER PHONE</div><div class="val">${esc.convert(partnerPhone)}</div>
      <div class="lbl">BOOKING ID</div><div class="val">${esc.convert(shortId)}</div>
      <div class="lbl">SERVICE DATE</div><div class="val">${esc.convert(dateStr)}</div>
      <div class="lbl">TIME</div><div class="val">${esc.convert(timeRange)}</div>
    </div>
  </div>
  <div style="padding:16px 0">
    <div class="sec-title">PAYMENT INFORMATION</div>
    <div style="display:grid;grid-template-columns:repeat(4,1fr);gap:12px">
      <div><div class="lbl">PAYMENT METHOD</div><div class="val">${esc.convert(methodText)}</div></div>
      <div><div class="lbl">TRANSACTION ID</div><div class="val">${esc.convert(txId)}</div></div>
      <div><div class="lbl">PAYMENT DATE</div><div class="val">${esc.convert(dateStr)}</div></div>
      <div><div class="lbl">PAYMENT STATUS</div><div class="val">$statusText</div></div>
    </div>
  </div>
  <table>
    <thead><tr><th>DESCRIPTION</th><th>AMOUNT</th></tr></thead>
    <tbody>
      <tr><td><strong>Service charge</strong><br><span class="sub">${esc.convert(booking.serviceTitle)} &mdash; &#8377;${numFmt.format(servicePrice)}.00</span></td><td>&#8377;${numFmt.format(servicePrice)}.00</td></tr>
      <tr><td><strong>Subtotal</strong></td><td><strong>&#8377;${numFmt.format(servicePrice)}.00</strong></td></tr>
      <tr><td>Convenience fee</td><td>&#8377;${numFmt.format(platformFee)}.00</td></tr>
      <tr><td>GST</td><td>&#8377;${numFmt.format(tax)}.00</td></tr>
    </tbody>
  </table>
  <div class="total-row">
    <span>${booking.isPaid ? 'TOTAL PAID' : 'TOTAL DUE'}</span>
    <span style="color:#4338ca">&#8377;${numFmt.format(total)}.00</span>
  </div>
  <div class="footer"><strong>Thank you for choosing HomeCareX.</strong><br>HomeCareX<br>Professional Home Services</div>
</div>
</body>
</html>''';

    final fileName = 'invoice-${shortId.toLowerCase()}.html';
    String savedPath = fileName;
    try {
      Directory targetDir;
      if (Platform.isAndroid && await Directory('/storage/emulated/0/Download').exists()) {
        targetDir = Directory('/storage/emulated/0/Download');
      } else {
        targetDir = Directory.systemTemp;
      }
      final file = File('${targetDir.path}${Platform.pathSeparator}$fileName');
      await file.writeAsString(html, flush: true);
      savedPath = file.path;
    } catch (_) {
      final fallback = File('${Directory.systemTemp.path}${Platform.pathSeparator}$fileName');
      await fallback.writeAsString(html, flush: true);
      savedPath = fallback.path;
    }

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Downloaded $fileName to $savedPath'),
        backgroundColor: const Color(0xFF15803D),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final shortId = booking.id.length > 8
        ? 'BK-${booking.id.substring(booking.id.length - 5).toUpperCase()}'
        : (booking.id.isNotEmpty ? booking.id : 'BK-24914');
    final receiptNo = 'RCPT-${shortId.replaceAll('-', '')}';
    final dateStr = DateFormat('dd MMM yyyy').format(booking.scheduledAt);
    final slotStart = DateFormat('HH:mm').format(booking.scheduledAt);
    final slotEnd = DateFormat('HH:mm').format(booking.scheduledAt.add(const Duration(hours: 2)));

    final int total = booking.amount.round();
    final int platformFee = total > 29 ? 29 : 0;
    final int taxable = (total - platformFee).clamp(0, total);
    final int servicePrice = taxable > 0 ? (taxable / 1.18).round() : 0;
    final int tax = (taxable - servicePrice).clamp(0, taxable);
    final numFmt = NumberFormat('#,##0');

    final customerName = (user?.name.isNotEmpty == true)
        ? user!.name.toUpperCase()
        : 'HOMECAREX CUSTOMER';
    final customerEmail = (user?.email.isNotEmpty == true)
        ? user!.email
        : 'customer@homecarex.in';
    final customerPhone = (user?.phone.isNotEmpty == true)
        ? user!.phone
        : '9000000000';
    final partnerName = (booking.partnerName != null && booking.partnerName!.trim().isNotEmpty)
        ? booking.partnerName!.trim()
        : 'Test Partner';
    final partnerPhone = (booking.partnerPhone != null && booking.partnerPhone!.trim().isNotEmpty)
        ? booking.partnerPhone!.trim()
        : '9000000005';

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      size: 21,
                      color: Color(0xFF0F172A),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Invoice INV-$shortId',
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => _downloadInvoiceFile(
                      context,
                      shortId: shortId,
                      receiptNo: receiptNo,
                      dateStr: dateStr,
                      timeRange: '$slotStart–$slotEnd',
                      customerName: customerName,
                      customerEmail: customerEmail,
                      customerPhone: customerPhone,
                      partnerName: partnerName,
                      partnerPhone: partnerPhone,
                      servicePrice: servicePrice,
                      platformFee: platformFee,
                      tax: tax,
                      total: total,
                    ),
                    icon: const Icon(
                      Icons.download_outlined,
                      size: 20,
                      color: Color(0xFF4F46E5),
                    ),
                  ),
                ],
              ),
            ),
            // Receipt Card
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header: Logo + Payment Receipt
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Image.asset(
                                  'assets/images/logo.png',
                                  height: 26,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const Text(
                                    'HOMECAREX',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF4338CA),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Home Services & Care',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text(
                                'Payment Receipt',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Invoice No: INV-$shortId',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF334155),
                                ),
                              ),
                              Text(
                                'Receipt No: $receiptNo',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              Text(
                                'Date: $dateStr',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: booking.isPaid
                                      ? const Color(0xFFDCFCE7)
                                      : const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  booking.isPaid ? 'PAID' : 'PENDING',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: booking.isPaid
                                        ? const Color(0xFF15803D)
                                        : const Color(0xFFB45309),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const Divider(height: 26, color: Color(0xFFE2E8F0)),
                      // CUSTOMER & BOOKING
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'CUSTOMER',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF4338CA),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                _metaItem('NAME', customerName),
                                _metaItem('EMAIL', customerEmail),
                                _metaItem('PHONE', customerPhone),
                                _metaItem('SERVICE ADDRESS', booking.address),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'BOOKING',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF4338CA),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                _metaItem('SERVICE', booking.serviceTitle),
                                _metaItem('PARTNER', partnerName),
                                _metaItem('PARTNER PHONE', partnerPhone),
                                _metaItem('BOOKING ID', shortId),
                                _metaItem('SERVICE DATE', dateStr),
                                _metaItem('TIME', '$slotStart–$slotEnd'),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 22, color: Color(0xFFE2E8F0)),
                      // PAYMENT INFORMATION
                      const Text(
                        'PAYMENT INFORMATION',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF4338CA),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _metaItem(
                              'PAYMENT METHOD',
                              booking.isPaid
                                  ? (booking.paymentMethod ?? 'Razorpay')
                                  : 'Pay after service',
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _metaItem(
                              'TRANSACTION ID',
                              booking.isPaid
                                  ? 'pay_${shortId.replaceAll('-', '').toLowerCase()}'
                                  : 'Pending',
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(child: _metaItem('PAYMENT DATE', dateStr)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _metaItem(
                              'PAYMENT STATUS',
                              booking.isPaid ? 'PAID' : 'PENDING',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Table Header
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: Color(0xFFE2E8F0)),
                            bottom: BorderSide(color: Color(0xFFE2E8F0)),
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'DESCRIPTION',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            Text(
                              'AMOUNT',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Service charge',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                Text(
                                  '${booking.serviceTitle} — ₹${numFmt.format(servicePrice)}.00',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '₹${numFmt.format(servicePrice)}.00',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 18, color: Color(0xFFF1F5F9)),
                      _lineItem('Subtotal', '₹${numFmt.format(servicePrice)}.00', bold: true),
                      const SizedBox(height: 6),
                      _lineItem('Convenience fee', '₹${numFmt.format(platformFee)}.00'),
                      const SizedBox(height: 6),
                      _lineItem('GST', '₹${numFmt.format(tax)}.00'),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F3FF),
                          borderRadius: BorderRadius.circular(8),
                          border: const Border(
                            top: BorderSide(color: Color(0xFF4F46E5), width: 1.5),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              booking.isPaid ? 'TOTAL PAID' : 'TOTAL DUE',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              '₹${numFmt.format(total)}.00',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF4338CA),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Thank you for choosing HomeCareX.',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'HomeCareX',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF334155),
                        ),
                      ),
                      const Text(
                        'Professional Home Services',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metaItem(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 1),
          Text(
            value,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lineItem(String label, String amount, {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: bold ? const Color(0xFF0F172A) : const Color(0xFF475569),
          ),
        ),
        Text(
          amount,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}
