import { Router } from 'express';
import mongoose from 'mongoose';
import { z } from 'zod';
import { TimerSession, Vehicle, RentEntry, Setting, Party, Payment, Attendance } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { moveToTrash } from '../utils/trash.js';
import { pushNotification } from './notifications.js';
import { reconcilePartyTimers } from './parties.js';
import {
  buildUpiLink,
  calculatePerMinuteAmount,
  formatMinutesToHHMM,
  normalizePhoneForWhatsApp,
  round2,
  todayStr,
} from '../utils/helpers.js';
import { streamJcbBillPdf, streamMultiJcbBillPdf } from '../utils/pdfGenerator.js';

const router = Router();

function istDateFromIso(iso) {
  if (!iso) return todayStr();
  const ms = new Date(iso).getTime();
  if (Number.isNaN(ms)) return todayStr();
  return new Date(ms + 5.5 * 3600 * 1000).toISOString().slice(0, 10);
}

function isDriverOwner(req, session) {
  if (req.user.role !== 'driver') return true;
  const ownerId =
    session.driverId && typeof session.driverId === 'object'
      ? String(session.driverId._id || session.driverId.id || '')
      : String(session.driverId || '');
  return ownerId !== '' && ownerId === String(req.user.driverId || '');
}

const FORBIDDEN_MSG = 'आपको इस काम को एक्सेस करने की अनुमति नहीं है';

/**
 * Automatically marks driver attendance as 'full' for a work date when a timer starts/syncs,
 * WITHOUT overwriting any manual attendance entry already set by Admin (e.g. half/absent).
 */
export async function markAutoAttendance(driverId, isoOrDate) {
  if (!driverId) return;
  try {
    let dateStr = todayStr();
    if (isoOrDate) {
      if (/^\d{4}-\d{2}-\d{2}$/.test(String(isoOrDate))) {
        dateStr = String(isoOrDate);
      } else {
        const d = new Date(isoOrDate);
        if (!Number.isNaN(d.getTime())) {
          const ist = new Date(d.getTime() + 5.5 * 60 * 60 * 1000);
          dateStr = `${ist.getUTCFullYear()}-${String(ist.getUTCMonth() + 1).padStart(2, '0')}-${String(ist.getUTCDate()).padStart(2, '0')}`;
        }
      }
    }
    const existing = await Attendance.findOne({ driverId, date: dateStr });
    if (!existing) {
      await Attendance.create({
        driverId,
        date: dateStr,
        status: 'full',
        notes: 'Auto: काम शुरू',
      });
    }
  } catch (_) {}
}

/**
 * Generates year-wise sequential Cash/UPI Receipt Voucher numbers (e.g., R-2027/1, R-2027/2...)
 */
export async function allocateReceiptNumberForYear(dateStr) {
  const year = /^\d{4}/.test(String(dateStr || ''))
    ? Number(String(dateStr).slice(0, 4))
    : Number(todayStr().slice(0, 4));
  const existing = await Payment.find({ receiptYear: year, receiptNo: { $ne: null } })
    .select('receiptNo')
    .lean();
  let maxSeq = 0;
  for (const doc of existing) {
    const m = /\/(\d+)$/.exec(String(doc.receiptNo || ''));
    if (m) {
      const n = Number(m[1]);
      if (n > maxSeq) maxSeq = n;
    }
  }
  const nextSeq = maxSeq + 1;
  return { receiptYear: year, receiptNo: `R-${year}/${nextSeq}` };
}

