import { Router } from 'express';
import { z } from 'zod';
import { Driver, User, Attendance, DriverAdvance, TimerSession, RentEntry, Expense, CashHandover, Payment, CreditPart } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { moveToTrash } from '../utils/trash.js';
import { attachFallbackBillPhotos } from './suppliers.js';
import { currentMonthStr, daysUntil, getMonthRange, round2, todayStr } from '../utils/helpers.js';

const router = Router();

const driverSchema = z.object({
  name: z.string().min(1),
  fatherName: z.string().nullable().optional(),
  photoUrl: z.string().nullable().optional(),
  mobile: z.string().nullable().optional(),
  salaryType: z.enum(['fixed_monthly', 'daily_rate']).default('fixed_monthly'),
  salaryAmount: z.number().min(0).default(0),
  licenseNo: z.string().nullable().optional(),
  licenseExpiry: z.string().nullable().optional(),
  assignedVehicleId: z.string().nullable().optional(),
  allowedVehicleIds: z.array(z.string()).optional(),
  joiningDate: z.string().nullable().optional(),
  isActive: z.boolean().default(true),
  notes: z.string().nullable().optional(),
});

export async function calculateDriverSalaryForMonth(driver, monthStr) {
  const { start, end, daysInMonth, month } = getMonthRange(monthStr);
  const dId = driver._id || driver.id;
  const [attendanceRows, advRows, rentRows, expenseRows, handoverRows] = await Promise.all([
    Attendance.find({ driverId: dId, date: { $gte: start, $lte: end } }),
    DriverAdvance.find({ driverId: dId, date: { $gte: start, $lte: end } }),
    RentEntry.find({ driverId: dId, date: { $gte: start, $lte: end } }).select('totalAmount discountAmount'),
    Expense.find({ driverId: dId, date: { $gte: start, $lte: end } }).select('amount'),
    CashHandover.find({ driverId: dId, date: { $gte: start, $lte: end } }).select('amount'),
  ]);

  let fullDays = 0;
  let halfDays = 0;
  let absentDays = 0;
  for (const row of attendanceRows) {
    if (row.status === 'full') fullDays += 1;
    else if (row.status === 'half') halfDays += 1;
    else if (row.status === 'absent') absentDays += 1;
  }

  const effectiveDays = round2(fullDays + halfDays * 0.5);
  let grossEarned = 0;
  if (driver.salaryType === 'daily_rate') {
    grossEarned = Math.round(effectiveDays * driver.salaryAmount);
  } else {
    if (attendanceRows.length > 0) {
      const perDay = driver.salaryAmount / daysInMonth;
      const deductedDays = absentDays + halfDays * 0.5;
      grossEarned = Math.round(Math.max(0, driver.salaryAmount - deductedDays * perDay));
    } else {
      grossEarned = Math.round(driver.salaryAmount);
    }
  }

  const totalAdvance = Math.round(advRows.reduce((s, a) => s + Number(a.amount || 0), 0));
  const netPayable = Math.round(grossEarned - totalAdvance);

  const monthIncome = Math.round(rentRows.reduce((s, r) => s + Number(r.totalAmount || 0), 0));
  const monthDiscount = Math.round(rentRows.reduce((s, r) => s + Number(r.discountAmount || 0), 0));
  const monthExpenses = Math.round(expenseRows.reduce((s, e) => s + Number(e.amount || 0), 0));
  const monthCashDeposited = Math.round(handoverRows.reduce((s, h) => s + Number(h.amount || 0), 0));
  const cashBalance = Math.round(monthIncome - monthExpenses - monthCashDeposited);

  return {
    driverId: String(dId),
    driverName: driver.name,
    mobile: driver.mobile,
    salaryType: driver.salaryType,
    salaryRate: driver.salaryAmount,
    month,
    daysInMonth,
    attendanceMarked: attendanceRows.length,
    fullDays,
    halfDays,
    absentDays,
    effectiveDays,
    grossEarned,
    totalAdvance,
    netPayable,
    monthIncome,
    monthDiscount,
    monthExpenses,
    monthCashDeposited,
    cashBalance,
  };
}

