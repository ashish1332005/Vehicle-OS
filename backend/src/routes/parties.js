import { Router } from 'express';
import { z } from 'zod';
import { Party, RentEntry, Payment, Setting, TimerSession, Driver } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { moveToTrash } from '../utils/trash.js';
import { getMessages } from '../config/i18n.js';
import { buildUpiLink, normalizePhoneForWhatsApp, round2, todayStr } from '../utils/helpers.js';
import { streamPartyStatementPdf, streamReceiptVoucherPdf } from '../utils/pdfGenerator.js';
import { allocateReceiptNumberForYear } from './timers.js';

const router = Router();

function istDateFromIso(iso) {
  if (!iso) return todayStr();
  const ms = new Date(iso).getTime();
  if (Number.isNaN(ms)) return todayStr();
  return new Date(ms + 5.5 * 3600 * 1000).toISOString().slice(0, 10);
}

const partySchema = z.object({
  name: z.string().min(1),
  fatherName: z.string().nullable().optional(),
  caste: z.string().nullable().optional(),
  village: z.string().nullable().optional(),
  mobile: z.string().nullable().optional(),
  address: z.string().nullable().optional(),
  gstNo: z.string().nullable().optional(),
  openingBalance: z.number().default(0),
  followUpDate: z.string().nullable().optional(),
  followUpNote: z.string().nullable().optional(),
  isWalkIn: z.boolean().optional(),
  notes: z.string().nullable().optional(),
});

function fullPartyName(party) {
  const n = String(party?.name || '').trim();
  const c = String(party?.caste || '').trim();
  if (!n) return '';
  return c && !n.toLowerCase().includes(c.toLowerCase()) ? `${n} ${c}` : n;
}

async function computePartyTotals(partyDoc) {
  const party = typeof partyDoc.toJSON === 'function' ? partyDoc.toJSON() : { ...partyDoc };
  const [rents, pays] = await Promise.all([
    RentEntry.find({ partyId: party._id }).select('totalAmount'),
    Payment.find({ partyId: party._id }).select('amount'),
  ]);
  const rentSum = rents.reduce((s, r) => s + Number(r.totalAmount || 0), 0);
  const paySum = pays.reduce((s, p) => s + Number(p.amount || 0), 0);
  const totalWork = round2((party.openingBalance || 0) + rentSum);
  const totalPaid = round2(paySum);
  const dueAmount = round2(totalWork - totalPaid);
  const fName = fullPartyName(party);
  return {
    ...party,
    fullName: fName,
    totalWork,
    totalPaid,
    dueAmount,
    workCount: rents.length,
    paymentCount: pays.length,
    displayLabel: `${fName}${party.fatherName ? ` S/O ${party.fatherName}` : ''}${party.village ? ` (${party.village})` : ''}${party.mobile ? ` - ${party.mobile}` : ''}`,
  };
}

