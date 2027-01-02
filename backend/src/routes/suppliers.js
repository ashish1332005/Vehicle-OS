import { Router } from 'express';
import mongoose from 'mongoose';
import { z } from 'zod';
import {
  Supplier,
  SupplierPayment,
  CreditPart,
  Expense,
  Setting,
  Attachment,
} from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { moveToTrash } from '../utils/trash.js';
import { pushNotification } from './notifications.js';
import { streamSupplierStatementPdf } from '../utils/pdfGenerator.js';
import { round2, todayStr } from '../utils/helpers.js';

const router = Router();

const SUPPLIER_TYPES = ['diesel_pump', 'spare_parts', 'tyre', 'mechanic', 'oil_grease', 'other'];

function escapeRegex(str) {
  return String(str || '').replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function inferSupplierType(categoryKey) {
  const k = String(categoryKey || '').toLowerCase();
  if (k.includes('fuel') || k.includes('diesel') || k.includes('petrol')) return 'diesel_pump';
  if (k.includes('tyre') || k.includes('tire')) return 'tyre';
  if (k.includes('service') || k.includes('repair') || k.includes('mechanic')) return 'mechanic';
  if (k.includes('oil') || k.includes('grease')) return 'oil_grease';
  return 'spare_parts';
}

function defaultCategoryForSupplierType(supplierType) {
  if (supplierType === 'diesel_pump') return 'fuel';
  if (supplierType === 'tyre') return 'tyre';
  if (supplierType === 'mechanic') return 'maintenance';
  if (supplierType === 'oil_grease') return 'oil';
  return 'spare_parts';
}

function extractShortVehicle(vehicleName, registrationNo) {
  const reg = String(registrationNo || '').trim();
  const regMatch = reg.match(/(\d{4})\s*$/);
  if (regMatch) return regMatch[1];
  const name = String(vehicleName || '').trim();
  return name || reg || '';
}

function getIdString(val) {
  if (!val) return null;
  if (typeof val === 'object') return val._id ? String(val._id) : val.id ? String(val.id) : null;
  return String(val);
}

function haversineMeters(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const toRad = (d) => (d * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

export async function attachFallbackBillPhotos(creditPartDocs) {
  const missingIds = [];
  const expIds = [];
  for (const d of creditPartDocs || []) {
    if (!d.billPhotoUrl) {
      missingIds.push(String(d._id || d.id));
      if (d.expenseId) expIds.push(String(d.expenseId));
    }
  }
  if (missingIds.length === 0) return new Map();
  const atts = await Attachment.find({
    $or: [
      { entityType: 'credit_part', entityId: { $in: missingIds } },
      ...(expIds.length ? [{ entityType: 'expense', entityId: { $in: expIds } }] : []),
    ],
  })
    .select('entityType entityId url')
    .sort({ createdAt: -1 });

  const photoMap = new Map();
  for (const a of atts) {
    const key = `${a.entityType}:${a.entityId}`;
    if (!photoMap.has(key) && a.url) photoMap.set(key, a.url);
  }
  return photoMap;
}

/**
 * Pure deterministic supplier ledger calculator (paper register style):
 * तिथि | विवरण (ड्राइवर • गाड़ी / सामान) | नामे (Debit) | जमा (Credit) | शेष (Balance)
 */
export function computeSupplierLedger({
  openingBalance = 0,
  purchases = [],
  payments = [],
  from = null,
  to = null,
  vehicleId = null,
}) {
  const vehFilter = vehicleId ? String(vehicleId) : null;
  const events = [];

  for (const raw of purchases) {
    const p = raw?.toJSON ? raw.toJSON() : raw;
    if (!p || p.status !== 'billed') continue;
    const debit = round2(Number(p.billedAmount || 0));
    if (debit <= 0) continue;

    const pVehId = getIdString(p.vehicleId);
    if (vehFilter && pVehId !== vehFilter) continue;

    const vehicleName = p.vehicleName || p.vehicleId?.name || null;
    const registrationNo = p.registrationNo || p.vehicleId?.registrationNo || null;
    const driverName = p.driverName || p.driverId?.name || null;
    const shortVeh = extractShortVehicle(vehicleName, registrationNo);
    const litresPart = p.fuelLitres ? ` (${round2(p.fuelLitres)}L)` : '';
    const prefix = [driverName, shortVeh].filter(Boolean).join(' • ');
    const particulars = prefix
      ? `${prefix} — ${p.itemDescription}${litresPart}`
      : `${p.itemDescription}${litresPart}`;

    events.push({
      id: `pur_${p.id || p._id}`,
      rawId: String(p.id || p._id),
      entryType: 'purchase',
      date: p.billedDate || p.date,
      entryDate: p.entryDate || (p.createdAt ? String(p.createdAt).slice(0, 10) : null),
      createdAt: p.createdAt || null,
      sortOrder: 0,
      vehicleId: pVehId,
      vehicleName,
      registrationNo,
      driverId: getIdString(p.driverId),
      driverName,
      categoryKey: p.categoryKey || 'spare_parts',
      itemDescription: p.itemDescription,
      lineItems: Array.isArray(p.lineItems) ? p.lineItems : [],
      isCashPurchase: Boolean(p.isCashPurchase),
      paidNowAmount: round2(Number(p.paidNowAmount || 0)),
      paymentMode: p.paymentMode || null,
      particulars,
      quantity: p.quantity || null,
      qtyNumber: p.qtyNumber || 1,
      fuelLitres: p.fuelLitres != null ? round2(Number(p.fuelLitres)) : null,
      unitRate: p.unitRate != null ? round2(Number(p.unitRate)) : null,
      billNo: p.billNo || null,
      billPhotoUrl: p.billPhotoUrl || null,
      debit,
      credit: 0,
    });
  }

  // Payments apply to the overall supplier account, so skip when filtering by a single vehicle
  if (!vehFilter) {
    for (const raw of payments) {
      const pay = raw?.toJSON ? raw.toJSON() : raw;
      if (!pay) continue;
      const credit = round2(Number(pay.amount || 0));
      if (credit <= 0) continue;

      const modeText = String(pay.paymentMode || 'cash').toUpperCase();
      const base = pay.paidByName ? `${pay.paidByName} (${modeText})` : `भुगतान (${modeText})`;
      const ref = pay.referenceNo ? ` #${pay.referenceNo}` : '';
      const notes = pay.notes ? ` • ${pay.notes}` : '';

      events.push({
        id: `spay_${pay.id || pay._id}`,
        rawId: String(pay.id || pay._id),
        entryType: 'payment',
        date: pay.date,
        createdAt: pay.createdAt || null,
        sortOrder: 1,
        paymentMode: pay.paymentMode || 'cash',
        paidByName: pay.paidByName || null,
        referenceNo: pay.referenceNo || null,
        notes: pay.notes || null,
        particulars: `${base}${ref}${notes}`,
        debit: 0,
        credit,
      });
    }
  }

  events.sort((a, b) => {
    const da = String(a.date || '');
    const db = String(b.date || '');
    if (da !== db) return da < db ? -1 : 1;
    const ta = a.createdAt ? new Date(a.createdAt).getTime() : NaN;
    const tb = b.createdAt ? new Date(b.createdAt).getTime() : NaN;
    if (!Number.isNaN(ta) && !Number.isNaN(tb) && ta !== tb) return ta - tb;
    return a.sortOrder - b.sortOrder;
  });

  const baseOpening = round2(Number(openingBalance || 0));
  let running = vehFilter ? 0 : baseOpening;
  let broughtForward = running;
  let totalDebit = 0;
  let totalCredit = 0;
  let totalLitres = 0;
  const rows = [];

  for (const ev of events) {
    if (from && ev.date < from) {
      running = round2(running + ev.debit - ev.credit);
      broughtForward = running;
      continue;
    }
    if (to && ev.date > to) continue;

    running = round2(running + ev.debit - ev.credit);
    totalDebit = round2(totalDebit + ev.debit);
    totalCredit = round2(totalCredit + ev.credit);
    if (ev.fuelLitres) totalLitres = round2(totalLitres + ev.fuelLitres);
    rows.push({
      ...ev,
      runningBalance: running,
    });
  }

  return {
    openingBalance: baseOpening,
    broughtForward,
    totalDebit,
    totalCredit,
    closingBalance: running,
    totalLitres,
    rows,
  };
}

/**
 * Finds an existing Supplier by case-insensitive exact name, or auto-creates one.
 */
function normalizeNameForFuzzy(str) {
  return String(str || '')
    .toLowerCase()
    .replace(/[^a-z0-9\u0900-\u097f]+/g, ' ')
    .trim()
    .replace(/\s+/g, ' ');
}

function levenshtein(a, b) {
  const m = a.length;
  const n = b.length;
  if (m === 0) return n;
  if (n === 0) return m;
  const dp = Array.from({ length: m + 1 }, () => new Array(n + 1).fill(0));
  for (let i = 0; i <= m; i++) dp[i][0] = i;
  for (let j = 0; j <= n; j++) dp[0][j] = j;
  for (let i = 1; i <= m; i++) {
    for (let j = 1; j <= n; j++) {
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      dp[i][j] = Math.min(dp[i - 1][j] + 1, dp[i][j - 1] + 1, dp[i - 1][j - 1] + cost);
    }
  }
  return dp[m][n];
}

/**
 * Finds an existing Supplier by exact OR strict high-confidence fuzzy name (>=84% similarity,
 * e.g. HIMALAYA FUEL PLAZA == HIMALIYA FUEL PLAZA, preventing 1-letter OCR typos from creating duplicates
 * while never merging genuinely different shops!).
 */
export async function findOrCreateSupplierByName(shopName, categoryKey = 'spare_parts') {
  const trimmed = String(shopName || '').trim();
  if (!trimmed) throw new Error('shopName is required');

  const existing = await Supplier.findOne({
    isActive: { $ne: false },
    name: { $regex: new RegExp(`^${escapeRegex(trimmed)}$`, 'i') },
  });
  if (existing) return existing;

  // High-confidence fuzzy match against active suppliers (prevents 1-2 letter OCR typos!)
  const normInput = normalizeNameForFuzzy(trimmed);
  if (normInput.length >= 5) {
    const allActive = await Supplier.find({ isActive: { $ne: false } });
    let best = null;
    let bestSim = 0;
    for (const sup of allActive) {
      const normSup = normalizeNameForFuzzy(sup.name);
      if (!normSup) continue;
      const maxLen = Math.max(normInput.length, normSup.length);
      const dist = levenshtein(normInput, normSup);
      const sim = 1 - dist / maxLen;
      if (sim >= 0.84 && sim > bestSim) {
        bestSim = sim;
        best = sup;
      }
    }
    if (best) return best;
  }

  return Supplier.create({
    name: trimmed,
    type: inferSupplierType(categoryKey),
    openingBalance: 0,
    isActive: true,
  });
}

/**
 * Duplicate guard for supplier/credit purchases.
 * Returns { code, message } if duplicate found, else null.
 */
export async function checkDuplicatePurchase({
  supplierId,
  vehicleId,
  billNo,
  billedAmount,
  allowDuplicate = false,
}) {
  if (allowDuplicate) return null;

  const cleanBillNo = String(billNo || '').trim();
  if (supplierId && cleanBillNo) {
    const dupBill = await CreditPart.findOne({
      supplierId,
      status: { $ne: 'cancelled' },
      billNo: { $regex: new RegExp(`^${escapeRegex(cleanBillNo)}$`, 'i') },
    }).select('date billedAmount billNo itemDescription');
    if (dupBill) {
      return {
        code: 'DUPLICATE_BILL',
        message: `बिल नंबर "${cleanBillNo}" पहले से दर्ज है (${dupBill.date}, ₹${dupBill.billedAmount || 0}).`,
        existing: dupBill.toJSON(),
      };
    }
  }

  const amt = round2(Number(billedAmount || 0));
  if (vehicleId && amt > 0) {
    const fiveMinAgo = new Date(Date.now() - 5 * 60 * 1000);
    const dupRecent = await CreditPart.findOne({
      vehicleId,
      billedAmount: amt,
      status: { $ne: 'cancelled' },
      createdAt: { $gte: fiveMinAgo },
    }).select('date billedAmount shopName itemDescription createdAt');
    if (dupRecent) {
      return {
        code: 'DUPLICATE_ENTRY',
        message: `इसी गाड़ी के लिए ₹${amt} की एंट्री पिछले 5 मिनट में पहले से हो चुकी है (${dupRecent.shopName}).`,
        existing: dupRecent.toJSON(),
      };
    }
  }

  return null;
}

async function computeSingleSupplierStats(supplierDoc) {
  const sId = supplierDoc._id;
  const [purchaseAgg, paymentAgg] = await Promise.all([
    CreditPart.aggregate([
      { $match: { supplierId: sId, status: { $ne: 'cancelled' } } },
      {
        $group: {
          _id: null,
          totalPurchase: {
            $sum: { $cond: [{ $eq: ['$status', 'billed'] }, { $ifNull: ['$billedAmount', 0] }, 0] },
          },
          pendingBillCount: {
            $sum: { $cond: [{ $eq: ['$status', 'pending_bill'] }, 1, 0] },
          },
          lastPurchaseDate: { $max: '$date' },
        },
      },
    ]),
    SupplierPayment.aggregate([
      { $match: { supplierId: sId } },
      {
        $group: {
          _id: null,
          totalPaid: { $sum: { $ifNull: ['$amount', 0] } },
          lastPaymentDate: { $max: '$date' },
        },
      },
    ]),
  ]);

  const pStat = purchaseAgg[0] || { totalPurchase: 0, pendingBillCount: 0, lastPurchaseDate: null };
  const payStat = paymentAgg[0] || { totalPaid: 0, lastPaymentDate: null };
  const opening = round2(Number(supplierDoc.openingBalance || 0));
  const totalPurchase = round2(Number(pStat.totalPurchase || 0));
  const totalPaid = round2(Number(payStat.totalPaid || 0));
  const payableDue = round2(opening + totalPurchase - totalPaid);
  const lastTransactionDate = [pStat.lastPurchaseDate, payStat.lastPaymentDate].filter(Boolean).sort().pop() || null;

  return {
    ...supplierDoc.toJSON(),
    openingBalance: opening,
    totalPurchase,
    totalPaid,
    payableDue,
    pendingBillCount: pStat.pendingBillCount || 0,
    lastTransactionDate,
  };
}

// GET /api/suppliers
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.user.role === 'driver') {
      filter.isActive = true;
    } else if (req.query.includeInactive !== 'true') {
      filter.isActive = true;
    }
    if (req.query.type && SUPPLIER_TYPES.includes(String(req.query.type))) {
      filter.type = String(req.query.type);
    }
    if (req.query.q) {
      const rx = new RegExp(escapeRegex(String(req.query.q).trim()), 'i');
      filter.$or = [{ name: rx }, { ownerName: rx }, { village: rx }, { mobile: rx }];
    }

    // Driver Privacy Guard: drivers ONLY receive basic pump/shop selector info (zero balances!)
    if (req.user.role === 'driver') {
      const docs = await Supplier.find(filter).select('name type village').sort({ type: 1, name: 1 });
      const data = docs.map((d) => ({
        id: String(d._id),
        name: d.name,
        type: d.type,
        village: d.village || null,
      }));
      return res.json({ success: true, count: data.length, data });
    }

    const [suppliers, purchaseAgg, paymentAgg] = await Promise.all([
      Supplier.find(filter).sort({ name: 1 }),
      CreditPart.aggregate([
        { $match: { supplierId: { $ne: null }, status: { $ne: 'cancelled' } } },
        {
          $group: {
            _id: '$supplierId',
            totalPurchase: {
              $sum: { $cond: [{ $eq: ['$status', 'billed'] }, { $ifNull: ['$billedAmount', 0] }, 0] },
            },
            billedCount: {
              $sum: { $cond: [{ $eq: ['$status', 'billed'] }, 1, 0] },
            },
            pendingBillCount: {
              $sum: { $cond: [{ $eq: ['$status', 'pending_bill'] }, 1, 0] },
            },
            totalLitres: { $sum: { $ifNull: ['$fuelLitres', 0] } },
            lastPurchaseDate: { $max: '$date' },
          },
        },
      ]),
      SupplierPayment.aggregate([
        {
          $group: {
            _id: '$supplierId',
            totalPaid: { $sum: { $ifNull: ['$amount', 0] } },
            lastPaymentDate: { $max: '$date' },
          },
        },
      ]),
    ]);

    const pMap = new Map(purchaseAgg.map((x) => [String(x._id), x]));
    const payMap = new Map(paymentAgg.map((x) => [String(x._id), x]));

    let rows = suppliers.map((doc) => {
      const s = doc.toJSON();
      const ps = pMap.get(s.id) || {
        totalPurchase: 0,
        billedCount: 0,
        pendingBillCount: 0,
        totalLitres: 0,
        lastPurchaseDate: null,
      };
      const pays = payMap.get(s.id) || { totalPaid: 0, lastPaymentDate: null };
      const openingBalance = round2(Number(s.openingBalance || 0));
      const totalPurchase = round2(Number(ps.totalPurchase || 0));
      const totalPaid = round2(Number(pays.totalPaid || 0));
      const payableDue = round2(openingBalance + totalPurchase - totalPaid);
      const lastTransactionDate = [ps.lastPurchaseDate, pays.lastPaymentDate].filter(Boolean).sort().pop() || null;

      return {
        ...s,
        openingBalance,
        totalPurchase,
        totalPaid,
        payableDue,
        billedCount: ps.billedCount || 0,
        pendingBillCount: ps.pendingBillCount || 0,
        totalLitres: round2(Number(ps.totalLitres || 0)),
        lastTransactionDate,
      };
    });

    if (req.query.dueOnly === 'true') {
      rows = rows.filter((r) => r.payableDue > 0);
    }

    rows.sort((a, b) => b.payableDue - a.payableDue);

    const summary = {
      totalPayableAll: round2(rows.reduce((s, r) => s + Math.max(0, r.payableDue), 0)),
      totalPurchasedAll: round2(rows.reduce((s, r) => s + r.totalPurchase, 0)),
      totalPaidAll: round2(rows.reduce((s, r) => s + r.totalPaid, 0)),
      pendingBillsAll: rows.reduce((s, r) => s + r.pendingBillCount, 0),
      dueSuppliersCount: rows.filter((r) => r.payableDue > 0).length,
    };

    res.json({ success: true, count: rows.length, summary, data: rows });
  })
);

