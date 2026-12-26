import { Router } from 'express';
import { z } from 'zod';
import { TimerSession, Vehicle, RentEntry, Setting } from '../models/index.js';
import { authenticate } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { pushNotification } from './notifications.js';
import { calculatePerMinuteAmount, formatMinutesToHHMM, round2, todayStr } from '../utils/helpers.js';
import { streamJcbBillPdf } from '../utils/pdfGenerator.js';

const router = Router();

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
    partyName: t.partyId?.name || null,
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
    const schema = z.object({
      lat: z.number(),
      lng: z.number(),
    });
    const { lat, lng } = schema.parse(req.body);
    const ts = new Date().toISOString();
    const updated = await TimerSession.findByIdAndUpdate(
      req.params.id,
      {
        endLat: lat,
        endLng: lng,
        lastPingAt: ts,
        $push: { locationHistory: { lat, lng, ts } },
      },
      { new: true }
    );
    if (!updated) return res.status(404).json({ success: false, error: 'Timer session not found' });
    res.json({ success: true, lat, lng, ts, pointsCount: updated.locationHistory?.length || 0 });
  })
);

// GET /api/timers/:id/route - Full GPS route trail, distance (km), and detected stops
router.get(
  '/:id/route',
  authenticate,
  asyncHandler(async (req, res) => {
    const doc = await TimerSession.findById(req.params.id)
      .populate('vehicleId', 'name registrationNo')
      .populate('driverId', 'name mobile')
      .populate('partyId', 'name village');
    if (!doc) return res.status(404).json({ success: false, error: 'Timer session not found' });

    const points = [...(doc.locationHistory || [])].map((p) => ({
      lat: p.lat,
      lng: p.lng,
      ts: p.ts,
    }));
    if (points.length === 0 && doc.startLat != null && doc.startLng != null) {
      points.push({ lat: doc.startLat, lng: doc.startLng, ts: doc.startTime });
    }
    if (doc.endLat != null && doc.endLng != null) {
      const last = points[points.length - 1];
      if (!last || haversineMeters(last.lat, last.lng, doc.endLat, doc.endLng) > 5) {
        points.push({ lat: doc.endLat, lng: doc.endLng, ts: doc.lastPingAt || doc.endTime || doc.startTime });
      }
    }

    let distanceMeters = 0;
    for (let i = 1; i < points.length; i++) {
      distanceMeters += haversineMeters(points[i - 1].lat, points[i - 1].lng, points[i].lat, points[i].lng);
    }
    const stops = detectStops(points);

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

// GET /api/timers/map-locations - Latest GPS position for every vehicle (Admin Fleet Map)
router.get(
  '/map-locations',
  authenticate,
  asyncHandler(async (req, res) => {
    const docs = await TimerSession.find({
      $or: [
        { startLat: { $ne: null }, startLng: { $ne: null } },
        { endLat: { $ne: null }, endLng: { $ne: null } },
      ],
    })
      .populate('vehicleId', 'name registrationNo type')
      .populate('driverId', 'name mobile')
      .populate('partyId', 'name village')
      .sort({ createdAt: -1 })
      .limit(100);

    const latestByVehicle = new Map();
    for (const doc of docs) {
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
          partyName: t.partyName,
          status: t.status,
          startTime: t.startTime,
          lastPingAt: t.lastPingAt || t.endTime || t.startTime,
          pointsCount: Array.isArray(doc.locationHistory) ? doc.locationHistory.length : 0,
          lat,
          lng,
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
    if (req.query.driverId) filter.driverId = req.query.driverId;

    const docs = await TimerSession.find(filter)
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
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const vehicle = await Vehicle.findById(data.vehicleId);
    if (!vehicle) return res.status(404).json({ success: false, error: 'Vehicle not found' });

    const driverId = data.driverId || req.user.driverId;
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
    const maxRate = data.billingMode === 'per_trip' ? vehicle.defaultTripRate : vehicle.defaultHourlyRate;
    const rate = data.agreedRate ?? data.rate ?? maxRate;
    const isLowerRate = maxRate > 0 && rate < maxRate;

    // Auto-increment serial number starting at 1001
    const lastSerial = await TimerSession.findOne({ serialNo: { $ne: null } }).sort({ serialNo: -1 }).select('serialNo');
    const nextSerial = (lastSerial?.serialNo || 1000) + 1;

    const created = await TimerSession.create({
      clientId: data.clientId || undefined,
      serialNo: nextSerial,
      vehicleId: vehicle._id,
      driverId,
      partyId: data.partyId || null,
      workName: data.workName || undefined,
      startTime,
      workSlots: [{ type: 'work', startTime }],
      startReadingHours: data.startReadingHours ?? vehicle.currentHours,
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
      notes: data.notes || undefined,
    });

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

// POST /api/timers/:id/pause - Start Lunch/Tea/Breakdown Break (NOT billed!)
router.post(
  '/:id/pause',
  authenticate,
  asyncHandler(async (req, res) => {
    const session = await TimerSession.findById(req.params.id);
    if (!session) return res.status(404).json({ success: false, error: 'Timer session not found' });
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
    const session = await TimerSession.findById(req.params.id);
    if (!session) return res.status(404).json({ success: false, error: 'Timer session not found' });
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
    const doc = await TimerSession.findById(req.params.id)
      .populate('vehicleId', 'name registrationNo')
      .populate('driverId', 'name mobile')
      .populate('partyId', 'name village mobile');
    if (!doc) return res.status(404).json({ success: false, error: 'Timer session not found' });
    const setting = await Setting.findOne({ key: 'business_name' });
    const businessName = setting?.value || 'Vehicle OS';
    return streamJcbBillPdf(res, { businessName, timer: formatTimer(doc) });
  })
);

// POST /api/timers/:id/stop
router.post(
  '/:id/stop',
  authenticate,
  asyncHandler(async (req, res) => {
    const session = await TimerSession.findById(req.params.id);
    if (!session) return res.status(404).json({ success: false, error: 'Timer session not found' });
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
    const partyId = data.partyId ?? session.partyId;
    const rate = data.agreedRate ?? data.rate ?? session.rate ?? 0;
    const nextHours = data.endReadingHours ?? round2((session.startReadingHours || 0) + durationHours);
    session.workSlots = slots;
    session.totalWorkMinutes = durationMinutes;
    session.totalBreakMinutes = breakSlotMinutes;
    if (data.agreedRate != null) session.agreedRate = data.agreedRate;

    const maxUpdate = { currentHours: nextHours };
    if (data.endReadingKm != null) maxUpdate.currentKm = data.endReadingKm;
    await Vehicle.findByIdAndUpdate(session.vehicleId, { $max: maxUpdate });

    let rentEntry = null;
    let newStatus = 'completed';

    // Exact per-minute calculation; accidental click (< 1 min) on hourly mode charges Rs. 0 and is NOT billed
    const isTripMode = session.billingMode === 'per_trip';
    const maxRate = Number(session.maxRate || 0);
    const hasDiscount = maxRate > 0 && rate < maxRate;
    const discountAmount = hasDiscount
      ? (isTripMode
          ? round2(tripsCount * (maxRate - rate))
          : calculatePerMinuteAmount(durationMinutes, maxRate - rate))
      : 0;
    const originalAmount = hasDiscount
      ? (isTripMode
          ? round2(tripsCount * maxRate)
          : calculatePerMinuteAmount(durationMinutes, maxRate))
      : undefined;

    if (data.autoCreateRent && partyId && (isTripMode || durationMinutes >= 1)) {
      const quantity = isTripMode ? tripsCount : durationMinutes;
      const totalAmount = isTripMode
        ? round2(tripsCount * rate)
        : calculatePerMinuteAmount(durationMinutes, rate);
      rentEntry = await RentEntry.create({
        date: todayStr(),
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
    if (data.notes) session.notes = data.notes;
    await session.save();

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
    });
  })
);

export default router;