function escapeRegex(str) {
  return String(str || '').replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

export function getIstYear(iso) {
  const d = iso ? new Date(iso) : new Date();
  const safe = Number.isNaN(d.getTime()) ? new Date() : d;
  const ist = new Date(safe.getTime() + 5.5 * 60 * 60 * 1000);
  return ist.getUTCFullYear();
}

/**
 * Finds the smallest unused positive integer (1, 2, 3...) for a given year.
 * Deleting bill 2027/3 guarantees the next bill reuses 2027/3 without breaking sequence!
 */
export function computeNextBillNumber(existingSerials, year) {
  const used = new Set(
    (existingSerials || [])
      .map((n) => Number(n))
      .filter((n) => Number.isInteger(n) && n >= 1)
  );
  let next = 1;
  while (used.has(next)) next += 1;
  return { billYear: year, serialNo: next, billCode: `${year}/${next}` };
}

export async function allocateBillNumberForYear(isoTime) {
  const year = getIstYear(isoTime);
  const docs = await TimerSession.find({ billYear: year }).select('serialNo');
  return computeNextBillNumber(
    docs.map((d) => d.serialNo),
    year
  );
}

async function resolveOrCreateParty({ partyId, customerName, customerMobile, customerVillage }) {
  if (partyId) return partyId;
  const name = String(customerName || '').trim();
  const mobile = String(customerMobile || '').trim();
  const village = String(customerVillage || '').trim();
  if (!name && !mobile) return null;

  let party = null;
  const digits = mobile.replace(/\D/g, '');
  if (digits.length >= 10) {
    const last10 = digits.slice(-10);
    party = await Party.findOne({ mobile: { $regex: new RegExp(`${last10}$`) } });
  }
  if (!party && name) {
    party = await Party.findOne({ name: { $regex: new RegExp(`^${escapeRegex(name)}$`, 'i') } });
  }
  if (!party) {
    party = await Party.create({
      name: name || `ग्राहक (${digits.slice(-4)})`,
      mobile: mobile || undefined,
      village: village || undefined,
      openingBalance: 0,
    });
  }
  return party._id;
}

export function computeBillSettlement({
  billingMode,
  durationMinutes = 0,
  tripsCount = 1,
  baseRate = 0,
  maxRate = 0,
  agreedRate = null,
  flatDiscount = 0,
  paymentStatus = 'due',
  paidAmount = 0,
  paymentMode = null,
}) {
  const isTrip = billingMode === 'per_trip';
  const effectiveMaxRate = Number(maxRate || baseRate || 0);
  const effectiveRate = agreedRate != null ? Number(agreedRate) : Number(baseRate || maxRate || 0);

  const grossAmount = isTrip
    ? round2(tripsCount * effectiveMaxRate)
    : calculatePerMinuteAmount(durationMinutes, effectiveMaxRate);
  const rateBasedAmount = isTrip
    ? round2(tripsCount * effectiveRate)
    : calculatePerMinuteAmount(durationMinutes, effectiveRate);

  const extraDiscount = Math.max(0, round2(Number(flatDiscount || 0)));
  const finalAmount = Math.max(0, round2(rateBasedAmount - extraDiscount));
  // ONLY true flat money discount counts as discount — negotiated rate (e.g. 1400 instead of 1500) is NOT a discount!
  const totalDiscount = extraDiscount;

  let effectivePaid = 0;
  if (paymentStatus === 'paid_cash' || paymentStatus === 'paid_online') {
    effectivePaid = finalAmount;
  } else if (paymentStatus === 'partial') {
    effectivePaid = round2(Math.min(finalAmount, Math.max(0, Number(paidAmount || 0))));
  }
  const dueAmount = Math.max(0, round2(finalAmount - effectivePaid));

  let paidMode = null;
  if (effectivePaid > 0) {
    if (paymentStatus === 'paid_online') paidMode = 'upi';
    else if (paymentStatus === 'paid_cash') paidMode = 'cash';
    else paidMode = paymentMode || 'cash';
  }

  return {
    grossAmount,
    rateBasedAmount,
    finalAmount,
    totalDiscount,
    effectiveRate,
    effectiveMaxRate,
    effectivePaid,
    dueAmount,
    paidMode,
  };
}

async function getBusinessUpiSettings() {
  const docs = await Setting.find({ key: { $in: ['business_name', 'upi_id', 'upi_name'] } });
  const map = {};
  for (const d of docs) map[d.key] = d.value;
  const businessName = map.business_name || 'Shree Ganesh Earthmovers';
  const upiId = map.upi_id || '';
  const upiName = map.upi_name || businessName;
  return { businessName, upiId, upiName };
}

function buildCustomerBillMessage({ businessName, timer, summary, upiLink }) {
  const isTrip = timer.billingMode === 'per_trip';
  const durationLabel = isTrip
    ? `${timer.tripsCount || 1} फेरे / ट्रिप`
    : formatMinutesToHHMM(timer.totalWorkMinutes || timer.durationMinutes || 0);
  const custName = timer.customerName || timer.partyName || 'ग्राहक';
  const mobile = timer.customerMobile || timer.partyMobile || '';
  const statusLabel =
    timer.paymentStatus === 'paid_cash'
      ? 'नकद जमा ✅'
      : timer.paymentStatus === 'paid_online'
        ? 'ऑनलाइन जमा (UPI) ✅'
        : timer.paymentStatus === 'partial'
          ? `आंशिक जमा (₹${summary.effectivePaid} मिला, ₹${summary.dueAmount} बाकी)`
          : 'उधार / बाकी';

  const lines = [
    `*${businessName}*`,
    `बिल क्रमांक: #${timer.billCode || timer.serialNo || '-'}`,
    `गाड़ी: ${timer.vehicleName || 'JCB'}${timer.registrationNo ? ` (${timer.registrationNo})` : ''}`,
    `ग्राहक: ${custName}${timer.customerVillage ? ` (${timer.customerVillage})` : ''}`,
    `काम: ${timer.workName || (isTrip ? 'फेरा / ट्रिप' : 'JCB कार्य')} — ${durationLabel}`,
    `रेट: ₹${summary.effectiveRate}${isTrip ? '/फेरा' : '/घंटा'}`,
    summary.totalDiscount > 0 ? `कुल राशि: ₹${summary.grossAmount}\nछूट (Discount): -₹${summary.totalDiscount}` : '',
    `*अंतिम बिल: ₹${summary.finalAmount}*`,
    `स्थिति: ${statusLabel}`,
    summary.dueAmount > 0 && upiLink
      ? `\n📲 *QR कोड / ऑनलाइन पेमेंट लिंक:*\nhttps://vehicle-os.onrender.com/pay/bill/${timer.id}`
      : '',
  ].filter(Boolean);

  const message = lines.join('\n');
  const waPhone = normalizePhoneForWhatsApp(mobile);
  const whatsappUrl = waPhone
    ? `https://wa.me/${waPhone}?text=${encodeURIComponent(message)}`
    : `https://wa.me/?text=${encodeURIComponent(message)}`;

  return { message, whatsappUrl };
}

function formatTimer(doc) {
  const t = doc.toJSON();
  return {
    ...t,
    vehicleName: t.vehicleId?.name || null,
    registrationNo: t.vehicleId?.registrationNo || null,
    defaultHourlyRate: t.vehicleId?.defaultHourlyRate || 0,
    defaultTripRate: t.vehicleId?.defaultTripRate || 0,
    vehicleId: t.vehicleId?.id || t.vehicleId,
    driverName: t.driverId?.name || null,
    driverId: t.driverId?.id || t.driverId,
    partyCaste: t.partyId?.caste || null,
    partyName: (() => {
      const n = String(t.partyId?.name || '').trim();
      const c = String(t.partyId?.caste || '').trim();
      if (!n) return null;
      return c && !n.toLowerCase().includes(c.toLowerCase()) ? `${n} ${c}` : n;
    })(),
    partyVillage: t.partyId?.village || null,
    partyMobile: t.partyId?.mobile || null,
    partyId: t.partyId?.id || t.partyId || null,
  };
}

// Haversine distance in meters between two GPS coordinates
function haversineMeters(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const toRad = (deg) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// Detect stops where driver stayed within 50m for >= 3 minutes
function detectStops(points) {
  const stops = [];
  if (points.length < 2) return stops;

  let anchor = points[0];
  let clusterEnd = points[0];

  for (let i = 1; i < points.length; i++) {
    const p = points[i];
    const dist = haversineMeters(anchor.lat, anchor.lng, p.lat, p.lng);
    if (dist <= 50) {
      clusterEnd = p;
    } else {
      const mins = Math.round((new Date(clusterEnd.ts) - new Date(anchor.ts)) / 60000);
      if (mins >= 3) {
        stops.push({ lat: anchor.lat, lng: anchor.lng, from: anchor.ts, to: clusterEnd.ts, minutes: mins });
      }
      anchor = p;
      clusterEnd = p;
    }
  }
  const tailMins = Math.round((new Date(clusterEnd.ts) - new Date(anchor.ts)) / 60000);
  if (tailMins >= 3) {
    stops.push({ lat: anchor.lat, lng: anchor.lng, from: anchor.ts, to: clusterEnd.ts, minutes: tailMins });
  }
  return stops;
}

// PATCH /api/timers/:id/location - Live GPS ping & breadcrumb trail recording
router.patch(
  '/:id/location',
  authenticate,
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const schema = z.object({
      lat: z.number(),
      lng: z.number(),
    });
    const { lat, lng } = schema.parse(req.body);
    const ts = new Date().toISOString();
    const existing = await TimerSession.findById(req.params.id).select('driverId endLat endLng lastPingAt locationHistory');
    if (!existing) return res.status(404).json({ success: false, error: 'Timer session not found' });
    if (!isDriverOwner(req, existing)) {
      return res.status(403).json({ success: false, error: FORBIDDEN_MSG });
    }
    const query = req.user.role === 'driver'
      ? { _id: req.params.id, driverId: req.user.driverId }
      : { _id: req.params.id };

    // Filter out indoor GPS jitter/drift (< 25 meters from last recorded point) so stationary phone shows 0 km & no fake zigzag line!
    const lastHist = Array.isArray(existing.locationHistory) && existing.locationHistory.length > 0
      ? existing.locationHistory[existing.locationHistory.length - 1]
      : null;
    const prevLat = lastHist?.lat ?? existing.endLat;
    const prevLng = lastHist?.lng ?? existing.endLng;
    const movedMeters = (prevLat != null && prevLng != null)
      ? haversineMeters(prevLat, prevLng, lat, lng)
      : 9999;
    const shouldAppend = !lastHist || movedMeters >= 25;

    const updateDoc = shouldAppend
      ? {
          endLat: lat,
          endLng: lng,
          lastPingAt: ts,
          $push: { locationHistory: { lat, lng, ts } },
        }
      : { lastPingAt: ts };

    const updated = await TimerSession.findOneAndUpdate(query, updateDoc, { new: true });
    if (!updated) return res.status(404).json({ success: false, error: 'Timer session not found' });
    res.json({ success: true, lat, lng, ts, appended: shouldAppend, pointsCount: updated.locationHistory?.length || 0 });
  })
);

// GET /api/timers/:id/route - Full GPS route trail, distance (km), and detected stops
router.get(
  '/:id/route',
  authenticate,
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const doc = await TimerSession.findById(req.params.id)
      .populate('vehicleId', 'name registrationNo')
      .populate('driverId', 'name mobile')
      .populate('partyId', 'name village');
    if (!doc) return res.status(404).json({ success: false, error: 'Timer session not found' });
    if (!isDriverOwner(req, doc)) {
      return res.status(403).json({ success: false, error: FORBIDDEN_MSG });
    }

    const rawPoints = [...(doc.locationHistory || [])].map((p) => ({
      lat: p.lat,
      lng: p.lng,
      ts: p.ts,
    }));
    if (rawPoints.length === 0 && doc.startLat != null && doc.startLng != null) {
      rawPoints.push({ lat: doc.startLat, lng: doc.startLng, ts: doc.startTime });
    }
    if (doc.endLat != null && doc.endLng != null) {
      const last = rawPoints[rawPoints.length - 1];
      if (!last || haversineMeters(last.lat, last.lng, doc.endLat, doc.endLng) >= 25) {
        rawPoints.push({ lat: doc.endLat, lng: doc.endLng, ts: doc.lastPingAt || doc.endTime || doc.startTime });
      }
    }

    // Filter out stationary indoor GPS drift (< 25m jitter) so route line & km stay clean and accurate!
    const points = [];
    for (const p of rawPoints) {
      if (points.length === 0) {
        points.push(p);
      } else {
        const prev = points[points.length - 1];
        if (haversineMeters(prev.lat, prev.lng, p.lat, p.lng) >= 25) {
          points.push(p);
        }
      }
    }

    let distanceMeters = 0;
    for (let i = 1; i < points.length; i++) {
      distanceMeters += haversineMeters(points[i - 1].lat, points[i - 1].lng, points[i].lat, points[i].lng);
    }
    const stops = detectStops(rawPoints);

    res.json({
      success: true,
      data: {
        timerId: String(doc._id),
        vehicleName: doc.vehicleId?.name || '-',
        registrationNo: doc.vehicleId?.registrationNo || '',
        driverName: doc.driverId?.name || '-',
        driverMobile: doc.driverId?.mobile || null,
        partyName: doc.partyId?.name || '-',
        status: doc.status,
        startTime: doc.startTime,
        endTime: doc.endTime,
        distanceKm: round2(distanceMeters / 1000),
        pointsCount: points.length,
        points,
        stops,
      },
    });
  })
);