// GET /api/parties/search?q=नारायण
router.get(
  '/search',
  authenticate,
  asyncHandler(async (req, res) => {
    const q = String(req.query.q || '').trim();
    const village = String(req.query.village || '').trim();
    const filter = {};
    if (q) {
      const rx = new RegExp(q.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i');
      filter.$or = [{ name: rx }, { fatherName: rx }, { caste: rx }, { village: rx }, { mobile: rx }];
    }
    if (village) {
      filter.village = new RegExp(village.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i');
    }
    const rows = await Party.find(filter).sort({ name: 1, village: 1, fatherName: 1 }).limit(50);
    const enriched = await Promise.all(rows.map(computePartyTotals));
    res.json({
      success: true,
      query: q,
      count: enriched.length,
      data: enriched.map((p) => ({
        id: p.id,
        name: p.name,
        fatherName: p.fatherName,
        caste: p.caste,
        village: p.village,
        mobile: p.mobile,
        dueAmount: p.dueAmount,
        displayLabel: p.displayLabel,
      })),
    });
  })
);

// Batch-compute totals for many parties in 2 single MongoDB aggregations (eliminates N+1 query storm!)
async function computePartiesTotalsBatch(partyDocs) {
  if (!partyDocs.length) return [];
  const ids = partyDocs.map((p) => p._id);
  const [rentAgg, payAgg] = await Promise.all([
    RentEntry.aggregate([
      { $match: { partyId: { $in: ids } } },
      { $group: { _id: '$partyId', sum: { $sum: '$totalAmount' }, count: { $sum: 1 } } },
    ]),
    Payment.aggregate([
      { $match: { partyId: { $in: ids } } },
      { $group: { _id: '$partyId', sum: { $sum: '$amount' }, count: { $sum: 1 } } },
    ]),
  ]);

  const rentMap = new Map(rentAgg.map((r) => [String(r._id), r]));
  const payMap = new Map(payAgg.map((p) => [String(p._id), p]));

  return partyDocs.map((doc) => {
    const party = typeof doc.toJSON === 'function' ? doc.toJSON() : { ...doc };
    const id = String(party._id);
    const r = rentMap.get(id);
    const p = payMap.get(id);
    const totalWork = round2((party.openingBalance || 0) + Number(r?.sum || 0));
    const totalPaid = round2(Number(p?.sum || 0));
    const dueAmount = round2(totalWork - totalPaid);
    const fName = fullPartyName(party);
    return {
      ...party,
      fullName: fName,
      totalWork,
      totalPaid,
      dueAmount,
      workCount: r?.count || 0,
      paymentCount: p?.count || 0,
      displayLabel: `${fName}${party.fatherName ? ` S/O ${party.fatherName}` : ''}${party.village ? ` (${party.village})` : ''}${party.mobile ? ` - ${party.mobile}` : ''}`,
    };
  });
}

// GET /api/parties
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const rows = await Party.find().sort({ name: 1 });
    let data = await computePartiesTotalsBatch(rows);
    if (req.query.dueOnly === 'true') {
      data = data.filter((p) => p.dueAmount > 0);
    }
    const totalDue = round2(data.reduce((s, p) => s + Math.max(0, p.dueAmount), 0));
    res.json({ success: true, count: data.length, totalDue, data });
  })
);

function formatRentQtyForDisplay(r) {
  const mode = String(r.billingMode || 'per_hour');
  const qty = Number(r.quantity || 0);
  const rate = Number(r.rate || 0);
  if (mode === 'per_trip') return `${qty} फेरे @ ₹${Math.round(rate)}`;
  if (mode.includes('minute') || qty > 24) {
    const m = Math.round(qty);
    const h = Math.floor(m / 60);
    const rem = m % 60;
    const hrRate = rate > 0 && rate < 100 ? Math.round(rate * 60) : Math.round(rate);
    const durStr = h > 0 ? (rem > 0 ? `${h} घं ${rem} मि` : `${h} घं`) : `${rem} मि`;
    return `${durStr} @ ₹${hrRate}/घंटा`;
  }
  return `${qty} घं @ ₹${Math.round(rate)}/घंटा`;
}

