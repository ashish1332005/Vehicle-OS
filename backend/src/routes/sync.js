import { Router } from 'express';
import { z } from 'zod';
import { RentEntry, Expense, CreditPart, VehicleReading, Supplier, SupplierPayment } from '../models/index.js';
import { authenticate } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { findOrCreateSupplierByName } from './suppliers.js';
import { round2, todayStr } from '../utils/helpers.js';

const router = Router();

// POST /api/sync/batch - Idempotent Offline Mode Auto-Sync via clientId
router.post(
  '/batch',
  authenticate,
  asyncHandler(async (req, res) => {
    const schema = z.object({
      rentEntries: z.array(z.any()).optional().default([]),
      expenses: z.array(z.any()).optional().default([]),
      creditParts: z.array(z.any()).optional().default([]),
      readings: z.array(z.any()).optional().default([]),
    });
    const batch = schema.parse(req.body);
    const results = {
      rentEntries: { inserted: 0, skipped: 0, errors: [] },
      expenses: { inserted: 0, skipped: 0, errors: [] },
      creditParts: { inserted: 0, skipped: 0, errors: [] },
      readings: { inserted: 0, skipped: 0, errors: [] },
    };

    for (const r of batch.rentEntries) {
      try {
        if (r.clientId && (await RentEntry.exists({ clientId: r.clientId }))) {
          results.rentEntries.skipped++;
          continue;
        }
        const qty = Number(r.quantity);
        const rate = Number(r.rate);
        await RentEntry.create({
          clientId: r.clientId || undefined,
          date: r.date || todayStr(),
          vehicleId: r.vehicleId,
          partyId: r.partyId,
          driverId: r.driverId || null,
          billingMode: r.billingMode || 'per_hour',
          quantity: qty,
          rate,
          totalAmount: round2(qty * rate),
          location: r.location || undefined,
          notes: r.notes || 'Synced from offline mode',
          createdBy: req.user.id,
        });
        results.rentEntries.inserted++;
      } catch (err) {
        results.rentEntries.errors.push({ clientId: r.clientId, error: err.message });
      }
    }

    for (const e of batch.expenses) {
      try {
        if (e.clientId && (await Expense.exists({ clientId: e.clientId }))) {
          results.expenses.skipped++;
          continue;
        }
        await Expense.create({
          clientId: e.clientId || undefined,
          date: e.date || todayStr(),
          categoryKey: e.categoryKey || 'other',
          vehicleId: e.vehicleId || null,
          driverId: e.driverId || null,
          amount: round2(e.amount),
          paymentMode: e.paymentMode || 'cash',
          fuelLitres: e.fuelLitres ? Number(e.fuelLitres) : undefined,
          vendorName: e.vendorName || undefined,
          description: e.description || 'Synced from offline mode',
          createdBy: req.user.id,
        });
        results.expenses.inserted++;
      } catch (err) {
        results.expenses.errors.push({ clientId: e.clientId, error: err.message });
      }
    }

    for (const cp of batch.creditParts) {
      try {
        if (cp.clientId && (await CreditPart.exists({ clientId: cp.clientId }))) {
          results.creditParts.skipped++;
          continue;
        }
        const categoryKey = cp.categoryKey || 'spare_parts';
        let supplier = cp.supplierId ? await Supplier.findById(cp.supplierId) : null;
        if (!supplier && cp.shopName) {
          supplier = await findOrCreateSupplierByName(cp.shopName, categoryKey);
        }
        const billedAmount = cp.billedAmount != null ? round2(Number(cp.billedAmount)) : 0;
        const isBilled = billedAmount > 0;
        const date = cp.date || todayStr();
        const driverId = cp.driverId || req.user.driverId || null;

        let expenseId = null;
        if (isBilled) {
          const exp = await Expense.create({
            date,
            categoryKey,
            vehicleId: cp.vehicleId || null,
            driverId,
            amount: billedAmount,
            paymentMode: 'credit',
            fuelLitres: cp.fuelLitres ? Number(cp.fuelLitres) : undefined,
            vendorName: supplier?.name || cp.shopName,
            description: `${cp.itemDescription}${cp.fuelLitres ? ` (${cp.fuelLitres}L)` : ''}`,
            billNo: cp.billNo || undefined,
            createdBy: req.user.id,
          });
          expenseId = exp._id;
        }

        await CreditPart.create({
          clientId: cp.clientId || undefined,
          date,
          supplierId: supplier?._id || null,
          vehicleId: cp.vehicleId || null,
          driverId,
          shopName: supplier?.name || cp.shopName,
          categoryKey,
          itemDescription: cp.itemDescription,
          quantity: cp.quantity || (cp.fuelLitres ? `${cp.fuelLitres} L` : undefined),
          fuelLitres: cp.fuelLitres ? Number(cp.fuelLitres) : undefined,
          unitRate: cp.unitRate ? Number(cp.unitRate) : undefined,
          billPhotoUrl: cp.billPhotoUrl || undefined,
          isCashPurchase: isBilled && cp.isCashPurchase === true,
          paidNowAmount: isBilled && cp.isCashPurchase === true ? billedAmount : 0,
          expenseId,
          status: isBilled ? 'billed' : 'pending_bill',
          billedAmount: isBilled ? billedAmount : undefined,
          billNo: cp.billNo || undefined,
          billedDate: isBilled ? date : undefined,
          paymentMode: isBilled && cp.isCashPurchase === true ? (cp.paymentMode || 'cash') : undefined,
          notes: cp.notes || 'Synced from offline mode',
        });

        if (isBilled && cp.isCashPurchase === true && supplier) {
          await SupplierPayment.create({
            supplierId: supplier._id,
            date,
            amount: billedAmount,
            paymentMode: cp.paymentMode || 'cash',
            paidByName: req.user.name || undefined,
            referenceNo: cp.billNo || undefined,
            notes: 'ऑफलाइन सिंक नकद भुगतान',
            createdBy: req.user.id,
          });
        }
        results.creditParts.inserted++;
      } catch (err) {
        results.creditParts.errors.push({ clientId: cp.clientId, error: err.message });
      }
    }

    for (const rd of batch.readings) {
      try {
        if (rd.clientId && (await VehicleReading.exists({ clientId: rd.clientId }))) {
          results.readings.skipped++;
          continue;
        }
        const date = rd.date || todayStr();
        await VehicleReading.create({
          clientId: rd.clientId || undefined,
          vehicleId: rd.vehicleId,
          date,
          month: date.slice(0, 7),
          readingType: rd.readingType || 'daily',
          hoursReading: rd.hoursReading != null ? Number(rd.hoursReading) : undefined,
          kmReading: rd.kmReading != null ? Number(rd.kmReading) : undefined,
          notes: rd.notes || 'Synced from offline mode',
        });
        results.readings.inserted++;
      } catch (err) {
        results.readings.errors.push({ clientId: rd.clientId, error: err.message });
      }
    }

    await logAudit({
      user: req.user,
      action: 'OFFLINE_SYNC',
      entityType: 'sync',
      summary: 'Offline sync batch processed',
      newData: results,
    });

    res.json({ success: true, results });
  })
);

export default router;
