import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';
import PDFDocument from 'pdfkit';
import { round2 } from './helpers.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const FONT_REGULAR = path.resolve(__dirname, '../../assets/fonts/NotoSansDevanagari-Regular.ttf');
const FONT_BOLD = path.resolve(__dirname, '../../assets/fonts/NotoSansDevanagari-Bold.ttf');

function hasUnicodeFont() {
  return fs.existsSync(FONT_REGULAR);
}

function registerFonts(doc) {
  if (hasUnicodeFont()) {
    doc.registerFont('AppRegular', FONT_REGULAR);
    doc.registerFont('AppBold', fs.existsSync(FONT_BOLD) ? FONT_BOLD : FONT_REGULAR);
    return { regular: 'AppRegular', bold: 'AppBold' };
  }
  return { regular: 'Helvetica', bold: 'Helvetica-Bold' };
}

function setupDoc(res, filename, title, subtitle) {
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);

  const doc = new PDFDocument({ margin: 36, size: 'A4', bufferPages: true });
  doc.pipe(res);

  const fonts = registerFonts(doc);

  // Header Banner (JCB Yellow + Charcoal)
  doc.rect(36, 36, 523, 62).fill('#1F2937');
  doc.fillColor('#F59E0B').fontSize(16).font(fonts.bold).text(String(title || ''), 50, 48, { width: 495 });
  doc.fillColor('#E2E8F0').fontSize(9.5).font(fonts.regular).text(String(subtitle || ''), 50, 72, { width: 495 });
  doc.fillColor('#1E293B');
  doc.y = 114;

  return { doc, fonts };
}

function drawSummaryBox(doc, fonts, items) {
  const startX = 36;
  const startY = doc.y;
  const boxWidth = 523 / items.length;

  items.forEach((item, idx) => {
    const x = startX + idx * boxWidth;
    doc.rect(x, startY, boxWidth - 6, 50).fillAndStroke('#F5F7FA', '#CBD5E1');
    doc.fillColor('#64748B').fontSize(8.5).font(fonts.regular).text(item.label, x + 8, startY + 8, {
      width: boxWidth - 20,
      lineBreak: false,
    });
    doc.fillColor(item.color || '#1E293B').fontSize(12.5).font(fonts.bold).text(item.value, x + 8, startY + 24, {
      width: boxWidth - 20,
      lineBreak: false,
    });
  });

  doc.y = startY + 66;
  doc.fillColor('#1E293B');
}

function drawTable(doc, fonts, headers, rows, colWidths) {
  const startX = 36;
  const totalWidth = colWidths.reduce((s, w) => s + w, 0);
  let y = doc.y;

  const renderHeader = () => {
    doc.rect(startX, y, totalWidth, 24).fill('#1F2937');
    let x = startX;
    headers.forEach((h, i) => {
      doc.fillColor('#FFFFFF').fontSize(8.5).font(fonts.bold).text(h, x + 5, y + 7, {
        width: colWidths[i] - 10,
        lineBreak: false,
      });
      x += colWidths[i];
    });
    y += 24;
  };

  renderHeader();

  rows.forEach((row, rIdx) => {
    if (y > 755) {
      doc.addPage();
      y = 36;
      renderHeader();
    }
    doc.rect(startX, y, totalWidth, 21).fill(rIdx % 2 === 1 ? '#F8FAFC' : '#FFFFFF');
    doc.moveTo(startX, y + 21).lineTo(startX + totalWidth, y + 21).strokeColor('#E2E8F0').lineWidth(0.5).stroke();

    let x = startX;
    row.forEach((cell, cIdx) => {
      const text = cell === null || cell === undefined || cell === '' ? '-' : String(cell);
      doc.fillColor('#1E293B').fontSize(8.2).font(fonts.regular).text(text, x + 5, y + 5, {
        width: colWidths[cIdx] - 10,
        height: 14,
        ellipsis: true,
        lineBreak: false,
      });
      x += colWidths[cIdx];
    });
    y += 21;
  });

  doc.y = y + 14;
}

function addFooter(doc, fonts) {
  const range = doc.bufferedPageRange();
  for (let i = range.start; i < range.start + range.count; i++) {
    doc.switchToPage(i);
    doc
      .fontSize(7.5)
      .font(fonts.regular)
      .fillColor('#64748B')
      .text(
        `Generated on ${new Date().toISOString().slice(0, 19).replace('T', ' ')}  |  Page ${i + 1} of ${range.count}  |  Vehicle OS`,
        36,
        802,
        { align: 'center', width: 523 }
      );
  }
}

export function streamRentReportPdf(res, data) {
  const { from, to, businessName, summary, entries } = data;
  const { doc, fonts } = setupDoc(
    res,
    `rent-report-${from}-to-${to}.pdf`,
    `${businessName} - Rent / Sale Report`,
    `Period: ${from} to ${to}  |  Total Entries: ${summary.count}`
  );

  drawSummaryBox(doc, fonts, [
    { label: 'Total Rent Income', value: `Rs. ${round2(summary.totalRent).toFixed(2)}`, color: '#16A34A' },
    { label: 'Total Trips / Hours', value: String(round2(summary.totalQuantity)), color: '#142B4A' },
    { label: 'Total Entries', value: String(summary.count), color: '#155EEF' },
  ]);

  drawTable(
    doc,
    fonts,
    ['Date', 'Vehicle', 'Party', 'Mode', 'Qty', 'Rate', 'Total (Rs.)'],
    entries.map((e) => [
      e.date,
      e.vehicleName || '-',
      e.partyName || '-',
      String(e.billingMode || '').replace('_', ' '),
      e.quantity,
      round2(e.rate).toFixed(2),
      round2(e.totalAmount).toFixed(2),
    ]),
    [64, 88, 128, 56, 42, 65, 80]
  );

  addFooter(doc, fonts);
  doc.end();
}

