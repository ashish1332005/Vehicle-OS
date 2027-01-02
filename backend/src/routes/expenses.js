import { Router } from 'express';
import { z } from 'zod';
import { Expense, ExpenseCategory, Vehicle, Attachment, CreditPart } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { moveToTrash } from '../utils/trash.js';
import { groupByDate, round2, todayStr } from '../utils/helpers.js';

const router = Router();

const expenseSchema = z.object({
  clientId: z.string().optional(),
  date: z.string().default(() => todayStr()),
  categoryKey: z.string().min(1),
  vehicleId: z.string().nullable().optional(),
  driverId: z.string().nullable().optional(),
  amount: z.number().positive(),
  paymentMode: z.enum(['cash', 'bank', 'upi', 'credit']).default('cash'),
  fuelLitres: z.number().positive().nullable().optional(),
  meterReadingHours: z.number().min(0).nullable().optional(),
  meterReadingKm: z.number().min(0).nullable().optional(),
  vendorName: z.string().nullable().optional(),
  description: z.string().nullable().optional(),
  billNo: z.string().nullable().optional(),
});

// GET /api/expenses/categories
router.get(
  '/categories',
  authenticate,
  asyncHandler(async (req, res) => {
    const categories = await ExpenseCategory.find().sort({ isSystem: -1, nameEn: 1 });
    res.json({ success: true, count: categories.length, data: categories.map((c) => c.toJSON()) });
  })
);

// POST /api/expenses/categories
router.post(
  '/categories',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      nameEn: z.string().min(1),
      nameHi: z.string().optional(),
      nameGu: z.string().optional(),
      icon: z.string().optional(),
    });
    const data = schema.parse(req.body);
    const key = data.nameEn.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, '');
    const created = await ExpenseCategory.create({
      key,
      nameEn: data.nameEn,
      nameHi: data.nameHi || data.nameEn,
      nameGu: data.nameGu || data.nameEn,
      icon: data.icon || 'receipt',
      isSystem: false,
    });
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'expense_category',
      entityId: created._id,
      summary: `Added expense category ${created.nameEn}`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, data: created.toJSON() });
  })
);

// GET /api/expenses/fuel-efficiency
router.get(
  '/fuel-efficiency',
  authenticate,
  asyncHandler(async (req, res) => {
    const { from, to, vehicleId } = req.query;
    const vehicles = vehicleId
      ? await Vehicle.find({ _id: vehicleId })
      : await Vehicle.find({ status: { $ne: 'inactive' } }).sort({ name: 1 });

    const results = [];
    for (const v of vehicles) {
      const filter = { vehicleId: v._id, categoryKey: 'fuel', fuelLitres: { $ne: null } };
      if (from || to) {
        filter.date = {};
        if (from) filter.date.$gte = from;
        if (to) filter.date.$lte = to;
      }
      const fuelLogs = await Expense.find(filter).sort({ date: 1, createdAt: 1 });
      const totalLitres = round2(fuelLogs.reduce((s, f) => s + Number(f.fuelLitres || 0), 0));
      const totalFuelCost = round2(fuelLogs.reduce((s, f) => s + Number(f.amount || 0), 0));
      const hoursVals = fuelLogs.map((f) => f.meterReadingHours).filter((x) => x != null);
      const kmVals = fuelLogs.map((f) => f.meterReadingKm).filter((x) => x != null);
      const hoursCovered = hoursVals.length >= 2 ? round2(Math.max(...hoursVals) - Math.min(...hoursVals)) : 0;
      const kmCovered = kmVals.length >= 2 ? round2(Math.max(...kmVals) - Math.min(...kmVals)) : 0;
      const avgLitresPerHour = hoursCovered > 0 ? round2(totalLitres / hoursCovered) : null;
      const avgKmPerLitre = totalLitres > 0 && kmCovered > 0 ? round2(kmCovered / totalLitres) : null;

      let alert = null;
      if (avgLitresPerHour !== null && v.expectedFuelPerHour && avgLitresPerHour > v.expectedFuelPerHour * 1.15) {
        alert = `High consumption: ${avgLitresPerHour} L/hr (expected ~${v.expectedFuelPerHour} L/hr)`;
      } else if (avgKmPerLitre !== null && v.expectedKmPerLitre && avgKmPerLitre < v.expectedKmPerLitre * 0.85) {
        alert = `Low mileage: ${avgKmPerLitre} km/L (expected ~${v.expectedKmPerLitre} km/L)`;
      }

      results.push({
        vehicleId: String(v._id),
        vehicleName: v.name,
        registrationNo: v.registrationNo,
        trackingMode: v.trackingMode,
        fillsCount: fuelLogs.length,
        totalLitres,
        totalFuelCost,
        hoursCovered,
        kmCovered,
        avgLitresPerHour,
        expectedFuelPerHour: v.expectedFuelPerHour,
        avgKmPerLitre,
        expectedKmPerLitre: v.expectedKmPerLitre,
        alert,
      });
    }

    res.json({ success: true, data: results });
  })
);