// GET /api/suppliers/nearby?lat=&lng=&radius=300 (Silent background GPS match for petrol pumps/shops)
router.get(
  '/nearby',
  authenticate,
  asyncHandler(async (req, res) => {
    const lat = Number(req.query.lat);
    const lng = Number(req.query.lng);
    const radius = Math.min(2000, Math.max(50, Number(req.query.radius) || 300));
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
      return res.json({ success: true, data: null });
    }
    const candidates = await Supplier.find({
      isActive: true,
      lat: { $ne: null },
      lng: { $ne: null },
    }).select('name type village lat lng geofenceRadiusMeters');

    let best = null;
    let bestDist = Infinity;
    for (const s of candidates) {
      const dist = haversineMeters(lat, lng, s.lat, s.lng);
      const limit = s.geofenceRadiusMeters || radius;
      if (dist <= Math.max(limit, radius) && dist < bestDist) {
        bestDist = dist;
        best = {
          id: String(s._id),
          name: s.name,
          type: s.type,
          village: s.village || null,
          distanceMeters: Math.round(dist),
        };
      }
    }
    res.json({ success: true, data: best });
  })
);

// GET /api/suppliers/purchases/all — Master purchase register with ALL filters (defined BEFORE /:id!)
router.get(
  '/purchases/all',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const filter = { status: { $ne: 'cancelled' } };
    const { from, to, vehicleId, supplierId, categoryKey, driverId, paymentMode, status, q } = req.query;

    if (from || to) {
      filter.date = {};
      if (from) filter.date.$gte = String(from);
      if (to) filter.date.$lte = String(to);
    }
    if (vehicleId) filter.vehicleId = vehicleId;
    if (supplierId) filter.supplierId = supplierId;
    if (categoryKey) filter.categoryKey = String(categoryKey);
    if (driverId) filter.driverId = driverId;
    if (status && status !== 'all') filter.status = String(status);

    if (paymentMode && paymentMode !== 'all') {
      const mode = String(paymentMode);
      if (mode === 'credit') {
        filter.isCashPurchase = { $ne: true };
        filter.$or = [{ paidNowAmount: { $lte: 0 } }, { paidNowAmount: null }];
      } else if (['cash', 'upi', 'bank'].includes(mode)) {
        filter.paymentMode = mode;
        filter.$or = [{ isCashPurchase: true }, { paidNowAmount: { $gt: 0 } }];
      }
    }

    if (q) {
      const rx = new RegExp(escapeRegex(String(q).trim()), 'i');
      const searchOr = [
        { itemDescription: rx },
        { shopName: rx },
        { billNo: rx },
        { notes: rx },
      ];
      if (filter.$or) {
        filter.$and = [{ $or: filter.$or }, { $or: searchOr }];
        delete filter.$or;
      } else {
        filter.$or = searchOr;
      }
    }

    const docs = await CreditPart.find(filter)
      .populate('supplierId', 'name type village')
      .populate('vehicleId', 'name registrationNo')
      .populate('driverId', 'name')
      .sort({ date: -1, createdAt: -1 });

    const photoMap = await attachFallbackBillPhotos(docs);

    const data = docs.map((doc) => {
      const cp = doc.toJSON();
      const fallbackUrl =
        cp.billPhotoUrl ||
        photoMap.get(`credit_part:${cp.id}`) ||
        (cp.expenseId ? photoMap.get(`expense:${cp.expenseId}`) : null) ||
        null;
      return {
        ...cp,
        billPhotoUrl: fallbackUrl,
        supplierName: cp.supplierId?.name || cp.shopName,
        supplierType: cp.supplierId?.type || null,
        supplierId: cp.supplierId?.id || cp.supplierId || null,
        vehicleName: cp.vehicleId?.name || null,
        registrationNo: cp.vehicleId?.registrationNo || null,
        vehicleId: cp.vehicleId?.id || cp.vehicleId || null,
        driverName: cp.driverId?.name || null,
        driverId: cp.driverId?.id || cp.driverId || null,
      };
    });

    const totalCost = round2(data.filter((d) => d.status === 'billed').reduce((s, d) => s + Number(d.billedAmount || 0), 0));
    const totalLitres = round2(data.reduce((s, d) => s + Number(d.fuelLitres || 0), 0));
    const billedCount = data.filter((d) => d.status === 'billed').length;
    const pendingCount = data.filter((d) => d.status === 'pending_bill').length;
    const cashPaidCost = round2(
      data
        .filter((d) => d.status === 'billed')
        .reduce((s, d) => s + (d.isCashPurchase ? Number(d.billedAmount || 0) : Number(d.paidNowAmount || 0)), 0)
    );
    const creditCost = round2(Math.max(0, totalCost - cashPaidCost));

    res.json({
      success: true,
      count: data.length,
      summary: { totalCost, totalLitres, billedCount, pendingCount, creditCost, cashPaidCost },
      data,
    });
  })
);