export function streamExpenseReportPdf(res, data) {
  const { from, to, businessName, summary, entries } = data;
  const { doc, fonts } = setupDoc(
    res,
    `expense-report-${from}-to-${to}.pdf`,
    `${businessName} - Expense / Purchase Report`,
    `Period: ${from} to ${to}  |  Total Entries: ${summary.count}`
  );

  drawSummaryBox(doc, fonts, [
    { label: 'Total Expenses', value: `Rs. ${round2(summary.totalExpense).toFixed(2)}`, color: '#DC2626' },
    { label: 'Total Fuel (Litres)', value: `${round2(summary.totalFuelLitres)} L`, color: '#B45309' },
    { label: 'Total Entries', value: String(summary.count), color: '#142B4A' },
  ]);

  drawTable(
    doc,
    fonts,
    ['Date', 'Category', 'Vehicle', 'Mode', 'Vendor / Description', 'Amount (Rs.)'],
    entries.map((e) => [
      e.date,
      e.categoryKey,
      e.vehicleName || 'General',
      String(e.paymentMode || 'cash').toUpperCase(),
      e.description || e.vendorName || '-',
      round2(e.amount).toFixed(2),
    ]),
    [64, 74, 88, 48, 169, 80]
  );

  addFooter(doc, fonts);
  doc.end();
}

export function streamServiceHistoryPdf(res, data) {
  const { businessName, vehicle, logs } = data;
  const { doc, fonts } = setupDoc(
    res,
    `service-history-${vehicle ? vehicle.registrationNo : 'all'}.pdf`,
    `${businessName} - Service History Statement`,
    vehicle
      ? `Machine: ${vehicle.name} (${vehicle.registrationNo}) | Current Reading: ${vehicle.currentHours} hrs / ${vehicle.currentKm} km`
      : 'All Vehicles Service History'
  );

  const totalCost = logs.reduce((s, l) => s + Number(l.cost || 0), 0);
  drawSummaryBox(doc, fonts, [
    { label: 'Total Services', value: String(logs.length), color: '#155EEF' },
    { label: 'Total Service Cost', value: `Rs. ${round2(totalCost).toFixed(2)}`, color: '#DC2626' },
  ]);

  drawTable(
    doc,
    fonts,
    ['Date', 'Vehicle', 'Service Type', 'Hours', 'KM', 'Cost (Rs.)', 'Notes'],
    logs.map((l) => [
      l.date,
      l.vehicleName || vehicle?.name || '-',
      String(l.serviceType || '').replace('_', ' '),
      l.hoursAtService ?? '-',
      l.kmAtService ?? '-',
      round2(l.cost).toFixed(2),
      l.notes || '-',
    ]),
    [64, 82, 76, 48, 46, 67, 140]
  );

  addFooter(doc, fonts);
  doc.end();
}

export function streamProfitLossPdf(res, data) {
  const { from, to, businessName, summary, vehicleBreakdown, categoryBreakdown } = data;
  const { doc, fonts } = setupDoc(
    res,
    `profit-loss-${from}-to-${to}.pdf`,
    `${businessName} - Net Profit & Loss Report`,
    `Period: ${from} to ${to}`
  );

  drawSummaryBox(doc, fonts, [
    { label: 'Total Income (Rent)', value: `Rs. ${round2(summary.totalRentIncome).toFixed(2)}`, color: '#16A34A' },
    { label: 'Expenses (Purchase)', value: `Rs. ${round2(summary.totalExpenses).toFixed(2)}`, color: '#DC2626' },
    { label: 'Driver Salaries', value: `Rs. ${round2(summary.totalDriverSalary).toFixed(2)}`, color: '#B45309' },
    {
      label: 'Net Profit / Loss',
      value: `Rs. ${round2(summary.netProfit).toFixed(2)}`,
      color: summary.netProfit >= 0 ? '#16A34A' : '#DC2626',
    },
  ]);

  doc.fontSize(11).font(fonts.bold).fillColor('#142B4A').text('Vehicle-wise Profit Summary', 36, doc.y);
  doc.moveDown(0.5);
  drawTable(
    doc,
    fonts,
    ['Vehicle', 'Reg No', 'Rent Income', 'Expenses', 'Net Profit'],
    vehicleBreakdown.map((v) => [
      v.vehicleName,
      v.registrationNo,
      round2(v.rentIncome).toFixed(2),
      round2(v.expenses).toFixed(2),
      round2(v.netProfit).toFixed(2),
    ]),
    [138, 100, 95, 95, 95]
  );

  doc.fontSize(11).font(fonts.bold).fillColor('#142B4A').text('Expense Category Breakdown', 36, doc.y);
  doc.moveDown(0.5);
  drawTable(
    doc,
    fonts,
    ['Category', 'Entries', 'Total Amount (Rs.)'],
    categoryBreakdown.map((c) => [c.categoryKey, c.count, round2(c.totalAmount).toFixed(2)]),
    [223, 100, 200]
  );

  addFooter(doc, fonts);
  doc.end();
}

