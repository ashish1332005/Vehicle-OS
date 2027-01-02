import { Router } from 'express';
import { z } from 'zod';
import { RentEntry, Vehicle, TimerSession, Payment, Party } from '../models/index.js';
import { reconcilePartyTimers } from './parties.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { moveToTrash } from '../utils/trash.js';
import { groupByDate, round2, todayStr } from '../utils/helpers.js';

const router = Router();

const rentItemZod = z.object({
  itemType: z.enum(['jcb_hour', 'jcb_minute', 'breaker_hour', 'breaker_minute', 'per_trip', 'per_hour', 'per_day', 'fixed']),
  label: z.string().optional(),
  quantity: z.number().positive(),
  rate: z.number().min(0),
});

const rentSchema = z.object({
  clientId: z.string().optional(),
  date: z.string().default(() => todayStr()),
  vehicleId: z.string().min(1),
  partyId: z.string().min(1),
  driverId: z.string().nullable().optional(),
  billingMode: z
    .enum(['per_trip', 'per_hour', 'per_minute', 'jcb_hour', 'jcb_minute', 'breaker_hour', 'breaker_minute', 'per_day', 'fixed', 'multi_item'])
    .default('per_hour'),
  items: z.array(rentItemZod).optional(),
  quantity: z.number().positive().default(1),
  rate: z.number().min(0).default(0),
  discountAmount: z.number().min(0).default(0),
  discountReason: z.string().nullable().optional(),
  startReading: z.number().min(0).nullable().optional(),
  endReading: z.number().min(0).nullable().optional(),
  location: z.string().nullable().optional(),
  notes: z.string().nullable().optional(),
});

function formatRent(doc) {
  const r = doc.toJSON();
  return {
    ...r,
    vehicleName: r.vehicleId?.name || null,
    registrationNo: r.vehicleId?.registrationNo || null,
    vehicleType: r.vehicleId?.type || null,
    vehicleId: r.vehicleId?.id || r.vehicleId,
    partyName: r.partyId?.name || null,
    partyFatherName: r.partyId?.fatherName || null,
    partyVillage: r.partyId?.village || null,
    partyMobile: r.partyId?.mobile || null,
    partyId: r.partyId?.id || r.partyId,
    driverName: r.driverId?.name || null,
    driverId: r.driverId?.id || r.driverId || null,
    createdByName: r.createdBy?.name || null,
  };
}