// All-Time Running Salary & Advance Ledger per Driver (Party-style cumulative Khata!)
export async function calculateDriverAllTimeSalary(driver) {
  const dId = driver._id || driver.id;
  const [allAttendance, allAdvances] = await Promise.all([
    Attendance.find({ driverId: dId }).sort({ date: 1 }),
    DriverAdvance.find({ driverId: dId }).sort({ date: 1 }),
  ]);

  let fullDays = 0;
  let halfDays = 0;
  let absentDays = 0;
  const byMonth = new Map();
  for (const row of allAttendance) {
    if (row.status === 'full') fullDays += 1;
    else if (row.status === 'half') halfDays += 1;
    else if (row.status === 'absent') absentDays += 1;
    const m = String(row.date || '').slice(0, 7);
    if (m) {
      if (!byMonth.has(m)) byMonth.set(m, { full: 0, half: 0, absent: 0 });
      const b = byMonth.get(m);
      if (row.status === 'full') b.full += 1;
      else if (row.status === 'half') b.half += 1;
      else if (row.status === 'absent') b.absent += 1;
    }
  }

  const effectiveDays = round2(fullDays + halfDays * 0.5);
  let totalEarned = 0;
  if (driver.salaryType === 'daily_rate') {
    totalEarned = Math.round(effectiveDays * Number(driver.salaryAmount || 0));
  } else {
    for (const [m, b] of byMonth.entries()) {
      const { daysInMonth } = getMonthRange(m);
      const perDay = Number(driver.salaryAmount || 0) / daysInMonth;
      const deducted = b.absent + b.half * 0.5;
      totalEarned += Math.round(Math.max(0, Number(driver.salaryAmount || 0) - deducted * perDay));
    }
  }

  const totalAdvance = Math.round(allAdvances.reduce((s, a) => s + Number(a.amount || 0), 0));
  const netBalance = Math.round(totalEarned - totalAdvance);

  return {
    totalAttendanceDays: allAttendance.length,
    fullDays,
    halfDays,
    absentDays,
    effectiveDays,
    totalEarned,
    totalAdvance,
    netBalance, // >0: मालिक को देना बाकी, <0: ड्राइवर ने ज़्यादा उपाड़ लिया है
    monthsWorked: byMonth.size,
  };
}