// POST /api/suppliers
router.post(
  '/',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      name: z.string().min(1),
      type: z.enum(SUPPLIER_TYPES).default('spare_parts'),
      ownerName: z.string().nullable().optional(),
      mobile: z.string().nullable().optional(),
      village: z.string().nullable().optional(),
      address: z.string().nullable().optional(),
      lat: z.number().nullable().optional(),
      lng: z.number().nullable().optional(),
      openingBalance: z.number().default(0),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);

    const created = await Supplier.create({
      name: data.name.trim(),
      type: data.type,
      ownerName: data.ownerName || undefined,
      mobile: data.mobile || undefined,
      village: data.village || undefined,
      address: data.address || undefined,
      lat: data.lat ?? undefined,
      lng: data.lng ?? undefined,
      openingBalance: round2(data.openingBalance),
      isActive: true,
      notes: data.notes || undefined,
    });

    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'supplier',
      entityId: created._id,
      summary: `Added supplier ${created.name} (${created.type}), opening Rs.${created.openingBalance}`,
      newData: created.toJSON(),
    });

    res.status(201).json({ success: true, data: await computeSingleSupplierStats(created) });
  })
);

// PUT /api/suppliers/:id
router.put(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid supplier id' });
    }
    const supplier = await Supplier.findById(req.params.id);
    if (!supplier) return res.status(404).json({ success: false, error: 'Supplier not found' });

    const schema = z.object({
      name: z.string().min(1).optional(),
      type: z.enum(SUPPLIER_TYPES).optional(),
      ownerName: z.string().nullable().optional(),
      mobile: z.string().nullable().optional(),
      village: z.string().nullable().optional(),
      address: z.string().nullable().optional(),
      openingBalance: z.number().optional(),
      isActive: z.boolean().optional(),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const oldData = supplier.toJSON();

    if (data.name !== undefined) supplier.name = data.name.trim();
    if (data.type !== undefined) supplier.type = data.type;
    if (data.ownerName !== undefined) supplier.ownerName = data.ownerName || undefined;
    if (data.mobile !== undefined) supplier.mobile = data.mobile || undefined;
    if (data.village !== undefined) supplier.village = data.village || undefined;
    if (data.address !== undefined) supplier.address = data.address || undefined;
    if (data.openingBalance !== undefined) supplier.openingBalance = round2(data.openingBalance);
    if (data.isActive !== undefined) supplier.isActive = data.isActive;
    if (data.notes !== undefined) supplier.notes = data.notes || undefined;
    await supplier.save();

    // Cascade renamed supplier to all linked CreditParts & Expenses so old bills show the new name everywhere
    if (data.name !== undefined && oldData.name !== supplier.name) {
      await CreditPart.updateMany({ supplierId: supplier._id }, { $set: { shopName: supplier.name } });
      const linkedCps = await CreditPart.find({ supplierId: supplier._id, expenseId: { $ne: null } }).select('expenseId');
      const expIds = linkedCps.map((c) => c.expenseId).filter(Boolean);
      if (expIds.length > 0) {
        await Expense.updateMany({ _id: { $in: expIds } }, { $set: { vendorName: supplier.name } });
      }
    }

    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'supplier',
      entityId: supplier._id,
      summary: `Updated supplier ${supplier.name}`,
      oldData,
      newData: supplier.toJSON(),
    });

    res.json({ success: true, data: await computeSingleSupplierStats(supplier) });
  })
);