export function streamPartyStatementPdf(res, data) {
  const { businessName, party, timeline } = data;
  const safeName = String(party.name || 'party').replace(/[^a-zA-Z0-9_-]/g, '_');
  const { doc, fonts } = setupDoc(
    res,
    `party-statement-${safeName}.pdf`,
    `${businessName} - Party Account Statement`,
    `${party.name}${party.fatherName ? ` S/O ${party.fatherName}` : ''}${party.caste ? ` [${party.caste}]` : ''}${party.village ? ` (${party.village})` : ''}  |  Mobile: ${party.mobile || '-'}`
  );

  drawSummaryBox(doc, fonts, [
    { label: 'Total Work (Debit)', value: `Rs. ${round2(party.totalWork).toFixed(2)}`, color: '#142B4A' },
    { label: 'Total Paid (Credit)', value: `Rs. ${round2(party.totalPaid).toFixed(2)}`, color: '#16A34A' },
    {
      label: 'Balance Due',
      value: `Rs. ${round2(party.dueAmount).toFixed(2)}`,
      color: party.dueAmount > 0 ? '#DC2626' : '#16A34A',
    },
  ]);

  drawTable(
    doc,
    fonts,
    ['Date', 'Type', 'Description', 'Debit (+)', 'Credit (-)', 'Balance'],
    timeline.map((t) => [
      t.date,
      String(t.entryType || '').toUpperCase(),
      t.description,
      t.debit > 0 ? round2(t.debit).toFixed(2) : '-',
      t.credit > 0 ? round2(t.credit).toFixed(2) : '-',
      round2(t.runningBalance).toFixed(2),
    ]),
    [64, 54, 205, 66, 66, 68]
  );

  addFooter(doc, fonts);
  doc.end();
}


/**
 * Generates the authentic Yellow JCB-2011 Paper Bill Slip PDF matching
 * the traditional Indian JCB work slip (क्रमांक, दिनांक, नाम, गाँव, कार्य का नाम,
 * रिडिंग, मोबाईल नम्बर, चालू / बन्द / कुल table, टोटल घन्टा, अन्य विवरण, हस्ताक्षर).
 */