// GET /api/parties/:id/ledger
router.get(
  '/:id/ledger',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const party = await Party.findById(req.params.id);
    if (!party) return res.status(404).json({ success: false, error: 'Party not found' });
    const { from, to } = req.query;
    const dateFilter = {};
    if (from || to) {
      dateFilter.date = {};
      if (from) dateFilter.date.$gte = from;
      if (to) dateFilter.date.$lte = to;
    }

    const [rentDocs, payDocs, partyTimers] = await Promise.all([
      RentEntry.find({ partyId: party._id, ...dateFilter }).populate('vehicleId', 'name registrationNo'),
      Payment.find({ partyId: party._id, ...dateFilter }),
      TimerSession.find({ partyId: party._id, rentEntryId: { $ne: null } })
        .select('rentEntryId paymentStatus paidAmount paidDate finalAmount totalWorkMinutes durationMinutes rate billingMode tripsCount'),
    ]);

    const timerByRentId = new Map();
    for (const ts of partyTimers) {
      if (ts.rentEntryId) timerByRentId.set(String(ts.rentEntryId), ts);
    }

    const rents = rentDocs.map((doc) => {
      const r = doc.toJSON();
      const vName = r.vehicleId?.name || 'Vehicle';
      const ts = timerByRentId.get(String(r.id));
      let statusTag = '';
      if (ts) {
        const billAmt = Math.round(Number(r.totalAmount || 0));
        const paid = Math.round(Number(ts.paidAmount || 0));
        const due = Math.max(0, billAmt - paid);
        if (ts.paymentStatus === 'paid_cash' || ts.paymentStatus === 'paid_online' || (billAmt > 0 && due === 0)) {
          statusTag = ` • 🟢 पूरा वसूल ✓${ts.paidDate ? ` (${ts.paidDate})` : ''}`;
        } else if (ts.paymentStatus === 'partial' || paid > 0) {
          statusTag = ` • 🟡 ₹${paid} जमा, ₹${due} बाकी`;
        } else {
          statusTag = ` • 🔴 ₹${billAmt} बाकी (DUE)`;
        }
      }
      return {
        entryType: 'rent',
        id: r.id,
        date: r.date,
        debit: round2(r.totalAmount),
        credit: 0,
        description: `${vName} — ${formatRentQtyForDisplay(r)}${r.location ? ` (${r.location})` : ''}${statusTag}`,
        meta: r,
      };
    });

    const payments = payDocs.map((doc) => {
      const p = doc.toJSON();
      const rTag = p.receiptNo ? `रसीद ${p.receiptNo} • ` : '';
      const narr = p.narration || p.notes || '';
      return {
        entryType: 'payment',
        id: p.id,
        date: p.date,
        debit: 0,
        credit: round2(p.amount),
        receiptNo: p.receiptNo || null,
        narration: narr || null,
        description: `${rTag}पेमेंट (${String(p.paymentMode).toUpperCase()})${narr ? ` — ${narr}` : ''}${p.referenceNo ? ` Ref: ${p.referenceNo}` : ''}`,
        meta: p,
      };
    });

    const timeline = [...rents, ...payments].sort((a, b) => {
      if (a.date !== b.date) return a.date < b.date ? -1 : 1;
      return a.entryType === 'rent' ? -1 : 1;
    });

    let runningBalance = round2(party.openingBalance || 0);
    const enrichedTimeline = timeline.map((item) => {
      runningBalance = round2(runningBalance + item.debit - item.credit);
      return { ...item, runningBalance };
    });

    // Fetch unpaid/due/partial TimerSessions for this party (oldest first) for Receipt Voucher checklist!
    const dueTimerDocs = await TimerSession.find({
      partyId: party._id,
      status: { $in: ['completed', 'billed'] },
      paymentStatus: { $in: ['unpaid', 'due', 'partial'] },
    })
      .select('-locationHistory')
      .populate('vehicleId', 'name')
      .populate('driverId', 'name')
      .sort({ startTime: 1 });

    const dueTimers = dueTimerDocs.map((doc) => {
      const t = doc.toJSON();
      const mins = t.totalWorkMinutes || t.durationMinutes || 0;
      const r = Number(t.rate || 0);
      const calc = t.billingMode === 'per_trip' ? Math.round((t.tripsCount || 1) * r) : Math.round((mins * r) / 60);
      const total = t.finalAmount != null ? Math.round(Number(t.finalAmount)) : calc;
      const paid = Math.round(Number(t.paidAmount || 0));
      return {
        id: t.id,
        billCode: t.billCode || (t.serialNo ? `#${t.serialNo}` : ''),
        date: istDateFromIso(t.startTime),
        vehicleName: t.vehicleId?.name || 'JCB',
        driverName: t.driverId?.name || '',
        totalAmount: total,
        paidAmount: paid,
        dueAmount: Math.max(0, total - paid),
      };
    });

    // Also return all completed/billed timers for this party so Admin can multi-select & batch-print any bills!
    const allPartyTimerDocs = await TimerSession.find({
      partyId: party._id,
      status: { $in: ['completed', 'billed'] },
    })
      .select('-locationHistory')
      .populate('vehicleId', 'name')
      .sort({ startTime: -1 })
      .limit(60);

    const printableTimers = allPartyTimerDocs.map((doc) => {
      const t = doc.toJSON();
      const mins = t.totalWorkMinutes || t.durationMinutes || 0;
      const r = Number(t.rate || 0);
      const calc = t.billingMode === 'per_trip' ? Math.round((t.tripsCount || 1) * r) : Math.round((mins * r) / 60);
      const total = t.finalAmount != null ? Math.round(Number(t.finalAmount)) : calc;
      return {
        id: t.id,
        billCode: t.billCode || (t.serialNo ? `#${t.serialNo}` : ''),
        date: istDateFromIso(t.startTime),
        vehicleName: t.vehicleId?.name || 'JCB',
        totalAmount: total,
        paidAmount: Math.round(Number(t.paidAmount || 0)),
        paymentStatus: t.paymentStatus || 'due',
      };
    });

    res.json({
      success: true,
      party: await computePartyTotals(party),
      dueTimers,
      printableTimers,
      timeline: enrichedTimeline.reverse(),
    });
  })
);