// GET /api/timers/map-locations - Latest GPS position for every vehicle (ALWAYS prioritizes active running/paused timers!)
router.get(
  '/map-locations',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const [activeDocs, gpsDocs] = await Promise.all([
      TimerSession.find({ status: { $in: ['running', 'paused'] } })
        .populate('vehicleId', 'name registrationNo type')
        .populate('driverId', 'name mobile')
        .populate('partyId', 'name village')
        .sort({ createdAt: -1 }),
      TimerSession.find({
        $or: [
          { startLat: { $ne: null }, startLng: { $ne: null } },
          { endLat: { $ne: null }, endLng: { $ne: null } },
        ],
      })
        .populate('vehicleId', 'name registrationNo type')
        .populate('driverId', 'name mobile')
        .populate('partyId', 'name village')
        .sort({ createdAt: -1 })
        .limit(100),
    ]);

    const lastCoordsByVehicle = new Map();
    for (const doc of gpsDocs) {
      const vId = String(doc.vehicleId?._id || doc.vehicleId || '');
      if (vId && !lastCoordsByVehicle.has(vId)) {
        const lat = doc.endLat ?? doc.startLat;
        const lng = doc.endLng ?? doc.startLng;
        if (lat != null && lng != null) lastCoordsByVehicle.set(vId, { lat, lng });
      }
    }

    const latestByVehicle = new Map();
    // 1. Active running/paused timers ALWAYS win for their vehicle (fallback to last known vehicle coords if first ping pending)
    for (const doc of activeDocs) {
      const t = formatTimer(doc);
      if (!latestByVehicle.has(t.vehicleId)) {
        const fallback = lastCoordsByVehicle.get(String(t.vehicleId));
        const lat = t.endLat ?? t.startLat ?? fallback?.lat ?? null;
        const lng = t.endLng ?? t.startLng ?? fallback?.lng ?? null;
        if (lat != null && lng != null) {
          latestByVehicle.set(t.vehicleId, {
            timerId: t.id,
            vehicleId: t.vehicleId,
            vehicleName: t.vehicleName,
            registrationNo: t.registrationNo,
            driverName: t.driverName,
            driverMobile: doc.driverId?.mobile || null,
            partyName: t.customerName || t.partyName,
            status: t.status,
            startTime: t.startTime,
            lastPingAt: t.lastPingAt || t.startTime,
            pointsCount: Array.isArray(doc.locationHistory) ? doc.locationHistory.length : 0,
            lat,
            lng,
            waitingForGps: t.endLat == null && t.startLat == null,
          });
        }
      }
    }
    // 2. Idle vehicles: show most recent GPS-tagged completed session
    for (const doc of gpsDocs) {
      const t = formatTimer(doc);
      if (!latestByVehicle.has(t.vehicleId)) {
        const lat = t.endLat ?? t.startLat;
        const lng = t.endLng ?? t.startLng;
        latestByVehicle.set(t.vehicleId, {
          timerId: t.id,
          vehicleId: t.vehicleId,
          vehicleName: t.vehicleName,
          registrationNo: t.registrationNo,
          driverName: t.driverName,
          driverMobile: doc.driverId?.mobile || null,
          partyName: t.customerName || t.partyName,
          status: t.status,
          startTime: t.startTime,
          lastPingAt: t.lastPingAt || t.endTime || t.startTime,
          pointsCount: Array.isArray(doc.locationHistory) ? doc.locationHistory.length : 0,
          lat,
          lng,
          waitingForGps: false,
        });
      }
    }
    res.json({ success: true, count: latestByVehicle.size, data: Array.from(latestByVehicle.values()) });
  })
);

// GET /api/timers/discounts?from=&to=&vehicleId=&driverId= - All jobs where driver gave a discount
router.get(
  '/discounts',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const filter = { $or: [{ isLowerRate: true }, { discountAmount: { $gt: 0 } }] };
    if (req.query.vehicleId) filter.vehicleId = req.query.vehicleId;
    if (req.query.driverId) filter.driverId = req.query.driverId;
    if (req.query.from || req.query.to) {
      filter.startTime = {};
      if (req.query.from) filter.startTime.$gte = new Date(`${req.query.from}T00:00:00+05:30`).toISOString();
      if (req.query.to) filter.startTime.$lte = new Date(`${req.query.to}T23:59:59.999+05:30`).toISOString();
    }

    const docs = await TimerSession.find(filter)
      .select('-locationHistory')
      .populate('vehicleId', 'name registrationNo')
      .populate('driverId', 'name mobile')
      .populate('partyId', 'name village mobile')
      .sort({ startTime: -1 })
      .limit(150);

    const rows = docs.map((d) => d.toJSON());
    const totalDiscount = round2(rows.reduce((s, r) => s + Number(r.discountAmount || 0), 0));
    res.json({ success: true, count: rows.length, totalDiscount, data: rows });
  })
);

// GET /api/timers
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.query.status) filter.status = req.query.status;
    if (req.query.vehicleId) filter.vehicleId = req.query.vehicleId;
    if (req.user.role === 'driver') {
      filter.driverId = req.user.driverId;
    } else if (req.query.driverId) {
      filter.driverId = req.query.driverId;
    }

    const docs = await TimerSession.find(filter)
      .select('-locationHistory')
      .populate('vehicleId', 'name registrationNo defaultHourlyRate defaultTripRate')
      .populate('driverId', 'name')
      .populate('partyId', 'name village')
      .sort({ createdAt: -1 })
      .limit(100);

    const rows = docs.map(formatTimer).sort((a, b) => {
      if (a.status === 'running' && b.status !== 'running') return -1;
      if (b.status === 'running' && a.status !== 'running') return 1;
      return 0;
    });
    res.json({ success: true, count: rows.length, data: rows });
  })
);