// GET /api/rent/summary - Complete Earnings Analytics (Day-Wise, Ranked Top Clients, Village-Wise, Vehicle & Driver Breakdown + Payment Status)
router.get(
  '/summary',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.query.from || req.query.to) {
      filter.date = {};
      if (req.query.from) filter.date.$gte = String(req.query.from);
      if (req.query.to) filter.date.$lte = String(req.query.to);
    }
    if (req.query.vehicleId) filter.vehicleId = req.query.vehicleId;
    if (req.query.partyId) filter.partyId = req.query.partyId;
    if (req.query.driverId) filter.driverId = req.query.driverId;

    const docs = await RentEntry.find(filter)
      .populate('vehicleId', 'name registrationNo type')
      .populate('partyId', 'name fatherName village mobile openingBalance')
      .populate('driverId', 'name')
      .sort({ date: -1, createdAt: -1 });

    const rentIds = docs.map((d) => d._id);
    const linkedTimers = rentIds.length
      ? await TimerSession.find({ rentEntryId: { $in: rentIds } })
          .select('rentEntryId paymentStatus paidAmount totalWorkMinutes durationMinutes tripsCount billCode serialNo')
      : [];
    const timerByRentId = new Map();
    for (const t of linkedTimers) {
      if (t.rentEntryId) timerByRentId.set(String(t.rentEntryId), t);
    }

    // Collect party-level payment totals for manual (non-timer) rents fallback
    const partyIdSet = new Set(docs.map((d) => (d.partyId?._id ? String(d.partyId._id) : '')).filter(Boolean));
    const partyIds = Array.from(partyIdSet);
    const [allPartyRents, allPartyPays] = partyIds.length
      ? await Promise.all([
          RentEntry.aggregate([
            { $match: { partyId: { $in: docs.map((d) => d.partyId?._id).filter(Boolean) } } },
            { $group: { _id: '$partyId', sum: { $sum: '$totalAmount' } } },
          ]),
          Payment.aggregate([
            { $match: { partyId: { $in: docs.map((d) => d.partyId?._id).filter(Boolean) } } },
            { $group: { _id: '$partyId', sum: { $sum: '$amount' } } },
          ]),
        ])
      : [[], []];
    const partyTotalRentMap = new Map(allPartyRents.map((x) => [String(x._id), Number(x.sum || 0)]));
    const partyTotalPayMap = new Map(allPartyPays.map((x) => [String(x._id), Number(x.sum || 0)]));

    const villageFilter = String(req.query.village || '').trim().toLowerCase();
    const searchFilter = String(req.query.search || '').trim().toLowerCase();
    const payFilter = String(req.query.payFilter || 'all');

    const formatWork = (r, workMins) => {
      const mode = String(r.billingMode || 'per_hour');
      const qty = Number(r.quantity || 0);
      const rate = Number(r.rate || 0);
      if (mode === 'per_trip') return `${qty} फेरे @ ₹${Math.round(rate)}`;
      const m = Math.round(workMins);
      const h = Math.floor(m / 60);
      const rem = m % 60;
      const hrRate = rate > 0 && rate < 100 ? Math.round(rate * 60) : Math.round(rate);
      const dur = h > 0 ? (rem > 0 ? `${h} घं ${rem} मि` : `${h} घं`) : `${rem} मि`;
      return `${dur} @ ₹${hrRate}/घंटा`;
    };

    const villagesSet = new Set();
    const enrichedRows = [];

    for (const doc of docs) {
      const r = doc.toJSON();
      const pid = r.partyId?.id || (typeof r.partyId === 'string' ? r.partyId : '');
      const pName = r.partyId?.name || 'ग्राहक';
      const pVillage = (r.partyId?.village || '').trim();
      const pMobile = r.partyId?.mobile || '';
      if (pVillage) villagesSet.add(pVillage);

      const vId = r.vehicleId?.id || (typeof r.vehicleId === 'string' ? r.vehicleId : '');
      const vName = r.vehicleId?.name || 'वाहन';
      const vReg = r.vehicleId?.registrationNo || '';
      const dId = r.driverId?.id || (typeof r.driverId === 'string' ? r.driverId : '');
      const dName = r.driverId?.name || '-';

      const ts = timerByRentId.get(String(r.id));
      const mode = String(r.billingMode || 'per_hour');
      const isTrip = mode === 'per_trip';
      let workMinutes = 0;
      let trips = 0;
      if (isTrip) {
        trips = Number(ts?.tripsCount || r.quantity || 1);
      } else if (ts) {
        workMinutes = Number(ts.totalWorkMinutes || ts.durationMinutes || 0);
      } else if (mode.includes('minute') || Number(r.quantity || 0) > 24) {
        workMinutes = Number(r.quantity || 0);
      } else {
        workMinutes = Math.round(Number(r.quantity || 0) * 60);
      }

      const billAmt = Math.round(Number(r.totalAmount || 0));
      let paidAmt = 0;
      let payStatus = 'due';
      if (ts) {
        paidAmt = Math.min(billAmt, Math.round(Number(ts.paidAmount || 0)));
        if (ts.paymentStatus === 'paid_cash' || ts.paymentStatus === 'paid_online' || (billAmt > 0 && paidAmt >= billAmt)) {
          payStatus = 'paid';
          paidAmt = billAmt;
        } else if (paidAmt > 0) {
          payStatus = 'partial';
        } else {
          payStatus = 'due';
        }
      } else if (pid) {
        const pTotalDue =
          Number(r.partyId?.openingBalance || 0) +
          (partyTotalRentMap.get(pid) || 0) -
          (partyTotalPayMap.get(pid) || 0);
        if (pTotalDue <= 0) {
          payStatus = 'paid';
          paidAmt = billAmt;
        }
      }
      const dueAmt = Math.max(0, billAmt - paidAmt);

      if (villageFilter && pVillage.toLowerCase() !== villageFilter) continue;
      if (payFilter === 'paid' && payStatus !== 'paid') continue;
      if (payFilter === 'due' && dueAmt <= 0) continue;
      if (searchFilter) {
        const hay = `${pName} ${pVillage} ${pMobile} ${vName} ${dName} ${r.date}`.toLowerCase();
        if (!hay.includes(searchFilter)) continue;
      }

      enrichedRows.push({
        id: r.id,
        date: r.date,
        partyId: pid,
        partyName: pName,
        partyVillage: pVillage,
        partyMobile: pMobile,
        vehicleId: vId,
        vehicleName: vName,
        registrationNo: vReg,
        driverId: dId,
        driverName: dName,
        billingMode: mode,
        workMinutes,
        trips,
        workDisplay: formatWork(r, workMinutes),
        totalAmount: billAmt,
        paidAmount: paidAmt,
        dueAmount: dueAmt,
        paymentStatus: payStatus,
        billCode: ts?.billCode || (ts?.serialNo ? `#${ts.serialNo}` : null),
        location: r.location || null,
        notes: r.notes || null,
      });
    }

    // Aggregate into byDate, byClient (Ranked), byVillage, byVehicle, byDriver
    const dateMap = new Map();
    const clientMap = new Map();
    const villageMap = new Map();
    const vehicleMap = new Map();
    const driverMap = new Map();

    let totalAmount = 0;
    let totalPaid = 0;
    let totalDue = 0;
    let totalMinutes = 0;
    let totalTrips = 0;

    for (const row of enrichedRows) {
      totalAmount += row.totalAmount;
      totalPaid += row.paidAmount;
      totalDue += row.dueAmount;
      totalMinutes += row.workMinutes;
      totalTrips += row.trips;

      // By Date
      if (!dateMap.has(row.date)) {
        dateMap.set(row.date, { date: row.date, count: 0, totalMinutes: 0, totalTrips: 0, totalAmount: 0, totalPaid: 0, totalDue: 0 });
      }
      const dObj = dateMap.get(row.date);
      dObj.count += 1;
      dObj.totalMinutes += row.workMinutes;
      dObj.totalTrips += row.trips;
      dObj.totalAmount += row.totalAmount;
      dObj.totalPaid += row.paidAmount;
      dObj.totalDue += row.dueAmount;

      // By Client
      const cKey = row.partyId || row.partyName;
      if (!clientMap.has(cKey)) {
        clientMap.set(cKey, {
          partyId: row.partyId,
          name: row.partyName,
          village: row.partyVillage,
          mobile: row.partyMobile,
          count: 0,
          totalMinutes: 0,
          totalTrips: 0,
          totalAmount: 0,
          totalPaid: 0,
          totalDue: 0,
        });
      }
      const cObj = clientMap.get(cKey);
      cObj.count += 1;
      cObj.totalMinutes += row.workMinutes;
      cObj.totalTrips += row.trips;
      cObj.totalAmount += row.totalAmount;
      cObj.totalPaid += row.paidAmount;
      cObj.totalDue += row.dueAmount;

      // By Village
      const vKey = row.partyVillage || 'अन्य / बिना गाँव';
      if (!villageMap.has(vKey)) {
        villageMap.set(vKey, { village: vKey, clients: new Set(), count: 0, totalMinutes: 0, totalAmount: 0, totalDue: 0 });
      }
      const vilObj = villageMap.get(vKey);
      vilObj.clients.add(cKey);
      vilObj.count += 1;
      vilObj.totalMinutes += row.workMinutes;
      vilObj.totalAmount += row.totalAmount;
      vilObj.totalDue += row.dueAmount;

      // By Vehicle
      const vehKey = row.vehicleId || row.vehicleName;
      if (!vehicleMap.has(vehKey)) {
        vehicleMap.set(vehKey, { vehicleId: row.vehicleId, name: row.vehicleName, registrationNo: row.registrationNo, count: 0, totalMinutes: 0, totalTrips: 0, totalAmount: 0 });
      }
      const vehObj = vehicleMap.get(vehKey);
      vehObj.count += 1;
      vehObj.totalMinutes += row.workMinutes;
      vehObj.totalTrips += row.trips;
      vehObj.totalAmount += row.totalAmount;

      // By Driver
      const drvKey = row.driverId || row.driverName;
      if (!driverMap.has(drvKey)) {
        driverMap.set(drvKey, { driverId: row.driverId, name: row.driverName, count: 0, totalMinutes: 0, totalTrips: 0, totalAmount: 0 });
      }
      const drvObj = driverMap.get(drvKey);
      drvObj.count += 1;
      drvObj.totalMinutes += row.workMinutes;
      drvObj.totalTrips += row.trips;
      drvObj.totalAmount += row.totalAmount;
    }

    const byDate = Array.from(dateMap.values())
      .map((d) => ({ ...d, totalHours: round2(d.totalMinutes / 60) }))
      .sort((a, b) => (a.date < b.date ? 1 : -1));

    const byClient = Array.from(clientMap.values())
      .sort((a, b) => b.totalAmount - a.totalAmount)
      .map((c, idx) => ({ ...c, rank: idx + 1, totalHours: round2(c.totalMinutes / 60) }));

    const byVillage = Array.from(villageMap.values())
      .map((v) => ({
        village: v.village,
        clientCount: v.clients.size,
        count: v.count,
        totalMinutes: v.totalMinutes,
        totalHours: round2(v.totalMinutes / 60),
        totalAmount: v.totalAmount,
        totalDue: v.totalDue,
      }))
      .sort((a, b) => b.totalAmount - a.totalAmount);

    const byVehicle = Array.from(vehicleMap.values())
      .map((v) => {
        const hrs = round2(v.totalMinutes / 60);
        return { ...v, totalHours: hrs, revenuePerHour: hrs > 0 ? Math.round(v.totalAmount / hrs) : 0 };
      })
      .sort((a, b) => b.totalAmount - a.totalAmount);

    const byDriver = Array.from(driverMap.values())
      .map((d) => {
        const hrs = round2(d.totalMinutes / 60);
        return { ...d, totalHours: hrs, revenuePerHour: hrs > 0 ? Math.round(d.totalAmount / hrs) : 0 };
      })
      .sort((a, b) => b.totalAmount - a.totalAmount);

    res.json({
      success: true,
      totals: {
        count: enrichedRows.length,
        totalAmount: Math.round(totalAmount),
        totalPaid: Math.round(totalPaid),
        totalDue: Math.round(totalDue),
        totalMinutes,
        totalHours: round2(totalMinutes / 60),
        totalTrips,
      },
      villages: Array.from(villagesSet).sort(),
      byDate,
      byClient,
      byVillage,
      byVehicle,
      byDriver,
      rows: enrichedRows,
    });
  })
);

