import { Router } from 'express';
import { z } from 'zod';
import { Vehicle, VehicleReading, ServiceLog, Expense, VehicleBooking, TimerSession, Attachment, RentEntry, Driver } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { moveToTrash } from '../utils/trash.js';
import { pushNotification } from './notifications.js';
import { daysUntil, round2, todayStr, currentMonthStr } from '../utils/helpers.js';

const router = Router();

const vehicleSchema = z.object({
  name: z.string().min(1),
  registrationNo: z.string().min(2),
  type: z.enum(['jcb', 'tractor', 'dumper', 'trolley', 'other']).default('jcb'),
  trackingMode: z.enum(['hours', 'km', 'both']).default('hours'),
  currentHours: z.number().min(0).default(0),
  currentKm: z.number().min(0).default(0),
  engineOilIntervalHours: z.number().positive().default(500),
  transmissionIntervalHours: z.number().positive().default(1000),
  lastEngineOilServiceHours: z.number().min(0).default(0),
  lastTransmissionServiceHours: z.number().min(0).default(0),
  expectedFuelPerHour: z.number().positive().nullable().optional(),
  expectedKmPerLitre: z.number().positive().nullable().optional(),
  defaultHourlyRate: z.number().min(0).default(0),
  defaultBreakerRate: z.number().min(0).default(0),
  defaultTripRate: z.number().min(0).default(0),
  insuranceExpiry: z.string().nullable().optional(),
  fitnessExpiry: z.string().nullable().optional(),
  permitExpiry: z.string().nullable().optional(),
  pucExpiry: z.string().nullable().optional(),
  status: z.enum(['active', 'maintenance', 'inactive']).default('active'),
  notes: z.string().nullable().optional(),
});

function enrichVehicle(doc) {
  const v = typeof doc.toJSON === 'function' ? doc.toJSON() : { ...doc };
  const engineHoursSince = round2((v.currentHours || 0) - (v.lastEngineOilServiceHours || 0));
  const engineNextDueAt = round2((v.lastEngineOilServiceHours || 0) + (v.engineOilIntervalHours || 500));
  const engineHoursRemaining = round2(engineNextDueAt - (v.currentHours || 0));

  const transHoursSince = round2((v.currentHours || 0) - (v.lastTransmissionServiceHours || 0));
  const transNextDueAt = round2((v.lastTransmissionServiceHours || 0) + (v.transmissionIntervalHours || 1000));
  const transHoursRemaining = round2(transNextDueAt - (v.currentHours || 0));

  const docAlerts = [];
  const docFields = [
    ['insurance', v.insuranceExpiry],
    ['fitness', v.fitnessExpiry],
    ['permit', v.permitExpiry],
    ['puc', v.pucExpiry],
  ];
  for (const [docType, dateVal] of docFields) {
    if (!dateVal) continue;
    const days = daysUntil(dateVal);
    if (days !== null && days <= 15) {
      docAlerts.push({ docType, expiryDate: dateVal, daysRemaining: days, expired: days < 0 });
    }
  }

  return {
    ...v,
    serviceStatus: {
      engineOil: {
        hoursSinceLast: engineHoursSince,
        nextDueAtHours: engineNextDueAt,
        hoursRemaining: engineHoursRemaining,
        isDue: engineHoursRemaining <= 0,
        isUpcoming: engineHoursRemaining > 0 && engineHoursRemaining <= 25,
      },
      transmission: {
        hoursSinceLast: transHoursSince,
        nextDueAtHours: transNextDueAt,
        hoursRemaining: transHoursRemaining,
        isDue: transHoursRemaining <= 0,
        isUpcoming: transHoursRemaining > 0 && transHoursRemaining <= 25,
      },
    },
    docAlerts,
  };
}

// GET /api/vehicles
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.query.type) filter.type = req.query.type;
    if (req.query.status) filter.status = req.query.status;
    // Strict Driver Vehicle Allotment: if Admin allotted specific vehicles to this driver, ONLY return those!
    if (req.user.role === 'driver' && req.user.driverId) {
      const drv = await Driver.findById(req.user.driverId).select('allowedVehicleIds').lean();
      if (drv && Array.isArray(drv.allowedVehicleIds) && drv.allowedVehicleIds.length > 0) {
        filter._id = { $in: drv.allowedVehicleIds };
      }
    }
    const rows = await Vehicle.find(filter).sort({ createdAt: -1 });
    res.json({ success: true, count: rows.length, data: rows.map(enrichVehicle) });
  })
);