// POST /api/timers/start
router.post(
  '/start',
  authenticate,
  asyncHandler(async (req, res) => {
    const schema = z.object({
      clientId: z.string().optional(),
      vehicleId: z.string().min(1),
      driverId: z.string().optional(),
      partyId: z.string().nullable().optional(),
      startTime: z.string().optional(),
      startReadingHours: z.number().min(0).nullable().optional(),
      startReadingKm: z.number().min(0).nullable().optional(),
      billingMode: z.enum(['per_trip', 'per_hour', 'jcb_hour', 'breaker_hour']).default('per_hour'),
      rate: z.number().min(0).nullable().optional(),
      workName: z.string().nullable().optional(),
      location: z.string().nullable().optional(),
      customerName: z.string().nullable().optional(),
      customerVillage: z.string().nullable().optional(),
      customerMobile: z.string().nullable().optional(),
      customerPhotoUrl: z.string().nullable().optional(),
      meterPhotoUrl: z.string().nullable().optional(),
      agreedRate: z.number().min(0).nullable().optional(),
      startLat: z.number().nullable().optional(),
      startLng: z.number().nullable().optional(),
      isWalkInCash: z.boolean().optional().default(false),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const vehicle = await Vehicle.findById(data.vehicleId);
    if (!vehicle) return res.status(404).json({ success: false, error: 'Vehicle not found' });

    const driverId = req.user.role === 'driver' ? req.user.driverId : (data.driverId || req.user.driverId);
    if (!driverId) return res.status(400).json({ success: false, error: 'driverId is required' });

    const active = await TimerSession.findOne({ vehicleId: vehicle._id, status: { $in: ['running', 'paused'] } });
    if (active) {
      return res.status(409).json({
        success: false,
        error: 'A timer is already running/paused for this vehicle. Stop it first.',
        activeTimerId: String(active._id),
      });
    }

    const startTime = data.startTime || new Date().toISOString();
    const maxRate =
      data.billingMode === 'per_trip'
        ? vehicle.defaultTripRate
        : data.billingMode === 'breaker_hour' && Number(vehicle.defaultBreakerRate || 0) > 0
          ? Number(vehicle.defaultBreakerRate)
          : vehicle.defaultHourlyRate;
    const rate = data.agreedRate ?? data.rate ?? maxRate;
    const isLowerRate = maxRate > 0 && rate < maxRate;

    // Year-wise sequential bill numbering (e.g. 2027/1, 2027/2) with automatic gap reuse on delete!
    const { billYear, serialNo: nextSerial, billCode } = await allocateBillNumberForYear(startTime);

    // Auto-create/link Party immediately when driver enters a customer name/mobile!
    let resolvedPartyId = await resolveOrCreateParty({
      partyId: data.partyId || null,
      customerName: data.customerName,
      customerMobile: data.customerMobile,
      customerVillage: data.customerVillage,
    });
    if (data.isWalkInCash && resolvedPartyId && !data.partyId) {
      await Party.findByIdAndUpdate(resolvedPartyId, { isWalkIn: true });
    }

    // Smart startReadingHours: use real OCR/manual reading if provided (and update Vehicle.currentHours),
    // otherwise continue seamlessly from the highest of Vehicle.currentHours or last job's endReadingHours (never repeat old reading!)
    let startReadingVal = data.startReadingHours;
    if (startReadingVal != null && Number(startReadingVal) > 0) {
      startReadingVal = Number(Number(startReadingVal).toFixed(1));
      await Vehicle.findByIdAndUpdate(vehicle._id, { $max: { currentHours: startReadingVal } });
    } else {
      const lastSession = await TimerSession.findOne({
        vehicleId: vehicle._id,
        endReadingHours: { $ne: null },
      })
        .select('endReadingHours')
        .sort({ createdAt: -1 })
        .lean();
      const candidate = Math.max(Number(vehicle.currentHours || 0), Number(lastSession?.endReadingHours || 0));
      startReadingVal = Number(candidate.toFixed(1));
    }

    const created = await TimerSession.create({
      clientId: data.clientId || undefined,
      billYear,
      serialNo: nextSerial,
      billCode,
      vehicleId: vehicle._id,
      driverId,
      partyId: resolvedPartyId,
      workName: data.workName || undefined,
      startTime,
      workSlots: [{ type: 'work', startTime }],
      startReadingHours: startReadingVal,
      billingMode: data.billingMode,
      rate,
      agreedRate: data.agreedRate ?? undefined,
      maxRate,
      isLowerRate,
      status: 'running',
      location: data.location || undefined,
      customerName: data.customerName || undefined,
      customerVillage: data.customerVillage || undefined,
      customerMobile: data.customerMobile || undefined,
      customerPhotoUrl: data.customerPhotoUrl || undefined,
      meterPhotoUrl: data.meterPhotoUrl || undefined,
      startLat: data.startLat ?? undefined,
      startLng: data.startLng ?? undefined,
      lastPingAt: data.startLat != null ? startTime : undefined,
      locationHistory:
        data.startLat != null && data.startLng != null
          ? [{ lat: data.startLat, lng: data.startLng, ts: startTime }]
          : [],
      isWalkInCash: data.isWalkInCash === true,
      notes: data.notes || undefined,
    });

    // Auto-mark driver's daily attendance as Full when work starts!
    await markAutoAttendance(driverId, startTime);

    const populated = await TimerSession.findById(created._id)
      .populate('vehicleId', 'name registrationNo defaultHourlyRate defaultTripRate')
      .populate('driverId', 'name')
      .populate('partyId', 'name village');
    const row = formatTimer(populated);

    await logAudit({
      user: req.user,
      action: 'TIMER_START',
      entityType: 'timer_session',
      entityId: row.id,
      summary: `Started timer for ${row.vehicleName} (Driver: ${row.driverName})`,
      newData: row,
    });
    await pushNotification({
      type: 'timer_start',
      title: `▶ काम शुरू — ${row.vehicleName}`,
      message: `${row.driverName} ने काम शुरू किया${row.partyName ? ` (${row.partyName})` : ''}`,
      entityType: 'timer_session',
      entityId: row.id,
      lat: data.startLat,
      lng: data.startLng,
    });
    res.status(201).json({ success: true, data: row });
  })
);

function sumSlotsMinutes(slots, type) {
  let totalMs = 0;
  for (const s of slots || []) {
    if (s.type !== type || !s.startTime || !s.endTime) continue;
    const diff = new Date(s.endTime).getTime() - new Date(s.startTime).getTime();
    if (diff > 0) totalMs += diff;
  }
  return Math.round(totalMs / 60000);
}

// PATCH /api/timers/:id/trips - Live +1/-1 Trip/Fera counter for per_trip mode
router.patch(
  '/:id/trips',
  authenticate,
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const session = await TimerSession.findById(req.params.id);
    if (!session) return res.status(404).json({ success: false, error: 'Timer session not found' });
    if (!isDriverOwner(req, session)) {
      return res.status(403).json({ success: false, error: FORBIDDEN_MSG });
    }
    const schema = z.object({
      tripsCount: z.number().int().positive().optional(),
      delta: z.number().int().optional(),
    });
    const data = schema.parse(req.body);
    const nextCount = data.tripsCount ?? Math.max(1, (session.tripsCount || 1) + (data.delta || 0));
    session.tripsCount = nextCount;
    await session.save();
    res.json({ success: true, tripsCount: session.tripsCount, data: session.toJSON() });
  })
);

// POST /api/timers/:id/pause - Start Lunch/Tea/Breakdown Break (NOT billed!)
router.post(
  '/:id/pause',
  authenticate,
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const session = await TimerSession.findById(req.params.id);
    if (!session) return res.status(404).json({ success: false, error: 'Timer session not found' });
    if (!isDriverOwner(req, session)) {
      return res.status(403).json({ success: false, error: FORBIDDEN_MSG });
    }
    if (session.status !== 'running') {
      return res.status(400).json({ success: false, error: 'Only a running timer can be paused' });
    }
    const nowIso = new Date().toISOString();
    const slots = Array.isArray(session.workSlots) && session.workSlots.length > 0
      ? [...session.workSlots]
      : [{ type: 'work', startTime: session.startTime }];

    const last = slots[slots.length - 1];
    if (last && !last.endTime) {
      last.endTime = nowIso;
      last.durationMinutes = Math.max(0, Math.round((new Date(nowIso) - new Date(last.startTime)) / 60000));
    }
    slots.push({ type: 'break', startTime: nowIso });

    session.workSlots = slots;
    session.totalWorkMinutes = sumSlotsMinutes(slots, 'work');
    session.status = 'paused';
    await session.save();

    res.json({ success: true, data: session.toJSON() });
  })
);

// POST /api/timers/:id/resume - Resume Work after Break
router.post(
  '/:id/resume',
  authenticate,
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const session = await TimerSession.findById(req.params.id);
    if (!session) return res.status(404).json({ success: false, error: 'Timer session not found' });
    if (!isDriverOwner(req, session)) {
      return res.status(403).json({ success: false, error: FORBIDDEN_MSG });
    }
    if (session.status !== 'paused') {
      return res.status(400).json({ success: false, error: 'Only a paused timer can be resumed' });
    }
    const nowIso = new Date().toISOString();
    const slots = [...(session.workSlots || [])];
    const last = slots[slots.length - 1];
    if (last && last.type === 'break' && !last.endTime) {
      last.endTime = nowIso;
      last.durationMinutes = Math.max(0, Math.round((new Date(nowIso) - new Date(last.startTime)) / 60000));
    }
    slots.push({ type: 'work', startTime: nowIso });

    session.workSlots = slots;
    session.totalBreakMinutes = sumSlotsMinutes(slots, 'break');
    session.status = 'running';
    await session.save();

    res.json({ success: true, data: session.toJSON() });
  })
);