// DELETE /api/suppliers/:id (soft delete -> Trash Backup)
router.delete(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid supplier id' });
    }
    const existing = await Supplier.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Supplier not found' });

    const trash = await moveToTrash({
      entityType: 'supplier',
      doc: existing,
      title: existing.name,
      subtitle: `${existing.type}${existing.village ? ` • ${existing.village}` : ''}`,
      amount: existing.openingBalance,
      date: todayStr(),
      user: req.user,
    });
    await Supplier.findByIdAndDelete(req.params.id);

    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'supplier',
      entityId: existing._id,
      summary: `Moved supplier ${existing.name} to Trash Backup`,
      oldData: existing.toJSON(),
    });

    res.json({
      success: true,
      message: 'Supplier moved to Trash Backup',
      trashId: String(trash._id),
      entityType: 'supplier',
      originalId: String(existing._id),
    });
  })
);

// GET /api/suppliers/:id/ledger — Paper register खाताबही
router.get(
  '/:id/ledger',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid supplier id' });
    }
    const supplier = await Supplier.findById(req.params.id);
    if (!supplier) return res.status(404).json({ success: false, error: 'Supplier not found' });

    const from = req.query.from ? String(req.query.from) : null;
    const to = req.query.to ? String(req.query.to) : null;
    const vehicleId = req.query.vehicleId ? String(req.query.vehicleId) : null;

    const [allPurchases, payments] = await Promise.all([
      CreditPart.find({ supplierId: supplier._id, status: { $ne: 'cancelled' } })
        .populate('vehicleId', 'name registrationNo')
        .populate('driverId', 'name')
        .sort({ date: 1, createdAt: 1 }),
      SupplierPayment.find({ supplierId: supplier._id }).sort({ date: 1, createdAt: 1 }),
    ]);

    const photoMap = await attachFallbackBillPhotos(allPurchases);
    const enrichedPurchases = allPurchases.map((doc) => {
      const cp = doc.toJSON();
      const fallbackUrl =
        cp.billPhotoUrl ||
        photoMap.get(`credit_part:${cp.id}`) ||
        (cp.expenseId ? photoMap.get(`expense:${cp.expenseId}`) : null) ||
        null;
      return { ...cp, billPhotoUrl: fallbackUrl };
    });

    const pendingBills = enrichedPurchases
      .filter((p) => p.status === 'pending_bill')
      .map((cp) => ({
        ...cp,
        vehicleName: cp.vehicleId?.name || null,
        registrationNo: cp.vehicleId?.registrationNo || null,
        vehicleId: cp.vehicleId?.id || cp.vehicleId || null,
        driverName: cp.driverId?.name || null,
        driverId: cp.driverId?.id || cp.driverId || null,
      }));

    const ledger = computeSupplierLedger({
      openingBalance: supplier.openingBalance || 0,
      purchases: enrichedPurchases,
      payments,
      from,
      to,
      vehicleId,
    });

    const overall = computeSupplierLedger({
      openingBalance: supplier.openingBalance || 0,
      purchases: enrichedPurchases,
      payments,
    });

    res.json({
      success: true,
      supplier: {
        ...supplier.toJSON(),
        totalPurchase: overall.totalDebit,
        totalPaid: overall.totalCredit,
        payableDue: overall.closingBalance,
        pendingBillCount: pendingBills.length,
      },
      summary: {
        openingBalance: ledger.openingBalance,
        broughtForward: ledger.broughtForward,
        totalDebit: ledger.totalDebit,
        totalCredit: ledger.totalCredit,
        closingBalance: ledger.closingBalance,
        totalLitres: ledger.totalLitres,
      },
      pendingBills,
      timeline: ledger.rows,
    });
  })
);