// GET /api/drivers/my-summary - Driver's OWN work, payment collections, expenses & cash-in-hand (strict isolation!)
router.get(
  '/my-summary',
  authenticate,
  asyncHandler(async (req, res) => {
    const driverId = req.user.role === 'driver' ? req.user.driverId : (req.query.driverId || req.user.driverId);
    if (!driverId) {
      return res.status(400).json({ success: false, error: 'driverId is required' });
    }
    const month = String(req.query.month || currentMonthStr());
    const dateParam = req.query.date ? String(req.query.date) : null;
    const fromParam = req.query.from ? String(req.query.from) : null;
    const toParam = req.query.to ? String(req.query.to) : null;
    const { start: mStart, end: mEnd } = getMonthRange(month);
    const start = dateParam || fromParam || mStart;
    const end = dateParam || toParam || mEnd;
    const startIso = new Date(`${start}T00:00:00+05:30`).toISOString();
    const endIso = new Date(`${end}T23:59:59.999+05:30`).toISOString();

    const [
      timers,
      creditParts,
      directExpenses,
      handovers,
      driverPayments,
      allDriverCashPayments,
      allDriverHandovers,
      allDriverCashExpenses,
      allDriverCashPurchases,
    ] = await Promise.all([
      TimerSession.find({ driverId, startTime: { $gte: startIso, $lte: endIso } })
        .select('-locationHistory')
        .populate('vehicleId', 'name registrationNo')
        .populate('partyId', 'name caste village mobile')
        .sort({ startTime: -1 }),
      CreditPart.find({ driverId, status: { $ne: 'cancelled' }, date: { $gte: start, $lte: end } })
        .populate('vehicleId', 'name registrationNo')
        .populate('supplierId', 'name type')
        .sort({ date: -1, createdAt: -1 }),
      Expense.find({ driverId, date: { $gte: start, $lte: end }, paymentMode: { $ne: 'credit' } })
        .populate('vehicleId', 'name registrationNo')
        .sort({ date: -1, createdAt: -1 }),
      CashHandover.find({ driverId, date: { $gte: start, $lte: end } }).sort({ date: -1, createdAt: -1 }),
      Payment.find({ collectedByDriverId: driverId, date: { $gte: start, $lte: end } })
        .populate('partyId', 'name caste village')
        .sort({ date: -1, createdAt: -1 }),
      Payment.find({ collectedByDriverId: driverId, paymentMode: 'cash' }).select('amount'),
      CashHandover.find({ driverId }).select('amount'),
      Expense.find({ driverId, paymentMode: 'cash' }).select('amount'),
      CreditPart.find({ driverId, status: { $ne: 'cancelled' }, isCashPurchase: true }).select('paidNowAmount billedAmount paymentMode'),
    ]);

    const photoMap = await attachFallbackBillPhotos(creditParts);
    const myPurchases = creditParts.map((doc) => {
      const cp = doc.toJSON();
      return {
        ...cp,
        billPhotoUrl:
          cp.billPhotoUrl ||
          photoMap.get(`credit_part:${cp.id}`) ||
          (cp.expenseId ? photoMap.get(`expense:${cp.expenseId}`) : null) ||
          null,
        supplierName: cp.supplierId?.name || cp.shopName,
        vehicleName: cp.vehicleId?.name || null,
      };
    });

    const totalCashCollected = Math.round(
      driverPayments
        .filter((p) => p.paymentMode === 'cash')
        .reduce((s, p) => s + Number(p.amount || 0), 0)
    );
    const totalOnlineCollected = Math.round(
      driverPayments
        .filter((p) => p.paymentMode === 'upi' || p.paymentMode === 'bank')
        .reduce((s, p) => s + Number(p.amount || 0), 0)
    );
    const totalCashExpenses = Math.round(
      directExpenses
        .filter((e) => e.paymentMode === 'cash')
        .reduce((s, e) => s + Number(e.amount || 0), 0) +
      myPurchases
        .filter((cp) => cp.isCashPurchase && (cp.paymentMode || 'cash') === 'cash')
        .reduce((s, cp) => s + Number(cp.paidNowAmount || cp.billedAmount || 0), 0)
    );
    const totalHandedOver = Math.round(
      handovers.reduce((s, h) => s + Number(h.amount || 0), 0)
    );

    // True running All-Time Driver Cash-in-Hand (never breaks across months & never erases total collected!)
    const allTimeCashCollected = Math.round(allDriverCashPayments.reduce((s, p) => s + Number(p.amount || 0), 0));
    const allTimeHandedOver = Math.round(allDriverHandovers.reduce((s, h) => s + Number(h.amount || 0), 0));
    const allTimeCashExpenses = Math.round(
      allDriverCashExpenses.reduce((s, e) => s + Number(e.amount || 0), 0) +
      allDriverCashPurchases
        .filter((cp) => (cp.paymentMode || 'cash') === 'cash')
        .reduce((s, cp) => s + Number(cp.paidNowAmount || cp.billedAmount || 0), 0)
    );
    const cashInHand = Math.round(allTimeCashCollected - allTimeCashExpenses - allTimeHandedOver);

    const serializedTimers = timers.map((t) => {
      const o = t.toJSON();
      const mins = o.totalWorkMinutes || o.durationMinutes || 0;
      const r = Number(o.rate || 0);
      const calc = o.billingMode === 'per_trip' ? Math.round((o.tripsCount || 1) * r) : Math.round((mins * r) / 60);
      const billed = o.finalAmount != null ? Math.round(Number(o.finalAmount)) : calc;
      const paid = Math.round(Number(o.paidAmount || 0));
      const due = Math.max(0, billed - paid);
      return { ...o, billedAmount: billed, dueAmount: due };
    });
    const totalDueFromCustomers = Math.round(serializedTimers.reduce((s, t) => s + Number(t.dueAmount || 0), 0));

    res.json({
      success: true,
      month,
      from: start,
      to: end,
      cashSummary: {
        totalCashCollected,
        totalOnlineCollected,
        totalCashExpenses,
        totalHandedOver,
        allTimeCashCollected,
        allTimeHandedOver,
        allTimeCashExpenses,
        cashInHand,
        totalDueFromCustomers,
      },
      timers: serializedTimers,
      payments: driverPayments.map((p) => {
        const o = p.toJSON();
        return { ...o, partyName: o.partyId?.name || 'ग्राहक', partyVillage: o.partyId?.village || null };
      }),
      purchases: myPurchases,
      expenses: directExpenses.map((e) => {
        const o = e.toJSON();
        return { ...o, vehicleName: o.vehicleId?.name || null };
      }),
      handovers: handovers.map((h) => h.toJSON()),
    });
  })
);