// GET /api/timers/:id/jcb-bill-pdf - Authentic Yellow JCB-2011 Paper Slip PDF
router.get(
  '/:id/jcb-bill-pdf',
  authenticate,
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const doc = await TimerSession.findById(req.params.id)
      .populate('vehicleId', 'name registrationNo')
      .populate('driverId', 'name mobile')
      .populate('partyId', 'name village mobile');
    if (!doc) return res.status(404).json({ success: false, error: 'Timer session not found' });
    if (!isDriverOwner(req, doc)) {
      return res.status(403).json({ success: false, error: FORBIDDEN_MSG });
    }
    const setting = await Setting.findOne({ key: 'business_name' });
    const businessName = setting?.value || 'Vehicle OS';
    return streamJcbBillPdf(res, { businessName, timer: formatTimer(doc) });
  })
);

// GET /api/timers/:id/bill-preview - Live bill calculation + dynamic UPI QR preview
router.get(
  '/:id/bill-preview',
  authenticate,
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const doc = await TimerSession.findById(req.params.id)
      .select('-locationHistory')
      .populate('vehicleId', 'name registrationNo defaultHourlyRate defaultTripRate')
      .populate('driverId', 'name mobile')
      .populate('partyId', 'name village mobile');
    if (!doc) return res.status(404).json({ success: false, error: 'Timer session not found' });
    if (!isDriverOwner(req, doc)) {
      return res.status(403).json({ success: false, error: FORBIDDEN_MSG });
    }

    const timer = formatTimer(doc);
    const agreedRateParam = req.query.agreedRate !== undefined && req.query.agreedRate !== ''
      ? Number(req.query.agreedRate)
      : null;
    const flatDiscountParam = req.query.discountAmount !== undefined && req.query.discountAmount !== ''
      ? Number(req.query.discountAmount)
      : 0;

    const summary = computeBillSettlement({
      billingMode: timer.billingMode,
      durationMinutes: timer.totalWorkMinutes || timer.durationMinutes || 0,
      tripsCount: timer.tripsCount || 1,
      baseRate: timer.rate || 0,
      maxRate: timer.maxRate || timer.rate || 0,
      agreedRate: Number.isFinite(agreedRateParam) && agreedRateParam >= 0 ? agreedRateParam : null,
      flatDiscount: Number.isFinite(flatDiscountParam) && flatDiscountParam >= 0 ? flatDiscountParam : 0,
      paymentStatus: timer.paymentStatus === 'unpaid' ? 'due' : timer.paymentStatus,
      paidAmount: timer.paidAmount || 0,
      paymentMode: timer.paidMode || null,
    });

    const { businessName, upiId, upiName } = await getBusinessUpiSettings();
    const qrAmount = summary.dueAmount > 0 ? summary.dueAmount : summary.finalAmount;
    const upiLink =
      upiId && qrAmount > 0
        ? buildUpiLink({
            upiId,
            name: upiName,
            amount: qrAmount,
            note: `Bill #${timer.serialNo || ''} ${timer.customerName || timer.partyName || ''}`.trim(),
          })
        : null;

    const { message: whatsappMessage, whatsappUrl } = buildCustomerBillMessage({
      businessName,
      timer,
      summary,
      upiLink,
    });

    res.json({
      success: true,
      timer,
      businessName,
      upiId,
      upiName,
      upiLink,
      summary,
      whatsappMessage,
      whatsappUrl,
    });
  })
);

// POST /api/timers/:id/stop
router.post(
  '/:id/stop',
  authenticate,
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const session = await TimerSession.findById(req.params.id);
    if (!session) return res.status(404).json({ success: false, error: 'Timer session not found' });
    if (!isDriverOwner(req, session)) {
      return res.status(403).json({ success: false, error: FORBIDDEN_MSG });
    }
    if (session.status !== 'running' && session.status !== 'paused') {
      return res.status(400).json({ success: false, error: `Timer is already ${session.status}` });
    }

    const schema = z.object({
      endTime: z.string().optional(),
      endReadingHours: z.number().min(0).nullable().optional(),
      endReadingKm: z.number().min(0).nullable().optional(),
      tripsCount: z.number().int().positive().optional(),
      partyId: z.string().nullable().optional(),
      rate: z.number().min(0).optional(),
      agreedRate: z.number().min(0).nullable().optional(),
      autoCreateRent: z.boolean().default(true),
      endLat: z.number().nullable().optional(),
      endLng: z.number().nullable().optional(),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const endTime = data.endTime || new Date().toISOString();

    // Close any open work/break slot and sum ONLY work slots (base-60 minutes; breaks never billed!)
    const slots = Array.isArray(session.workSlots) && session.workSlots.length > 0
      ? [...session.workSlots]
      : [{ type: 'work', startTime: session.startTime }];
    const lastSlot = slots[slots.length - 1];
    if (lastSlot && !lastSlot.endTime) {
      lastSlot.endTime = endTime;
      lastSlot.durationMinutes = Math.max(0, Math.round((new Date(endTime) - new Date(lastSlot.startTime)) / 60000));
    }
    // Sum exact milliseconds across all work/break slots FIRST so seconds are never lost across breaks!
    const workSlotMinutes = sumSlotsMinutes(slots, 'work');
    const breakSlotMinutes = sumSlotsMinutes(slots, 'break');

    let durationMinutes = workSlotMinutes;

    // If hour-meter readings were explicitly entered and increased, use reading difference in minutes (0.1 hr = 6 min)
    if (data.endReadingHours != null && session.startReadingHours != null && data.endReadingHours > session.startReadingHours) {
      durationMinutes = Math.round((data.endReadingHours - session.startReadingHours) * 60);
    }

    const durationHours = round2(durationMinutes / 60);
    const tripsCount = data.tripsCount ?? session.tripsCount ?? 1;
    let partyId = data.partyId ?? session.partyId;
    if (!partyId && (session.customerName || session.customerMobile)) {
      partyId = await resolveOrCreateParty({
        partyId: null,
        customerName: session.customerName,
        customerMobile: session.customerMobile,
        customerVillage: session.customerVillage,
      });
    }
    const rate = data.agreedRate ?? data.rate ?? session.rate ?? 0;
    // Exact JCB 10-point hour-meter math: 10 points = 1 hour (60 min), 1 point (0.1) = 6 minutes!
    const startTenths = Math.round(Number(session.startReadingHours || 0) * 10);
    const deltaPoints = Math.round(durationMinutes / 6);
    const computedEndReading = Number(((startTenths + deltaPoints) / 10).toFixed(1));
    const nextHours = data.endReadingHours != null
      ? Number(Number(data.endReadingHours).toFixed(1))
      : computedEndReading;
    session.workSlots = slots;
    session.totalWorkMinutes = durationMinutes;
    session.totalBreakMinutes = breakSlotMinutes;
    if (data.agreedRate != null) session.agreedRate = data.agreedRate;

    // ONLY update Vehicle.currentHours from REAL meter readings (OCR photo or manual entry) — NEVER overwrite real hour-meter with billed working hours!
    const maxUpdate = {};
    if (data.endReadingHours != null && Number(data.endReadingHours) > 0) {
      maxUpdate.currentHours = Number(Number(data.endReadingHours).toFixed(1));
    }
    if (data.endReadingKm != null && Number(data.endReadingKm) > 0) {
      maxUpdate.currentKm = Number(data.endReadingKm);
    }
    if (Object.keys(maxUpdate).length > 0) {
      await Vehicle.findByIdAndUpdate(session.vehicleId, { $max: maxUpdate });
    }

    let rentEntry = null;
    let newStatus = 'completed';

    // Exact per-minute calculation; accidental click (< 1 min) on hourly mode charges Rs. 0 and is NOT billed
    const isTripMode = session.billingMode === 'per_trip';
    // Negotiated rate is NOT a discount — only explicit flat bill discount counts
    const discountAmount = 0;
    const originalAmount = undefined;

    if (data.autoCreateRent && partyId && (isTripMode || durationMinutes >= 1)) {
      const quantity = isTripMode ? tripsCount : durationMinutes;
      const totalAmount = isTripMode
        ? round2(tripsCount * rate)
        : calculatePerMinuteAmount(durationMinutes, rate);
      rentEntry = await RentEntry.create({
        date: istDateFromIso(session.startTime),
        vehicleId: session.vehicleId,
        partyId,
        driverId: session.driverId,
        billingMode: session.billingMode,
        items: [
          {
            itemType: isTripMode ? 'per_trip' : 'jcb_minute',
            label: isTripMode ? 'Trip' : formatMinutesToHHMM(durationMinutes),
            quantity: isTripMode ? tripsCount : durationMinutes,
            rate: isTripMode ? rate : round2(rate / 60),
            amount: totalAmount,
          },
        ],
        quantity,
        rate,
        originalAmount,
        discountAmount,
        discountReason: hasDiscount ? `Driver lower rate (Max ₹${maxRate} → ₹${rate})` : undefined,
        totalAmount,
        startReading: session.startReadingHours,
        endReading: nextHours,
        location: session.location,
        notes: data.notes ?? session.notes ?? `Timer: ${formatMinutesToHHMM(durationMinutes)}`,
        createdBy: req.user.id,
      });
      newStatus = 'billed';
    }

    session.endTime = endTime;
    session.durationMinutes = durationMinutes;
    session.durationHours = durationHours;
    session.tripsCount = tripsCount;
    session.endReadingHours = nextHours;
    session.partyId = partyId || null;
    session.rate = rate;
    session.isLowerRate = hasDiscount;
    session.discountAmount = discountAmount;
    session.status = newStatus;
    if (data.endLat != null && data.endLng != null) {
      session.endLat = data.endLat;
      session.endLng = data.endLng;
      session.lastPingAt = endTime;
      session.locationHistory = [
        ...(session.locationHistory || []),
        { lat: data.endLat, lng: data.endLng, ts: endTime },
      ];
    }
    if (rentEntry) {
      session.rentEntryId = rentEntry._id;
    }
    if (data.notes) session.notes = data.notes;
    await session.save();

    const { businessName, upiId, upiName } = await getBusinessUpiSettings();
    const previewSummary = computeBillSettlement({
      billingMode: session.billingMode,
      durationMinutes,
      tripsCount,
      baseRate: rate,
      maxRate: maxRate || rate,
      flatDiscount: 0,
      paymentStatus: 'due',
    });
    const upiLink =
      upiId && previewSummary.finalAmount > 0
        ? buildUpiLink({
            upiId,
            name: upiName,
            amount: previewSummary.finalAmount,
            note: `Bill #${session.serialNo || ''} ${session.customerName || ''}`.trim(),
          })
        : null;
    const billPreview = {
      businessName,
      upiId,
      upiName,
      upiLink,
      grossAmount: previewSummary.grossAmount,
      finalAmount: previewSummary.finalAmount,
      totalDiscount: previewSummary.totalDiscount,
    };

    await logAudit({
      user: req.user,
      action: 'TIMER_STOP',
      entityType: 'timer_session',
      entityId: session._id,
      summary: `Stopped timer: ${formatMinutesToHHMM(durationMinutes)}, ${tripsCount} trip(s)${rentEntry ? `, billed Rs.${rentEntry.totalAmount}` : ' (not billed)'}`,
      newData: { timer: session.toJSON(), rentEntry: rentEntry ? rentEntry.toJSON() : null },
    });
    await pushNotification({
      type: 'timer_stop',
      title: '■ काम पूरा हुआ',
      message: `${formatMinutesToHHMM(durationMinutes)}, ${tripsCount} फेरे${rentEntry ? ` • ₹${rentEntry.totalAmount}` : ''}`,
      entityType: 'timer_session',
      entityId: session._id,
      lat: data.endLat,
      lng: data.endLng,
    });

    res.json({
      success: true,
      data: session.toJSON(),
      rentEntry: rentEntry ? rentEntry.toJSON() : null,
      billPreview,
    });
  })
);

