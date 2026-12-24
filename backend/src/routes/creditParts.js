import { Router } from 'express';
import { z } from 'zod';
import { CreditPart, Expense } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { moveToTrash } from '../utils/trash.js';
import { pushNotification } from './notifications.js';
import { round2, todayStr } from '../utils/helpers.js';

const router = Router();

// GET /api/credit-parts
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.query.status) filter.status = req.query.status;
    if (req.query.vehicleId) filter.vehicleId = req.query.vehicleId;

    const docs = await CreditPart.find(filter)
      .populate('vehicleId', 'name registrationNo')
      .populate('driverId', 'name')
      .sort({ date: -1, createdAt: -1 });

    const rows = docs
      .map((doc) => {
        const cp = doc.toJSON();
        return {
          ...cp,
          vehicleName: cp.vehicleId?.name || null,
          registrationNo: cp.vehicleId?.registrationNo || null,
          vehicleId: cp.vehicleId?.id || cp.vehicleId || null,
          driverName: cp.driverId?.name || null,
          driverId: cp.driverId?.id || cp.driverId || null,
        };
      })
      .sort((a, b) => {
        if (a.status === 'pending_bill' && b.status !== 'pending_bill') return -1;
        if (b.status === 'pending_bill' && a.status !== 'pending_bill') return 1;
        return 0;
      });

    const pendingCount = rows.filter((r) => r.status === 'pending_bill').length;
    res.json({ success: true, count: rows.length, pendingCount, data: rows });
  })
);

// POST /api/credit-parts
router.post(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const schema = z.object({
      clientId: z.string().optional(),
      date: z.string().default(todayStr()),
      vehicleId: z.string().nullable().optional(),
      driverId: z.string().nullable().optional(),
      shopName: z.string().min(1),
      itemDescription: z.string().min(1),
      quantity: z.string().nullable().optional(),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const created = await CreditPart.create({
      clientId: data.clientId || undefined,
      date: data.date,
      vehicleId: data.vehicleId || null,
      driverId: data.driverId || req.user.driverId || null,
      shopName: data.shopName.trim(),
      itemDescription: data.itemDescription.trim(),
      quantity: data.quantity || undefined,
      status: 'pending_bill',
      notes: data.notes || undefined,
    });
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'credit_part',
      entityId: created._id,
      summary: `Credit part taken from ${created.shopName}: ${created.itemDescription} (Amount pending)`,
      newData: created.toJSON(),
    });
    await pushNotification({
      type: 'credit_part',
      title: `🔧 उधार सामान — ${created.shopName}`,
      message: `${created.itemDescription} (बिल राशि बाकी है)`,
      entityType: 'credit_part',
      entityId: created._id,
    });
    res.status(201).json({
      success: true,
      message: 'Credit part saved. Owner alert generated for pending bill.',
      data: created.toJSON(),
    });
  })
);

// POST /api/credit-parts/:id/reconcile
router.post(
  '/:id/reconcile',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const cp = await CreditPart.findById(req.params.id);
    if (!cp) return res.status(404).json({ success: false, error: 'Credit part entry not found' });
    if (cp.status !== 'pending_bill') {
      return res.status(400).json({ success: false, error: `Already ${cp.status}` });
    }
    const schema = z.object({
      amount: z.number().positive(),
      billNo: z.string().nullable().optional(),
      billedDate: z.string().default(todayStr()),
      paymentMode: z.enum(['cash', 'bank', 'upi']).default('cash'),
      categoryKey: z.string().default('spare_parts'),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);

    const expense = await Expense.create({
      date: data.billedDate,
      categoryKey: data.categoryKey,
      vehicleId: cp.vehicleId,
      driverId: cp.driverId,
      amount: round2(data.amount),
      paymentMode: data.paymentMode,
      vendorName: cp.shopName,
      description: `${cp.itemDescription}${cp.quantity ? ` (Qty: ${cp.quantity})` : ''}${data.notes ? ' - ' + data.notes : ''}`,
      billNo: data.billNo || undefined,
      createdBy: req.user.id,
    });

    const oldData = cp.toJSON();
    cp.status = 'billed';
    cp.billedAmount = round2(data.amount);
    cp.billNo = data.billNo || undefined;
    cp.billedDate = data.billedDate;
    cp.paymentMode = data.paymentMode;
    await cp.save();

    await logAudit({
      user: req.user,
      action: 'RECONCILE_BILL',
      entityType: 'credit_part',
      entityId: cp._id,
      summary: `Reconciled credit part from ${cp.shopName} for Rs.${data.amount} -> added to Expenses`,
      oldData,
      newData: { creditPart: cp.toJSON(), expense: expense.toJSON() },
    });

    res.json({ success: true, data: cp.toJSON(), expense: expense.toJSON() });
  })
);

// DELETE /api/credit-parts/:id (Soft delete -> Trash Backup)
router.delete(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await CreditPart.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Credit part not found' });
    const trash = await moveToTrash({
      entityType: 'credit_part',
      doc: existing,
      title: `${existing.shopName} — ${existing.itemDescription}`,
      subtitle: existing.date,
      amount: existing.billedAmount,
      date: existing.date,
      user: req.user,
    });
    await CreditPart.findByIdAndDelete(req.params.id);
    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'credit_part',
      entityId: existing._id,
      summary: `Moved credit part (${existing.shopName}) to backup`,
      oldData: existing.toJSON(),
    });
    res.json({ success: true, message: 'Credit part moved to Trash Backup', trashId: String(trash._id), entityType: 'credit_part', originalId: String(existing._id) });
  })
);

export default router;