// GET /api/vehicles/:id
router.get(
  '/:id',
  authenticate,
  asyncHandler(async (req, res) => {
    const vehicle = await Vehicle.findById(req.params.id);
    if (!vehicle) return res.status(404).json({ success: false, error: 'Vehicle not found' });
    if (req.user.role === 'driver' && req.user.driverId) {
      const drv = await Driver.findById(req.user.driverId).select('allowedVehicleIds').lean();
      if (drv && Array.isArray(drv.allowedVehicleIds) && drv.allowedVehicleIds.length > 0) {
        const ok = drv.allowedVehicleIds.some((vid) => String(vid) === String(vehicle._id));
        if (!ok) {
          return res.status(403).json({ success: false, error: 'यह गाड़ी आपको अलॉट नहीं है — मालिक से संपर्क करें।' });
        }
      }
    }
    const readings = await VehicleReading.find({ vehicleId: vehicle._id }).sort({ date: -1, createdAt: -1 }).limit(30);
    const serviceLogs = await ServiceLog.find({ vehicleId: vehicle._id }).sort({ date: -1, createdAt: -1 }).limit(20);
    res.json({
      success: true,
      data: {
        ...enrichVehicle(vehicle),
        recentReadings: readings.map((r) => r.toJSON()),
        recentServiceLogs: serviceLogs.map((l) => l.toJSON()),
      },
    });
  })
);

// POST /api/vehicles
router.post(
  '/',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const data = vehicleSchema.parse(req.body);
    // Default last service readings to currentHours so newly added used machines don't trigger fake overdue alerts
    const lastOil =
      req.body.lastEngineOilServiceHours !== undefined ? data.lastEngineOilServiceHours : data.currentHours;
    const lastTrans =
      req.body.lastTransmissionServiceHours !== undefined ? data.lastTransmissionServiceHours : data.currentHours;
    const created = await Vehicle.create({
      ...data,
      lastEngineOilServiceHours: lastOil,
      lastTransmissionServiceHours: lastTrans,
      registrationNo: data.registrationNo.toUpperCase().trim(),
    });
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'vehicle',
      entityId: created._id,
      summary: `Added vehicle ${created.name} (${created.registrationNo})`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, data: enrichVehicle(created) });
  })
);

// PUT /api/vehicles/:id
router.put(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await Vehicle.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Vehicle not found' });
    const data = vehicleSchema.partial().parse(req.body);
    if (data.registrationNo) data.registrationNo = data.registrationNo.toUpperCase().trim();
    const updated = await Vehicle.findByIdAndUpdate(req.params.id, data, { new: true });
    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'vehicle',
      entityId: updated._id,
      summary: `Updated vehicle ${updated.name}`,
      oldData: existing.toJSON(),
      newData: updated.toJSON(),
    });
    res.json({ success: true, data: enrichVehicle(updated) });
  })
);

// DELETE /api/vehicles/:id (Soft delete -> Trash Backup)
router.delete(
  '/:id',
  authenticate,
  authorize('owner'),
  asyncHandler(async (req, res) => {
    const existing = await Vehicle.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Vehicle not found' });
    const trash = await moveToTrash({
      entityType: 'vehicle',
      doc: existing,
      title: `${existing.name} (${existing.registrationNo})`,
      subtitle: existing.type?.toUpperCase(),
      user: req.user,
    });
    await Vehicle.findByIdAndDelete(req.params.id);
    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'vehicle',
      entityId: existing._id,
      summary: `Moved vehicle ${existing.name} to backup`,
      oldData: existing.toJSON(),
    });
    res.json({ success: true, message: 'Vehicle moved to Trash Backup', trashId: String(trash._id), entityType: 'vehicle', originalId: String(existing._id) });
  })
);

// POST /api/vehicles/:id/readings
router.post(
  '/:id/readings',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const vehicle = await Vehicle.findById(req.params.id);
    if (!vehicle) return res.status(404).json({ success: false, error: 'Vehicle not found' });
    if (req.user.role === 'driver' && req.user.driverId) {
      const drv = await Driver.findById(req.user.driverId).select('allowedVehicleIds').lean();
      if (drv && Array.isArray(drv.allowedVehicleIds) && drv.allowedVehicleIds.length > 0) {
        const ok = drv.allowedVehicleIds.some((vid) => String(vid) === String(vehicle._id));
        if (!ok) {
          return res.status(403).json({ success: false, error: 'यह गाड़ी आपको अलॉट नहीं है — मालिक से संपर्क करें।' });
        }
      }
    }
    const schema = z.object({
      clientId: z.string().optional(),
      date: z.string().default(todayStr()),
      month: z.string().optional(),
      readingType: z.enum(['opening', 'closing', 'daily', 'service']).default('daily'),
      hoursReading: z.number().min(0).nullable().optional(),
      kmReading: z.number().min(0).nullable().optional(),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const created = await VehicleReading.create({
      ...data,
      vehicleId: vehicle._id,
      month: data.month || data.date.slice(0, 7),
    });
    if (data.hoursReading != null && data.hoursReading > vehicle.currentHours) {
      vehicle.currentHours = data.hoursReading;
    }
    if (data.kmReading != null && data.kmReading > vehicle.currentKm) {
      vehicle.currentKm = data.kmReading;
    }
    await vehicle.save();
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'vehicle_reading',
      entityId: created._id,
      summary: `Logged ${data.readingType} reading for ${vehicle.name}`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, data: created.toJSON() });
  })
);