// POST /api/suppliers/:id/purchase — Credit, Partial Cash, Full Cash, or Pending Bill purchase
router.post(
  '/:id/purchase',
  authenticate,
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid supplier id' });
    }
    const supplier = await Supplier.findById(req.params.id);
    if (!supplier) return res.status(404).json({ success: false, error: 'Supplier not found' });

    const schema = z.object({
      clientId: z.string().optional(),
      date: z.string().default(() => todayStr()),
      entryDate: z.string().optional(),
      vehicleId: z.string().nullable().optional(),
      driverId: z.string().nullable().optional(),
      categoryKey: z.string().optional(),
      itemDescription: z.string().min(1),
      lineItems: z.array(z.any()).optional().default([]),
      quantity: z.string().nullable().optional(),
      qtyNumber: z.number().positive().default(1),
      fuelLitres: z.number().positive().nullable().optional(),
      unitRate: z.number().positive().nullable().optional(),
      billedAmount: z.number().min(0).nullable().optional(),
      billNo: z.string().nullable().optional(),
      billPhotoUrl: z.string().nullable().optional(),
      isCashPurchase: z.boolean().default(false),
      paidNowAmount: z.number().min(0).default(0),
      paymentMode: z.enum(['cash', 'bank', 'upi']).default('cash'),
      lat: z.number().nullable().optional(),
      lng: z.number().nullable().optional(),
      notes: z.string().nullable().optional(),
      allowDuplicate: z.boolean().default(false),
    });
    const data = schema.parse(req.body);
    if (data.lat != null && data.lng != null && (supplier.lat == null || supplier.lng == null)) {
      supplier.lat = data.lat;
      supplier.lng = data.lng;
      await supplier.save();
    }
    const categoryKey = data.categoryKey || defaultCategoryForSupplierType(supplier.type);
    const billedAmount = data.billedAmount != null ? round2(data.billedAmount) : 0;

    const dup = await checkDuplicatePurchase({
      supplierId: supplier._id,
      vehicleId: data.vehicleId || null,
      billNo: data.billNo,
      billedAmount,
      allowDuplicate: data.allowDuplicate,
    });
    if (dup) {
      return res.status(409).json({
        success: false,
        code: dup.code,
        error: dup.message,
        existing: dup.existing,
      });
    }

    const driverId = data.driverId || req.user.driverId || null;
    let expense = null;
    let supplierPayment = null;
    const isBilled = billedAmount > 0;
    const effectivePaidNow = isBilled
      ? round2(data.isCashPurchase ? billedAmount : Math.min(billedAmount, data.paidNowAmount || 0))
      : 0;

    if (isBilled) {
      // ALWAYS create linked Expense with paymentMode: 'credit' so Cashbook never double-counts!
      expense = await Expense.create({
        date: data.date,
        categoryKey,
        vehicleId: data.vehicleId || null,
        driverId,
        amount: billedAmount,
        paymentMode: 'credit',
        fuelLitres: data.fuelLitres ?? undefined,
        vendorName: supplier.name,
        description: `${data.itemDescription.trim()}${data.fuelLitres ? ` (${data.fuelLitres}L)` : ''}${data.notes ? ` - ${data.notes}` : ''}`,
        billNo: data.billNo || undefined,
        createdBy: req.user.id,
      });
    }

    const created = await CreditPart.create({
      clientId: data.clientId || undefined,
      date: data.date,
      entryDate: data.entryDate || todayStr(),
      supplierId: supplier._id,
      vehicleId: data.vehicleId || null,
      driverId,
      shopName: supplier.name,
      categoryKey,
      itemDescription: data.itemDescription.trim(),
      lineItems: Array.isArray(data.lineItems) ? data.lineItems : [],
      quantity: data.quantity || (data.fuelLitres ? `${data.fuelLitres} L` : undefined),
      qtyNumber: data.qtyNumber,
      fuelLitres: data.fuelLitres ?? undefined,
      unitRate: data.unitRate ?? undefined,
      billPhotoUrl: data.billPhotoUrl || undefined,
      isCashPurchase: isBilled && (data.isCashPurchase || effectivePaidNow >= billedAmount),
      paidNowAmount: effectivePaidNow,
      expenseId: expense?._id || null,
      status: isBilled ? 'billed' : 'pending_bill',
      billedAmount: isBilled ? billedAmount : undefined,
      billNo: data.billNo || undefined,
      billedDate: isBilled ? data.date : undefined,
      paymentMode: effectivePaidNow > 0 ? data.paymentMode : undefined,
      notes: data.notes || undefined,
    });

    if (isBilled && effectivePaidNow > 0) {
      supplierPayment = await SupplierPayment.create({
        supplierId: supplier._id,
        date: data.date,
        amount: effectivePaidNow,
        paymentMode: data.paymentMode,
        paidByName: req.user.name || undefined,
        referenceNo: data.billNo || undefined,
        notes: 'खरीदी के समय भुगतान',
        createdBy: req.user.id,
      });
      created.supplierPaymentId = supplierPayment._id;
      await created.save();
    }

    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'credit_part',
      entityId: created._id,
      summary: `${isBilled ? `Purchase Rs.${billedAmount}` : 'Pending bill'} at ${supplier.name}: ${created.itemDescription}${effectivePaidNow > 0 ? ` (Paid Rs.${effectivePaidNow} ${data.paymentMode})` : ' (Udhaar)'}`,
      newData: created.toJSON(),
    });

    await pushNotification({
      type: 'credit_part',
      title: `${supplier.type === 'diesel_pump' ? '⛽ डीज़ल पर्ची' : '🔧 सामान बिल'} — ${supplier.name}`,
      message: isBilled
        ? `${created.itemDescription} — ₹${billedAmount}${effectivePaidNow > 0 ? ` (नकद/ऑनलाइन ₹${effectivePaidNow})` : ' (उधार)'}`
        : `${created.itemDescription} (बिल राशि बाकी है)`,
      entityType: 'credit_part',
      entityId: created._id,
    });

    res.status(201).json({
      success: true,
      data: created.toJSON(),
      expense: expense ? expense.toJSON() : null,
      supplierPayment: supplierPayment ? supplierPayment.toJSON() : null,
    });
  })
);