// DELETE /api/drivers/advances/:advanceId (Soft delete driver advance -> Trash Backup)
router.delete(
  '/advances/:advanceId',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await DriverAdvance.findById(req.params.advanceId).populate('driverId', 'name');
    if (!existing) return res.status(404).json({ success: false, error: 'Advance not found' });
    const title = `ड्राइवर उपाड़ — ${existing.driverId?.name || 'Driver'}`;
    const trash = await moveToTrash({
      entityType: 'driver_advance',
      doc: existing,
      title,
      subtitle: `${existing.date} • ${existing.paymentMode}`,
      amount: existing.amount,
      date: existing.date,
      user: req.user,
    });
    await DriverAdvance.findByIdAndDelete(req.params.advanceId);
    res.json({
      success: true,
      message: 'Driver advance moved to Trash Backup',
      trashId: String(trash._id),
      originalId: String(existing._id),
    });
  })
);

// GET /api/drivers
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const filter = req.query.activeOnly === 'false' ? {} : { isActive: true };
    const rows = await Driver.find(filter)
      .populate('assignedVehicleId', 'name registrationNo')
      .sort({ name: 1 });

    const data = rows.map((doc) => {
      const d = doc.toJSON();
      const licDays = d.licenseExpiry ? daysUntil(d.licenseExpiry) : null;
      return {
        ...d,
        assignedVehicleName: d.assignedVehicleId?.name || null,
        assignedVehicleRegNo: d.assignedVehicleId?.registrationNo || null,
        assignedVehicleId: d.assignedVehicleId?.id || d.assignedVehicleId || null,
        allowedVehicleIds: Array.isArray(d.allowedVehicleIds) ? d.allowedVehicleIds.map((x) => String(x)) : [],
        licenseAlert:
          licDays !== null && licDays <= 15
            ? { expiryDate: d.licenseExpiry, daysRemaining: licDays, expired: licDays < 0 }
            : null,
      };
    });
    res.json({ success: true, count: data.length, data });
  })
);

// POST /api/drivers
router.post(
  '/',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const data = driverSchema.parse(req.body);
    const created = await Driver.create({
      ...data,
      name: data.name.trim(),
      assignedVehicleId: data.assignedVehicleId || null,
      joiningDate: data.joiningDate || todayStr(),
    });
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'driver',
      entityId: created._id,
      summary: `Added driver ${created.name} (${created.salaryType})`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, data: created.toJSON() });
  })
);

// PUT /api/drivers/:id
router.put(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await Driver.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Driver not found' });
    const data = driverSchema.partial().parse(req.body);
    if (data.assignedVehicleId === '') data.assignedVehicleId = null;
    const updated = await Driver.findByIdAndUpdate(req.params.id, data, { new: true });
    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'driver',
      entityId: updated._id,
      summary: `Updated driver ${updated.name}`,
      oldData: existing.toJSON(),
      newData: updated.toJSON(),
    });
    res.json({ success: true, data: updated.toJSON() });
  })
);

// POST /api/drivers/attendance/bulk
router.post(
  '/attendance/bulk',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      date: z.string().default(todayStr()),
      records: z
        .array(
          z.object({
            driverId: z.string().min(1),
            status: z.enum(['full', 'half', 'absent']),
            notes: z.string().nullable().optional(),
          })
        )
        .min(1),
    });
    const { date, records } = schema.parse(req.body);
    if (date > todayStr()) {
      return res.status(400).json({
        success: false,
        error: `आने वाली तारीख़ (${date}) की हाज़िरी नहीं लग सकती — सिर्फ़ आज (${todayStr()}) या पिछली तारीख़ की हाज़िरी लगाएं।`,
      });
    }
    for (const rec of records) {
      await Attendance.findOneAndUpdate(
        { driverId: rec.driverId, date },
        { driverId: rec.driverId, date, status: rec.status, notes: rec.notes || undefined },
        { upsert: true, new: true }
      );
    }
    await logAudit({
      user: req.user,
      action: 'BULK_ATTENDANCE',
      entityType: 'attendance',
      summary: `Marked bulk attendance for ${records.length} drivers on ${date}`,
      newData: { date, records },
    });
    const saved = await Attendance.find({ date }).populate('driverId', 'name');
    res.json({
      success: true,
      date,
      count: saved.length,
      data: saved.map((s) => {
        const obj = s.toJSON();
        return { ...obj, driverName: obj.driverId?.name || null, driverId: obj.driverId?.id || obj.driverId };
      }),
    });
  })
);