// GET /api/parties/:id/statement-pdf - Downloadable PDF Khata Bahi for one party
router.get(
  '/:id/statement-pdf',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const party = await Party.findById(req.params.id);
    if (!party) return res.status(404).json({ success: false, error: 'Party not found' });

    const [rentDocs, payDocs, bizDoc] = await Promise.all([
      RentEntry.find({ partyId: party._id }).populate('vehicleId', 'name'),
      Payment.find({ partyId: party._id }),
      Setting.findOne({ key: 'business_name' }),
    ]);

    const rents = rentDocs.map((doc) => {
      const r = doc.toJSON();
      return {
        entryType: 'rent',
        date: r.date,
        debit: round2(r.totalAmount),
        credit: 0,
        description: `${r.vehicleId?.name || 'Vehicle'} — ${formatRentQtyForDisplay(r)}`,
      };
    });
    const payments = payDocs.map((doc) => {
      const p = doc.toJSON();
      return {
        entryType: 'payment',
        date: p.date,
        debit: 0,
        credit: round2(p.amount),
        description: `Payment (${String(p.paymentMode).toUpperCase()})`,
      };
    });

    const timeline = [...rents, ...payments].sort((a, b) => {
      if (a.date !== b.date) return a.date < b.date ? -1 : 1;
      return a.entryType === 'rent' ? -1 : 1;
    });
    let runningBalance = round2(party.openingBalance || 0);
    const enrichedTimeline = timeline.map((item) => {
      runningBalance = round2(runningBalance + item.debit - item.credit);
      return { ...item, runningBalance };
    });

    streamPartyStatementPdf(res, {
      businessName: bizDoc?.value || 'Shree Ganesh Earthmovers',
      party: await computePartyTotals(party),
      timeline: enrichedTimeline,
    });
  })
);

// GET /api/parties/:id/whatsapp-statement
router.get(
  '/:id/whatsapp-statement',
  authenticate,
  asyncHandler(async (req, res) => {
    const party = await Party.findById(req.params.id);
    if (!party) return res.status(404).json({ success: false, error: 'Party not found' });
    const lang = req.query.lang || req.user.language || 'hi';
    const msg = getMessages(lang);
    const totals = await computePartyTotals(party);

    const settingsDocs = await Setting.find({ key: { $in: ['business_name', 'upi_id', 'upi_name'] } });
    const sMap = {};
    for (const s of settingsDocs) sMap[s.key] = s.value;

    const businessName = sMap.business_name || 'Shree Ganesh Earthmovers';
    const upiId = sMap.upi_id || '';
    const upiName = sMap.upi_name || businessName;

    const upiLink =
      upiId && totals.dueAmount > 0
        ? buildUpiLink({ upiId, name: upiName, amount: totals.dueAmount, note: 'JCB Payment' })
        : null;
    const publicBase = process.env.PUBLIC_URL || 'https://vehicle-os.onrender.com';
    const payPageUrl = upiId && totals.dueAmount > 0 ? `${publicBase}/pay/${party._id}` : null;

    const lines = [
      `*${businessName}*`,
      `${msg.whatsappHeader} ${party.name}${party.village ? ` (${party.village})` : ''},`,
      `${msg.whatsappStatement}`,
      `• ${msg.totalWork}: ₹${Math.round(totals.totalWork)}`,
      `• ${msg.totalPaid}: ₹${Math.round(totals.totalPaid)}`,
      `• *${msg.dueAmount}: ₹${Math.round(totals.dueAmount)}*`,
    ];
    if (payPageUrl) {
      lines.push(`\n💳 *UPI ID:* ${upiId}`);
      lines.push(`📲 *QR कोड / ऑनलाइन पेमेंट लिंक:*\n${payPageUrl}`);
    }
    if (totals.dueAmount > 0) lines.push(`\n${msg.thankYou}`);

    const messageText = lines.join('\n');
    const phone = normalizePhoneForWhatsApp(party.mobile);
    const whatsappUrl = phone
      ? `https://wa.me/${phone}?text=${encodeURIComponent(messageText)}`
      : `https://wa.me/?text=${encodeURIComponent(messageText)}`;

    res.json({
      success: true,
      data: { party: totals, language: lang, messageText, upiLink, whatsappUrl },
    });
  })
);