// GET /api/rent
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.query.from || req.query.to) {
      filter.date = {};
      if (req.query.from) filter.date.$gte = req.query.from;
      if (req.query.to) filter.date.$lte = req.query.to;
    }
    if (req.query.vehicleId) filter.vehicleId = req.query.vehicleId;
    if (req.query.partyId) filter.partyId = req.query.partyId;
    if (req.user.role === 'driver') {
      if (!req.user.driverId) {
        return res.json({ success: true, summary: { count: 0, totalAmount: 0, totalQuantity: 0 }, clusters: [], data: [] });
      }
      filter.driverId = req.user.driverId;
    } else if (req.query.driverId) {
      filter.driverId = req.query.driverId;
    }

    const docs = await RentEntry.find(filter)
      .populate('vehicleId', 'name registrationNo type')
      .populate('partyId', 'name fatherName village mobile')
      .populate('driverId', 'name')
      .populate('createdBy', 'name')
      .sort({ date: -1, createdAt: -1 });

    const rows = docs.map(formatRent);
    const totalAmount = round2(rows.reduce((s, r) => s + Number(r.totalAmount || 0), 0));
    const totalQuantity = round2(rows.reduce((s, r) => s + Number(r.quantity || 0), 0));

    if (req.query.clustered === 'false') {
      return res.json({ success: true, summary: { count: rows.length, totalAmount, totalQuantity }, data: rows });
    }
    res.json({
      success: true,
      summary: { count: rows.length, totalAmount, totalQuantity },
      clusters: groupByDate(rows, 'date'),
      data: rows,
    });
  })
);