// GET /api/drivers/attendance/calendar
router.get(
  '/attendance/calendar',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const month = req.query.month || currentMonthStr();
    const { start, end, daysInMonth } = getMonthRange(month);
    const [drivers, records] = await Promise.all([
      Driver.find({ isActive: true }).sort({ name: 1 }),
      Attendance.find({ date: { $gte: start, $lte: end } }),
    ]);

    const recordMap = new Map();
    for (const r of records) {
      recordMap.set(`${r.driverId}:${r.date}`, r.status);
    }

    const calendar = drivers.map((d) => {
      const days = {};
      let full = 0;
      let half = 0;
      let absent = 0;
      for (let day = 1; day <= daysInMonth; day++) {
        const dateStr = `${month}-${String(day).padStart(2, '0')}`;
        const status = recordMap.get(`${d._id}:${dateStr}`) || null;
        days[dateStr] = status;
        if (status === 'full') full++;
        else if (status === 'half') half++;
        else if (status === 'absent') absent++;
      }
      return {
        driverId: String(d._id),
        driverName: d.name,
        salaryType: d.salaryType,
        summary: { full, half, absent },
        days,
      };
    });

    res.json({ success: true, month, daysInMonth, data: calendar });
  })
);

// GET /api/drivers/salary-summary
router.get(
  '/salary-summary',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const month = req.query.month || currentMonthStr();
    const drivers = await Driver.find({ isActive: true }).sort({ name: 1 });
    const summaries = await Promise.all(
      drivers.map(async (d) => {
        const [monthly, allTime] = await Promise.all([
          calculateDriverSalaryForMonth(d, month),
          calculateDriverAllTimeSalary(d),
        ]);
        return { ...monthly, allTime };
      })
    );
    const totals = {
      totalGrossEarned: round2(summaries.reduce((s, x) => s + x.grossEarned, 0)),
      totalAdvance: round2(summaries.reduce((s, x) => s + x.totalAdvance, 0)),
      totalNetPayable: round2(summaries.reduce((s, x) => s + Math.max(0, x.netPayable), 0)),
      allTimeEarned: round2(summaries.reduce((s, x) => s + (x.allTime?.totalEarned || 0), 0)),
      allTimeAdvance: round2(summaries.reduce((s, x) => s + (x.allTime?.totalAdvance || 0), 0)),
      allTimeNetPayable: round2(summaries.reduce((s, x) => s + Math.max(0, x.allTime?.netBalance || 0), 0)),
    };
    res.json({ success: true, month, totals, data: summaries });
  })
);

