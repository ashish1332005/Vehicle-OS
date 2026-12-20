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
} from '../models/index.js';
import { authenticate } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { currentMonthStr, getMonthRange, round2, todayStr } from '../utils/helpers.js';
import { calculateDriverSalaryForMonth } from './drivers.js';
import { collectAllAlerts } from './alerts.js';

const router = Router();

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