// GET /api/expenses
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
    if (req.query.categoryKey) filter.categoryKey = req.query.categoryKey;
    if (req.query.vehicleId) filter.vehicleId = req.query.vehicleId;
    if (req.user.role === 'driver') {
      if (!req.user.driverId) {
        return res.json({ success: true, summary: { count: 0, totalAmount: 0 }, clusters: [], data: [] });
      }
      filter.driverId = req.user.driverId;
    } else if (req.query.driverId) {
      filter.driverId = req.query.driverId;
    }
    if (req.query.paymentMode) filter.paymentMode = req.query.paymentMode;

    const [docs, categories] = await Promise.all([
      Expense.find(filter)
        .populate('vehicleId', 'name registrationNo')
        .populate('driverId', 'name')
        .populate('createdBy', 'name')
        .sort({ date: -1, createdAt: -1 }),
      ExpenseCategory.find(),
    ]);

    // Batch-resolve bill photos from BOTH Attachment(expense) AND linked CreditPart(billPhotoUrl / Attachment)!
    const expIds = docs.map((d) => d._id);
    const expIdStrs = expIds.map((id) => String(id));
    const [expAtts, linkedCps] = expIds.length > 0
      ? await Promise.all([
          Attachment.find({ entityType: 'expense', entityId: { $in: expIdStrs } })
            .select('entityId url')
            .sort({ createdAt: -1 })
            .lean(),
          CreditPart.find({ expenseId: { $in: expIds } })
            .select('_id expenseId billPhotoUrl')
            .lean(),
        ])
      : [[], []];

    const photoByExpId = new Map();
    for (const a of expAtts) {
      if (a.url && !photoByExpId.has(String(a.entityId))) {
        photoByExpId.set(String(a.entityId), a.url);
      }
    }
    const cpIdsNeedAtt = [];
    const cpToExp = new Map();
    for (const cp of linkedCps) {
      const eId = String(cp.expenseId);
      if (cp.billPhotoUrl && !photoByExpId.has(eId)) {
        photoByExpId.set(eId, cp.billPhotoUrl);
      } else if (!photoByExpId.has(eId)) {
        cpIdsNeedAtt.push(String(cp._id));
        cpToExp.set(String(cp._id), eId);
      }
    }
    if (cpIdsNeedAtt.length > 0) {
      const cpAtts = await Attachment.find({ entityType: 'credit_part', entityId: { $in: cpIdsNeedAtt } })
        .select('entityId url')
        .sort({ createdAt: -1 })
        .lean();
      for (const a of cpAtts) {
        const eId = cpToExp.get(String(a.entityId));
        if (eId && a.url && !photoByExpId.has(eId)) {
          photoByExpId.set(eId, a.url);
        }
      }
    }

    const catMap = new Map(categories.map((c) => [c.key, c]));
    const rows = docs.map((doc) => {
      const e = doc.toJSON();
      const cat = catMap.get(e.categoryKey);
      return {
        ...e,
        billPhotoUrl: photoByExpId.get(String(e.id || e._id)) || null,
        vehicleName: e.vehicleId?.name || null,
        registrationNo: e.vehicleId?.registrationNo || null,
        vehicleId: e.vehicleId?.id || e.vehicleId || null,
        driverName: e.driverId?.name || null,
        driverId: e.driverId?.id || e.driverId || null,
        categoryNameEn: cat?.nameEn || e.categoryKey,
        categoryNameHi: cat?.nameHi || e.categoryKey,
        categoryNameGu: cat?.nameGu || e.categoryKey,
        createdByName: e.createdBy?.name || null,
      };
    });

    const totalExpense = round2(rows.reduce((s, e) => s + Number(e.amount || 0), 0));
    const totalFuelLitres = round2(rows.reduce((s, e) => s + Number(e.fuelLitres || 0), 0));

    res.json({
      success: true,
      summary: { count: rows.length, totalExpense, totalFuelLitres },
      clusters: groupByDate(rows, 'date'),
      data: rows,
    });
  })
);

