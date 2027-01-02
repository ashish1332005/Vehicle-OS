import { Router } from 'express';
import { RentEntry, Expense, ServiceLog, Vehicle, Driver, Setting } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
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
  return s?.value || 'Vehicle OS';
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
  authorize('owner', 'manager', 'operator'),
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
  authorize('owner', 'manager', 'operator'),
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
  authorize('owner', 'manager', 'operator'),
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

// GET /api/reports/profit-loss?from=&to=&vehicleId=&driverId=
router.get(
  '/profit-loss',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const { from, to } = defaultDateRange(req);
    const { format = 'json', vehicleId, driverId } = req.query;

    const rentFilter = { date: { $gte: from, $lte: to } };
    const expFilter = { date: { $gte: from, $lte: to } };
    if (vehicleId) {
      rentFilter.vehicleId = vehicleId;
      expFilter.vehicleId = vehicleId;
    }
    if (driverId) {
      rentFilter.driverId = driverId;
      expFilter.driverId = driverId;
    }

    const driverQuery = driverId
      ? { _id: driverId }
      : vehicleId
        ? { isActive: true, assignedVehicleId: vehicleId }
        : { isActive: true };
    const [rents, expenses, vehicles, drivers, businessName] = await Promise.all([
      RentEntry.find(rentFilter),
      Expense.find(expFilter),
      Vehicle.find(vehicleId ? { _id: vehicleId } : {}).sort({ name: 1 }),
      Driver.find(driverQuery),
      getBusinessName(),
    ]);

    const totalRentIncome = round2(rents.reduce((s, r) => s + Number(r.totalAmount || 0), 0));
    const totalExpenses = round2(expenses.reduce((s, e) => s + Number(e.amount || 0), 0));
    const totalDiscount = round2(rents.reduce((s, r) => s + Number(r.discountAmount || 0), 0));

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
      const monthStart = `${m}-01`;
      const daysInM = salaries[0]?.daysInMonth || 30;
      const monthEnd = `${m}-${String(daysInM).padStart(2, '0')}`;
      const effStart = from > monthStart ? from : monthStart;
      const effEnd = to < monthEnd ? to : monthEnd;
      const overlapDays = Math.max(
        0,
        Math.round((new Date(`${effEnd}T00:00:00Z`) - new Date(`${effStart}T00:00:00Z`)) / 86400000) + 1
      );
      const ratio = Math.min(1, overlapDays / daysInM);
      totalDriverSalary += salaries.reduce((s, x) => s + (x.salaryType === 'fixed_monthly' ? x.grossEarned * ratio : x.grossEarned), 0);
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
      summary: { totalRentIncome, totalExpenses, totalDriverSalary, totalDiscount, netProfit },
      vehicleBreakdown,
      categoryBreakdown,
    };

    if (format === 'pdf') return streamProfitLossPdf(res, payload);
    res.json({ success: true, data: payload });
  })
);

// GET /api/reports/export-csv?from=YYYY-MM-DD&to=YYYY-MM-DD (UTF-8 BOM for Excel Hindi support)
router.get(
  '/export-csv',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const { from, to } = defaultDateRange(req);
    const [rents, expenses] = await Promise.all([
      RentEntry.find({ date: { $gte: from, $lte: to } })
        .populate('vehicleId', 'name')
        .populate('partyId', 'name village mobile')
        .populate('driverId', 'name')
        .sort({ date: 1 }),
      Expense.find({ date: { $gte: from, $lte: to } })
        .populate('vehicleId', 'name')
        .sort({ date: 1 }),
    ]);

    const esc = (v) => `"${String(v ?? '').replace(/"/g, '""')}"`;
    const lines = [
      ['Date', 'Type', 'Party/Vendor', 'Vehicle', 'Driver', 'Mode', 'Original Amount', 'Discount', 'Final Amount', 'Notes'].map(esc).join(','),
    ];

    for (const r of rents) {
      lines.push(
        [
          r.date,
          'Rent (Income)',
          r.partyId?.name || '',
          r.vehicleId?.name || '',
          r.driverId?.name || '',
          r.billingMode,
          r.originalAmount ?? r.totalAmount,
          r.discountAmount || 0,
          r.totalAmount,
          r.discountReason || r.notes || '',
        ]
          .map(esc)
          .join(',')
      );
    }

    for (const e of expenses) {
      lines.push(
        [
          e.date,
          `Expense (${e.categoryKey})`,
          e.vendorName || '',
          e.vehicleId?.name || 'General',
          '',
          e.paymentMode,
          e.amount,
          0,
          -Math.abs(Number(e.amount || 0)),
          e.description || '',
        ]
          .map(esc)
          .join(',')
      );
    }

    const csv = '\uFEFF' + lines.join('\r\n');
    res.setHeader('Content-Type', 'text/csv; charset=utf-8');
    res.setHeader('Content-Disposition', `attachment; filename="vehicle-os-${from}-to-${to}.csv"`);
    res.send(csv);
  })
);

export default router;