// GET /api/drivers/:id/day-detail?date=YYYY-MM-DD
// Returns complete date-wise work sessions (with Start/Stop IST times & customer photo),
// rents, expenses, advances, cash handovers, attendance, and active month dates for calendar highlighting.
router.get(
  '/:id/day-detail',
  authenticate,
  asyncHandler(async (req, res) => {
    if (req.user.role === 'driver' && String(req.user.driverId) !== String(req.params.id)) {
      return res.status(403).json({ success: false, error: 'Forbidden' });
    }
    const driver = await Driver.findById(req.params.id).populate('assignedVehicleId', 'name registrationNo');
    if (!driver) return res.status(404).json({ success: false, error: 'Driver not found' });

    const date = String(req.query.date || todayStr());
    const month = date.slice(0, 7);
    const { start: monthStart, end: monthEnd } = getMonthRange(month);

    const dayStartIso = new Date(`${date}T00:00:00+05:30`).toISOString();
    const dayEndIso = new Date(`${date}T23:59:59.999+05:30`).toISOString();
    const monthStartIso = new Date(`${monthStart}T00:00:00+05:30`).toISOString();
    const monthEndIso = new Date(`${monthEnd}T23:59:59.999+05:30`).toISOString();

    const [timers, rents, expenses, advances, handovers, attendance, monthTimers, monthExpenses] = await Promise.all([
      TimerSession.find({
        driverId: driver._id,
        startTime: { $gte: dayStartIso, $lte: dayEndIso },
      })
        .populate('vehicleId', 'name registrationNo')
        .populate('partyId', 'name fatherName village mobile')
        .sort({ startTime: 1 }),
      RentEntry.find({ driverId: driver._id, date })
        .populate('vehicleId', 'name')
        .populate('partyId', 'name village mobile')
        .sort({ createdAt: -1 }),
      Expense.find({ driverId: driver._id, date })
        .populate('vehicleId', 'name')
        .sort({ createdAt: -1 }),
      DriverAdvance.find({ driverId: driver._id, date }).sort({ createdAt: -1 }),
      CashHandover.find({ driverId: driver._id, date }).sort({ createdAt: -1 }),
      Attendance.findOne({ driverId: driver._id, date }),
      TimerSession.find({
        driverId: driver._id,
        startTime: { $gte: monthStartIso, $lte: monthEndIso },
      }).select('startTime'),
      Expense.find({
        driverId: driver._id,
        date: { $gte: monthStart, $lte: monthEnd },
      }).select('date'),
    ]);

    const toIstDate = (iso) => {
      const dt = new Date(iso);
      if (Number.isNaN(dt.getTime())) return String(iso).slice(0, 10);
      const ist = new Date(dt.getTime() + 5.5 * 60 * 60 * 1000);
      return ist.toISOString().slice(0, 10);
    };

    const workedDatesSet = new Set();
    for (const t of monthTimers) workedDatesSet.add(toIstDate(t.startTime));
    for (const e of monthExpenses) workedDatesSet.add(e.date);

    const totalMinutes = timers.reduce((s, t) => s + Number(t.durationMinutes || 0), 0);
    const totalIncome = round2(rents.reduce((s, r) => s + Number(r.totalAmount || 0), 0));
    const totalExpenses = round2(expenses.reduce((s, e) => s + Number(e.amount || 0), 0));
    const totalAdvance = round2(advances.reduce((s, a) => s + Number(a.amount || 0), 0));
    const totalHandover = round2(handovers.reduce((s, h) => s + Number(h.amount || 0), 0));

    res.json({
      success: true,
      date,
      month,
      driver: driver.toJSON(),
      attendance: attendance ? attendance.toJSON() : null,
      workedDates: Array.from(workedDatesSet).sort(),
      summary: {
        workCount: timers.length,
        totalMinutes,
        totalHours: round2(totalMinutes / 60),
        totalIncome,
        totalExpenses,
        totalAdvance,
        totalHandover,
      },
      timers: timers.map((t) => t.toJSON()),
      rents: rents.map((r) => r.toJSON()),
      expenses: expenses.map((e) => e.toJSON()),
      advances: advances.map((a) => a.toJSON()),
      handovers: handovers.map((h) => h.toJSON()),
    });
  })
);

