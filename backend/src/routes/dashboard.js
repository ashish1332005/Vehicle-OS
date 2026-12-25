import { Router } from 'express';
import {
  RentEntry,
  Expense,
  Party,
  Payment,
  Driver,
  Vehicle,
  TimerSession,
  CreditPart,
  CashHandover,
} from '../models/index.js';
import { authenticate } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { currentMonthStr, getMonthRange, round2, todayStr } from '../utils/helpers.js';
import { calculateDriverSalaryForMonth } from './drivers.js';
import { collectAllAlerts } from './alerts.js';

const router = Router();

// GET /api/dashboard/day-ledger?date=YYYY-MM-DD - Complete KhataBook Day Summary
router.get(
  '/day-ledger',
  authenticate,
  asyncHandler(async (req, res) => {
    const date = String(req.query.date || todayStr());
    const dayStartIso = new Date(`${date}T00:00:00+05:30`).toISOString();
    const dayEndIso = new Date(`${date}T23:59:59.999+05:30`).toISOString();
    const [rents, expenses, payments, timers, handovers] = await Promise.all([
      RentEntry.find({ date }).populate('vehicleId', 'name registrationNo').populate('partyId', 'name village mobile').populate('driverId', 'name fatherName mobile photoUrl'),
      Expense.find({ date }).populate('vehicleId', 'name').populate('driverId', 'name'),
      Payment.find({ date }).populate('partyId', 'name village'),
      TimerSession.find({ startTime: { $gte: dayStartIso, $lte: dayEndIso } })
        .populate('vehicleId', 'name registrationNo')
        .populate('driverId', 'name fatherName mobile photoUrl')
        .populate('partyId', 'name mobile village')
        .sort({ startTime: 1 }),
      CashHandover.find({ date }).populate('driverId', 'name mobile'),
    ]);

    const totalIncome = round2(rents.reduce((s, r) => s + Number(r.totalAmount || 0), 0));
    const totalExpenses = round2(expenses.reduce((s, e) => s + Number(e.amount || 0), 0));
    const totalReceived = round2(payments.reduce((s, p) => s + Number(p.amount || 0), 0));
    const totalHandovers = round2(handovers.reduce((s, h) => s + Number(h.amount || 0), 0));
    const netProfit = round2(totalIncome - totalExpenses);

    // Group day activity cleanly by Driver for Calendar -> Driver Cards -> Customer Drill-Down
    const drvMap = new Map();
    const ensureDriver = (dObj) => {
      if (!dObj) return null;
      const id = String(dObj._id || dObj.id || dObj);
      if (!drvMap.has(id)) {
        drvMap.set(id, {
          driverId: id,
          driverName: dObj.name || 'Driver',
          fatherName: dObj.fatherName || null,
          mobile: dObj.mobile || null,
          photoUrl: dObj.photoUrl || null,
          vehicles: new Set(),
          workMinutes: 0,
          breakMinutes: 0,
          jobCount: 0,
          income: 0,
          expenses: 0,
          discount: 0,
          cashDeposited: 0,
        });
      }
      return drvMap.get(id);
    };

    for (const t of timers) {
      const entry = ensureDriver(t.driverId);
      if (!entry) continue;
      if (t.vehicleId?.name) entry.vehicles.add(t.vehicleId.name);
      entry.jobCount += 1;
      entry.workMinutes += Number(t.totalWorkMinutes || t.durationMinutes || 0);
      entry.breakMinutes += Number(t.totalBreakMinutes || 0);
      entry.discount = round2(entry.discount + Number(t.discountAmount || 0));
    }
    for (const r of rents) {
      const entry = ensureDriver(r.driverId);
      if (!entry) continue;
      if (r.vehicleId?.name) entry.vehicles.add(r.vehicleId.name);
      entry.income = round2(entry.income + Number(r.totalAmount || 0));
    }
    for (const e of expenses) {
      const entry = ensureDriver(e.driverId);
      if (!entry) continue;
      entry.expenses = round2(entry.expenses + Number(e.amount || 0));
    }
    for (const h of handovers) {
      const entry = ensureDriver(h.driverId);
      if (!entry) continue;
      entry.cashDeposited = round2(entry.cashDeposited + Number(h.amount || 0));
    }

    const driverSummaries = Array.from(drvMap.values()).map((d) => ({
      ...d,
      vehicles: Array.from(d.vehicles),
    }));

    res.json({
      success: true,
      date,
      summary: { totalIncome, totalExpenses, totalReceived, totalHandovers, netProfit },
      driverSummaries,
      rents: rents.map((r) => r.toJSON()),
      expenses: expenses.map((e) => e.toJSON()),
      payments: payments.map((p) => p.toJSON()),
      timers: timers.map((t) => t.toJSON()),
      handovers: handovers.map((h) => h.toJSON()),
    });
  })
);