// POST /api/vehicles/:id/driver-meter - Driver/Admin Daily Morning/Evening Meter Photo + OCR Reading + Auto Service Notification!
router.post(
  '/:id/driver-meter',
  authenticate,
  asyncHandler(async (req, res) => {
    const vehicle = await Vehicle.findById(req.params.id);
    if (!vehicle) return res.status(404).json({ success: false, error: 'Vehicle not found' });
    if (req.user.role === 'driver' && req.user.driverId) {
      const drv = await Driver.findById(req.user.driverId).select('allowedVehicleIds').lean();
      if (drv && Array.isArray(drv.allowedVehicleIds) && drv.allowedVehicleIds.length > 0) {
        const ok = drv.allowedVehicleIds.some((vid) => String(vid) === String(vehicle._id));
        if (!ok) {
          return res.status(403).json({ success: false, error: 'यह गाड़ी आपको अलॉट नहीं है — मालिक से संपर्क करें।' });
        }
      }
    }

    const schema = z.object({
      date: z.string().default(() => todayStr()),
      readingType: z.enum(['opening', 'closing', 'daily']).default('daily'),
      hoursReading: z.number().min(0),
      photoUrl: z.string().nullable().optional(),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const exactHours = Number(Number(data.hoursReading).toFixed(1));

    const driverId = req.user.role === 'driver' ? (req.user.driverId || null) : null;
    const created = await VehicleReading.create({
      vehicleId: vehicle._id,
      driverId,
      date: data.date,
      month: data.date.slice(0, 7),
      readingType: data.readingType,
      hoursReading: exactHours,
      photoUrl: data.photoUrl || undefined,
      notes: data.notes || (data.readingType === 'opening' ? 'सुबह काम शुरू मीटर फोटो' : data.readingType === 'closing' ? 'शाम काम बंद मीटर फोटो' : 'दैनिक मीटर फोटो'),
    });

    if (exactHours > Number(vehicle.currentHours || 0)) {
      vehicle.currentHours = exactHours;
      await vehicle.save();
    }

    // Auto-check Engine Oil & Transmission service thresholds and push instant Owner notification!
    const enriched = enrichVehicle(vehicle);
    const eo = enriched.serviceStatus.engineOil;
    const tr = enriched.serviceStatus.transmission;
    if (eo.isDue || eo.isUpcoming) {
      await pushNotification({
        type: 'service_alert',
        title: `🔧 इंजन ऑयल सर्विस — ${vehicle.name}`,
        message: eo.isDue
          ? `मीटर ${exactHours} hrs पहुँच गया! इंजन ऑयल सर्विस ${Math.abs(eo.hoursRemaining)} घंटे ओवरड्यू है (नियत: ${eo.nextDueAtHours} hrs)।`
          : `मीटर ${exactHours} hrs — इंजन ऑयल सर्विस सिर्फ ${eo.hoursRemaining} घंटे बाद (${eo.nextDueAtHours} hrs पर) करवानी है।`,
        entityType: 'vehicle',
        entityId: vehicle._id,
      });
    }
    if (tr.isDue || tr.isUpcoming) {
      await pushNotification({
        type: 'service_alert',
        title: `⚙️ ट्रांसमिशन सर्विस — ${vehicle.name}`,
        message: tr.isDue
          ? `मीटर ${exactHours} hrs पहुँच गया! ट्रांसमिशन सर्विस ${Math.abs(tr.hoursRemaining)} घंटे ओवरड्यू है (नियत: ${tr.nextDueAtHours} hrs)।`
          : `मीटर ${exactHours} hrs — ट्रांसमिशन सर्विस सिर्फ ${tr.hoursRemaining} घंटे बाद (${tr.nextDueAtHours} hrs पर) करवानी है।`,
        entityType: 'vehicle',
        entityId: vehicle._id,
      });
    }

    await logAudit({
      user: req.user,
      action: 'DRIVER_METER_PHOTO',
      entityType: 'vehicle_reading',
      entityId: created._id,
      summary: `Logged ${data.readingType} meter ${exactHours} hrs for ${vehicle.name}`,
      newData: created.toJSON(),
    });

    res.status(201).json({ success: true, data: created.toJSON(), vehicle: enriched });
  })
);

// GET /api/vehicles/:id/meter-log - Complete Machine Intelligence: Real Meter vs Billed Work vs Extra/Road Hours + Revenue + Service + Diesel Prediction + Day-wise Table!
router.get(
  '/:id/meter-log',
  authenticate,
  asyncHandler(async (req, res) => {
    const vehicle = await Vehicle.findById(req.params.id);
    if (!vehicle) return res.status(404).json({ success: false, error: 'Vehicle not found' });
    if (req.user.role === 'driver' && req.user.driverId) {
      const drv = await Driver.findById(req.user.driverId).select('allowedVehicleIds').lean();
      if (drv && Array.isArray(drv.allowedVehicleIds) && drv.allowedVehicleIds.length > 0) {
        const ok = drv.allowedVehicleIds.some((vid) => String(vid) === String(vehicle._id));
        if (!ok) {
          return res.status(403).json({ success: false, error: 'यह गाड़ी आपको अलॉट नहीं है — मालिक से संपर्क करें।' });
        }
      }
    }

    const [readings, timers, fuelExpenses, rents] = await Promise.all([
      VehicleReading.find({ vehicleId: vehicle._id })
        .populate('driverId', 'name')
        .sort({ date: -1, createdAt: -1 }),
      TimerSession.find({ vehicleId: vehicle._id, status: { $ne: 'cancelled' } })
        .select('startTime endTime startReadingHours endReadingHours meterPhotoUrl totalWorkMinutes durationMinutes driverId partyId finalAmount')
        .populate('driverId', 'name')
        .sort({ startTime: -1 }),
      Expense.find({
        vehicleId: vehicle._id,
        $or: [{ meterReadingHours: { $ne: null } }, { fuelLitres: { $gt: 0 } }, { categoryKey: 'fuel' }],
      })
        .populate('driverId', 'name')
        .sort({ date: -1, createdAt: -1 }),
      RentEntry.find({ vehicleId: vehicle._id }).select('date totalAmount quantity billingMode'),
    ]);

    const expIds = fuelExpenses.map((e) => e._id);
    const expAtts = expIds.length
      ? await Attachment.find({ entityType: 'expense', entityId: { $in: expIds } }).select('entityId url')
      : [];
    const expPhotoMap = new Map();
    for (const a of expAtts) {
      if (a.url && !expPhotoMap.has(String(a.entityId))) expPhotoMap.set(String(a.entityId), a.url);
    }

    const istDateOf = (iso) => {
      if (!iso) return todayStr();
      const ms = new Date(iso).getTime();
      if (Number.isNaN(ms)) return String(iso).slice(0, 10);
      return new Date(ms + 5.5 * 3600 * 1000).toISOString().slice(0, 10);
    };

    const entries = [];
    const dayMap = new Map();
    const ensureDay = (d) => {
      if (!dayMap.has(d)) {
        dayMap.set(d, {
          date: d,
          readings: [],
          billedMinutes: 0,
          revenue: 0,
          fuelLitres: 0,
        });
      }
      return dayMap.get(d);
    };

    for (const r of readings) {
      if (r.hoursReading != null) {
        const hrs = Number(Number(r.hoursReading).toFixed(1));
        const dRow = ensureDay(r.date);
        dRow.readings.push(hrs);
        const srcLabel =
          r.readingType === 'opening'
            ? 'सुबह मीटर फोटो'
            : r.readingType === 'closing'
              ? 'शाम मीटर फोटो'
              : r.readingType === 'service'
                ? 'सर्विस रीडिंग'
                : 'मीटर रीडिंग';
        entries.push({
          id: `rd_${r._id}`,
          date: r.date,
          timestamp: r.createdAt,
          source: srcLabel,
          readingHours: hrs,
          photoUrl: r.photoUrl || null,
          driverName: r.driverId?.name || 'Admin',
          notes: r.notes || null,
        });
      }
    }

    for (const t of timers) {
      const dt = istDateOf(t.startTime);
      const dRow = ensureDay(dt);
      const mins = Number(t.totalWorkMinutes || t.durationMinutes || 0);
      dRow.billedMinutes += mins;
      if (t.startReadingHours != null && Number(t.startReadingHours) > 0) {
        dRow.readings.push(Number(Number(t.startReadingHours).toFixed(1)));
      }
      if (t.meterPhotoUrl || (t.startReadingHours != null && t.startReadingHours > 0)) {
        entries.push({
          id: `tm_${t._id}`,
          date: dt,
          timestamp: t.startTime,
          source: 'काम शुरू (मीटर फोटो)',
          readingHours: t.startReadingHours != null ? Number(Number(t.startReadingHours).toFixed(1)) : null,
          photoUrl: t.meterPhotoUrl || null,
          driverName: t.driverId?.name || 'Driver',
          notes: null,
        });
      }
    }

    for (const r of rents) {
      const dRow = ensureDay(r.date);
      dRow.revenue = round2(dRow.revenue + Number(r.totalAmount || 0));
    }

    for (const e of fuelExpenses) {
      const dRow = ensureDay(e.date);
      if (e.fuelLitres) dRow.fuelLitres = round2(dRow.fuelLitres + Number(e.fuelLitres));
      if (e.meterReadingHours != null && Number(e.meterReadingHours) > 0) {
        dRow.readings.push(Number(Number(e.meterReadingHours).toFixed(1)));
      }
      if (e.meterReadingHours != null || expPhotoMap.has(String(e._id))) {
        entries.push({
          id: `ex_${e._id}`,
          date: e.date,
          timestamp: e.createdAt,
          source: 'डीज़ल / फ्यूल',
          readingHours: e.meterReadingHours != null ? Number(Number(e.meterReadingHours).toFixed(1)) : null,
          photoUrl: expPhotoMap.get(String(e._id)) || null,
          driverName: e.driverId?.name || 'Driver',
          notes: e.fuelLitres ? `${e.fuelLitres} Ltr` : null,
        });
      }
    }

    entries.sort((a, b) => new Date(b.timestamp || b.date || 0) - new Date(a.timestamp || a.date || 0));

    // Build Day-by-Day Audit Table (1 morning meter photo/day: Day N's real run = Day N+1's meter - Day N's meter!)
    // CRITICAL: Ignore meter baseline jumps (> 24 hrs in a single day, e.g. 19.7 -> 5695.7 when admin sets real machine meter!)
    const sortedDates = Array.from(dayMap.keys()).sort();
    const dayOpenings = sortedDates.map((d) => {
      const rds = dayMap.get(d).readings.filter((v) => v > 0);
      return {
        date: d,
        minReading: rds.length > 0 ? Math.min(...rds) : null,
        maxReading: rds.length > 0 ? Math.max(...rds) : null,
        count: rds.length,
      };
    });

    const dailyAudit = [];
    let validMeterRunSum = 0;
    let meterDaysWorkSum = 0;
    let meterDaysExtraSum = 0;
    for (let i = 0; i < sortedDates.length; i++) {
      const d = sortedDates[i];
      const row = dayMap.get(d);
      const cur = dayOpenings[i];
      // Find next day's first meter reading (which automatically closes Day i's total 24-hr meter run!)
      let nextDayOpening = null;
      let dayGap = 1;
      for (let j = i + 1; j < dayOpenings.length; j++) {
        if (dayOpenings[j].minReading != null) {
          nextDayOpening = dayOpenings[j].minReading;
          const d1 = new Date(`${d}T00:00:00Z`).getTime();
          const d2 = new Date(`${dayOpenings[j].date}T00:00:00Z`).getTime();
          dayGap = Math.max(1, Math.round((d2 - d1) / 86400000));
          break;
        }
      }
      const openM = cur.minReading;
      const closeM =
        nextDayOpening != null && openM != null && nextDayOpening >= openM
          ? nextDayOpening
          : (cur.count > 1 ? cur.maxReading : null);
      const rawDelta =
        openM != null && closeM != null && closeM >= openM ? Number((closeM - openM).toFixed(1)) : 0;
      // Realistic max JCB run per day = 24h; anything larger is an admin meter baseline jump (not real run!)
      const isBaselineJump = rawDelta > dayGap * 24;
      const dayRealHrs = isBaselineJump ? 0 : rawDelta;
      validMeterRunSum = Number((validMeterRunSum + dayRealHrs).toFixed(1));

      const dayWorkHrs = Number((row.billedMinutes / 60).toFixed(1));
      const dayExtraHrs = dayRealHrs > 0 ? Number(Math.max(0, dayRealHrs - dayWorkHrs).toFixed(1)) : 0;
      if (dayRealHrs > 0) {
        meterDaysWorkSum = Number((meterDaysWorkSum + dayWorkHrs).toFixed(1));
        meterDaysExtraSum = Number((meterDaysExtraSum + dayExtraHrs).toFixed(1));
      }
      dailyAudit.push({
        date: d,
        openingMeter: openM,
        closingMeter: isBaselineJump ? null : closeM,
        isBaselineJump,
        realRunHours: dayRealHrs,
        billedWorkHours: dayWorkHrs,
        extraHours: dayExtraHrs,
        revenue: Math.round(row.revenue),
        fuelLitres: row.fuelLitres,
      });
    }

    // Overall Real Meter Run vs Billed Work vs Extra/Road Hours + Revenue (using realistic jump-filtered sum!)
    const validReadings = entries
      .filter((x) => x.readingHours != null && x.readingHours > 0)
      .map((x) => x.readingHours);
    const latestRealMeter = validReadings.length > 0 ? Math.max(...validReadings) : Number(vehicle.currentHours || 0);
    const earliestRealMeter = validReadings.length > 1 ? Math.min(...validReadings) : latestRealMeter;
    const realMeterRunHours = validMeterRunSum;
    const totalBilledMinutes = timers.reduce((s, t) => s + Number(t.totalWorkMinutes || t.durationMinutes || 0), 0);
    const billedWorkHours = Number((totalBilledMinutes / 60).toFixed(1));
    const meterDaysBilledWorkHours = meterDaysWorkSum;
    const extraRoadHours = meterDaysExtraSum;
    const efficiencyPct = realMeterRunHours > 0
      ? Math.min(100, Math.round((meterDaysBilledWorkHours / realMeterRunHours) * 100))
      : 100;

    const totalRevenue = Math.round(rents.reduce((s, r) => s + Number(r.totalAmount || 0), 0));
    const revenuePerWorkHour = billedWorkHours > 0 ? Math.round(totalRevenue / billedWorkHours) : 0;
    const revenuePerMeterHour = realMeterRunHours > 0 ? Math.round(totalRevenue / realMeterRunHours) : revenuePerWorkHour;

    // Diesel / Fuel Burn Rate & Next Refill Prediction ("कितने घंटे बाद डीज़ल की ज़रूरत है")
    const onlyFuel = fuelExpenses.filter((e) => Number(e.fuelLitres || 0) > 0);
    const totalFuelLitres = round2(onlyFuel.reduce((s, e) => s + Number(e.fuelLitres || 0), 0));
    const totalFuelCost = Math.round(onlyFuel.reduce((s, e) => s + Number(e.amount || 0), 0));
    const denominatorHours = realMeterRunHours > 0 ? realMeterRunHours : billedWorkHours;
    const rawBurnRate = denominatorHours > 0 && totalFuelLitres > 0 ? round2(totalFuelLitres / denominatorHours) : null;
    // Sanity-clamp computed burn rate to realistic JCB/Tractor range (2.0 - 12.0 L/hr) so skewed old data never shows 0.03 L/hr!
    const computedBurnRate = rawBurnRate != null && rawBurnRate >= 2.0 && rawBurnRate <= 12.0 ? rawBurnRate : null;
    const burnRatePerHour = Number(vehicle.expectedFuelPerHour || computedBurnRate || 4.5);

    const latestFill = onlyFuel[0] || null; // sorted date desc
    let hoursRunSinceLastFuel = 0;
    let estimatedFuelLeft = null;
    let hoursUntilNextFuel = null;
    if (latestFill) {
      const fillLitres = Number(latestFill.fuelLitres || 0);
      if (
        latestFill.meterReadingHours != null &&
        Number(latestFill.meterReadingHours) > 0 &&
        latestRealMeter >= Number(latestFill.meterReadingHours) &&
        latestRealMeter - Number(latestFill.meterReadingHours) <= 200
      ) {
        hoursRunSinceLastFuel = Number((latestRealMeter - Number(latestFill.meterReadingHours)).toFixed(1));
      } else {
        // Fallback: sum billed hours on/after last fuel fill date
        const minsSinceFill = timers
          .filter((t) => istDateOf(t.startTime) >= latestFill.date)
          .reduce((s, t) => s + Number(t.totalWorkMinutes || t.durationMinutes || 0), 0);
        hoursRunSinceLastFuel = Number((minsSinceFill / 60).toFixed(1));
      }
      const usedSinceFill = round2(hoursRunSinceLastFuel * burnRatePerHour);
      estimatedFuelLeft = Number(Math.max(0, fillLitres - usedSinceFill).toFixed(1));
      hoursUntilNextFuel = burnRatePerHour > 0 ? Number((estimatedFuelLeft / burnRatePerHour).toFixed(1)) : null;
    }

    res.json({
      success: true,
      data: {
        vehicle: enrichVehicle(vehicle),
        audit: {
          currentRealMeter: Number(Number(vehicle.currentHours || latestRealMeter || 0).toFixed(1)),
          earliestRealMeter,
          latestRealMeter,
          realMeterRunHours,
          meterDaysBilledWorkHours,
          billedWorkHours,
          extraRoadHours,
          efficiencyPct,
          totalRevenue,
          revenuePerWorkHour,
          revenuePerMeterHour,
        },
        fuel: {
          totalFuelLitres,
          totalFuelCost,
          burnRatePerHour,
          computedBurnRate,
          lastFillDate: latestFill?.date || null,
          lastFillLitres: latestFill ? Number(latestFill.fuelLitres || 0) : null,
          lastFillMeterHours: latestFill?.meterReadingHours ?? null,
          hoursRunSinceLastFuel,
          estimatedFuelLeft,
          hoursUntilNextFuel,
          needsFuelSoon: hoursUntilNextFuel != null && hoursUntilNextFuel <= 4,
        },
        dailyAudit: dailyAudit.reverse().slice(0, 31),
        entries: entries.slice(0, 60),
      },
    });
  })
);

// PATCH /api/vehicles/:id/meter - Admin 1-tap set exact real machine hour-meter reading
router.patch(
  '/:id/meter',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const vehicle = await Vehicle.findById(req.params.id);
    if (!vehicle) return res.status(404).json({ success: false, error: 'Vehicle not found' });
    if (req.user.role === 'driver' && req.user.driverId) {
      const drv = await Driver.findById(req.user.driverId).select('allowedVehicleIds').lean();
      if (drv && Array.isArray(drv.allowedVehicleIds) && drv.allowedVehicleIds.length > 0) {
        const ok = drv.allowedVehicleIds.some((vid) => String(vid) === String(vehicle._id));
        if (!ok) {
          return res.status(403).json({ success: false, error: 'यह गाड़ी आपको अलॉट नहीं है — मालिक से संपर्क करें।' });
        }
      }
    }
    const schema = z.object({
      hoursReading: z.number().min(0),
      date: z.string().default(todayStr()),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const exactHours = Number(Number(data.hoursReading).toFixed(1));
    vehicle.currentHours = exactHours;
    await vehicle.save();
    await VehicleReading.create({
      vehicleId: vehicle._id,
      date: data.date,
      month: data.date.slice(0, 7),
      readingType: 'daily',
      hoursReading: exactHours,
      notes: data.notes || 'Admin real meter update',
    });
    res.json({ success: true, data: enrichVehicle(vehicle) });
  })
);

// GET /api/vehicles/:id/monthly-usage
router.get(
  '/:id/monthly-usage',
  authenticate,
  asyncHandler(async (req, res) => {
    const month = req.query.month || currentMonthStr();
    const vehicle = await Vehicle.findById(req.params.id);
    if (!vehicle) return res.status(404).json({ success: false, error: 'Vehicle not found' });
    if (req.user.role === 'driver' && req.user.driverId) {
      const drv = await Driver.findById(req.user.driverId).select('allowedVehicleIds').lean();
      if (drv && Array.isArray(drv.allowedVehicleIds) && drv.allowedVehicleIds.length > 0) {
        const ok = drv.allowedVehicleIds.some((vid) => String(vid) === String(vehicle._id));
        if (!ok) {
          return res.status(403).json({ success: false, error: 'यह गाड़ी आपको अलॉट नहीं है — मालिक से संपर्क करें।' });
        }
      }
    }
    const readings = await VehicleReading.find({ vehicleId: vehicle._id, month }).sort({ date: 1, createdAt: 1 });
    const opening = readings.find((r) => r.readingType === 'opening') || readings[0] || null;
    const closing = [...readings].reverse().find((r) => r.readingType === 'closing') || readings[readings.length - 1] || null;

    const totalHoursRun =
      opening && closing && opening.hoursReading != null && closing.hoursReading != null
        ? round2(Math.max(0, closing.hoursReading - opening.hoursReading))
        : 0;
    const totalKmRun =
      opening && closing && opening.kmReading != null && closing.kmReading != null
        ? round2(Math.max(0, closing.kmReading - opening.kmReading))
        : 0;

    res.json({
      success: true,
      data: {
        vehicleId: String(vehicle._id),
        vehicleName: vehicle.name,
        month,
        openingReading: opening ? opening.toJSON() : null,
        closingReading: closing ? closing.toJSON() : null,
        totalHoursRun,
        totalKmRun,
        readingsCount: readings.length,
        readings: readings.map((r) => r.toJSON()),
      },
    });
  })
);

// GET /api/vehicles/:id/service-logs
router.get(
  '/:id/service-logs',
  authenticate,
  asyncHandler(async (req, res) => {
    const logs = await ServiceLog.find({ vehicleId: req.params.id })
      .populate('vehicleId', 'name registrationNo')
      .sort({ date: -1, createdAt: -1 });
    const data = logs.map((l) => {
      const obj = l.toJSON();
      return {
        ...obj,
        vehicleName: obj.vehicleId?.name || null,
        registrationNo: obj.vehicleId?.registrationNo || null,
        vehicleId: obj.vehicleId?.id || obj.vehicleId,
      };
    });
    res.json({ success: true, count: data.length, data });
  })
);

// POST /api/vehicles/:id/service-logs
router.post(
  '/:id/service-logs',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const vehicle = await Vehicle.findById(req.params.id);
    if (!vehicle) return res.status(404).json({ success: false, error: 'Vehicle not found' });
    if (req.user.role === 'driver' && req.user.driverId) {
      const drv = await Driver.findById(req.user.driverId).select('allowedVehicleIds').lean();
      if (drv && Array.isArray(drv.allowedVehicleIds) && drv.allowedVehicleIds.length > 0) {
        const ok = drv.allowedVehicleIds.some((vid) => String(vid) === String(vehicle._id));
        if (!ok) {
          return res.status(403).json({ success: false, error: 'यह गाड़ी आपको अलॉट नहीं है — मालिक से संपर्क करें।' });
        }
      }
    }
    const schema = z.object({
      date: z.string().default(todayStr()),
      serviceType: z.enum(['engine_oil', 'transmission', 'general', 'tyre', 'hydraulic', 'other']),
      hoursAtService: z.number().min(0).optional(),
      kmAtService: z.number().min(0).optional(),
      cost: z.number().min(0).default(0),
      vendorName: z.string().nullable().optional(),
      paymentMode: z.enum(['cash', 'bank', 'upi']).default('cash'),
      addToExpenses: z.boolean().default(true),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const hrs = data.hoursAtService ?? vehicle.currentHours;
    const km = data.kmAtService ?? vehicle.currentKm;

    if (data.addToExpenses && data.cost > 0) {
      await Expense.create({
        date: data.date,
        categoryKey: 'oil_grease',
        vehicleId: vehicle._id,
        amount: round2(data.cost),
        paymentMode: data.paymentMode,
        vendorName: data.vendorName || undefined,
        description: `Service: ${data.serviceType} @ ${hrs} hrs${data.notes ? ' - ' + data.notes : ''}`,
        createdBy: req.user.id,
      });
    }

    let nextDueHours = null;
    if (data.serviceType === 'engine_oil') {
      nextDueHours = round2(hrs + vehicle.engineOilIntervalHours);
      vehicle.lastEngineOilServiceHours = hrs;
    } else if (data.serviceType === 'transmission') {
      nextDueHours = round2(hrs + vehicle.transmissionIntervalHours);
      vehicle.lastTransmissionServiceHours = hrs;
    }
    vehicle.currentHours = Math.max(vehicle.currentHours, hrs);
    vehicle.currentKm = Math.max(vehicle.currentKm, km);
    await vehicle.save();

    const created = await ServiceLog.create({
      vehicleId: vehicle._id,
      date: data.date,
      serviceType: data.serviceType,
      hoursAtService: hrs,
      kmAtService: km,
      cost: round2(data.cost),
      vendorName: data.vendorName || undefined,
      nextDueHours,
      notes: data.notes || undefined,
    });

    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'service_log',
      entityId: created._id,
      summary: `Recorded ${data.serviceType} service for ${vehicle.name} at ${hrs} hrs`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, data: created.toJSON() });
  })
);