// POST /api/parties
router.post(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const data = partySchema.parse(req.body);
    const created = await Party.create({
      ...data,
      name: data.name.trim(),
      fatherName: data.fatherName?.trim() || undefined,
      village: data.village?.trim() || undefined,
      mobile: data.mobile?.trim() || undefined,
    });
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'party',
      entityId: created._id,
      summary: `Added party ${created.name}${created.village ? ` (${created.village})` : ''}`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, data: await computePartyTotals(created) });
  })
);

// PUT /api/parties/:id
router.put(
  '/:id',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const existing = await Party.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Party not found' });
    const data = partySchema.partial().parse(req.body);
    const updated = await Party.findByIdAndUpdate(req.params.id, data, { new: true });

    // Cascade updated Party name/village/mobile to all linked TimerSessions so Driver App, Calendar & Bill PDFs stay 100% synced!
    const timerUpdates = {};
    if (data.name !== undefined) timerUpdates.customerName = updated.name;
    if (data.village !== undefined) timerUpdates.customerVillage = updated.village || '';
    if (data.mobile !== undefined) timerUpdates.customerMobile = updated.mobile || '';
    if (Object.keys(timerUpdates).length > 0) {
      await TimerSession.updateMany({ partyId: updated._id }, { $set: timerUpdates });
    }

    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'party',
      entityId: updated._id,
      summary: `Updated party ${updated.name}`,
      oldData: existing.toJSON(),
      newData: updated.toJSON(),
    });
    res.json({ success: true, data: await computePartyTotals(updated) });
  })
);

// DELETE /api/parties/:id (Soft delete -> Trash Backup)
router.delete(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await Party.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Party not found' });
    const totals = await computePartyTotals(existing);
    const trash = await moveToTrash({
      entityType: 'party',
      doc: existing,
      title: existing.name,
      subtitle: `${existing.village || ''}${existing.mobile ? ` • ${existing.mobile}` : ''}`.trim(),
      amount: totals.dueAmount,
      user: req.user,
    });
    await Party.findByIdAndDelete(req.params.id);
    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'party',
      entityId: existing._id,
      summary: `Moved party ${existing.name} to backup`,
      oldData: existing.toJSON(),
    });
    res.json({ success: true, message: 'Party moved to Trash Backup', trashId: String(trash._id), entityType: 'party', originalId: String(existing._id) });
  })
);