// POST /api/suppliers/:id/payments — Record payment to supplier/petrol pump
router.post(
  '/:id/payments',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid supplier id' });
    }
    const supplier = await Supplier.findById(req.params.id);
    if (!supplier) return res.status(404).json({ success: false, error: 'Supplier not found' });

    const schema = z.object({
      date: z.string().default(todayStr()),
      amount: z.number().positive(),
      paymentMode: z.enum(['cash', 'bank', 'upi']).default('cash'),
      paidByName: z.string().nullable().optional(),
      referenceNo: z.string().nullable().optional(),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);

    const payment = await SupplierPayment.create({
      supplierId: supplier._id,
      date: data.date,
      amount: round2(data.amount),
      paymentMode: data.paymentMode,
      paidByName: data.paidByName?.trim() || undefined,
      referenceNo: data.referenceNo?.trim() || undefined,
      notes: data.notes?.trim() || undefined,
      createdBy: req.user.id,
    });

    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'supplier_payment',
      entityId: payment._id,
      summary: `Paid Rs.${payment.amount} (${payment.paymentMode}) to ${supplier.name}${payment.paidByName ? ` via ${payment.paidByName}` : ''}`,
      newData: payment.toJSON(),
    });

    const updatedSupplier = await computeSingleSupplierStats(supplier);
    res.status(201).json({
      success: true,
      data: payment.toJSON(),
      supplier: updatedSupplier,
    });
  })
);