// POST /api/expenses
router.post(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const data = expenseSchema.parse(req.body);
    const created = await Expense.create({
      ...data,
      vehicleId: data.vehicleId || null,
      driverId: data.driverId || null,
      amount: round2(data.amount),
      createdBy: req.user.id,
    });
    if (data.vehicleId && (data.meterReadingHours != null || data.meterReadingKm != null)) {
      const maxUpdate = {};
      if (data.meterReadingHours != null) maxUpdate.currentHours = data.meterReadingHours;
      if (data.meterReadingKm != null) maxUpdate.currentKm = data.meterReadingKm;
      await Vehicle.findByIdAndUpdate(data.vehicleId, { $max: maxUpdate });
    }
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'expense',
      entityId: created._id,
      summary: `Added ${created.categoryKey} expense Rs.${created.amount} (${created.paymentMode})`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, data: created.toJSON() });
  })
);

// PUT /api/expenses/:id
router.put(
  '/:id',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const existing = await Expense.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Expense not found' });
    const data = expenseSchema.partial().parse(req.body);
    if (data.vehicleId === '') data.vehicleId = null;
    if (data.driverId === '') data.driverId = null;
    if (data.amount != null) data.amount = round2(data.amount);
    const updated = await Expense.findByIdAndUpdate(req.params.id, data, { new: true });

    // Sync linked CreditPart so Supplier Ledger & Vehicle Expenses never disagree!
    const linkedCp = await CreditPart.findOne({ expenseId: updated._id });
    if (linkedCp) {
      if (data.amount != null) linkedCp.billedAmount = updated.amount;
      if (data.date !== undefined) {
        linkedCp.date = updated.date;
        linkedCp.billedDate = updated.date;
      }
      if (data.vehicleId !== undefined) linkedCp.vehicleId = updated.vehicleId;
      if (data.driverId !== undefined) linkedCp.driverId = updated.driverId;
      if (data.fuelLitres !== undefined) linkedCp.fuelLitres = updated.fuelLitres;
      await linkedCp.save();
    }
    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'expense',
      entityId: updated._id,
      summary: `Edited expense: Rs.${existing.amount} -> Rs.${updated.amount}`,
      oldData: existing.toJSON(),
      newData: updated.toJSON(),
    });
    res.json({ success: true, data: updated.toJSON() });
  })
);

// DELETE /api/expenses/:id (Soft delete -> Trash Backup)
router.delete(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await Expense.findById(req.params.id).populate('vehicleId', 'name');
    if (!existing) return res.status(404).json({ success: false, error: 'Expense not found' });
    const trash = await moveToTrash({
      entityType: 'expense',
      doc: existing,
      title: existing.vendorName || existing.categoryKey,
      subtitle: `${existing.date}${existing.vehicleId?.name ? ` • ${existing.vehicleId.name}` : ''}`,
      amount: existing.amount,
      date: existing.date,
      user: req.user,
    });
    await Expense.findByIdAndDelete(req.params.id);
    // Also move any linked CreditPart to Trash so no orphaned supplier ledger bill remains
    const linkedCp = await CreditPart.findOne({ expenseId: existing._id });
    if (linkedCp) {
      await moveToTrash({
        entityType: 'credit_part',
        doc: linkedCp,
        title: `${linkedCp.shopName} — ${linkedCp.itemDescription}`,
        subtitle: `${linkedCp.date} • लिंक्ड खर्च डिलीट`,
        amount: linkedCp.billedAmount,
        date: linkedCp.date,
        user: req.user,
      });
      await CreditPart.findByIdAndDelete(linkedCp._id);
    }
    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'expense',
      entityId: existing._id,
      summary: `Moved expense to backup (Rs.${existing.amount})`,
      oldData: existing.toJSON(),
    });
    res.json({ success: true, message: 'Moved to Trash Backup', trashId: String(trash._id), entityType: 'expense', originalId: String(existing._id) });
  })
);

export default router;