// POST /api/parties/:id/payments (Issues Receipt Voucher R-2027/x + marks linked Due bills Red -> Green!)
router.post(
  '/:id/payments',
  authenticate,
  asyncHandler(async (req, res) => {
    const party = await Party.findById(req.params.id);
    if (!party) return res.status(404).json({ success: false, error: 'Party not found' });
    const schema = z.object({
      clientId: z.string().optional(),
      date: z.string().default(todayStr()),
      amount: z.number().positive(),
      paymentMode: z.enum(['cash', 'bank', 'upi']).default('cash'),
      referenceNo: z.string().nullable().optional(),
      narration: z.string().nullable().optional(),
      notes: z.string().nullable().optional(),
      linkedTimerIds: z.array(z.string()).optional().default([]),
      collectedByDriverId: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const { receiptYear, receiptNo } = await allocateReceiptNumberForYear(data.date);

    // Strict server-side driver lock: if logged-in user is a driver, always record their own driverId!
    const collectorDriverId =
      req.user.role === 'driver'
        ? req.user.driverId || null
        : data.collectedByDriverId || null;

    const narrationText = (data.narration || data.notes || '').trim() || undefined;
    const created = await Payment.create({
      clientId: data.clientId || undefined,
      receiptYear,
      receiptNo,
      date: data.date,
      partyId: party._id,
      amount: round2(data.amount),
      paymentMode: data.paymentMode,
      referenceNo: data.referenceNo || undefined,
      narration: narrationText,
      notes: narrationText,
      linkedTimerIds: data.linkedTimerIds || [],
      collectedByDriverId: collectorDriverId,
      createdBy: req.user.id,
    });

    // Always reconcile Opening Balance FIRST, then oldest-to-newest bills (FIFO) so every party's bill badges match dueAmount 100%!
    await reconcilePartyTimers(party._id);

    const totals = await computePartyTotals(party);
    const [bizDoc, drvDoc] = await Promise.all([
      Setting.findOne({ key: 'business_name' }),
      collectorDriverId ? Driver.findById(collectorDriverId).select('name') : null,
    ]);
    const businessName = bizDoc?.value || 'Shree Ganesh Earthmovers';
    const collectorName = drvDoc?.name || req.user.name || 'Admin';

    const waLines = [
      `*${businessName} — भुगतान रसीद*`,
      `रसीद नं: *${receiptNo}* • दिनांक: ${data.date}`,
      `पार्टी: ${party.name}${party.village ? ` (${party.village})` : ''}`,
      `प्राप्त राशि: *₹${Math.round(created.amount)}* (${String(data.paymentMode).toUpperCase()})`,
      `वसूलीकर्ता: ${collectorName}`,
      narrationText ? `विवरण: ${narrationText}` : '',
      `शेष बकाया: *₹${Math.round(totals.dueAmount)}*`,
    ].filter(Boolean);
    const phone = normalizePhoneForWhatsApp(party.mobile);
    const whatsappUrl = phone
      ? `https://wa.me/${phone}?text=${encodeURIComponent(waLines.join('\n'))}`
      : `https://wa.me/?text=${encodeURIComponent(waLines.join('\n'))}`;

    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'payment',
      entityId: created._id,
      summary: `Issued Receipt ${receiptNo}: Rs.${created.amount} (${created.paymentMode}) from ${party.name}`,
      newData: created.toJSON(),
    });
    res.status(201).json({
      success: true,
      data: created.toJSON(),
      receiptNo,
      whatsappUrl,
      partyTotals: totals,
    });
  })
);

// GET /api/parties/:id/payments/:paymentId/receipt-pdf - Compact Receipt Voucher PDF Slip
router.get(
  '/:id/payments/:paymentId/receipt-pdf',
  authenticate,
  asyncHandler(async (req, res) => {
    const [party, receipt, bizDoc] = await Promise.all([
      Party.findById(req.params.id),
      Payment.findOne({ _id: req.params.paymentId, partyId: req.params.id }).populate('collectedByDriverId', 'name'),
      Setting.findOne({ key: 'business_name' }),
    ]);
    if (!party || !receipt) return res.status(404).json({ success: false, error: 'Receipt not found' });
    const totals = await computePartyTotals(party);
    streamReceiptVoucherPdf(res, {
      businessName: bizDoc?.value || 'Shree Ganesh Earthmovers',
      receipt: receipt.toJSON(),
      party: totals,
      collectorName: receipt.collectedByDriverId?.name || 'Admin / मालिक',
    });
  })
);

// Reconcile a party's TimerSession paidAmount/paymentStatus cleanly from all remaining Payments (FIFO: Opening Balance + Manual Rents FIRST, then oldest timer bills!)
export async function reconcilePartyTimers(partyId) {
  const [party, timers, payments, allRents] = await Promise.all([
    Party.findById(partyId).select('openingBalance'),
    TimerSession.find({ partyId, status: { $in: ['completed', 'billed'] } }).sort({ startTime: 1 }),
    Payment.find({ partyId }).sort({ date: 1, createdAt: 1 }),
    RentEntry.find({ partyId }).select('_id totalAmount'),
  ]);
  const totalPaid = payments.reduce((s, p) => s + Number(p.amount || 0), 0);
  const timerRentIds = new Set(timers.map((ts) => (ts.rentEntryId ? String(ts.rentEntryId) : '')).filter(Boolean));
  const manualRentSum = allRents
    .filter((r) => !timerRentIds.has(String(r._id)))
    .reduce((s, r) => s + Number(r.totalAmount || 0), 0);
  // Clear oldest Opening Balance + non-timer Manual Rents FIRST before applying remaining payment pool to TimerSession bills!
  const priorObligation = Math.max(0, Number(party?.openingBalance || 0) + manualRentSum);
  let pool = Math.max(0, totalPaid - priorObligation);
  const lastPay = payments[payments.length - 1] || null;
  for (const ts of timers) {
    const mins = ts.totalWorkMinutes || ts.durationMinutes || 0;
    const rate = Number(ts.rate || 0);
    const calc = ts.billingMode === 'per_trip' ? Math.round((ts.tripsCount || 1) * rate) : Math.round((mins * rate) / 60);
    const billAmt = ts.finalAmount != null ? Math.round(Number(ts.finalAmount)) : calc;
    const apply = Math.min(pool, Math.max(0, billAmt));
    ts.paidAmount = Math.round(apply);
    if (billAmt > 0 && apply >= billAmt) {
      ts.paymentStatus = lastPay?.paymentMode === 'cash' ? 'paid_cash' : 'paid_online';
      ts.paidDate = lastPay?.date || ts.paidDate;
      ts.paidMode = lastPay?.paymentMode || ts.paidMode;
    } else if (apply > 0) {
      ts.paymentStatus = 'partial';
      ts.paidDate = lastPay?.date || ts.paidDate;
      ts.paidMode = lastPay?.paymentMode || ts.paidMode;
    } else {
      ts.paymentStatus = 'due';
      ts.paidDate = undefined;
      ts.paidMode = null;
    }
    await ts.save();
    pool = Math.max(0, pool - apply);
  }
}