// DELETE /api/suppliers/:id/payments/:paymentId — Soft delete supplier payment to Trash Backup
router.delete(
  '/:id/payments/:paymentId',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id) || !mongoose.Types.ObjectId.isValid(req.params.paymentId)) {
      return res.status(400).json({ success: false, error: 'Invalid id' });
    }
    const existing = await SupplierPayment.findOne({ _id: req.params.paymentId, supplierId: req.params.id });
    if (!existing) return res.status(404).json({ success: false, error: 'Supplier payment not found' });

    const supplier = await Supplier.findById(req.params.id).select('name');
    const trash = await moveToTrash({
      entityType: 'supplier_payment',
      doc: existing,
      title: `भुगतान — ${supplier?.name || 'Supplier'}`,
      subtitle: `${existing.date} • ${existing.paymentMode}${existing.paidByName ? ` • ${existing.paidByName}` : ''}`,
      amount: existing.amount,
      date: existing.date,
      user: req.user,
    });
    await SupplierPayment.findByIdAndDelete(req.params.paymentId);

    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'supplier_payment',
      entityId: existing._id,
      summary: `Moved supplier payment Rs.${existing.amount} (${supplier?.name || req.params.id}) to Trash Backup`,
      oldData: existing.toJSON(),
    });

    res.json({
      success: true,
      message: 'Supplier payment moved to Trash Backup',
      trashId: String(trash._id),
      entityType: 'supplier_payment',
      originalId: String(existing._id),
    });
  })
);