// GET /api/dashboard
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const today = todayStr();
    const month = req.query.month || currentMonthStr();
    const { start, end } = getMonthRange(month);

    const [
      rentTodayDocs,
      rentMonthDocs,
      expenseMonthDocs,
      allParties,
      allRents,
      allPayments,
      drivers,
      totalVehicles,
      activeTimers,
      pendingCreditParts,
      alerts,
      recentRentDocs,
    ] = await Promise.all([
      RentEntry.find({ date: today }).select('totalAmount'),
      RentEntry.find({ date: { $gte: start, $lte: end } }).select('totalAmount'),
      Expense.find({ date: { $gte: start, $lte: end } }).select('amount'),
      Party.find().select('openingBalance'),
      RentEntry.find().select('totalAmount'),
      Payment.find().select('amount'),
      Driver.find({ isActive: true }),
      Vehicle.countDocuments({ status: { $ne: 'inactive' } }),
      TimerSession.countDocuments({ status: 'running' }),
      CreditPart.countDocuments({ status: 'pending_bill' }),
      collectAllAlerts(req.user.language || 'hi'),
      RentEntry.find()
        .populate('vehicleId', 'name')
        .populate('partyId', 'name')
        .sort({ date: -1, createdAt: -1 })
        .limit(5),
    ]);

    const partyOpening = allParties.reduce((s, p) => s + Number(p.openingBalance || 0), 0);
    const totalRentAll = allRents.reduce((s, r) => s + Number(r.totalAmount || 0), 0);
    const totalPaidAll = allPayments.reduce((s, p) => s + Number(p.amount || 0), 0);
    const pendingFromParties = round2(Math.max(0, partyOpening + totalRentAll - totalPaidAll));

    const salarySummaries = await Promise.all(drivers.map((d) => calculateDriverSalaryForMonth(d, month)));
    const driverSalaryPending = round2(salarySummaries.reduce((s, x) => s + Math.max(0, x.netPayable), 0));

    const recentRent = recentRentDocs.map((doc) => {
      const r = doc.toJSON();
      return {
        id: r.id,
        date: r.date,
        totalAmount: r.totalAmount,
        billingMode: r.billingMode,
        quantity: r.quantity,
        vehicleName: r.vehicleId?.name || null,
        partyName: r.partyId?.name || null,
      };
    });

    res.json({
      success: true,
      data: {
        date: today,
        month,
        cards: {
          rentEarnedToday: round2(rentTodayDocs.reduce((s, r) => s + Number(r.totalAmount || 0), 0)),
          rentEarnedTodayCount: rentTodayDocs.length,
          rentThisMonth: round2(rentMonthDocs.reduce((s, r) => s + Number(r.totalAmount || 0), 0)),
          monthExpenses: round2(expenseMonthDocs.reduce((s, e) => s + Number(e.amount || 0), 0)),
          monthExpensesCount: expenseMonthDocs.length,
          pendingFromParties,
          driverSalaryPending,
          totalVehicles,
          totalDrivers: drivers.length,
          activeTimers,
          pendingCreditParts,
          alertsCount: alerts.length,
        },
        quickAddOptions: ['vehicle', 'team', 'party', 'category'],
        topAlerts: alerts.slice(0, 6),
        recentRent,
      },
    });
  })
);

export default router;
