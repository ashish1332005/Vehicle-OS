import PDFDocument from 'pdfkit';
import { round2 } from './helpers.js';

function setupDoc(res, filename, title, subtitle) {
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);

  const doc = new PDFDocument({ margin: 40, size: 'A4' });
  doc.pipe(res);

  // Header Banner
  doc.rect(40, 40, 515, 58).fill('#1E293B');
  doc.fillColor('#FACC15').fontSize(17).font('Helvetica-Bold').text(title, 54, 52);
  doc.fillColor('#E2E8F0').fontSize(10).font('Helvetica').text(subtitle, 54, 75);
  doc.fillColor('#0F172A').moveDown(2);
  doc.y = 114;

  return doc;
}

function drawSummaryBox(doc, items) {
  const startX = 40;
  const startY = doc.y;
  const boxWidth = 515 / items.length;

  items.forEach((item, idx) => {
    const x = startX + idx * boxWidth;
    doc.rect(x, startY, boxWidth - 6, 48).fillAndStroke('#F8FAFC', '#CBD5E1');
    doc.fillColor('#64748B').fontSize(8.5).font('Helvetica').text(item.label, x + 8, startY + 9, { width: boxWidth - 20 });
    doc.fillColor(item.color || '#0F172A').fontSize(13).font('Helvetica-Bold').text(item.value, x + 8, startY + 24, { width: boxWidth - 20 });
  });

  doc.y = startY + 62;
  doc.fillColor('#0F172A');
}

function drawTable(doc, headers, rows, colWidths) {
  const startX = 40;
  let y = doc.y;

  const renderHeader = () => {
    doc.rect(startX, y, 515, 22).fill('#0F172A');
    let x = startX;
    headers.forEach((h, i) => {
      doc.fillColor('#FFFFFF').fontSize(8.5).font('Helvetica-Bold').text(h, x + 4, y + 6, { width: colWidths[i] - 8 });
      x += colWidths[i];
    });
    y += 22;
  };

  renderHeader();

  rows.forEach((row, rIdx) => {
    if (y > 760) {
      doc.addPage();
      y = 40;
      renderHeader();
    }
    if (rIdx % 2 === 1) {
      doc.rect(startX, y, 515, 19).fill('#F8FAFC');
    }
    let x = startX;
    row.forEach((cell, cIdx) => {
      doc.fillColor('#1E293B').fontSize(8).font('Helvetica').text(String(cell ?? '-'), x + 4, y + 5, {
        width: colWidths[cIdx] - 8,
        ellipsis: true,
        lineBreak: false,
      });
      x += colWidths[cIdx];
    });
    y += 19;
  });

  doc.y = y + 12;
}

function addFooter(doc) {
  const y = 795;
  doc.fontSize(8).fillColor('#64748B').text(
    `Generated on ${new Date().toISOString().slice(0, 19).replace('T', ' ')} | Vehicle & Machinery Management System`,
    40,
    y,
    { align: 'center', width: 515 }
  );
}

export function streamRentReportPdf(res, data) {
  const { from, to, businessName, summary, entries } = data;
  const doc = setupDoc(
    res,
    `rent-report-${from}-to-${to}.pdf`,
    `${businessName} - Rent / Sale Report`,
    `Period: ${from} to ${to} | Total Entries: ${summary.count}`
  );

  drawSummaryBox(doc, [
    { label: 'Total Rent Income', value: `Rs. ${round2(summary.totalRent).toFixed(2)}`, color: '#15803D' },
    { label: 'Total Trips / Qty', value: String(round2(summary.totalQuantity)), color: '#0F172A' },
    { label: 'Total Entries', value: String(summary.count), color: '#1D4ED8' },
  ]);

  drawTable(
    doc,
    ['Date', 'Vehicle', 'Party', 'Mode', 'Qty', 'Rate', 'Total (Rs.)'],
    entries.map((e) => [
      e.date,
      e.vehicleName || '-',
      e.partyName || '-',
      e.billingMode,
      e.quantity,
      round2(e.rate).toFixed(2),
      round2(e.totalAmount).toFixed(2),
    ]),
    [65, 85, 115, 60, 45, 65, 80]
  );

  addFooter(doc);
  doc.end();
}

export function streamExpenseReportPdf(res, data) {
  const { from, to, businessName, summary, entries } = data;
  const doc = setupDoc(
    res,
    `expense-report-${from}-to-${to}.pdf`,
    `${businessName} - Expense / Purchase Report`,
    `Period: ${from} to ${to} | Total Entries: ${summary.count}`
  );

  drawSummaryBox(doc, [
    { label: 'Total Expenses', value: `Rs. ${round2(summary.totalExpense).toFixed(2)}`, color: '#B91C1C' },
    { label: 'Total Fuel (Litres)', value: `${round2(summary.totalFuelLitres)} L`, color: '#B45309' },
    { label: 'Total Entries', value: String(summary.count), color: '#0F172A' },
  ]);

  drawTable(
    doc,
    ['Date', 'Category', 'Vehicle', 'Mode', 'Vendor/Desc', 'Amount (Rs.)'],
    entries.map((e) => [
      e.date,
      e.categoryKey,
      e.vehicleName || 'General',
      e.paymentMode.toUpperCase(),
      e.description || e.vendorName || '-',
      round2(e.amount).toFixed(2),
    ]),
    [65, 75, 85, 50, 155, 85]
  );

  addFooter(doc);
  doc.end();
}