// GET /api/vehicles/:id/bookings
router.get(
  '/:id/bookings',
  authenticate,
  asyncHandler(async (req, res) => {
    const rows = await VehicleBooking.find({ vehicleId: req.params.id, status: { $ne: 'cancelled' } })
      .sort({ date: 1, createdAt: -1 });
    res.json({ success: true, data: rows.map((r) => r.toJSON()) });
  })
);

// POST /api/vehicles/:id/bookings (prevents double-booking same date!)
router.post(
  '/:id/bookings',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const vehicle = await Vehicle.findById(req.params.id);
    if (!vehicle) return res.status(404).json({ success: false, error: 'Vehicle not found' });
    if (req.user.role === 'driver' && req.user.driverId) {
      const drv = await Driver.findById(req.user.driverId).select('allowedVehicleIds').lean();
      if (drv && Array.isArray(drv.allowedVehicleIds) && drv.allowedVehicleIds.length > 0) {
        const ok = drv.allowedVehicleIds.some((vid) => String(vid) === String(vehicle._id));
        if (!ok) {
          return res.status(403).json({ success: false, error: 'यह गाड़ी आपको अलॉट नहीं है — मालिक से संपर्क करें।' });
        }
      }
    }
    const schema = z.object({
      date: z.string().min(10),
      partyName: z.string().min(1),
      mobile: z.string().nullable().optional(),
      siteLocation: z.string().nullable().optional(),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const conflict = await VehicleBooking.findOne({
      vehicleId: vehicle._id,
      date: data.date,
      status: 'booked',
    });
    if (conflict) {
      return res.status(409).json({
        success: false,
        error: `यह गाड़ी ${data.date} को पहले से "${conflict.partyName}" के लिए बुक है!`,
      });
    }
    const created = await VehicleBooking.create({
      vehicleId: vehicle._id,
      date: data.date,
      partyName: data.partyName.trim(),
      mobile: data.mobile?.trim() || undefined,
      siteLocation: data.siteLocation?.trim() || undefined,
      notes: data.notes?.trim() || undefined,
      createdBy: req.user.id,
    });
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'vehicle_booking',
      entityId: created._id,
      summary: `Booked ${vehicle.name} on ${data.date} for ${created.partyName}`,
    });
    res.status(201).json({ success: true, data: created.toJSON() });
  })
);

// DELETE /api/vehicles/:id/bookings/:bookingId
router.delete(
  '/:id/bookings/:bookingId',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const deleted = await VehicleBooking.findOneAndDelete({
      _id: req.params.bookingId,
      vehicleId: req.params.id,
    });
    if (!deleted) return res.status(404).json({ success: false, error: 'Booking not found' });
    res.json({ success: true, message: 'Booking cancelled' });
  })
);

export default router;
