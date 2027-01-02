import { Router } from 'express';
import { z } from 'zod';
import { CreditPart, Expense, Supplier, SupplierPayment } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { moveToTrash } from '../utils/trash.js';
import { pushNotification } from './notifications.js';
import { checkDuplicatePurchase, findOrCreateSupplierByName, attachFallbackBillPhotos } from './suppliers.js';
import { round2, todayStr } from '../utils/helpers.js';

const router = Router();

// GET /api/credit-parts
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const filter = { status: { $ne: 'cancelled' } };
    if (req.query.status && req.query.status !== 'all') filter.status = req.query.status;
    if (req.query.vehicleId) filter.vehicleId = req.query.vehicleId;
    if (req.query.supplierId) filter.supplierId = req.query.supplierId;
    if (req.query.categoryKey) filter.categoryKey = String(req.query.categoryKey);
    if (req.query.driverId) filter.driverId = req.query.driverId;
    if (req.query.from || req.query.to) {
      filter.date = {};
      if (req.query.from) filter.date.$gte = String(req.query.from);
      if (req.query.to) filter.date.$lte = String(req.query.to);
    }

    const docs = await CreditPart.find(filter)
      .populate('supplierId', 'name type')
      .populate('vehicleId', 'name registrationNo')
      .populate('driverId', 'name')
      .sort({ date: -1, createdAt: -1 });

    const photoMap = await attachFallbackBillPhotos(docs);

    const rows = docs
      .map((doc) => {
        const cp = doc.toJSON();
        const fallbackUrl =
          cp.billPhotoUrl ||
          photoMap.get(`credit_part:${cp.id}`) ||
          (cp.expenseId ? photoMap.get(`expense:${cp.expenseId}`) : null) ||
          null;
        return {
          ...cp,
          billPhotoUrl: fallbackUrl,
          supplierName: cp.supplierId?.name || cp.shopName || null,
          supplierType: cp.supplierId?.type || null,
          supplierId: cp.supplierId?.id || cp.supplierId || null,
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
      date: z.string().default(() => todayStr()),
      entryDate: z.string().optional(),
      supplierId: z.string().nullable().optional(),
      vehicleId: z.string().nullable().optional(),
      driverId: z.string().nullable().optional(),
      shopName: z.string().optional(),
      categoryKey: z.string().default('spare_parts'),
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

    let supplier = null;
    if (data.supplierId) {
      supplier = await Supplier.findById(data.supplierId);
      if (!supplier) return res.status(404).json({ success: false, error: 'Supplier not found' });
    } else if (data.shopName && data.shopName.trim()) {
      supplier = await findOrCreateSupplierByName(data.shopName.trim(), data.categoryKey);
    } else {
      return res.status(400).json({ success: false, error: 'supplierId or shopName is required' });
    }

    if (data.lat != null && data.lng != null && (supplier.lat == null || supplier.lng == null)) {
      supplier.lat = data.lat;
      supplier.lng = data.lng;
      await supplier.save();
    }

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
    const isBilled = billedAmount > 0;
    const effectivePaidNow = isBilled
      ? round2(data.isCashPurchase ? billedAmount : Math.min(billedAmount, data.paidNowAmount || 0))
      : 0;

    let expense = null;
    let supplierPayment = null;

    if (isBilled) {
      // ALWAYS create linked Expense with paymentMode: 'credit' so Cashbook never double-counts!
      expense = await Expense.create({
        date: data.date,
        categoryKey: data.categoryKey,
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
      categoryKey: data.categoryKey,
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
      summary: isBilled
        ? `Bill saved at ${supplier.name}: ${created.itemDescription} — Rs.${billedAmount}`
        : `Credit part taken from ${supplier.name}: ${created.itemDescription} (Amount pending)`,
      newData: created.toJSON(),
    });
    await pushNotification({
      type: 'credit_part',
      title: data.categoryKey === 'fuel' ? `⛽ डीज़ल पर्ची — ${supplier.name}` : `🔧 उधार सामान — ${supplier.name}`,
      message: isBilled
        ? `${created.itemDescription} — ₹${billedAmount}${data.fuelLitres ? ` (${data.fuelLitres}L)` : ''}`
        : `${created.itemDescription} (बिल राशि बाकी है)`,
      entityType: 'credit_part',
      entityId: created._id,
    });
    res.status(201).json({
      success: true,
      message: isBilled
        ? 'Bill saved and added to supplier ledger & vehicle expense.'
        : 'Credit part saved. Owner alert generated for pending bill.',
      data: created.toJSON(),
      expense: expense ? expense.toJSON() : null,
      supplierPayment: supplierPayment ? supplierPayment.toJSON() : null,
    });
  })
);

// PUT /api/credit-parts/:id - Direct Admin edit (date, amount, item, billNo, or mark cash/UPI paid)
router.put(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await CreditPart.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Credit part not found' });

    const schema = z.object({
      date: z.string().optional(),
      itemDescription: z.string().min(1).optional(),
      lineItems: z.array(z.any()).optional(),
      billedAmount: z.number().min(0).optional(),
      fuelLitres: z.number().min(0).nullable().optional(),
      billNo: z.string().nullable().optional(),
      notes: z.string().nullable().optional(),
      markPaidNow: z.boolean().optional(),
      paidNowAmount: z.number().positive().optional(),
      paidDate: z.string().optional(),
      paymentMode: z.enum(['cash', 'bank', 'upi']).optional(),
    });
    const data = schema.parse(req.body);
    const oldData = existing.toJSON();

    if (data.date !== undefined) {
      existing.date = data.date;
      existing.billedDate = data.date;
    }
    if (data.itemDescription !== undefined) existing.itemDescription = data.itemDescription.trim();
    if (data.lineItems !== undefined) existing.lineItems = data.lineItems;
    if (data.billedAmount !== undefined) {
      existing.billedAmount = round2(data.billedAmount);
      if (existing.billedAmount > 0 && existing.status === 'pending_bill') existing.status = 'billed';
    }
    if (data.fuelLitres !== undefined) existing.fuelLitres = data.fuelLitres ?? undefined;
    if (data.billNo !== undefined) existing.billNo = data.billNo || undefined;
    if (data.notes !== undefined) existing.notes = data.notes || undefined;

    // Sync linked Expense
    if (existing.expenseId) {
      const expUpdates = {};
      if (data.date !== undefined) expUpdates.date = data.date;
      if (data.billedAmount !== undefined) expUpdates.amount = existing.billedAmount;
      if (data.fuelLitres !== undefined) expUpdates.fuelLitres = existing.fuelLitres;
      if (data.itemDescription !== undefined) expUpdates.description = existing.itemDescription;
      if (data.billNo !== undefined) expUpdates.billNo = existing.billNo;
      if (Object.keys(expUpdates).length > 0) {
        await Expense.findByIdAndUpdate(existing.expenseId, expUpdates);
      }
    }

    // Optional: Mark previously udhaar bill as Full OR Partial Cash/UPI/Bank Paid now!
    if (data.markPaidNow && existing.supplierId && (existing.billedAmount || 0) > 0) {
      const mode = data.paymentMode || 'upi';
      const remainingToPay = Math.max(0, round2(Number(existing.billedAmount || 0) - Number(existing.paidNowAmount || 0)));
      const payAmt = data.paidNowAmount != null
        ? Math.min(remainingToPay || existing.billedAmount, round2(data.paidNowAmount))
        : (remainingToPay > 0 ? remainingToPay : existing.billedAmount);
      if (payAmt > 0) {
        const sp = await SupplierPayment.create({
          supplierId: existing.supplierId,
          date: data.paidDate || todayStr(),
          amount: payAmt,
          paymentMode: mode,
          paidByName: req.user.name || undefined,
          referenceNo: existing.billNo || undefined,
          notes: `बिल भुगतान (${existing.itemDescription})`,
          createdBy: req.user.id,
        });
        const newPaidTotal = round2(Number(existing.paidNowAmount || 0) + payAmt);
        existing.paidNowAmount = newPaidTotal;
        existing.isCashPurchase = newPaidTotal >= Number(existing.billedAmount || 0);
        existing.paymentMode = mode;
        existing.supplierPaymentId = sp._id;
      }
    }

    await existing.save();
    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'credit_part',
      entityId: existing._id,
      summary: `Edited purchase ${existing.shopName} (${existing.itemDescription}) -> Rs.${existing.billedAmount || 0}`,
      oldData,
      newData: existing.toJSON(),
    });
    res.json({ success: true, data: existing.toJSON() });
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
      categoryKey: z.string().default(cp.categoryKey || 'spare_parts'),
      isCashPurchase: z.boolean().default(false),
      paidNowAmount: z.number().min(0).default(0),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const amount = round2(data.amount);

    if (!cp.supplierId) {
      const supplier = await findOrCreateSupplierByName(cp.shopName, data.categoryKey);
      cp.supplierId = supplier._id;
    }

    // ALWAYS create Expense with paymentMode: 'credit' so Cashbook stays consistent with SupplierPayment!
    const expense = await Expense.create({
      date: data.billedDate,
      categoryKey: data.categoryKey,
      vehicleId: cp.vehicleId,
      driverId: cp.driverId,
      amount,
      paymentMode: 'credit',
      fuelLitres: cp.fuelLitres ?? undefined,
      vendorName: cp.shopName,
      description: `${cp.itemDescription}${cp.quantity ? ` (Qty: ${cp.quantity})` : ''}${data.notes ? ' - ' + data.notes : ''}`,
      billNo: data.billNo || cp.billNo || undefined,
      createdBy: req.user.id,
    });

    const effectivePaidNow = round2(
      data.isCashPurchase ? amount : Math.min(amount, data.paidNowAmount || 0)
    );
    let supplierPayment = null;
    if (effectivePaidNow > 0) {
      supplierPayment = await SupplierPayment.create({
        supplierId: cp.supplierId,
        date: data.billedDate,
        amount: effectivePaidNow,
        paymentMode: data.paymentMode,
        paidByName: req.user.name || undefined,
        referenceNo: data.billNo || cp.billNo || undefined,
        notes: 'बिल मिलाते समय भुगतान',
        createdBy: req.user.id,
      });
    }

    const oldData = cp.toJSON();
    cp.status = 'billed';
    cp.categoryKey = data.categoryKey;
    cp.billedAmount = amount;
    cp.billNo = data.billNo || cp.billNo || undefined;
    cp.billedDate = data.billedDate;
    cp.paymentMode = effectivePaidNow > 0 ? data.paymentMode : undefined;
    cp.isCashPurchase = data.isCashPurchase || effectivePaidNow >= amount;
    cp.paidNowAmount = effectivePaidNow;
    cp.expenseId = expense._id;
    await cp.save();

    await logAudit({
      user: req.user,
      action: 'RECONCILE_BILL',
      entityType: 'credit_part',
      entityId: cp._id,
      summary: `Reconciled credit part from ${cp.shopName} for Rs.${amount} -> added to Expenses & Supplier Ledger`,
      oldData,
      newData: { creditPart: cp.toJSON(), expense: expense.toJSON(), supplierPayment: supplierPayment?.toJSON() || null },
    });

    res.json({
      success: true,
      data: cp.toJSON(),
      expense: expense.toJSON(),
      supplierPayment: supplierPayment ? supplierPayment.toJSON() : null,
    });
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
    if (existing.expenseId) {
      const linkedExp = await Expense.findById(existing.expenseId);
      if (linkedExp) {
        await moveToTrash({
          entityType: 'expense',
          doc: linkedExp,
          title: linkedExp.vendorName || existing.shopName,
          subtitle: `${linkedExp.date} • लिंक्ड खरीदी खर्च`,
          amount: linkedExp.amount,
          date: linkedExp.date,
          user: req.user,
        });
        await Expense.findByIdAndDelete(existing.expenseId);
      }
    }
    if (existing.supplierPaymentId) {
      const linkedPay = await SupplierPayment.findById(existing.supplierPaymentId);
      if (linkedPay) {
        await moveToTrash({
          entityType: 'supplier_payment',
          doc: linkedPay,
          title: `भुगतान — ${existing.shopName}`,
          subtitle: `${linkedPay.date} • ${linkedPay.paymentMode}`,
          amount: linkedPay.amount,
          date: linkedPay.date,
          user: req.user,
        });
        await SupplierPayment.findByIdAndDelete(existing.supplierPaymentId);
      }
    }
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