export function streamServiceHistoryPdf(res, data) {
  const { businessName, vehicle, logs } = data;
  const doc = setupDoc(
    res,
    `service-history-${vehicle ? vehicle.registrationNo : 'all'}.pdf`,
    `${businessName} - Service History Statement`,
    vehicle
      ? `Machine: ${vehicle.name} (${vehicle.registrationNo}) | Current Reading: ${vehicle.currentHours} hrs / ${vehicle.currentKm} km`
      : 'All Vehicles Service History'
  );

  const totalCost = logs.reduce((s, l) => s + Number(l.cost || 0), 0);
  drawSummaryBox(doc, [
    { label: 'Total Services', value: String(logs.length), color: '#1D4ED8' },
    { label: 'Total Service Cost', value: `Rs. ${round2(totalCost).toFixed(2)}`, color: '#B91C1C' },
  ]);

  drawTable(
    doc,
    ['Date', 'Vehicle', 'Service Type', 'Hours', 'KM', 'Cost (Rs.)', 'Notes'],
    logs.map((l) => [
      l.date,
      l.vehicleName || vehicle?.name || '-',
      l.serviceType,
      l.hoursAtService ?? '-',
      l.kmAtService ?? '-',
      round2(l.cost).toFixed(2),
      l.notes || '-',
    ]),
    [62, 80, 75, 50, 50, 68, 130]
  );

  addFooter(doc);
  doc.end();
}

export function streamProfitLossPdf(res, data) {
  const { from, to, businessName, summary, vehicleBreakdown, categoryBreakdown } = data;
  const doc = setupDoc(
    res,
    `profit-loss-${from}-to-${to}.pdf`,
    `${businessName} - Net Profit & Loss Report`,
    `Period: ${from} to ${to}`
  );

  drawSummaryBox(doc, [
    { label: 'Total Income (Rent)', value: `Rs. ${round2(summary.totalRentIncome).toFixed(2)}`, color: '#15803D' },
    { label: 'Expenses (Purchase)', value: `Rs. ${round2(summary.totalExpenses).toFixed(2)}`, color: '#B91C1C' },
    { label: 'Driver Salaries', value: `Rs. ${round2(summary.totalDriverSalary).toFixed(2)}`, color: '#B45309' },
    {
      label: 'Net Profit / Loss',
      value: `Rs. ${round2(summary.netProfit).toFixed(2)}`,
      color: summary.netProfit >= 0 ? '#15803D' : '#B91C1C',
    },
  ]);

  doc.fontSize(11).font('Helvetica-Bold').fillColor('#0F172A').text('Vehicle-wise Profit Summary', 40, doc.y);
  doc.moveDown(0.5);
  drawTable(
    doc,
    ['Vehicle', 'Reg No', 'Rent Income', 'Expenses', 'Net Profit'],
    vehicleBreakdown.map((v) => [
      v.vehicleName,
      v.registrationNo,
      round2(v.rentIncome).toFixed(2),
      round2(v.expenses).toFixed(2),
      round2(v.netProfit).toFixed(2),
    ]),
    [130, 100, 95, 95, 95]
  );

  doc.fontSize(11).font('Helvetica-Bold').fillColor('#0F172A').text('Expense Category Breakdown', 40, doc.y);
  doc.moveDown(0.5);
  drawTable(
    doc,
    ['Category', 'Entries', 'Total Amount (Rs.)'],
    categoryBreakdown.map((c) => [c.categoryKey, c.count, round2(c.totalAmount).toFixed(2)]),
    [220, 100, 195]
  );

  addFooter(doc);
  doc.end();
}

export function streamPartyStatementPdf(res, data) {
  const { businessName, party, timeline } = data;
  const safeName = String(party.name || 'party').replace(/[^a-zA-Z0-9_-]/g, '_');
  const doc = setupDoc(
    res,
    `party-statement-${safeName}.pdf`,
    `${businessName} - Party Account Statement`,
    `${party.name}${party.fatherName ? ` S/O ${party.fatherName}` : ''}${party.village ? ` (${party.village})` : ''} | Mobile: ${party.mobile || '-'}`
  );

  drawSummaryBox(doc, [
    { label: 'Total Work (Debit)', value: `Rs. ${round2(party.totalWork).toFixed(2)}`, color: '#0F172A' },
    { label: 'Total Paid (Credit)', value: `Rs. ${round2(party.totalPaid).toFixed(2)}`, color: '#15803D' },
    {
      label: 'Balance Due',
      value: `Rs. ${round2(party.dueAmount).toFixed(2)}`,
      color: party.dueAmount > 0 ? '#B91C1C' : '#15803D',
    },
  ]);

  drawTable(
    doc,
    ['Date', 'Type', 'Description', 'Debit (+)', 'Credit (-)', 'Balance'],
    timeline.map((t) => [
      t.date,
      t.entryType.toUpperCase(),
      t.description,
      t.debit > 0 ? round2(t.debit).toFixed(2) : '-',
      t.credit > 0 ? round2(t.credit).toFixed(2) : '-',
      round2(t.runningBalance).toFixed(2),
    ]),
    [62, 55, 200, 66, 66, 66]
  );

  addFooter(doc);
  doc.end();
}