// POST /api/rent
router.post(
  '/',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const data = rentSchema.parse(req.body);
    let normalizedItems = [];
    let originalAmount = 0;
    let billingMode = data.billingMode;
    let quantity = data.quantity;
    let rate = data.rate;

    if (data.items && data.items.length > 0) {
      normalizedItems = data.items.map((it) => ({
        itemType: it.itemType,
        label: it.label || it.itemType.replace('_', ' '),
        quantity: it.quantity,
        rate: it.rate,
        amount: Math.round(it.quantity * it.rate),
      }));
      originalAmount = Math.round(normalizedItems.reduce((s, it) => s + it.amount, 0));
      billingMode = normalizedItems.length > 1 ? 'multi_item' : normalizedItems[0].itemType;
      quantity = round2(normalizedItems.reduce((s, it) => s + it.quantity, 0));
      rate = normalizedItems.length === 1 ? normalizedItems[0].rate : originalAmount;
    } else {
      originalAmount = Math.round(data.quantity * data.rate);
    }

    const discountAmount = Math.min(originalAmount, Math.max(0, Math.round(data.discountAmount || 0)));
    const totalAmount = Math.max(0, originalAmount - discountAmount);

    const created = await RentEntry.create({
      ...data,
      billingMode,
      items: normalizedItems,
      quantity,
      rate,
      originalAmount,
      discountAmount,
      discountReason: data.discountReason || undefined,
      driverId: data.driverId || null,
      totalAmount,
      createdBy: req.user.id,
    });
    if (data.endReading != null) {
      await Vehicle.findByIdAndUpdate(data.vehicleId, { $max: { currentHours: data.endReading } });
    }
    const populated = await RentEntry.findById(created._id)
      .populate('vehicleId', 'name registrationNo type')
      .populate('partyId', 'name fatherName village mobile')
      .populate('driverId', 'name');
    const row = formatRent(populated);
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'rent',
      entityId: row.id,
      summary: `Added rent Rs.${row.totalAmount} for ${row.partyName} (${row.vehicleName})`,
      newData: row,
    });
    res.status(201).json({ success: true, data: row });
  })
);

