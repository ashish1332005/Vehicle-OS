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