export function streamJcbBillPdf(res, { businessName, timer }) {
  const serial = timer.billCode || timer.serialNo || String(timer.id || '').slice(-4);
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="jcb-bill-${String(serial).replace(/[^a-zA-Z0-9_-]/g, '_')}-A5.pdf"`);

  const slots = Array.isArray(timer.workSlots) && timer.workSlots.length > 0
    ? timer.workSlots
    : [{ type: 'work', startTime: timer.startTime, endTime: timer.endTime, durationMinutes: timer.durationMinutes || 0 }];
  const rowCount = Math.max(5, Math.min(8, slots.length));

  // Exact A5 Landscape (210 x 148 mm = 595.28 x 419.53 pt) — edge-to-edge half-A4 with ZERO wasted space!
  const doc = new PDFDocument({ margin: 6, size: [595.28, 419.53] });
  doc.pipe(res);
  const fonts = registerFonts(doc);

  const fmtIstTime = (iso) => {
    if (!iso) return '-';
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return '-';
    const ist = new Date(d.getTime() + 5.5 * 60 * 60 * 1000);
    const hh = ist.getUTCHours();
    const mm = String(ist.getUTCMinutes()).padStart(2, '0');
    const ampm = hh >= 12 ? 'PM' : 'AM';
    const h12 = hh % 12 === 0 ? 12 : hh % 12;
    return `${String(h12).padStart(2, '0')}:${mm} ${ampm}`;
  };
  const fmtIstDate = (iso) => {
    if (!iso) return '-';
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return String(iso).slice(0, 10);
    const ist = new Date(d.getTime() + 5.5 * 60 * 60 * 1000);
    return `${String(ist.getUTCDate()).padStart(2, '0')}-${String(ist.getUTCMonth() + 1).padStart(2, '0')}-${ist.getUTCFullYear()}`;
  };
  const fmtHHMM = (mins) => {
    const m = Math.max(0, Math.round(Number(mins || 0)));
    const h = Math.floor(m / 60);
    const r = m % 60;
    return `${h}:${String(r).padStart(2, '0')}`;
  };

  // Clean White Print-Ready Exact Half-A4 (A5 Landscape 210 x 148 mm) — Larger text + Punch-safe margins!
  const pw = doc.page.width;
  const ph = doc.page.height;
  const boxTop = 6;
  const boxH = ph - 12;
  doc.rect(0, 0, pw, ph).fill('#FFFFFF');
  doc.lineWidth(1.3).rect(14, boxTop, pw - 28, boxH).stroke('#111827');

  // Extra left/right inner padding (x0 = 32) so punch holes NEVER cut Party Name or Bill No!
  const x0 = 32;
  const w = pw - 64;
  let y = boxTop + 8;

  const vehLabel = `${timer.vehicleName || 'JCB'}${timer.registrationNo ? ` (${timer.registrationNo})` : ''}`;
  doc.fillColor('#111827').font(fonts.bold).fontSize(16).text(vehLabel, x0, y, { width: w, align: 'center' });
  y += 19;
  doc.font(fonts.bold).fontSize(10.5).text(businessName || '', x0, y, { width: w, align: 'center' });
  y += 15;

  // Right-aligned Bill No. directly above Date (100% safe from left-side paper punching!)
  doc.font(fonts.bold).fontSize(11.5).fillColor('#DC2626')
    .text(`क्रमांक: ${serial}`, x0 + w - 180, y, { width: 180, align: 'right' });
  y += 15;
  doc.font(fonts.bold).fontSize(11).fillColor('#111827')
    .text(`दिनांक: ${fmtIstDate(timer.startTime)}`, x0 + w - 180, y, { width: 180, align: 'right' });
  y += 16;
  doc.moveTo(x0, y).lineTo(x0 + w, y).lineWidth(0.8).stroke('#111827');
  y += 5;

  const custName = timer.customerName || timer.partyName || '-';
  const village = timer.customerVillage || timer.partyVillage || '-';
  const mobile = timer.customerMobile || timer.partyMobile || '-';
  const workName = timer.workName || (timer.billingMode === 'per_trip' ? 'फेरा / ट्रिप' : 'JCB कार्य');
  const fmtReading = (v) => (v != null && !Number.isNaN(Number(v)) ? Number(v).toFixed(1) : '-');
  const reading = `${fmtReading(timer.startReadingHours)} -> ${fmtReading(timer.endReadingHours)}`;

  // Center-aligned big bold Party Name & Mobile (punch-safe, clean layout!)
  doc.font(fonts.bold).fontSize(13.5).fillColor('#111827')
    .text(`नाम: ${custName}${village !== '-' ? ` (${village})` : ''}`, x0, y, { width: w, align: 'center' });
  y += 17;
  doc.font(fonts.bold).fontSize(10.5).fillColor('#374151')
    .text(`मोबाईल: ${mobile}`, x0, y, { width: w, align: 'center' });
  y += 15;
  doc.moveTo(x0, y - 2).lineTo(x0 + w, y - 2).lineWidth(0.5).stroke('#9CA3AF');

  doc.font(fonts.bold).fontSize(10.5).fillColor('#111827').text('कार्य: ', x0, y, { continued: true });
  doc.font(fonts.regular).text(workName);
  doc.font(fonts.bold).text('रिडिंग: ', x0 + w / 2, y, { continued: true });
  doc.font(fonts.regular).text(reading);
  y += 16;

  const cols = [w * 0.27, w * 0.27, w * 0.20, w * 0.26];
  const headers = ['चालू', 'बन्द', 'कुल', 'विवरण'];
  doc.rect(x0, y, w, 20).fillAndStroke('#F3F4F6', '#111827');
  let cx = x0;
  headers.forEach((h, i) => {
    doc.fillColor('#111827').font(fonts.bold).fontSize(10.5).text(h, cx + 3, y + 4.5, { width: cols[i] - 6, align: 'center' });
    cx += cols[i];
  });
  y += 20;

  const rowH = rowCount <= 6 ? 21 : 17;
  for (let i = 0; i < rowCount; i++) {
    const sl = slots[i];
    doc.rect(x0, y, w, rowH).stroke('#111827');
    let rx = x0;
    const rowVals = sl
      ? [
          fmtIstTime(sl.startTime),
          sl.endTime ? fmtIstTime(sl.endTime) : 'चालू',
          fmtHHMM(sl.durationMinutes),
          sl.type === 'break' ? 'ब्रेक' : 'काम',
        ]
      : ['', '', '', ''];
    rowVals.forEach((val, idx) => {
      if (idx > 0) doc.moveTo(rx, y).lineTo(rx, y + rowH).stroke('#111827');
      doc.fillColor(sl?.type === 'break' ? '#B45309' : '#111827')
        .font(fonts.regular)
        .fontSize(9)
        .text(val, rx + 2, y + (rowH - 10) / 2, { width: cols[idx] - 4, align: 'center' });
      rx += cols[idx];
    });
    y += rowH;
  }

  const workMins = timer.totalWorkMinutes || timer.durationMinutes || 0;
  doc.rect(x0, y, w, 19).fillAndStroke('#F3F4F6', '#111827');
  doc.fillColor('#111827').font(fonts.bold).fontSize(9).text('कुल काम', x0 + 4, y + 5, { width: cols[0] + cols[1] - 8, align: 'right' });
  doc.text(timer.billingMode === 'per_trip' ? `${timer.tripsCount || 1} फेरे` : fmtHHMM(workMins), x0 + cols[0] + cols[1] + 2, y + 5, { width: cols[2] - 4, align: 'center' });
  const rate = Number(timer.rate || 0);
  const calcBilled = timer.billingMode === 'per_trip'
    ? round2((timer.tripsCount || 1) * rate)
    : round2((workMins * rate) / 60);
  const billed = timer.finalAmount != null ? round2(Number(timer.finalAmount)) : calcBilled;
  doc.text(`₹${billed.toFixed(0)}`, x0 + cols[0] + cols[1] + cols[2] + 2, y + 5, { width: cols[3] - 4, align: 'center' });
  y += 23;

  const maxRate = Number(timer.maxRate || 0);
  const disc = Number(timer.discountAmount || 0);
  const payStatus =
    timer.paymentStatus === 'paid_cash'
      ? 'भुगतान: नकद जमा (PAID ✓)'
      : timer.paymentStatus === 'paid_online'
        ? 'भुगतान: ऑनलाइन जमा (PAID ✓)'
        : timer.paymentStatus === 'partial'
          ? `भुगतान: आंशिक (₹${Math.round(Number(timer.paidAmount || 0))} मिला)`
          : 'भुगतान: उधार / बाकी (DUE)';
  const detailLines = [
    `रेट: ₹${rate}/${timer.billingMode === 'per_trip' ? 'फेरा' : 'घंटा'}${disc > 0 ? ` • छूट: -₹${Math.round(disc)}` : ''} • कुल राशि: ₹${billed.toFixed(0)}`,
    payStatus,
    timer.totalBreakMinutes > 0 ? `ब्रेक: ${fmtHHMM(timer.totalBreakMinutes)} (बिल में शामिल नहीं)` : '',
    timer.notes ? `विवरण: ${timer.notes}` : '',
  ].filter(Boolean);

  detailLines.forEach((line, idx) => {
    const isStatus = idx === 1;
    doc.font(isStatus ? fonts.bold : fonts.regular)
      .fontSize(10.5)
      .fillColor(isStatus ? (timer.paymentStatus?.startsWith('paid') ? '#15803D' : '#DC2626') : '#111827')
      .text(line, x0 + 2, y, { width: w - 4 });
    y += 15;
  });

  // Place Driver & Party signatures cleanly inside bottom of exact 210x148 mm A5 Landscape box!
  const sigY = boxTop + boxH - 20;
  doc.font(fonts.bold).fontSize(10).fillColor('#111827');
  doc.text(`ड्राईवर (${timer.driverName || ''})`, x0, sigY, { width: w / 2 });
  doc.text('पार्टी हस्ताक्षर', x0 + w / 2, sigY, { width: w / 2, align: 'right' });

  doc.end();
}

/**
 * Compact Cash/UPI Receipt Voucher PDF Slip (360 x 270 pt)
 */
export function streamReceiptVoucherPdf(res, { businessName, receipt, party, collectorName }) {
  const rNo = receipt.receiptNo || String(receipt.id || receipt._id || '').slice(-4);
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="receipt-${String(rNo).replace(/[^a-zA-Z0-9_-]/g, '_')}.pdf"`);

  const doc = new PDFDocument({ margin: 16, size: [360, 275] });
  doc.pipe(res);
  const fonts = registerFonts(doc);

  const pw = doc.page.width;
  const ph = doc.page.height;
  doc.rect(0, 0, pw, ph).fill('#FFFFFF');
  doc.lineWidth(1.2).rect(12, 12, pw - 24, ph - 24).stroke('#111827');

  const x0 = 20;
  const w = pw - 40;
  let y = 18;

  doc.fillColor('#111827').font(fonts.bold).fontSize(13).text(businessName || 'Shree Ganesh Earthmovers', x0, y, { width: w, align: 'center' });
  y += 16;
  doc.font(fonts.bold).fontSize(10).fillColor('#15803D').text('भुगतान रसीद / RECEIPT VOUCHER', x0, y, { width: w, align: 'center' });
  y += 16;

  doc.font(fonts.bold).fontSize(9).fillColor('#111827').text('रसीद नं: ', x0, y, { continued: true });
  doc.fillColor('#DC2626').text(String(rNo));
  doc.fillColor('#111827').text(`दिनांक: ${receipt.date || '-'}`, x0 + w - 120, y, { width: 120, align: 'right' });
  y += 15;
  doc.moveTo(x0, y).lineTo(x0 + w, y).lineWidth(0.7).stroke('#111827');
  y += 7;

  const drawRow = (label, value, highlightColor) => {
    doc.font(fonts.bold).fontSize(9).fillColor('#111827').text(`${label}: `, x0, y, { continued: true });
    doc.font(highlightColor ? fonts.bold : fonts.regular).fillColor(highlightColor || '#111827').text(String(value));
    y += 16;
  };

  drawRow('पार्टी / ग्राहक', `${party?.name || '-'}${party?.village ? ` (${party.village})` : ''}`);
  drawRow('प्राप्त राशि', `₹${Math.round(Number(receipt.amount || 0))} (${String(receipt.paymentMode || 'cash').toUpperCase()})`, '#15803D');
  drawRow('वसूलीकर्ता', collectorName || 'Admin / मालिक');
  drawRow('विवरण (Narration)', receipt.narration || receipt.notes || 'उधार वसूली / खाता जमा');
  if (party?.dueAmount != null) {
    drawRow('शेष बकाया', `₹${Math.round(Number(party.dueAmount || 0))}`, Number(party.dueAmount || 0) > 0 ? '#DC2626' : '#15803D');
  }

  const sigY = ph - 34;
  doc.font(fonts.bold).fontSize(8.5).fillColor('#111827');
  doc.text(`प्राप्तकर्ता (${collectorName || 'Admin'})`, x0, sigY, { width: w / 2 });
  doc.text('ग्राहक हस्ताक्षर', x0 + w / 2, sigY, { width: w / 2, align: 'right' });

  doc.end();
}

