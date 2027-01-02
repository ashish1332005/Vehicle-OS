import { Router } from 'express';
import { z } from 'zod';
import { RentEntry, Vehicle, TimerSession } from '../models/index.js';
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
    const linkedTimer = await TimerSession.findOne({ rentEntryId: updated._id });
    if (linkedTimer) {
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
    if (updated?.partyId) {
      await reconcilePartyTimers(updated.partyId);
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