// PUT /api/parties/:id/payments/:paymentId (Edit receipt amount/mode/date/narration + auto-reconcile linked timers!)
router.put(
  '/:id/payments/:paymentId',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await Payment.findOne({ _id: req.params.paymentId, partyId: req.params.id });
    if (!existing) return res.status(404).json({ success: false, error: 'Payment not found' });
    const schema = z.object({
      date: z.string().optional(),
      amount: z.number().positive().optional(),
      paymentMode: z.enum(['cash', 'bank', 'upi']).optional(),
      referenceNo: z.string().nullable().optional(),
      narration: z.string().nullable().optional(),
      collectedByDriverId: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const oldData = existing.toJSON();
    if (data.date !== undefined) existing.date = data.date;
    if (data.amount !== undefined) existing.amount = round2(data.amount);
    if (data.paymentMode !== undefined) existing.paymentMode = data.paymentMode;
    if (data.referenceNo !== undefined) existing.referenceNo = data.referenceNo || undefined;
    if (data.narration !== undefined) {
      existing.narration = data.narration || undefined;
      existing.notes = data.narration || undefined;
    }
    if (data.collectedByDriverId !== undefined) {
      existing.collectedByDriverId = data.collectedByDriverId || null;
    }
    await existing.save();
    await reconcilePartyTimers(existing.partyId);
    const party = await Party.findById(existing.partyId);
    const partyTotals = party ? await computePartyTotals(party) : null;
    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'payment',
      entityId: existing._id,
      summary: `Updated receipt ${existing.receiptNo || ''}: Rs.${oldData.amount} -> Rs.${existing.amount}`,
      oldData,
      newData: existing.toJSON(),
    });
    res.json({ success: true, data: existing.toJSON(), partyTotals });
  })
);

// DELETE /api/parties/:id/payments/:paymentId (Soft delete individual payment -> Trash Backup + auto-reconcile timers!)
router.delete(
  '/:id/payments/:paymentId',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await Payment.findOne({ _id: req.params.paymentId, partyId: req.params.id }).populate('partyId', 'name');
    if (!existing) return res.status(404).json({ success: false, error: 'Payment not found' });
    const title = `पेमेंट — ${existing.partyId?.name || 'Party'}`;
    const trash = await moveToTrash({
      entityType: 'payment',
      doc: existing,
      title,
      subtitle: `${existing.date} • ${existing.paymentMode}`,
      amount: existing.amount,
      date: existing.date,
      user: req.user,
    });
    await Payment.findByIdAndDelete(req.params.paymentId);
    await reconcilePartyTimers(existing.partyId?._id || existing.partyId);
    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'payment',
      entityId: existing._id,
      summary: `Moved party payment Rs.${existing.amount} (${existing.partyId?.name || ''}) to backup`,
      oldData: existing.toJSON(),
    });
    res.json({
      success: true,
      message: 'Payment moved to Trash Backup',
      trashId: String(trash._id),
      entityType: 'payment',
      originalId: String(existing._id),
    });
  })
);

export default router;