/**
 * Draws one JCB Bill Slip inside an arbitrary bounding box (boxX, boxY, boxW, boxH)
 * so we can pack 2 bills per A4 (2up / 2copy) or 4 bills per A4 (4up 2x2) with ZERO wasted paper!
 */
function drawJcbSlipInBox(doc, fonts, { businessName, timer, copyTag, x, y, w, h, compact = false }) {
  const fmtIstTime = (iso) => {
    if (!iso) return '-';
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return '-';
    const ist = new Date(d.getTime() + 5.5 * 60 * 60 * 1000);
    const hh = ist.getUTCHours();
    const mm = String(ist.getUTCMinutes()).padStart(2, '0');
    const ampm = hh >= 12 ? 'PM' : 'AM';
    const h12 = hh % 12 === 0 ? 12 : hh % 12;
    return `${String(h12).padStart(2, '0')}:${mm} ${ampm}`;
  };
  const fmtIstDate = (iso) => {
    if (!iso) return '-';
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return String(iso).slice(0, 10);
    const ist = new Date(d.getTime() + 5.5 * 60 * 60 * 1000);
    return `${String(ist.getUTCDate()).padStart(2, '0')}-${String(ist.getUTCMonth() + 1).padStart(2, '0')}-${ist.getUTCFullYear()}`;
  };
  const fmtHHMM = (mins) => {
    const m = Math.max(0, Math.round(Number(mins || 0)));
    return `${Math.floor(m / 60)}:${String(m % 60).padStart(2, '0')}`;
  };

  doc.lineWidth(1).rect(x, y, w, h).stroke('#111827');
  const pad = compact ? 7 : 10;
  const x0 = x + pad;
  const iw = w - pad * 2;
  let cy = y + (compact ? 6 : 8);

  const fsTitle = compact ? 10 : 12.5;
  const fsSub = compact ? 7 : 8.5;
  const fsBody = compact ? 7.2 : 8.5;
  const rowH = compact ? 12.5 : 15;

  const serial = timer.billCode || timer.serialNo || String(timer.id || '').slice(-4);
  const vehLabel = `${timer.vehicleName || 'JCB'}${timer.registrationNo ? ` (${timer.registrationNo})` : ''}`;
  doc.fillColor('#111827').font(fonts.bold).fontSize(fsTitle).text(vehLabel, x0, cy, { width: iw, align: 'center' });
  cy += fsTitle + 2;
  doc.font(fonts.regular).fontSize(fsSub).text(`${businessName || ''}${copyTag ? ` • ${copyTag}` : ''}`, x0, cy, { width: iw, align: 'center' });
  cy += fsSub + 3;

  doc.font(fonts.bold).fontSize(fsBody).fillColor('#111827').text('क्रमांक: ', x0, cy, { continued: true });
  doc.fillColor('#DC2626').text(String(serial));
  doc.fillColor('#111827').text(`दिनांक: ${fmtIstDate(timer.startTime)}`, x0 + iw - 95, cy, { width: 95, align: 'right' });
  cy += fsBody + 4;
  doc.moveTo(x0, cy).lineTo(x0 + iw, cy).lineWidth(0.5).stroke('#111827');
  cy += 3;

  const custName = timer.customerName || timer.partyName || '-';
  const village = timer.customerVillage || timer.partyVillage || '-';
  const mobile = timer.customerMobile || timer.partyMobile || '-';
  const workName = timer.workName || (timer.billingMode === 'per_trip' ? 'फेरा / ट्रिप' : 'JCB कार्य');
  const fmtReading = (v) => (v != null && !Number.isNaN(Number(v)) ? Number(v).toFixed(1) : '-');
  const reading = `${fmtReading(timer.startReadingHours)} -> ${fmtReading(timer.endReadingHours)}`;

  doc.font(fonts.bold).fontSize(compact ? fsBody + 1 : fsBody + 2.5).fillColor('#111827')
    .text(`नाम: ${custName}${village !== '-' ? ` (${village})` : ''}`, x0, cy, { width: iw, align: 'center' });
  cy += (compact ? fsBody + 4 : fsBody + 6);
  doc.font(fonts.bold).text('कार्य: ', x0, cy, { continued: true });
  doc.font(fonts.regular).text(`${workName}  •  मो: ${mobile}`, { width: iw });
  cy += fsBody + 4;
  doc.font(fonts.bold).text('रिडिंग: ', x0, cy, { continued: true });
  doc.font(fonts.regular).text(reading, { width: iw });
  cy += fsBody + 5;

  const cols = [iw * 0.27, iw * 0.27, iw * 0.20, iw * 0.26];
  const headers = ['चालू', 'बन्द', 'कुल', 'विवरण'];
  doc.rect(x0, cy, iw, rowH).fillAndStroke('#F3F4F6', '#111827');
  let cx = x0;
  headers.forEach((hdr, i) => {
    doc.fillColor('#111827').font(fonts.bold).fontSize(fsBody - 0.5).text(hdr, cx + 2, cy + 3, { width: cols[i] - 4, align: 'center' });
    cx += cols[i];
  });
  cy += rowH;

  const rawSlots = Array.isArray(timer.workSlots) && timer.workSlots.length > 0
    ? timer.workSlots
    : [{ type: 'work', startTime: timer.startTime, endTime: timer.endTime, durationMinutes: timer.durationMinutes || 0 }];
  const maxRows = compact ? 5 : 7;
  const slots = rawSlots.slice(0, maxRows);

  for (const sl of slots) {
    doc.rect(x0, cy, iw, rowH).stroke('#111827');
    let rx = x0;
    const vals = [
      fmtIstTime(sl.startTime),
      sl.endTime ? fmtIstTime(sl.endTime) : 'चालू',
      fmtHHMM(sl.durationMinutes),
      sl.type === 'break' ? 'ब्रेक' : 'काम',
    ];
    vals.forEach((val, idx) => {
      if (idx > 0) doc.moveTo(rx, cy).lineTo(rx, cy + rowH).stroke('#111827');
      doc.fillColor(sl.type === 'break' ? '#B45309' : '#111827')
        .font(fonts.regular)
        .fontSize(fsBody - 0.7)
        .text(val, rx + 1, cy + 3, { width: cols[idx] - 2, align: 'center' });
      rx += cols[idx];
    });
    cy += rowH;
  }

  const workMins = timer.totalWorkMinutes || timer.durationMinutes || 0;
  const rate = Number(timer.rate || 0);
  const calcBilled = timer.billingMode === 'per_trip'
    ? round2((timer.tripsCount || 1) * rate)
    : round2((workMins * rate) / 60);
  const billed = timer.finalAmount != null ? round2(Number(timer.finalAmount)) : calcBilled;

  doc.rect(x0, cy, iw, rowH + 2).fillAndStroke('#F3F4F6', '#111827');
  doc.fillColor('#111827').font(fonts.bold).fontSize(fsBody).text('कुल काम', x0 + 3, cy + 3.5, { width: cols[0] + cols[1] - 6, align: 'right' });
  doc.text(timer.billingMode === 'per_trip' ? `${timer.tripsCount || 1} फेरे` : fmtHHMM(workMins), x0 + cols[0] + cols[1] + 2, cy + 3.5, { width: cols[2] - 4, align: 'center' });
  doc.text(`₹${billed.toFixed(0)}`, x0 + cols[0] + cols[1] + cols[2] + 2, cy + 3.5, { width: cols[3] - 4, align: 'center' });
  cy += rowH + 6;

  const disc = Number(timer.discountAmount || 0);
  const isPaid = timer.paymentStatus === 'paid_cash' || timer.paymentStatus === 'paid_online';
  const payText = isPaid
    ? `भुगतान: जमा ✓${timer.paidDate ? ` (${timer.paidDate})` : ''}`
    : timer.paymentStatus === 'partial'
      ? `भुगतान: आंशिक (₹${Math.round(Number(timer.paidAmount || 0))} मिला)`
      : 'भुगतान: उधार / बाकी (DUE)';
  doc.font(fonts.regular).fontSize(fsBody - 0.5).fillColor('#111827')
    .text(`रेट: ₹${rate}/${timer.billingMode === 'per_trip' ? 'फेरा' : 'घंटा'} • कुल राशि: ₹${billed.toFixed(0)}`, x0, cy, { width: iw });
  cy += fsBody + 3;
  doc.font(fonts.bold).fontSize(fsBody - 0.3).fillColor(isPaid ? '#15803D' : '#DC2626')
    .text(payText, x0, cy, { width: iw });

  const sigY = y + h - (compact ? 16 : 20);
  doc.font(fonts.bold).fontSize(fsBody - 0.7).fillColor('#111827');
  doc.text(`ड्राईवर (${timer.driverName || ''})`, x0, sigY, { width: iw / 2 });
  doc.text('पार्टी हस्ताक्षर', x0 + iw / 2, sigY, { width: iw / 2, align: 'right' });
}