// POST /api/timers/:id/settle - Post-STOP Discount + Cash / PhonePe QR / Partial / Udhaar Settlement
router.post(
  '/:id/settle',
  authenticate,
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const session = await TimerSession.findById(req.params.id);
    if (!session) return res.status(404).json({ success: false, error: 'Timer session not found' });
    if (!isDriverOwner(req, session)) {
      return res.status(403).json({ success: false, error: FORBIDDEN_MSG });
    }
    if (session.status !== 'completed' && session.status !== 'billed') {
      return res.status(400).json({ success: false, error: 'पहले काम बंद (STOP) करें, फिर बिल सेटल करें।' });
    }
    if (session.paymentStatus === 'paid_cash' || session.paymentStatus === 'paid_online') {
      return res.status(409).json({ success: false, error: 'इस बिल का भुगतान पहले से दर्ज है।' });
    }

    const schema = z.object({
      partyId: z.string().nullable().optional(),
      collectedByDriverId: z.string().nullable().optional(),
      agreedRate: z.number().min(0).nullable().optional(),
      discountAmount: z.number().min(0).default(0),
      discountReason: z.string().nullable().optional(),
      paymentStatus: z.enum(['paid_cash', 'paid_online', 'partial', 'due']),
      paidAmount: z.number().min(0).default(0),
      paymentMode: z.enum(['cash', 'upi', 'bank']).nullable().optional(),
      customerName: z.string().nullable().optional(),
      customerMobile: z.string().nullable().optional(),
      customerVillage: z.string().nullable().optional(),
      referenceNo: z.string().nullable().optional(),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);

    const isTrip = session.billingMode === 'per_trip';
    const durationMinutes = session.totalWorkMinutes || session.durationMinutes || 0;
    const tripsCount = session.tripsCount || 1;

    const summary = computeBillSettlement({
      billingMode: session.billingMode,
      durationMinutes,
      tripsCount,
      baseRate: session.rate || 0,
      maxRate: session.maxRate || session.rate || 0,
      agreedRate: data.agreedRate ?? null,
      flatDiscount: data.discountAmount || 0,
      paymentStatus: data.paymentStatus,
      paidAmount: data.paidAmount || 0,
      paymentMode: data.paymentMode ?? null,
    });

    const custName = (data.customerName || session.customerName || '').trim();
    const custMobile = (data.customerMobile || session.customerMobile || '').trim();
    const custVillage = (data.customerVillage || session.customerVillage || '').trim();

    // Auto-resolve or create Party (honor explicit partyId if driver switched customer via dropdown!)
    let party =
      data.partyId && mongoose.Types.ObjectId.isValid(data.partyId)
        ? await Party.findById(data.partyId)
        : null;
    if (!party && session.partyId) {
      party = await Party.findById(session.partyId);
    }
    if (!party && custMobile.replace(/\D/g, '').length >= 10) {
      const last10 = custMobile.replace(/\D/g, '').slice(-10);
      party = await Party.findOne({ mobile: { $regex: new RegExp(`${last10}$`) } });
    }
    if (!party && custName) {
      party = await Party.findOne({ name: { $regex: new RegExp(`^${escapeRegex(custName)}$`, 'i') } });
    }
    if (!party) {
      party = await Party.create({
        name: custName || `ग्राहक #${session.serialNo || 'Bill'}`,
        mobile: custMobile || undefined,
        village: custVillage || undefined,
        openingBalance: 0,
      });
    }

    // Upsert RentEntry (zero duplicates!)
    const discountReason = summary.totalDiscount > 0
      ? (data.discountReason || `बिल छूट ₹${summary.totalDiscount}`)
      : undefined;

    const items = [
      {
        itemType: isTrip ? 'per_trip' : 'jcb_minute',
        label: isTrip ? 'Trip' : formatMinutesToHHMM(durationMinutes),
        quantity: isTrip ? tripsCount : durationMinutes,
        rate: isTrip ? summary.effectiveRate : round2(summary.effectiveRate / 60),
        amount: summary.finalAmount,
      },
    ];

    let rentEntry = session.rentEntryId ? await RentEntry.findById(session.rentEntryId) : null;
    if (rentEntry) {
      rentEntry.partyId = party._id;
      rentEntry.rate = summary.effectiveRate;
      rentEntry.originalAmount = summary.totalDiscount > 0 ? summary.rateBasedAmount : undefined;
      rentEntry.discountAmount = summary.totalDiscount;
      rentEntry.discountReason = discountReason;
      rentEntry.totalAmount = summary.finalAmount;
      rentEntry.items = items;
      if (data.notes) rentEntry.notes = data.notes;
      await rentEntry.save();
    } else if (isTrip || durationMinutes >= 1 || summary.finalAmount > 0) {
      rentEntry = await RentEntry.create({
        date: istDateFromIso(session.startTime),
        vehicleId: session.vehicleId,
        partyId: party._id,
        driverId: session.driverId,
        billingMode: session.billingMode,
        items,
        quantity: isTrip ? tripsCount : durationMinutes,
        rate: summary.effectiveRate,
        originalAmount: summary.totalDiscount > 0 ? summary.grossAmount : undefined,
        discountAmount: summary.totalDiscount,
        discountReason,
        totalAmount: summary.finalAmount,
        startReading: session.startReadingHours,
        endReading: session.endReadingHours,
        location: session.location,
        notes: data.notes || session.notes || `Bill #${session.serialNo || ''}: ${formatMinutesToHHMM(durationMinutes)}`,
        createdBy: req.user.id,
      });
      session.rentEntryId = rentEntry._id;
    }

    let payment = null;
    if (summary.effectivePaid > 0) {
      const payDate = data.notes && /^\d{4}-\d{2}-\d{2}$/.test(data.notes) ? data.notes : todayStr();
      const { receiptYear, receiptNo } = await allocateReceiptNumberForYear(payDate);
      const narrationText = (data.notes && !/^\d{4}-\d{2}-\d{2}$/.test(data.notes))
        ? data.notes
        : `बिल ${session.billCode || (session.serialNo ? '#' + session.serialNo : '')} का भुगतान`.trim();
      payment = await Payment.create({
        receiptYear,
        receiptNo,
        date: payDate,
        partyId: party._id,
        amount: summary.effectivePaid,
        paymentMode: summary.paidMode || 'cash',
        collectedByDriverId:
          summary.paidMode === 'cash'
            ? (req.user.role === 'driver' ? req.user.driverId : (data.collectedByDriverId || null))
            : null,
        referenceNo: data.referenceNo || undefined,
        narration: narrationText,
        notes: narrationText,
        linkedTimerIds: [session._id],
        createdBy: req.user.id,
      });
    }

    session.partyId = party._id;
    if (custName) session.customerName = custName;
    if (custMobile) session.customerMobile = custMobile;
    if (custVillage) session.customerVillage = custVillage;
    session.rate = summary.effectiveRate;
    if (data.agreedRate != null) session.agreedRate = data.agreedRate;
    session.isLowerRate = summary.totalDiscount > 0;
    session.discountAmount = summary.totalDiscount;
    session.finalAmount = summary.finalAmount;
    session.status = 'billed';
    session.paymentStatus = data.paymentStatus;
    session.paidAmount = summary.effectivePaid;
    session.paidMode = summary.paidMode;
    if (summary.effectivePaid > 0) {
      session.paidDate = data.notes && /^\d{4}-\d{2}-\d{2}$/.test(data.notes) ? data.notes : todayStr();
    }
    session.settledAt = new Date().toISOString();
    if (data.notes) session.notes = data.notes;
    await session.save();

    const populated = await TimerSession.findById(session._id)
      .select('-locationHistory')
      .populate('vehicleId', 'name registrationNo defaultHourlyRate defaultTripRate')
      .populate('driverId', 'name mobile')
      .populate('partyId', 'name village mobile');
    const formatted = formatTimer(populated);

    const { businessName, upiId, upiName } = await getBusinessUpiSettings();
    const upiLink =
      upiId && summary.dueAmount > 0
        ? buildUpiLink({
            upiId,
            name: upiName,
            amount: summary.dueAmount,
            note: `Due Bill #${formatted.serialNo || ''} ${party.name}`.trim(),
          })
        : null;
    const { message: whatsappMessage, whatsappUrl } = buildCustomerBillMessage({
      businessName,
      timer: formatted,
      summary,
      upiLink,
    });

    await logAudit({
      user: req.user,
      action: 'TIMER_SETTLE',
      entityType: 'timer_session',
      entityId: session._id,
      summary: `Settled bill #${formatted.serialNo || formatted.id}: final Rs.${summary.finalAmount}, paid Rs.${summary.effectivePaid} (${data.paymentStatus}), due Rs.${summary.dueAmount}${summary.totalDiscount > 0 ? `, discount Rs.${summary.totalDiscount}` : ''}`,
      newData: { timer: formatted, rentEntry: rentEntry?.toJSON() || null, payment: payment?.toJSON() || null },
    });

    const payText =
      data.paymentStatus === 'paid_cash'
        ? `नकद ₹${summary.effectivePaid}`
        : data.paymentStatus === 'paid_online'
          ? `UPI ऑनलाइन ₹${summary.effectivePaid}`
          : data.paymentStatus === 'partial'
            ? `जमा ₹${summary.effectivePaid} (${summary.paidMode}), बाकी ₹${summary.dueAmount}`
            : `उधार ₹${summary.dueAmount}`;
    await pushNotification({
      type: 'timer_stop',
      title: `🧾 बिल सेटल #${formatted.serialNo || ''} — ${party.name}`,
      message: `${payText}${summary.totalDiscount > 0 ? ` • ⚠️ छूट: ₹${summary.totalDiscount}` : ''}`,
      entityType: 'timer_session',
      entityId: session._id,
    });

    res.json({
      success: true,
      data: formatted,
      rentEntry: rentEntry ? rentEntry.toJSON() : null,
      payment: payment ? payment.toJSON() : null,
      summary,
      upiId,
      upiName,
      upiLink,
      whatsappMessage,
      whatsappUrl,
    });
  })
);