// PUT /api/rent/:id
router.put(
  '/:id',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const existing = await RentEntry.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Rent entry not found' });
    const data = rentSchema.partial().parse(req.body);
    if (data.driverId === '') data.driverId = null;

    let normalizedItems = existing.items || [];
    let originalAmount = existing.originalAmount ?? existing.totalAmount;
    let billingMode = data.billingMode ?? existing.billingMode;
    let quantity = data.quantity ?? existing.quantity;
    let rate = data.rate ?? existing.rate;

    if (data.items && data.items.length > 0) {
      normalizedItems = data.items.map((it) => ({
        itemType: it.itemType,
        label: it.label || it.itemType.replace('_', ' '),
        quantity: it.quantity,
        rate: it.rate,
        amount: Math.round(it.quantity * it.rate),
      }));
      originalAmount = Math.round(normalizedItems.reduce((s, it) => s + it.amount, 0));
      billingMode = normalizedItems.length > 1 ? 'multi_item' : normalizedItems[0].itemType;
      quantity = round2(normalizedItems.reduce((s, it) => s + it.quantity, 0));
      rate = normalizedItems.length === 1 ? normalizedItems[0].rate : originalAmount;
    } else {
      originalAmount = Math.round(quantity * rate);
    }

    const discountAmount = Math.min(
      originalAmount,
      Math.max(0, Math.round(data.discountAmount ?? existing.discountAmount ?? 0))
    );
    const totalAmount = Math.max(0, originalAmount - discountAmount);

    const updated = await RentEntry.findByIdAndUpdate(
      req.params.id,
      { ...data, billingMode, items: normalizedItems, quantity, rate, originalAmount, discountAmount, totalAmount },
      { new: true }
    );

    // Permanently keep linked TimerSession + Party FIFO status 100% synced whenever Admin edits a RentEntry!
    const oldPartyId = existing.partyId ? String(existing.partyId) : null;
    const newPartyId = updated?.partyId ? String(updated.partyId) : null;
    const linkedTimer = await TimerSession.findOne({ rentEntryId: updated._id });
    if (linkedTimer) {
      if (newPartyId && oldPartyId !== newPartyId) {
        const newPartyDoc = await Party.findById(newPartyId).select('name village mobile').lean();
        linkedTimer.partyId = updated.partyId;
        if (newPartyDoc?.name) linkedTimer.customerName = newPartyDoc.name;
        if (newPartyDoc?.village !== undefined) linkedTimer.customerVillage = newPartyDoc.village || undefined;
        if (newPartyDoc?.mobile !== undefined) linkedTimer.customerMobile = newPartyDoc.mobile || undefined;

        // Also transfer any Payment that was specifically recorded for this bill/timer from oldPartyId -> newPartyId!
        const payMatch = [{ linkedTimerIds: linkedTimer._id }];
        if (linkedTimer.billCode) {
          payMatch.push({ notes: new RegExp(`बिल\\s*${linkedTimer.billCode.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}`) });
        }
        await Payment.updateMany(
          { partyId: existing.partyId, $or: payMatch },
          { $set: { partyId: updated.partyId } }
        );
      }
      linkedTimer.finalAmount = Math.round(Number(updated.totalAmount || 0));
      linkedTimer.discountAmount = Math.round(Number(updated.discountAmount || 0));
      if (String(updated.billingMode).includes('minute') || Number(updated.quantity || 0) > 24) {
        const mins = Math.round(Number(updated.quantity || 0));
        linkedTimer.totalWorkMinutes = mins;
        linkedTimer.durationMinutes = mins;
        linkedTimer.durationHours = round2(mins / 60);
      }
      const hrRate = Number(updated.rate || 0) > 0 && Number(updated.rate || 0) < 100
        ? Math.round(Number(updated.rate) * 60)
        : Number(updated.rate || linkedTimer.rate || 0);
      if (hrRate > 0) linkedTimer.rate = hrRate;
      await linkedTimer.save();
    }
    if (oldPartyId && oldPartyId !== newPartyId) {
      await reconcilePartyTimers(oldPartyId);
    }
    if (newPartyId) {
      await reconcilePartyTimers(newPartyId);
    }
    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'rent',
      entityId: updated._id,
      summary: `Edited rent #${updated._id}: Rs.${existing.totalAmount} -> Rs.${updated.totalAmount}`,
      oldData: existing.toJSON(),
      newData: updated.toJSON(),
    });
    res.json({ success: true, data: updated.toJSON() });
  })
);

