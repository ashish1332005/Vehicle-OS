import { Router } from 'express';
import mongoose from 'mongoose';
import { z } from 'zod';
import {
  RentEntry,
  Expense,
  CreditPart,
  VehicleReading,
  Supplier,
  SupplierPayment,
  TimerSession,
  Party,
  Payment,
  CashHandover,
} from '../models/index.js';
import { authenticate } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { findOrCreateSupplierByName } from './suppliers.js';
import { allocateBillNumberForYear, allocateReceiptNumberForYear, computeBillSettlement, markAutoAttendance } from './timers.js';
import { reconcilePartyTimers } from './parties.js';
import { calculatePerMinuteAmount, formatMinutesToHHMM, round2, todayStr } from '../utils/helpers.js';

const router = Router();

function istDateFromIso(iso) {
  if (!iso) return todayStr();
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return todayStr();
  const ist = new Date(d.getTime() + 5.5 * 60 * 60 * 1000);
  const y = ist.getUTCFullYear();
  const m = String(ist.getUTCMonth() + 1).padStart(2, '0');
  const day = String(ist.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function sumWorkSlotsMins(slots, type) {
  let ms = 0;
  for (const s of slots || []) {
    if (s.type !== type || !s.startTime || !s.endTime) continue;
    const diff = new Date(s.endTime).getTime() - new Date(s.startTime).getTime();
    if (diff > 0) ms += diff;
  }
  return Math.round(ms / 60000);
}

// POST /api/sync/batch - Idempotent Offline Mode Auto-Sync via clientId (preserves ORIGINAL device timestamps!)
router.post(
  '/batch',
  authenticate,
  asyncHandler(async (req, res) => {
    const schema = z.object({
      timerSessions: z.array(z.any()).optional().default([]),
      rentEntries: z.array(z.any()).optional().default([]),
      expenses: z.array(z.any()).optional().default([]),
      creditParts: z.array(z.any()).optional().default([]),
      readings: z.array(z.any()).optional().default([]),
      handovers: z.array(z.any()).optional().default([]),
      receipts: z.array(z.any()).optional().default([]),
    });
    const batch = schema.parse(req.body);
    const results = {
      timerSessions: { inserted: 0, skipped: 0, errors: [] },
      rentEntries: { inserted: 0, skipped: 0, errors: [] },
      expenses: { inserted: 0, skipped: 0, errors: [] },
      creditParts: { inserted: 0, skipped: 0, errors: [] },
      readings: { inserted: 0, skipped: 0, errors: [] },
      handovers: { inserted: 0, skipped: 0, errors: [] },
      receipts: { inserted: 0, skipped: 0, errors: [] },
    };

    // 0. Full Offline TimerSessions (START -> BREAK -> RESUME -> GPS -> STOP -> SETTLE with ORIGINAL 8:00 AM timestamps!)
    for (const ts of batch.timerSessions) {
      try {
        if (ts.clientId) {
          let existingTs = await TimerSession.findOne({ clientId: ts.clientId });
          if (!existingTs && mongoose.Types.ObjectId.isValid(ts.clientId)) {
            existingTs = await TimerSession.findById(ts.clientId);
          }
          if (existingTs) {
            const wasStillActive = existingTs.status === 'running' || existingTs.status === 'paused';
            const incomingStatus = ts.paymentStatus || 'unpaid';
            const needsClose = wasStillActive && Boolean(ts.endTime || ts.status === 'completed' || ts.status === 'billed');
            const needsSettle =
              (existingTs.paymentStatus === 'unpaid' || existingTs.paymentStatus === 'due') &&
              incomingStatus !== 'unpaid';

            if (needsClose || needsSettle) {
              if (needsClose) {
                const slots = Array.isArray(ts.workSlots) && ts.workSlots.length > 0 ? ts.workSlots : existingTs.workSlots;
                existingTs.workSlots = slots;
                existingTs.endTime = ts.endTime || new Date().toISOString();
                existingTs.totalWorkMinutes =
                  ts.totalWorkMinutes != null ? Number(ts.totalWorkMinutes) : sumWorkSlotsMins(slots, 'work');
                existingTs.totalBreakMinutes =
                  ts.totalBreakMinutes != null ? Number(ts.totalBreakMinutes) : sumWorkSlotsMins(slots, 'break');
                existingTs.durationMinutes = existingTs.totalWorkMinutes;
                existingTs.durationHours = round2(existingTs.totalWorkMinutes / 60);
                if (ts.endLat != null) existingTs.endLat = Number(ts.endLat);
                if (ts.endLng != null) existingTs.endLng = Number(ts.endLng);
                existingTs.status = incomingStatus !== 'unpaid' ? 'billed' : 'completed';
              }

              const disc = Math.max(0, round2(Number(ts.discountAmount || 0)));
              const mins = existingTs.totalWorkMinutes || existingTs.durationMinutes || 0;
              const isTrip = existingTs.billingMode === 'per_trip';
              const summary = computeBillSettlement({
                billingMode: existingTs.billingMode,
                durationMinutes: mins,
                tripsCount: existingTs.tripsCount || 1,
                baseRate: existingTs.rate || 0,
                maxRate: existingTs.maxRate || existingTs.rate || 0,
                flatDiscount: disc,
                paymentStatus: incomingStatus !== 'unpaid' ? incomingStatus : 'due',
                paidAmount: Number(ts.paidAmount || 0),
                paymentMode: ts.paidMode || null,
              });
              existingTs.discountAmount = summary.totalDiscount;
              existingTs.finalAmount = summary.finalAmount;
              if (incomingStatus !== 'unpaid') {
                existingTs.paymentStatus = incomingStatus;
                existingTs.paidAmount = summary.effectivePaid;
                existingTs.paidMode = summary.paidMode;
                existingTs.settledAt = ts.settledAt || new Date().toISOString();
                existingTs.status = 'billed';
              }
              if (ts.customerName) existingTs.customerName = ts.customerName;
              if (ts.customerMobile) existingTs.customerMobile = ts.customerMobile;
              if (ts.customerVillage) existingTs.customerVillage = ts.customerVillage;

              const workDate = istDateFromIso(existingTs.startTime);
              if (existingTs.rentEntryId) {
                await RentEntry.findByIdAndUpdate(existingTs.rentEntryId, {
                  quantity: isTrip ? existingTs.tripsCount || 1 : mins,
                  discountAmount: summary.totalDiscount,
                  totalAmount: summary.finalAmount,
                });
              } else if (existingTs.partyId && (isTrip || mins >= 1 || summary.finalAmount > 0)) {
                const rent = await RentEntry.create({
                  date: workDate,
                  vehicleId: existingTs.vehicleId,
                  partyId: existingTs.partyId,
                  driverId: existingTs.driverId,
                  billingMode: existingTs.billingMode,
                  items: [
                    {
                      itemType: isTrip ? 'per_trip' : 'jcb_minute',
                      label: isTrip ? 'Trip' : formatMinutesToHHMM(mins),
                      quantity: isTrip ? existingTs.tripsCount || 1 : mins,
                      rate: isTrip ? summary.effectiveRate : round2(summary.effectiveRate / 60),
                      amount: summary.finalAmount,
                    },
                  ],
                  quantity: isTrip ? existingTs.tripsCount || 1 : mins,
                  rate: summary.effectiveRate,
                  discountAmount: summary.totalDiscount,
                  totalAmount: summary.finalAmount,
                  createdBy: req.user.id,
                });
                existingTs.rentEntryId = rent._id;
              }
              await existingTs.save();

              if (existingTs.partyId && summary.effectivePaid > 0 && needsSettle) {
                const { receiptYear, receiptNo } = await allocateReceiptNumberForYear(workDate);
                await Payment.create({
                  receiptYear,
                  receiptNo,
                  date: workDate,
                  partyId: existingTs.partyId,
                  amount: summary.effectivePaid,
                  paymentMode: summary.paidMode || 'cash',
                  narration: 'ऑफलाइन बिल सेटलमेंट',
                  notes: 'ऑफलाइन बिल सेटलमेंट',
                  linkedTimerIds: [existingTs._id],
                  collectedByDriverId: existingTs.driverId || req.user.driverId || null,
                  createdBy: req.user.id,
                });
                await reconcilePartyTimers(existingTs.partyId);
              }
              results.timerSessions.inserted++;
              continue;
            }
            results.timerSessions.skipped++;
            continue;
          }
        }
        const startTime = ts.startTime || new Date().toISOString();
        const endTime = ts.endTime || null;
        const slots = Array.isArray(ts.workSlots) && ts.workSlots.length > 0
          ? ts.workSlots
          : [{ type: 'work', startTime, ...(endTime ? { endTime } : {}) }];
        const workMins = ts.totalWorkMinutes != null ? Number(ts.totalWorkMinutes) : sumWorkSlotsMins(slots, 'work');
        const breakMins = ts.totalBreakMinutes != null ? Number(ts.totalBreakMinutes) : sumWorkSlotsMins(slots, 'break');
        const workDate = istDateFromIso(startTime);

        // Auto-resolve/create Party
        let partyId = ts.partyId || null;
        if (!partyId && (ts.customerName || ts.customerMobile)) {
          const digits = String(ts.customerMobile || '').replace(/\D/g, '');
          let p = digits.length >= 10
            ? await Party.findOne({ mobile: { $regex: new RegExp(`${digits.slice(-10)}$`) } })
            : null;
          if (!p && ts.customerName) {
            p = await Party.findOne({ name: { $regex: new RegExp(`^${String(ts.customerName).trim().replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}$`, 'i') } });
          }
          if (!p) {
            p = await Party.create({
              name: String(ts.customerName || '').trim() || `ग्राहक (${digits.slice(-4)})`,
              mobile: ts.customerMobile || undefined,
              village: ts.customerVillage || undefined,
              openingBalance: 0,
            });
          }
          partyId = p._id;
        }

        const { billYear, serialNo, billCode } = await allocateBillNumberForYear(startTime);
        const billingMode = ts.billingMode || 'per_hour';
        const isTrip = billingMode === 'per_trip';
        const tripsCount = Math.max(1, Number(ts.tripsCount || 1));
        const rate = Number(ts.rate || 0);
        const maxRate = Number(ts.maxRate || rate || 0);
        const paymentStatus = ts.paymentStatus || 'unpaid';

        const summary = computeBillSettlement({
          billingMode,
          durationMinutes: workMins,
          tripsCount,
          baseRate: rate,
          maxRate,
          flatDiscount: Number(ts.discountAmount || 0),
          paymentStatus: paymentStatus === 'unpaid' ? 'due' : paymentStatus,
          paidAmount: Number(ts.paidAmount || 0),
          paymentMode: ts.paidMode || null,
        });

        let rentEntryId = null;
        if (endTime && partyId && (isTrip || workMins >= 1 || summary.finalAmount > 0)) {
          const rent = await RentEntry.create({
            clientId: ts.clientId ? `rent_${ts.clientId}` : undefined,
            date: workDate,
            vehicleId: ts.vehicleId,
            partyId,
            driverId: ts.driverId || req.user.driverId || null,
            billingMode,
            items: [
              {
                itemType: isTrip ? 'per_trip' : 'jcb_minute',
                label: isTrip ? 'Trip' : formatMinutesToHHMM(workMins),
                quantity: isTrip ? tripsCount : workMins,
                rate: isTrip ? summary.effectiveRate : round2(summary.effectiveRate / 60),
                amount: summary.finalAmount,
              },
            ],
            quantity: isTrip ? tripsCount : workMins,
            rate: summary.effectiveRate,
            originalAmount: summary.totalDiscount > 0 ? summary.grossAmount : undefined,
            discountAmount: summary.totalDiscount,
            totalAmount: summary.finalAmount,
            startReading: ts.startReadingHours ?? undefined,
            endReading: ts.endReadingHours ?? undefined,
            location: ts.location || undefined,
            notes: ts.notes || `Offline Sync (${billCode}): ${formatMinutesToHHMM(workMins)}`,
            createdBy: req.user.id,
          });
          rentEntryId = rent._id;
        }

        if (summary.effectivePaid > 0 && partyId) {
          const payDate = istDateFromIso(ts.settledAt || endTime || startTime);
          const { receiptYear, receiptNo } = await allocateReceiptNumberForYear(payDate);
          await Payment.create({
            clientId: ts.clientId ? `pay_${ts.clientId}` : undefined,
            receiptYear,
            receiptNo,
            date: payDate,
            partyId,
            amount: summary.effectivePaid,
            paymentMode: summary.paidMode || 'cash',
            collectedByDriverId:
              summary.paidMode === 'cash' ? (ts.driverId || req.user.driverId || null) : null,
            narration: ts.notes || `ऑफलाइन बिल सेटलमेंट (${billCode})`,
            notes: `ऑफलाइन बिल सेटलमेंट (${billCode})`,
            createdBy: req.user.id,
          });
        }

        await markAutoAttendance(ts.driverId || req.user.driverId, startTime);

        await TimerSession.create({
          clientId: ts.clientId || undefined,
          billYear,
          serialNo,
          billCode,
          vehicleId: ts.vehicleId,
          driverId: ts.driverId || req.user.driverId,
          partyId,
          workName: ts.workName || undefined,
          startTime,
          endTime: endTime || undefined,
          workSlots: slots,
          totalWorkMinutes: workMins,
          totalBreakMinutes: breakMins,
          durationMinutes: workMins,
          durationHours: round2(workMins / 60),
          tripsCount,
          startReadingHours: ts.startReadingHours ?? undefined,
          endReadingHours: ts.endReadingHours ?? undefined,
          billingMode,
          rate: summary.effectiveRate,
          maxRate,
          isLowerRate: summary.totalDiscount > 0,
          discountAmount: summary.totalDiscount,
          status: endTime ? (rentEntryId ? 'billed' : 'completed') : (ts.status || 'running'),
          customerName: ts.customerName || undefined,
          customerVillage: ts.customerVillage || undefined,
          customerMobile: ts.customerMobile || undefined,
          customerPhotoUrl: ts.customerPhotoUrl || undefined,
          meterPhotoUrl: ts.meterPhotoUrl || undefined,
          paymentStatus,
          paidAmount: summary.effectivePaid,
          paidMode: summary.paidMode,
          settledAt: ts.settledAt || (paymentStatus !== 'unpaid' ? (endTime || startTime) : undefined),
          rentEntryId,
          startLat: ts.startLat ?? undefined,
          startLng: ts.startLng ?? undefined,
          endLat: ts.endLat ?? undefined,
          endLng: ts.endLng ?? undefined,
          lastPingAt: ts.lastPingAt || endTime || startTime,
          locationHistory: Array.isArray(ts.locationHistory) ? ts.locationHistory : [],
          notes: ts.notes || undefined,
        });
        results.timerSessions.inserted++;
      } catch (err) {
        results.timerSessions.errors.push({ clientId: ts.clientId, error: err.message });
      }
    }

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
        if (supplier && cp.lat != null && cp.lng != null && (supplier.lat == null || supplier.lng == null)) {
          supplier.lat = Number(cp.lat);
          supplier.lng = Number(cp.lng);
          await supplier.save();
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

    // Offline Cash Handovers (Driver -> Owner/Family)
    for (const ho of batch.handovers) {
      try {
        if (ho.clientId && (await CashHandover.exists({ clientId: ho.clientId }))) {
          results.handovers.skipped++;
          continue;
        }
        const drvId = req.user.role === 'driver' ? (req.user.driverId || ho.driverId) : ho.driverId;
        if (!drvId || Number(ho.amount || 0) <= 0) continue;
        await CashHandover.create({
          clientId: ho.clientId || undefined,
          date: ho.date || todayStr(),
          driverId: drvId,
          amount: round2(Number(ho.amount || 0)),
          receiverName: ho.receiverName || 'Owner / Admin',
          receiverRelation: ho.receiverRelation || 'Owner',
          verificationMethod: ho.verificationMethod || 'manual',
          notes: ho.notes || 'ऑफलाइन कैश जमा',
          createdBy: req.user.id,
        });
        results.handovers.inserted++;
      } catch (err) {
        results.handovers.errors.push({ clientId: ho.clientId, error: err.message });
      }
    }

    // Offline Cash/UPI Receipt Vouchers (preserves original collection date + FIFO reconciles party bills!)
    for (const rc of batch.receipts) {
      try {
        if (rc.clientId && (await Payment.exists({ clientId: rc.clientId }))) {
          results.receipts.skipped++;
          continue;
        }
        const date = rc.date || todayStr();
        const { receiptYear, receiptNo } = await allocateReceiptNumberForYear(date);
        const collectorDriverId = req.user.role === 'driver' ? (req.user.driverId || null) : (rc.collectedByDriverId || null);
        await Payment.create({
          clientId: rc.clientId || undefined,
          receiptYear,
          receiptNo,
          date,
          partyId: rc.partyId,
          amount: round2(Number(rc.amount || 0)),
          paymentMode: rc.paymentMode || 'cash',
          narration: rc.narration || rc.notes || 'ऑफलाइन रसीद वसूली',
          notes: rc.narration || rc.notes || 'ऑफलाइन रसीद वसूली',
          linkedTimerIds: Array.isArray(rc.linkedTimerIds) ? rc.linkedTimerIds : [],
          collectedByDriverId: collectorDriverId,
          createdBy: req.user.id,
        });
        if (rc.partyId) {
          await reconcilePartyTimers(rc.partyId);
        }
        results.receipts.inserted++;
      } catch (err) {
        results.receipts.errors.push({ clientId: rc.clientId, error: err.message });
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