// GET /api/timers/batch-bill-pdf?ids=id1,id2&layout=2up|4up|2copy
router.get(
  '/batch-bill-pdf',
  authenticate,
  asyncHandler(async (req, res) => {
    const rawIds = String(req.query.ids || '')
      .split(',')
      .map((s) => s.trim())
      .filter((s) => mongoose.Types.ObjectId.isValid(s));
    if (rawIds.length === 0) {
      return res.status(400).json({ success: false, error: 'At least one valid timer id required' });
    }
    const layout = ['1up', '2up', '4up', '2copy'].includes(String(req.query.layout))
      ? String(req.query.layout)
      : '2up';
    const timerQuery = { _id: { $in: rawIds } };
    if (req.user.role === 'driver') {
      if (!req.user.driverId) {
        return res.status(403).json({ success: false, error: 'Forbidden' });
      }
      timerQuery.driverId = req.user.driverId;
    }
    const [docs, bizDoc] = await Promise.all([
      TimerSession.find(timerQuery)
        .select('-locationHistory')
        .populate('vehicleId', 'name registrationNo')
        .populate('driverId', 'name mobile')
        .populate('partyId', 'name village mobile'),
      Setting.findOne({ key: 'business_name' }),
    ]);
    const mapById = new Map(docs.map((d) => [String(d._id), formatTimer(d)]));
    const ordered = rawIds.map((id) => mapById.get(id)).filter(Boolean);
    streamMultiJcbBillPdf(res, {
      businessName: bizDoc?.value || 'Shree Ganesh Earthmovers',
      timers: ordered,
      layout,
    });
  })
);