// GET /api/drivers/:id/khata — Complete Party-style All-Time Running Driver Khata Book (Salary + Advances + Running Balance)
router.get(
  '/:id/khata',
  authenticate,
  asyncHandler(async (req, res) => {
    if (req.user.role === 'driver' && String(req.user.driverId) !== String(req.params.id)) {
      return res.status(403).json({ success: false, error: 'Forbidden' });
    }
    const driver = await Driver.findById(req.params.id).populate('assignedVehicleId', 'name registrationNo');
    if (!driver) return res.status(404).json({ success: false, error: 'Driver not found' });

    const [allAttendance, allAdvances] = await Promise.all([
      Attendance.find({ driverId: driver._id }).sort({ date: 1 }),
      DriverAdvance.find({ driverId: driver._id }).sort({ date: 1, createdAt: 1 }),
    ]);

    const byMonth = new Map();
    let fullDays = 0;
    let halfDays = 0;
    let absentDays = 0;
    for (const row of allAttendance) {
      if (row.status === 'full') fullDays += 1;
      else if (row.status === 'half') halfDays += 1;
      else if (row.status === 'absent') absentDays += 1;
      const m = String(row.date || '').slice(0, 7);
      if (m) {
        if (!byMonth.has(m)) byMonth.set(m, { full: 0, half: 0, absent: 0, lastDate: row.date });
        const b = byMonth.get(m);
        if (row.status === 'full') b.full += 1;
        else if (row.status === 'half') b.half += 1;
        else if (row.status === 'absent') b.absent += 1;
        if (row.date > b.lastDate) b.lastDate = row.date;
      }
    }

    const events = [];
    let totalEarned = 0;
    const sortedMonths = Array.from(byMonth.keys()).sort();
    for (const m of sortedMonths) {
      const b = byMonth.get(m);
      const { daysInMonth } = getMonthRange(m);
      const effDays = round2(b.full + b.half * 0.5);
      let earned = 0;
      if (driver.salaryType === 'daily_rate') {
        earned = Math.round(effDays * Number(driver.salaryAmount || 0));
      } else {
        const perDay = Number(driver.salaryAmount || 0) / daysInMonth;
        const deducted = b.absent + b.half * 0.5;
        earned = Math.round(Math.max(0, Number(driver.salaryAmount || 0) - deducted * perDay));
      }
      totalEarned += earned;
      events.push({
        id: `sal_${m}`,
        entryType: 'salary',
        month: m,
        date: b.lastDate || `${m}-${String(daysInMonth).padStart(2, '0')}`,
        sortOrder: 0,
        description: `महीने की सैलरी (${m}) • Full ${b.full}${b.half > 0 ? `, Half ${b.half}` : ''}${b.absent > 0 ? `, Absent ${b.absent}` : ''}`,
        credit: earned, // Driver earned (+)
        debit: 0,
      });
    }

    let totalAdvance = 0;
    for (const a of allAdvances) {
      const amt = Math.round(Number(a.amount || 0));
      totalAdvance += amt;
      const modeLabel = String(a.paymentMode || 'cash').toUpperCase();
      events.push({
        id: String(a._id),
        entryType: 'advance',
        date: a.date,
        createdAt: a.createdAt || null,
        sortOrder: 1,
        paymentMode: a.paymentMode || 'cash',
        notes: a.notes || '',
        description: `उपाड़ / भुगतान (${modeLabel})${a.notes ? ` — ${a.notes}` : ''}`,
        credit: 0,
        debit: amt, // Paid to driver (-)
      });
    }

    events.sort((a, b) => {
      if (a.date !== b.date) return a.date < b.date ? -1 : 1;
      if (a.sortOrder !== b.sortOrder) return a.sortOrder - b.sortOrder;
      return new Date(a.createdAt || 0) - new Date(b.createdAt || 0);
    });

    let running = 0;
    const timeline = events.map((ev) => {
      running = Math.round(running + ev.credit - ev.debit);
      return { ...ev, runningBalance: running };
    });

    res.json({
      success: true,
      driver: driver.toJSON(),
      summary: {
        fullDays,
        halfDays,
        absentDays,
        effectiveDays: round2(fullDays + halfDays * 0.5),
        monthsWorked: sortedMonths.length,
        totalEarned: Math.round(totalEarned),
        totalAdvance: Math.round(totalAdvance),
        netBalance: Math.round(totalEarned - totalAdvance),
      },
      timeline: timeline.reverse(),
    });
  })
);

// PUT /api/drivers/:id/advances/:advanceId — Full Admin Edit on Driver Advance/Salary Payment
router.put(
  '/:id/advances/:advanceId',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await DriverAdvance.findOne({ _id: req.params.advanceId, driverId: req.params.id });
    if (!existing) return res.status(404).json({ success: false, error: 'Advance entry not found' });
    const schema = z.object({
      date: z.string().optional(),
      amount: z.number().positive().optional(),
      paymentMode: z.enum(['cash', 'bank', 'upi']).optional(),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const oldData = existing.toJSON();
    if (data.date !== undefined) existing.date = data.date;
    if (data.amount !== undefined) existing.amount = round2(data.amount);
    if (data.paymentMode !== undefined) existing.paymentMode = data.paymentMode;
    if (data.notes !== undefined) existing.notes = data.notes || undefined;
    await existing.save();

    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'driver_advance',
      entityId: existing._id,
      summary: `Edited driver advance: Rs.${oldData.amount} -> Rs.${existing.amount}`,
      oldData,
      newData: existing.toJSON(),
    });
    res.json({ success: true, data: existing.toJSON() });
  })
);

