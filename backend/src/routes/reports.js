import { Router } from 'express';
import { RentEntry, Expense, ServiceLog, Vehicle, Driver, Setting } from '../models/index.js';
import { authenticate } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { getMonthRange, round2, todayStr } from '../utils/helpers.js';
import { calculateDriverSalaryForMonth } from './drivers.js';
import {
  streamExpenseReportPdf,
  streamProfitLossPdf,
  streamRentReportPdf,
  streamServiceHistoryPdf,
} from '../utils/pdfGenerator.js';

const router = Router();

async function getBusinessName() {
  const s = await Setting.findOne({ key: 'business_name' });
  return s?.value || 'Shree Ganesh Earthmovers';
}

function defaultDateRange(req) {
  const { start } = getMonthRange();
  return {
    from: req.query.from || start,
    to: req.query.to || todayStr(),
  };
}

// GET /api/reports/rent
router.get(
  '/rent',
  authenticate,
  asyncHandler(async (req, res) => {
    const { from, to } = defaultDateRange(req);
    const { vehicleId, partyId, format = 'json' } = req.query;
    const filter = { date: { $gte: from, $lte: to } };
    if (vehicleId) filter.vehicleId = vehicleId;
    if (partyId) filter.partyId = partyId;

    const docs = await RentEntry.find(filter)
      .populate('vehicleId', 'name registrationNo')
      .populate('partyId', 'name village')
      .sort({ date: -1, createdAt: -1 });

    const entries = docs.map((doc) => {
      const r = doc.toJSON();
      return {
        ...r,
        vehicleName: r.vehicleId?.name || '-',
        registrationNo: r.vehicleId?.registrationNo || '',
        partyName: r.partyId?.name || '-',
        partyVillage: r.partyId?.village || '',
      };
    });

    const summary = {
      count: entries.length,
      totalRent: round2(entries.reduce((s, e) => s + Number(e.totalAmount || 0), 0)),
      totalQuantity: round2(entries.reduce((s, e) => s + Number(e.quantity || 0), 0)),
    };
    const payload = { from, to, businessName: await getBusinessName(), summary, entries };
    if (format === 'pdf') return streamRentReportPdf(res, payload);
    res.json({ success: true, data: payload });
  })
);

// GET /api/reports/expenses
router.get(
  '/expenses',
  authenticate,
  asyncHandler(async (req, res) => {
    const { from, to } = defaultDateRange(req);
    const { vehicleId, categoryKey, format = 'json' } = req.query;
    const filter = { date: { $gte: from, $lte: to } };
    if (vehicleId) filter.vehicleId = vehicleId;
    if (categoryKey) filter.categoryKey = categoryKey;

    const docs = await Expense.find(filter)
      .populate('vehicleId', 'name registrationNo')
      .sort({ date: -1, createdAt: -1 });

    const entries = docs.map((doc) => {
      const e = doc.toJSON();
      return {
        ...e,
        vehicleName: e.vehicleId?.name || 'General',
        registrationNo: e.vehicleId?.registrationNo || '',
      };
    });

    const summary = {
      count: entries.length,
      totalExpense: round2(entries.reduce((s, e) => s + Number(e.amount || 0), 0)),
      totalFuelLitres: round2(entries.reduce((s, e) => s + Number(e.fuelLitres || 0), 0)),
    };
    const payload = { from, to, businessName: await getBusinessName(), summary, entries };
    if (format === 'pdf') return streamExpenseReportPdf(res, payload);
    res.json({ success: true, data: payload });
  })
);

// GET /api/reports/service-history
router.get(
  '/service-history',
  authenticate,
  asyncHandler(async (req, res) => {
    const { vehicleId, format = 'json' } = req.query;
    const vehicle = vehicleId ? await Vehicle.findById(vehicleId) : null;
    const filter = vehicleId ? { vehicleId } : {};
    const docs = await ServiceLog.find(filter)
      .populate('vehicleId', 'name registrationNo')
      .sort({ date: -1, createdAt: -1 });

    const logs = docs.map((doc) => {
      const l = doc.toJSON();
      return {
        ...l,
        vehicleName: l.vehicleId?.name || '-',
        registrationNo: l.vehicleId?.registrationNo || '',
      };
    });

    const payload = {
      businessName: await getBusinessName(),
      vehicle: vehicle ? vehicle.toJSON() : null,
      logs,
    };
    if (format === 'pdf') return streamServiceHistoryPdf(res, payload);
    res.json({ success: true, data: payload });
  })
);

// GET /api/reports/profit-loss
router.get(
  '/profit-loss',
  authenticate,
  asyncHandler(async (req, res) => {
    const { from, to } = defaultDateRange(req);
    const { format = 'json' } = req.query;

    const [rents, expenses, vehicles, drivers, businessName] = await Promise.all([
      RentEntry.find({ date: { $gte: from, $lte: to } }),
      Expense.find({ date: { $gte: from, $lte: to } }),
      Vehicle.find().sort({ name: 1 }),
      Driver.find({ isActive: true }),
      getBusinessName(),
    ]);

    const totalRentIncome = round2(rents.reduce((s, r) => s + Number(r.totalAmount || 0), 0));
    const totalExpenses = round2(expenses.reduce((s, e) => s + Number(e.amount || 0), 0));

    const months = new Set();
    const cursor = new Date(from.slice(0, 7) + '-01T00:00:00');
    const endDate = new Date(to.slice(0, 7) + '-01T00:00:00');
    while (cursor <= endDate) {
      months.add(`${cursor.getFullYear()}-${String(cursor.getMonth() + 1).padStart(2, '0')}`);
      cursor.setMonth(cursor.getMonth() + 1);
    }

    let totalDriverSalary = 0;
    for (const m of months) {
      const salaries = await Promise.all(drivers.map((d) => calculateDriverSalaryForMonth(d, m)));
      totalDriverSalary += salaries.reduce((s, x) => s + x.grossEarned, 0);
    }
    totalDriverSalary = round2(totalDriverSalary);
    const netProfit = round2(totalRentIncome - (totalExpenses + totalDriverSalary));

    const vehicleBreakdown = vehicles.map((v) => {
      const vId = String(v._id);
      const inc = round2(rents.filter((r) => String(r.vehicleId) === vId).reduce((s, r) => s + Number(r.totalAmount || 0), 0));
      const exp = round2(expenses.filter((e) => String(e.vehicleId) === vId).reduce((s, e) => s + Number(e.amount || 0), 0));
      return {
        vehicleId: vId,
        vehicleName: v.name,
        registrationNo: v.registrationNo,
        rentIncome: inc,
        expenses: exp,
        netProfit: round2(inc - exp),
      };
    });

    const catMap = new Map();
    for (const e of expenses) {
      const cur = catMap.get(e.categoryKey) || { categoryKey: e.categoryKey, count: 0, totalAmount: 0 };
      cur.count += 1;
      cur.totalAmount = round2(cur.totalAmount + Number(e.amount || 0));
      catMap.set(e.categoryKey, cur);
    }
    const categoryBreakdown = Array.from(catMap.values()).sort((a, b) => b.totalAmount - a.totalAmount);

    const payload = {
      from,
      to,
      businessName,
      summary: { totalRentIncome, totalExpenses, totalDriverSalary, netProfit },
      vehicleBreakdown,
      categoryBreakdown,
    };

    if (format === 'pdf') return streamProfitLossPdf(res, payload);
    res.json({ success: true, data: payload });
  })
);

export default router;
