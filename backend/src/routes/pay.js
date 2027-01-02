import { Router } from 'express';
import mongoose from 'mongoose';
import { Party, RentEntry, Payment, Setting, TimerSession } from '../models/index.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { buildUpiLink, round2 } from '../utils/helpers.js';

const router = Router();

function escHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function renderPayHtml({ businessName, customerName, village, amount, upiId, upiLink, note }) {
  const qrUrl = upiLink
    ? `https://api.qrserver.com/v1/create-qr-code/?size=280x280&data=${encodeURIComponent(upiLink)}`
    : '';
  const amtText = amount > 0 ? `₹${Math.round(amount).toLocaleString('en-IN')}` : '₹0 (कोई बकाया नहीं)';

  return `<!DOCTYPE html>
<html lang="hi">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>${escHtml(businessName)} — ऑनलाइन भुगतान</title>
  <style>
    body { margin: 0; font-family: system-ui, -apple-system, sans-serif; background: #FAFAF9; color: #1F2937; display: flex; justify-content: center; padding: 18px; }
    .card { width: 100%; max-width: 400px; background: #FFFFFF; border-radius: 18px; border: 2px solid #F59E0B; overflow: hidden; box-shadow: 0 8px 24px rgba(0,0,0,0.08); }
    .head { background: #1F2937; color: #F59E0B; padding: 18px; text-align: center; }
    .head h1 { margin: 0; font-size: 20px; font-weight: 800; }
    .head p { margin: 4px 0 0; color: #E5E7EB; font-size: 13px; }
    .body { padding: 20px; text-align: center; }
    .cust { font-size: 16px; font-weight: 700; margin-bottom: 6px; }
    .amt { font-size: 34px; font-weight: 900; color: #DC2626; margin: 6px 0 14px; }
    .amt.zero { color: #16A34A; font-size: 22px; }
    .qr { width: 240px; height: 240px; border: 2px solid #E7E5E4; border-radius: 14px; padding: 8px; background: #FFFFFF; }
    .btn { display: block; width: 100%; box-sizing: border-box; margin-top: 16px; padding: 14px; border-radius: 12px; font-size: 16px; font-weight: 800; text-decoration: none; border: none; cursor: pointer; }
    .btn-pay { background: #16A34A; color: #FFFFFF; }
    .btn-copy { background: #FEF3C7; color: #1F2937; border: 1px solid #F59E0B; margin-top: 10px; }
    .upi { margin-top: 12px; font-size: 14px; font-weight: 700; color: #57534E; }
    .note { margin-top: 10px; font-size: 12px; color: #78716C; }
  </style>
</head>
<body>
  <div class="card">
    <div class="head">
      <h1>${escHtml(businessName)}</h1>
      <p>ऑनलाइन UPI भुगतान / QR कोड</p>
    </div>
    <div class="body">
      <div class="cust">ग्राहक: ${escHtml(customerName)}${village ? ` (${escHtml(village)})` : ''}</div>
      <div class="amt ${amount <= 0 ? 'zero' : ''}">${escHtml(amtText)}</div>
      ${
        upiLink && amount > 0
          ? `<img class="qr" src="${escHtml(qrUrl)}" alt="UPI QR Code" />
             <a class="btn btn-pay" href="${escHtml(upiLink)}">📱 PhonePe / GPay / Paytm से पेमेंट करें</a>
             <button class="btn btn-copy" onclick="navigator.clipboard.writeText('${escHtml(upiId)}');this.innerText='UPI ID कॉपी हो गया ✓'">📋 UPI ID कॉपी करें: ${escHtml(upiId)}</button>
             <div class="note">QR स्कैन करें या ऊपर हरा बटन दबाकर सीधा पेमेंट करें।</div>`
          : `<div class="upi">${upiId ? `UPI ID: ${escHtml(upiId)}` : 'UPI ID सेट नहीं है।'}</div>`
      }
      ${note ? `<div class="note">${escHtml(note)}</div>` : ''}
    </div>
  </div>
</body>
</html>`;
}

async function getUpiSettings() {
  const docs = await Setting.find({ key: { $in: ['business_name', 'upi_id', 'upi_name'] } });
  const map = {};
  for (const d of docs) map[d.key] = d.value;
  const businessName = map.business_name || 'Shree Ganesh Earthmovers';
  return {
    businessName,
    upiId: (map.upi_id || '').trim(),
    upiName: (map.upi_name || businessName).trim(),
  };
}

// GET /pay/bill/:timerId — Public QR payment page for a specific JCB bill
router.get(
  '/bill/:timerId',
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.timerId)) {
      return res.status(404).send('Invalid Bill Link');
    }
    const timer = await TimerSession.findById(req.params.timerId).populate('partyId', 'name village');
    if (!timer) return res.status(404).send('Bill not found');

    const { businessName, upiId, upiName } = await getUpiSettings();
    const isTrip = timer.billingMode === 'per_trip';
    const workMins = timer.totalWorkMinutes || timer.durationMinutes || 0;
    const calcBilled = isTrip
      ? round2((timer.tripsCount || 1) * Number(timer.rate || 0))
      : Math.round((workMins * Number(timer.rate || 0)) / 60);
    const actualBill = timer.finalAmount != null ? round2(Number(timer.finalAmount)) : calcBilled;
    const amount = Math.max(0, round2(actualBill - Number(timer.paidAmount || 0)));

    const upiLink =
      upiId && amount > 0
        ? buildUpiLink({ upiId, name: upiName, amount, note: `JCB Bill #${timer.serialNo || ''}`.trim() })
        : null;

    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    res.send(
      renderPayHtml({
        businessName,
        customerName: timer.customerName || timer.partyId?.name || 'ग्राहक',
        village: timer.customerVillage || timer.partyId?.village || '',
        amount,
        upiId,
        upiLink,
        note: timer.serialNo ? `बिल क्रमांक #${timer.serialNo}` : '',
      })
    );
  })
);

// GET /pay/:partyId — Public QR payment page for a Party's remaining due
router.get(
  '/:partyId',
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.partyId)) {
      return res.status(404).send('Invalid Payment Link');
    }
    const party = await Party.findById(req.params.partyId);
    if (!party) return res.status(404).send('Customer not found');

    const [rents, pays, settings] = await Promise.all([
      RentEntry.find({ partyId: party._id }).select('totalAmount'),
      Payment.find({ partyId: party._id }).select('amount'),
      getUpiSettings(),
    ]);
    const totalWork = round2((party.openingBalance || 0) + rents.reduce((s, r) => s + Number(r.totalAmount || 0), 0));
    const totalPaid = round2(pays.reduce((s, p) => s + Number(p.amount || 0), 0));
    const due = Math.max(0, round2(totalWork - totalPaid));

    const upiLink =
      settings.upiId && due > 0
        ? buildUpiLink({ upiId: settings.upiId, name: settings.upiName, amount: due, note: 'JCB Payment' })
        : null;

    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    res.send(
      renderPayHtml({
        businessName: settings.businessName,
        customerName: party.name,
        village: party.village || '',
        amount: due,
        upiId: settings.upiId,
        upiLink,
        note: `कुल काम: ₹${Math.round(totalWork)} • जमा: ₹${Math.round(totalPaid)}`,
      })
    );
  })
);

export default router;