// DELETE /api/drivers/:id/advances/:advanceId — Soft-delete Driver Advance to Trash Backup
router.delete(
  '/:id/advances/:advanceId',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await DriverAdvance.findOne({ _id: req.params.advanceId, driverId: req.params.id });
    if (!existing) return res.status(404).json({ success: false, error: 'Advance entry not found' });
    const driver = await Driver.findById(req.params.id).select('name');
    const trash = await moveToTrash({
      entityType: 'driver_advance',
      doc: existing,
      title: `उपाड़ — ${driver?.name || 'Driver'}`,
      subtitle: `${existing.date} • ${existing.paymentMode || 'cash'}${existing.notes ? ` • ${existing.notes}` : ''}`,
      amount: existing.amount,
      date: existing.date,
      user: req.user,
    });
    await DriverAdvance.findByIdAndDelete(existing._id);
    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'driver_advance',
      entityId: existing._id,
      summary: `Moved driver advance Rs.${existing.amount} (${driver?.name || ''}) to Trash Backup`,
      oldData: existing.toJSON(),
    });
    res.json({
      success: true,
      message: 'Advance moved to Trash Backup',
      trashId: String(trash._id),
      entityType: 'driver_advance',
      originalId: String(existing._id),
    });
  })
);

// GET /api/drivers/:id/advances
router.get(
  '/:id/advances',
  authenticate,
  asyncHandler(async (req, res) => {
    if (req.user.role === 'driver' && String(req.user.driverId) !== String(req.params.id)) {
      return res.status(403).json({ success: false, error: 'Forbidden' });
    }
    const driver = await Driver.findById(req.params.id);
    if (!driver) return res.status(404).json({ success: false, error: 'Driver not found' });
    const isAllTime = req.query.mode === 'all_time';
    const month = req.query.month || currentMonthStr();
    const { start, end } = getMonthRange(month);
    const advFilter = isAllTime
      ? { driverId: driver._id }
      : { driverId: driver._id, date: { $gte: start, $lte: end } };
    const [advances, salary, allTime] = await Promise.all([
      DriverAdvance.find(advFilter).sort({ date: -1, createdAt: -1 }),
      calculateDriverSalaryForMonth(driver, month),
      calculateDriverAllTimeSalary(driver),
    ]);
    res.json({ success: true, month, mode: isAllTime ? 'all_time' : 'monthly', salary, allTime, advances: advances.map((a) => a.toJSON()) });
  })
);

// POST /api/drivers/:id/advances
router.post(
  '/:id/advances',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const driver = await Driver.findById(req.params.id);
    if (!driver) return res.status(404).json({ success: false, error: 'Driver not found' });
    const schema = z.object({
      date: z.string().default(todayStr()),
      amount: z.number().positive(),
      paymentMode: z.enum(['cash', 'bank', 'upi']).default('cash'),
      notes: z.string().nullable().optional(),
    });
    const data = schema.parse(req.body);
    const created = await DriverAdvance.create({
      driverId: driver._id,
      date: data.date,
      amount: round2(data.amount),
      paymentMode: data.paymentMode,
      notes: data.notes || undefined,
    });
    const updatedSalary = await calculateDriverSalaryForMonth(driver, data.date.slice(0, 7));
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'driver_advance',
      entityId: created._id,
      summary: `Gave Upad/Advance Rs.${created.amount} to ${driver.name}`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, data: created.toJSON(), updatedSalary });
  })
);

// DELETE /api/drivers/:id (Soft delete -> Trash Backup)
router.delete(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await Driver.findById(req.params.id);
    if (!existing) return res.status(404).json({ success: false, error: 'Driver not found' });
    const trash = await moveToTrash({
      entityType: 'driver',
      doc: existing,
      title: existing.name,
      subtitle: existing.mobile || existing.salaryType,
      amount: existing.salaryAmount,
      user: req.user,
    });
    await Driver.findByIdAndDelete(req.params.id);
    // Deactivate any linked driver login accounts immediately so deleted driver cannot log in
    await User.updateMany({ driverId: existing._id }, { isActive: false });
    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'driver',
      entityId: existing._id,
      summary: `Moved driver ${existing.name} to backup`,
      oldData: existing.toJSON(),
    });
    res.json({ success: true, message: 'Driver moved to Trash Backup', trashId: String(trash._id), entityType: 'driver', originalId: String(existing._id) });
  })
);

export default router;