/**
 * Smart A4 Multi-Bill Print PDF (Zero Paper Waste!):
 * - layout = '2up'   -> 2 bills per A4 page (Top + Bottom with dashed scissor cut line)
 * - layout = '4up'   -> 4 bills per A4 page (2x2 grid with dashed cut lines)
 * - layout = '2copy' -> 1 bill printed TWICE on 1 A4 (Top: ग्राहक कॉपी, Bottom: ऑफिस कॉपी)
 */
export function streamMultiJcbBillPdf(res, { businessName, timers = [], layout = '2up' }) {
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="jcb-bills-${layout}.pdf"`);

  // '1up': Separate A5 Landscape (210x148 mm) page for EVERY selected bill (1 bill per half-A4 sheet!)
  if (layout === '1up') {
    const a5Doc = new PDFDocument({ margin: 6, size: [595.28, 419.53] });
    a5Doc.pipe(res);
    const a5Fonts = registerFonts(a5Doc);
    const a5W = a5Doc.page.width;
    const a5H = a5Doc.page.height;
    timers.forEach((t, idx) => {
      if (idx > 0) a5Doc.addPage({ margin: 6, size: [595.28, 419.53] });
      a5Doc.rect(0, 0, a5W, a5H).fill('#FFFFFF');
      drawJcbSlipInBox(a5Doc, a5Fonts, {
        businessName,
        timer: t,
        x: 8,
        y: 6,
        w: a5W - 16,
        h: a5H - 12,
        compact: false,
      });
    });
    a5Doc.end();
    return;
  }

  const doc = new PDFDocument({ margin: 18, size: 'A4' });
  doc.pipe(res);
  const fonts = registerFonts(doc);

  const pw = doc.page.width; // 595.28
  const ph = doc.page.height; // 841.89
  const m = 18;

  if (layout === '2copy' && timers.length > 0) {
    const t = timers[0];
    const halfH = (ph - m * 2 - 20) / 2;
    drawJcbSlipInBox(doc, fonts, { businessName, timer: t, copyTag: 'ग्राहक कॉपी', x: m, y: m, w: pw - m * 2, h: halfH });
    doc.save().dash(5, { space: 4 }).moveTo(m, m + halfH + 10).lineTo(pw - m, m + halfH + 10).stroke('#9CA3AF').undash().restore();
    drawJcbSlipInBox(doc, fonts, { businessName, timer: t, copyTag: 'ऑफिस कॉपी', x: m, y: m + halfH + 20, w: pw - m * 2, h: halfH });
    doc.end();
    return;
  }

  if (layout === '4up') {
    const cellW = (pw - m * 2 - 14) / 2;
    const cellH = (ph - m * 2 - 14) / 2;
    for (let i = 0; i < timers.length; i += 4) {
      if (i > 0) doc.addPage({ margin: 18, size: 'A4' });
      const slice = timers.slice(i, i + 4);
      // Cut guides
      doc.save().dash(4, { space: 4 })
        .moveTo(m + cellW + 7, m).lineTo(m + cellW + 7, ph - m)
        .moveTo(m, m + cellH + 7).lineTo(pw - m, m + cellH + 7)
        .stroke('#9CA3AF').undash().restore();
      const coords = [
        [m, m],
        [m + cellW + 14, m],
        [m, m + cellH + 14],
        [m + cellW + 14, m + cellH + 14],
      ];
      slice.forEach((t, idx) => {
        drawJcbSlipInBox(doc, fonts, {
          businessName,
          timer: t,
          x: coords[idx][0],
          y: coords[idx][1],
          w: cellW,
          h: cellH,
          compact: true,
        });
      });
    }
    doc.end();
    return;
  }

  // Default: '2up' (2 bills per A4 page, top + bottom with scissor cut line)
  const halfH = (ph - m * 2 - 20) / 2;
  for (let i = 0; i < timers.length; i += 2) {
    if (i > 0) doc.addPage({ margin: 18, size: 'A4' });
    drawJcbSlipInBox(doc, fonts, { businessName, timer: timers[i], x: m, y: m, w: pw - m * 2, h: halfH });
    if (timers[i + 1]) {
      doc.save().dash(5, { space: 4 }).moveTo(m, m + halfH + 10).lineTo(pw - m, m + halfH + 10).stroke('#9CA3AF').undash().restore();
      drawJcbSlipInBox(doc, fonts, { businessName, timer: timers[i + 1], x: m, y: m + halfH + 20, w: pw - m * 2, h: halfH });
    }
  }
  doc.end();
}

export function streamSupplierStatementPdf(res, data) {
  const { businessName, supplier, summary, timeline, from, to } = data;
  const periodLabel = from || to ? ` • अवधि: ${from || 'शुरू'} से ${to || 'आज'}` : '';
  const subtitleParts = [
    `${supplier.name} (${supplier.type || 'supplier'})`,
    supplier.village || null,
    supplier.mobile || null,
  ].filter(Boolean);

  const { doc, fonts } = setupDoc(
    res,
    `supplier-ledger-${String(supplier.name || 'supplier').replace(/[^a-zA-Z0-9\u0900-\u097F_-]/g, '_')}.pdf`,
    `${businessName} - खाताबही (Supplier Ledger)`,
    `${subtitleParts.join(' • ')}${periodLabel}`
  );

  const closing = round2(summary.closingBalance || 0);
  drawSummaryBox(doc, fonts, [
    { label: 'प्रारंभिक शेष (Opening)', value: `Rs. ${round2(summary.broughtForward ?? summary.openingBalance ?? 0)}` },
    { label: 'कुल खरीदी (नामे)', value: `Rs. ${round2(summary.totalDebit || 0)}`, color: '#B45309' },
    { label: 'कुल भुगतान (जमा)', value: `Rs. ${round2(summary.totalCredit || 0)}`, color: '#16A34A' },
    {
      label: 'बाकी देना (Balance)',
      value: `Rs. ${closing}`,
      color: closing > 0 ? '#DC2626' : '#16A34A',
    },
  ]);

  const rows = (timeline || []).map((item) => [
    item.date || '-',
    item.particulars || '-',
    item.debit > 0 ? `Rs. ${round2(item.debit)}` : '-',
    item.credit > 0 ? `Rs. ${round2(item.credit)}` : '-',
    `Rs. ${round2(item.runningBalance || 0)}`,
  ]);

  drawTable(
    doc,
    fonts,
    ['तिथि', 'विवरण (ड्राइवर • गाड़ी / सामान)', 'नामे (Debit)', 'जमा (Credit)', 'शेष (Balance)'],
    rows.length ? rows : [['-', 'कोई एंट्री नहीं मिली', '-', '-', `Rs. ${closing}`]],
    [72, 225, 72, 72, 82]
  );

  addFooter(doc, fonts);
  doc.end();
}

