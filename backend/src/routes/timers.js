import { Router } from 'express';
import { z } from 'zod';
import { TimerSession, Vehicle, RentEntry } from '../models/index.js';
import { authenticate } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { pushNotification } from './notifications.js';
import { calculatePerMinuteAmount, formatMinutesToHHMM, round2, todayStr } from '../utils/helpers.js';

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
    partyId: t.partyId?.id || t.partyId || null,
  };
}

// PATCH /api/timers/:id/location - Live GPS ping while driver work is running
router.patch(
  '/:id/location',
  authenticate,
  asyncHandler(async (req, res) => {
    const schema = z.object({
      lat: z.number(),
      lng: z.number(),
    });
    const { lat, lng } = schema.parse(req.body);
    const updated = await TimerSession.findByIdAndUpdate(
      req.params.id,
      { endLat: lat, endLng: lng },
      { new: true }
    );
    if (!updated) return res.status(404).json({ success: false, error: 'Timer session not found' });
    res.json({ success: true, lat, lng });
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
          lat,
          lng,
        });
      }
    }
    res.json({ success: true, count: latestByVehicle.size, data: Array.from(latestByVehicle.values()) });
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
      location: z.string().nullable().optional(),
      customerName: z.string().nullable().optional(),
      customerMobile: z.string().nullable().optional(),
      customerPhotoUrl: z.string().nullable().optional(),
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

    const active = await TimerSession.findOne({ vehicleId: vehicle._id, status: 'running' });
    if (active) {
      return res.status(409).json({
        success: false,
        error: 'A timer is already running for this vehicle. Stop it first.',
        activeTimerId: String(active._id),
      });
    }

    const startTime = data.startTime || new Date().toISOString();
    const maxRate = data.billingMode === 'per_trip' ? vehicle.defaultTripRate : vehicle.defaultHourlyRate;
    const rate = data.agreedRate ?? data.rate ?? maxRate;
    const isLowerRate = maxRate > 0 && rate < maxRate;

    const created = await TimerSession.create({
      clientId: data.clientId || undefined,
      vehicleId: vehicle._id,
      driverId,
      partyId: data.partyId || null,
      startTime,
      startReadingHours: data.startReadingHours ?? vehicle.currentHours,
      billingMode: data.billingMode,
      rate,
      agreedRate: data.agreedRate ?? undefined,
      maxRate,
      isLowerRate,
      status: 'running',
      location: data.location || undefined,
      customerName: data.customerName || undefined,
      customerMobile: data.customerMobile || undefined,
      customerPhotoUrl: data.customerPhotoUrl || undefined,
      startLat: data.startLat ?? undefined,
      startLng: data.startLng ?? undefined,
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

// POST /api/timers/:id/stop
router.post(
  '/:id/stop',
  authenticate,
  asyncHandler(async (req, res) => {
    const session = await TimerSession.findById(req.params.id);
    if (!session) return res.status(404).json({ success: false, error: 'Timer session not found' });
    if (session.status !== 'running') {
      return res.status(400).json({ success: false, error: `Timer is already ${session.status}` });
    }

    const schema = z.object({
      endTime: z.string().optional(),
      endReadingHours: z.number().min(0).nullable().optional(),
      endReadingKm: z.number().min(0).nullable().optional(),
      tripsCount: z.number().int().positive().optional(),
      partyId: z.string().nullable().optional(),
      rate: z.number().min(0).optional(),
      autoCreateRent: z.boolean().default(true),
      endLat: z.number().nullable().optional(),
      endLng: z.number().nullable().optional(),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const endTime = data.endTime || new Date().toISOString();

    const startMs = new Date(session.startTime).getTime();
    const endMs = new Date(endTime).getTime();
    const rawMinutes = Math.max(0, (endMs - startMs) / (1000 * 60));
    let durationMinutes = Math.floor(rawMinutes);

    // If hour-meter readings were explicitly entered and increased, use reading difference in minutes
    if (data.endReadingHours != null && session.startReadingHours != null && data.endReadingHours > session.startReadingHours) {
      durationMinutes = Math.round((data.endReadingHours - session.startReadingHours) * 60);
    }

    const durationHours = round2(durationMinutes / 60);
    const tripsCount = data.tripsCount ?? session.tripsCount ?? 1;
    const partyId = data.partyId ?? session.partyId;
    const rate = data.rate ?? session.rate ?? 0;
    const nextHours = data.endReadingHours ?? round2((session.startReadingHours || 0) + durationHours);

    const maxUpdate = { currentHours: nextHours };
    if (data.endReadingKm != null) maxUpdate.currentKm = data.endReadingKm;
    await Vehicle.findByIdAndUpdate(session.vehicleId, { $max: maxUpdate });

    let rentEntry = null;
    let newStatus = 'completed';

    // Exact per-minute calculation; accidental click (< 1 min) on hourly mode charges Rs. 0 and is NOT billed
    const isTripMode = session.billingMode === 'per_trip';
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
    session.status = newStatus;
    if (data.endLat != null) session.endLat = data.endLat;
    if (data.endLng != null) session.endLng = data.endLng;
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