// PATCH /api/timers/:id/edit-bill - Admin Pre-Print Direct Edit (Timing slots, merge accidental breaks, rate, discount, customer details)
router.patch(
  '/:id/edit-bill',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const session = await TimerSession.findById(req.params.id).populate('vehicleId');
    if (!session) return res.status(404).json({ success: false, error: 'Timer session not found' });

    const schema = z.object({
      customerName: z.string().nullable().optional(),
      customerVillage: z.string().nullable().optional(),
      customerMobile: z.string().nullable().optional(),
      workName: z.string().nullable().optional(),
      startReadingHours: z.number().min(0).nullable().optional(),
      endReadingHours: z.number().min(0).nullable().optional(),
      rate: z.number().min(0).nullable().optional(),
      discountAmount: z.number().min(0).nullable().optional(),
      notes: z.string().nullable().optional(),
      mergeAllBreaksToWork: z.boolean().optional(),
      removeBreakIndex: z.number().int().min(0).optional(),
      workSlots: z
        .array(
          z.object({
            type: z.enum(['work', 'break']),
            startTime: z.string(),
            endTime: z.string().nullable().optional(),
          })
        )
        .optional(),
    });
    const data = schema.parse(req.body);

    if (data.customerName !== undefined) session.customerName = data.customerName || undefined;
    if (data.customerVillage !== undefined) session.customerVillage = data.customerVillage || undefined;
    if (data.customerMobile !== undefined) session.customerMobile = data.customerMobile || undefined;
    if (data.workName !== undefined) session.workName = data.workName || undefined;
    if (data.startReadingHours !== undefined) {
      session.startReadingHours = data.startReadingHours != null ? Number(Number(data.startReadingHours).toFixed(1)) : undefined;
    }
    if (data.endReadingHours !== undefined) {
      session.endReadingHours = data.endReadingHours != null ? Number(Number(data.endReadingHours).toFixed(1)) : undefined;
    }
    if (data.notes !== undefined) session.notes = data.notes || undefined;

    if (data.removeBreakIndex != null && Array.isArray(session.workSlots) && data.removeBreakIndex < session.workSlots.length) {
      // Remove ONLY the selected accidental break slot and merge adjacent work slots cleanly (keep all other real breaks intact!)
      const rawSlots = session.workSlots.map((sl) => ({
        type: sl.type === 'break' ? 'break' : 'work',
        startTime: sl.startTime,
        endTime: sl.endTime || undefined,
      }));
      if (rawSlots[data.removeBreakIndex]?.type === 'break') {
        rawSlots[data.removeBreakIndex].type = 'work';
      }
      const merged = [];
      for (const sl of rawSlots) {
        const prev = merged[merged.length - 1];
        if (prev && prev.type === 'work' && sl.type === 'work') {
          prev.endTime = sl.endTime || prev.endTime;
        } else {
          merged.push({ ...sl });
        }
      }
      session.workSlots = merged.map((sl) => {
        const mins = sl.endTime
          ? Math.max(0, Math.round((new Date(sl.endTime).getTime() - new Date(sl.startTime).getTime()) / 60000))
          : 0;
        return { ...sl, durationMinutes: mins };
      });
    } else if (data.mergeAllBreaksToWork && Array.isArray(session.workSlots) && session.workSlots.length > 0) {
      const firstStart = session.workSlots[0].startTime || session.startTime;
      const lastEnd = session.workSlots[session.workSlots.length - 1].endTime || session.endTime || null;
      const mins = lastEnd
        ? Math.max(0, Math.round((new Date(lastEnd).getTime() - new Date(firstStart).getTime()) / 60000))
        : 0;
      session.workSlots = [{ type: 'work', startTime: firstStart, endTime: lastEnd || undefined, durationMinutes: mins }];
      if (session.status === 'paused') session.status = 'running';
    } else if (Array.isArray(data.workSlots) && data.workSlots.length > 0) {
      session.workSlots = data.workSlots.map((sl) => {
        const mins = sl.endTime
          ? Math.max(0, Math.round((new Date(sl.endTime).getTime() - new Date(sl.startTime).getTime()) / 60000))
          : 0;
        return { type: sl.type, startTime: sl.startTime, endTime: sl.endTime || undefined, durationMinutes: mins };
      });
      session.startTime = session.workSlots[0].startTime;
      const last = session.workSlots[session.workSlots.length - 1];
      if (last.endTime) session.endTime = last.endTime;
    }

    // Recompute work & break totals from workSlots
    let workMins = 0;
    let breakMins = 0;
    for (const sl of session.workSlots || []) {
      const d = sl.durationMinutes != null
        ? Number(sl.durationMinutes)
        : sl.endTime
          ? Math.max(0, Math.round((new Date(sl.endTime).getTime() - new Date(sl.startTime).getTime()) / 60000))
          : 0;
      if (sl.type === 'break') breakMins += d;
      else workMins += d;
    }
    session.totalWorkMinutes = workMins;
    session.totalBreakMinutes = breakMins;
    session.durationMinutes = workMins;
    session.durationHours = round2(workMins / 60);
    // Keep 10-point JCB meter reading (0.1 = 6 min) in sync when startReadingHours exists and endReadingHours was not manually overridden
    if (session.startReadingHours != null && data.endReadingHours === undefined) {
      const sT = Math.round(Number(session.startReadingHours) * 10);
      session.endReadingHours = Number(((sT + Math.round(workMins / 6)) / 10).toFixed(1));
    }

    // Dynamic maxRate from vehicle (NEVER hardcoded!)
    const v = session.vehicleId;
    if (v && typeof v === 'object') {
      session.maxRate =
        session.billingMode === 'per_trip'
          ? Number(v.defaultTripRate || 0)
          : session.billingMode === 'breaker_hour' && Number(v.defaultBreakerRate || 0) > 0
            ? Number(v.defaultBreakerRate)
            : Number(v.defaultHourlyRate || 0);
    }
    if (data.rate != null) {
      session.rate = data.rate;
      session.agreedRate = data.rate;
    }
    const isTrip = session.billingMode === 'per_trip';
    const qty = isTrip ? (session.tripsCount || 1) : workMins;
    const gross = isTrip ? round2(qty * (session.maxRate || session.rate || 0)) : round2((workMins * (session.maxRate || session.rate || 0)) / 60);
    const rateBill = isTrip ? round2(qty * (session.rate || 0)) : round2((workMins * (session.rate || 0)) / 60);
    const explicitDisc = data.discountAmount != null ? Number(data.discountAmount) : Math.max(0, round2(gross - rateBill));
    const finalAmt = Math.max(0, round2(rateBill - (data.discountAmount != null ? data.discountAmount : 0)));
    session.discountAmount = explicitDisc;
    session.isLowerRate = explicitDisc > 0;
    session.finalAmount = finalAmt;
    await session.save();

    if (session.rentEntryId) {
      await RentEntry.findByIdAndUpdate(session.rentEntryId, {
        quantity: qty,
        rate: session.rate,
        originalAmount: explicitDisc > 0 ? gross : undefined,
        discountAmount: explicitDisc,
        totalAmount: finalAmt,
        startReading: session.startReadingHours,
        endReading: session.endReadingHours,
        notes: session.notes,
      });
    }

    const populated = await TimerSession.findById(session._id)
      .select('-locationHistory')
      .populate('vehicleId', 'name registrationNo')
      .populate('driverId', 'name mobile')
      .populate('partyId', 'name village mobile');
    res.json({ success: true, data: formatTimer(populated), finalAmount: finalAmt });
  })
);

// DELETE /api/timers/:id - Soft-delete timer session (+ linked RentEntry) -> Trash Backup (bill serial auto-reuses!)
router.delete(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({ success: false, error: 'Invalid timer id' });
    }
    const existing = await TimerSession.findById(req.params.id)
      .populate('vehicleId', 'name')
      .populate('partyId', 'name');
    if (!existing) return res.status(404).json({ success: false, error: 'Timer session not found' });

    const label = `${existing.billCode || (existing.serialNo ? '#' + existing.serialNo : 'Bill')} — ${existing.customerName || existing.partyId?.name || existing.vehicleId?.name || 'Work'}`;
    const trash = await moveToTrash({
      entityType: 'timer',
      doc: existing,
      title: label,
      subtitle: `${existing.vehicleId?.name || ''} • ${existing.status}`,
      amount: existing.paidAmount || 0,
      date: istDateFromIso(existing.startTime),
      user: req.user,
    });

    if (existing.rentEntryId) {
      const linkedRent = await RentEntry.findById(existing.rentEntryId);
      if (linkedRent) {
        await moveToTrash({
          entityType: 'rent',
          doc: linkedRent,
          title: label,
          subtitle: `${linkedRent.date} • लिंक्ड बिल डिलीट`,
          amount: linkedRent.totalAmount,
          date: linkedRent.date,
          user: req.user,
        });
        await RentEntry.findByIdAndDelete(existing.rentEntryId);
      }
    }
    await TimerSession.findByIdAndDelete(req.params.id);
    if (existing.partyId?._id || existing.partyId) {
      await reconcilePartyTimers(existing.partyId._id || existing.partyId);
    }

    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'timer_session',
      entityId: existing._id,
      summary: `Moved timer ${label} to Trash Backup`,
      oldData: existing.toJSON(),
    });
    res.json({
      success: true,
      message: 'Timer moved to Trash Backup',
      trashId: String(trash._id),
      entityType: 'timer',
      originalId: String(existing._id),
    });
  })
);

export default router;