// DELETE /api/rent/:id (Soft delete -> Trash Backup)
router.delete(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await RentEntry.findById(req.params.id).populate('vehicleId', 'name').populate('partyId', 'name');
    if (!existing) return res.status(404).json({ success: false, error: 'Rent entry not found' });
    const title = `${existing.partyId?.name || 'Party'} — ${existing.vehicleId?.name || 'Vehicle'}`;
    const trash = await moveToTrash({
      entityType: 'rent',
      doc: existing,
      title,
      subtitle: `${existing.date} • ${existing.billingMode}`,
      amount: existing.totalAmount,
      date: existing.date,
      user: req.user,
    });
    await RentEntry.findByIdAndDelete(req.params.id);
    // Unlink/cancel any TimerSession pointing to this deleted RentEntry & reconcile party FIFO
    await TimerSession.updateMany(
      { rentEntryId: existing._id },
      { $set: { rentEntryId: null, status: 'cancelled' } }
    );
    if (existing.partyId?._id || existing.partyId) {
      await reconcilePartyTimers(existing.partyId._id || existing.partyId);
    }
    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'rent',
      entityId: existing._id,
      summary: `Moved rent to backup (Rs.${existing.totalAmount})`,
      oldData: existing.toJSON(),
    });
    res.json({ success: true, message: 'Moved to Trash Backup', trashId: String(trash._id), entityType: 'rent', originalId: String(existing._id) });
  })
);

export default router;