// GET /api/suppliers/:id/whatsapp-statement
router.get(
  '/:id/whatsapp-statement',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid supplier id' });
    }
    const supplier = await Supplier.findById(req.params.id);
    if (!supplier) return res.status(404).json({ success: false, error: 'Supplier not found' });

    const [purchases, payments, bizDoc] = await Promise.all([
      CreditPart.find({ supplierId: supplier._id, status: 'billed' })
        .populate('vehicleId', 'name registrationNo')
        .populate('driverId', 'name')
        .sort({ date: 1, createdAt: 1 }),
      SupplierPayment.find({ supplierId: supplier._id }).sort({ date: 1, createdAt: 1 }),
      Setting.findOne({ key: 'business_name' }),
    ]);

    const businessName = bizDoc?.value || 'Shree Ganesh Earthmovers';
    const ledger = computeSupplierLedger({
      openingBalance: supplier.openingBalance || 0,
      purchases,
      payments,
    });

    const recentLines = ledger.rows.slice(-5).map((r) => {
      const sign = r.debit > 0 ? `+₹${r.debit} (नामे)` : `-₹${r.credit} (जमा)`;
      return `• ${r.date}: ${r.particulars} | ${sign} | शेष ₹${r.runningBalance}`;
    });

    const message = [
      `*${businessName}*`,
      `खाताबही विवरण: *${supplier.name}*`,
      `प्रारंभिक शेष: ₹${ledger.openingBalance}`,
      `कुल खरीदी (नामे): ₹${ledger.totalDebit}`,
      `कुल भुगतान (जमा): ₹${ledger.totalCredit}`,
      `*बाकी देना (Balance): ₹${ledger.closingBalance}*`,
      recentLines.length ? '\n*अंतिम एंट्रियाँ:*\n' + recentLines.join('\n') : '',
    ]
      .filter(Boolean)
      .join('\n');

    const digits = String(supplier.mobile || '').replace(/\D/g, '');
    const waPhone = digits.length === 10 ? `91${digits}` : digits.length >= 11 ? digits : '';
    const whatsappUrl = waPhone
      ? `https://wa.me/${waPhone}?text=${encodeURIComponent(message)}`
      : `https://wa.me/?text=${encodeURIComponent(message)}`;

    res.json({
      success: true,
      supplier: supplier.toJSON(),
      summary: {
        openingBalance: ledger.openingBalance,
        totalDebit: ledger.totalDebit,
        totalCredit: ledger.totalCredit,
        closingBalance: ledger.closingBalance,
      },
      message,
      whatsappUrl,
    });
  })
);

// GET /api/suppliers/:id/statement-pdf
router.get(
  '/:id/statement-pdf',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid supplier id' });
    }
    const supplier = await Supplier.findById(req.params.id);
    if (!supplier) return res.status(404).json({ success: false, error: 'Supplier not found' });

    const from = req.query.from ? String(req.query.from) : null;
    const to = req.query.to ? String(req.query.to) : null;
    const vehicleId = req.query.vehicleId ? String(req.query.vehicleId) : null;

    const [purchases, payments, bizDoc] = await Promise.all([
      CreditPart.find({ supplierId: supplier._id, status: 'billed' })
        .populate('vehicleId', 'name registrationNo')
        .populate('driverId', 'name')
        .sort({ date: 1, createdAt: 1 }),
      SupplierPayment.find({ supplierId: supplier._id }).sort({ date: 1, createdAt: 1 }),
      Setting.findOne({ key: 'business_name' }),
    ]);

    const ledger = computeSupplierLedger({
      openingBalance: supplier.openingBalance || 0,
      purchases,
      payments,
      from,
      to,
      vehicleId,
    });

    streamSupplierStatementPdf(res, {
      businessName: bizDoc?.value || 'Shree Ganesh Earthmovers',
      supplier: supplier.toJSON(),
      summary: {
        openingBalance: ledger.openingBalance,
        broughtForward: ledger.broughtForward,
        totalDebit: ledger.totalDebit,
        totalCredit: ledger.totalCredit,
        closingBalance: ledger.closingBalance,
      },
      timeline: ledger.rows,
      from,
      to,
    });
  })
);

export default router;
