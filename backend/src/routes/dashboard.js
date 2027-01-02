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
  DriverAdvance,
  Setting,
  Supplier,
  SupplierPayment,
} from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { currentMonthStr, getMonthRange, round2, todayStr } from '../utils/helpers.js';
import { calculateDriverSalaryForMonth } from './drivers.js';
import { collectAllAlerts } from './alerts.js';

const router = Router();

// GET /api/dashboard/day-ledger?date=YYYY-MM-DD - Complete KhataBook Day Summary
router.get(
  '/day-ledger',
  authenticate,
  authorize('owner', 'manager', 'operator'),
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

    const isOnlineMode = (m) => m === 'upi' || m === 'bank';
    // Count ONLY customer Payments in cashReceived/onlineReceived (NEVER add Driver Handovers — internal transfer, already in totalHandovers!)
    const cashReceived = Math.round(
      payments.filter((p) => !isOnlineMode(p.paymentMode)).reduce((s, p) => s + Number(p.amount || 0), 0)
    );
    const onlineReceived = Math.round(
      payments.filter((p) => isOnlineMode(p.paymentMode)).reduce((s, p) => s + Number(p.amount || 0), 0)
    );
    const cashExpenses = Math.round(
      expenses.filter((e) => e.paymentMode !== 'credit' && !isOnlineMode(e.paymentMode)).reduce((s, e) => s + Number(e.amount || 0), 0)
    );
    const onlineExpenses = Math.round(
      expenses.filter((e) => isOnlineMode(e.paymentMode)).reduce((s, e) => s + Number(e.amount || 0), 0)
    );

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
      summary: {
        totalIncome,
        totalExpenses,
        totalReceived,
        totalHandovers,
        netProfit,
        cashReceived,
        onlineReceived,
        cashExpenses,
        onlineExpenses,
      },
      driverSummaries,
      rents: rents.map((r) => r.toJSON()),
      expenses: expenses.map((e) => e.toJSON()),
      payments: payments.map((p) => p.toJSON()),
      timers: timers.map((t) => t.toJSON()),
      handovers: handovers.map((h) => h.toJSON()),
    });
  })
);

// GET /api/dashboard/cashbook?from=YYYY-MM-DD&to=YYYY-MM-DD&mode=all|cash|online
// Unified Cash vs Online (UPI/Bank) Diary with True Brought-Forward Galla Balances (ZERO double-counting!)
router.get(
  '/cashbook',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const { start: monthStart } = getMonthRange();
    const from = String(req.query.from || monthStart);
    const to = String(req.query.to || todayStr());
    const modeFilter = String(req.query.mode || 'all');

    const dateQuery = { $gte: from, $lte: to };
    const priorQuery = { $lt: from };
    const [
      payments,
      handovers,
      expenses,
      advances,
      supplierPayments,
      priorPayments,
      priorExpenses,
      priorAdvances,
      priorSupplierPayments,
      settingDocs,
    ] = await Promise.all([
      Payment.find({ date: dateQuery }).populate('partyId', 'name village mobile').sort({ date: -1, createdAt: -1 }),
      CashHandover.find({ date: dateQuery }).populate('driverId', 'name mobile').sort({ date: -1, createdAt: -1 }),
      Expense.find({ date: dateQuery, paymentMode: { $ne: 'credit' } }).populate('vehicleId', 'name').populate('driverId', 'name').sort({ date: -1, createdAt: -1 }),
      DriverAdvance.find({ date: dateQuery }).populate('driverId', 'name').sort({ date: -1, createdAt: -1 }),
      SupplierPayment.find({ date: dateQuery }).populate('supplierId', 'name type').sort({ date: -1, createdAt: -1 }),
      Payment.find({ date: priorQuery }).select('partyId amount paymentMode'),
      Expense.find({ date: priorQuery, paymentMode: { $ne: 'credit' } }).select('amount paymentMode'),
      DriverAdvance.find({ date: priorQuery }).select('amount paymentMode'),
      SupplierPayment.find({ date: priorQuery }).select('amount paymentMode'),
      Setting.find({ key: { $in: ['opening_cash_balance', 'opening_online_balance'] } }),
    ]);

    const sMap = {};
    for (const s of settingDocs) sMap[s.key] = Number(s.value || 0);
    const baseOpeningCash = Math.round(sMap.opening_cash_balance || 0);
    const baseOpeningOnline = Math.round(sMap.opening_online_balance || 0);

    const toChannel = (m) => (m === 'upi' || m === 'bank' ? 'online' : 'cash');

    // Ignore orphan priorPayments from deleted parties so Opening Galla balance never jumps
    const activePartyDocsForPrior = await Party.find().select('_id');
    const activePartyIdsForPrior = new Set(activePartyDocsForPrior.map((p) => String(p._id)));
    const validPriorPayments = priorPayments.filter((p) => p.partyId && activePartyIdsForPrior.has(String(p.partyId)));

    // True brought-forward balance = base opening + all prior IN - all prior OUT before `from`
    const priorCashIn = validPriorPayments.filter((p) => toChannel(p.paymentMode) === 'cash').reduce((s, p) => s + Math.round(Number(p.amount || 0)), 0);
    const priorCashOut =
      priorExpenses.filter((e) => toChannel(e.paymentMode) === 'cash').reduce((s, e) => s + Math.round(Number(e.amount || 0)), 0) +
      priorAdvances.filter((a) => toChannel(a.paymentMode) === 'cash').reduce((s, a) => s + Math.round(Number(a.amount || 0)), 0) +
      priorSupplierPayments.filter((sp) => toChannel(sp.paymentMode) === 'cash').reduce((s, sp) => s + Math.round(Number(sp.amount || 0)), 0);
    const priorOnlineIn = validPriorPayments.filter((p) => toChannel(p.paymentMode) === 'online').reduce((s, p) => s + Math.round(Number(p.amount || 0)), 0);
    const priorOnlineOut =
      priorExpenses.filter((e) => toChannel(e.paymentMode) === 'online').reduce((s, e) => s + Math.round(Number(e.amount || 0)), 0) +
      priorAdvances.filter((a) => toChannel(a.paymentMode) === 'online').reduce((s, a) => s + Math.round(Number(a.amount || 0)), 0) +
      priorSupplierPayments.filter((sp) => toChannel(sp.paymentMode) === 'online').reduce((s, sp) => s + Math.round(Number(sp.amount || 0)), 0);

    const openingCash = baseOpeningCash + priorCashIn - priorCashOut;
    const openingOnline = baseOpeningOnline + priorOnlineIn - priorOnlineOut;

    const allEntries = [];

    for (const p of payments) {
      if (!p.partyId) continue; // Ignore orphan payments from already-deleted parties!
      const ch = toChannel(p.paymentMode);
      allEntries.push({
        id: `pay_${p._id}`,
        rawId: String(p._id),
        entityType: 'payment',
        deletePath: p.partyId?._id ? `/parties/${p.partyId._id}/payments/${p._id}` : null,
        date: p.date,
        createdAt: p.createdAt,
        direction: 'in',
        countsInBalance: true,
        channel: ch,
        paymentMode: p.paymentMode || 'cash',
        sourceType: 'party_payment',
        sourceLabel: 'पार्टी पेमेंट',
        title: p.partyId?.name || 'Party',
        subtitle: `${p.partyId?.village ? `${p.partyId.village} • ` : ''}${p.referenceNo || p.notes || ''}`.trim(),
        amount: Math.round(Number(p.amount || 0)),
      });
    }

    // Show Driver Cash Handovers as verified internal transfers (excluded from balance sum to prevent double-counting with Party Payment!)
    for (const h of handovers) {
      const ch = toChannel(h.paymentMode);
      allEntries.push({
        id: `hnd_${h._id}`,
        rawId: String(h._id),
        entityType: 'cash_handover',
        deletePath: `/handovers/${h._id}`,
        date: h.date,
        createdAt: h.createdAt,
        direction: 'in',
        countsInBalance: false,
        channel: ch,
        paymentMode: h.paymentMode || 'cash',
        sourceType: 'cash_handover',
        sourceLabel: 'ड्राइवर जमा (आंतरिक ट्रांसफर)',
        title: `${h.driverId?.name || 'Driver'} → ${h.receiverName}`,
        subtitle: h.verifiedByBiometric ? `वेरिफाइड ✓ (${h.verificationMethod || 'biometric'})` : (h.notes || ''),
        amount: Math.round(Number(h.amount || 0)),
      });
    }

    for (const e of expenses) {
      const ch = toChannel(e.paymentMode);
      allEntries.push({
        id: `exp_${e._id}`,
        rawId: String(e._id),
        entityType: 'expense',
        deletePath: `/expenses/${e._id}`,
        date: e.date,
        createdAt: e.createdAt,
        direction: 'out',
        countsInBalance: true,
        channel: ch,
        paymentMode: e.paymentMode || 'cash',
        sourceType: 'expense',
        sourceLabel: `खर्च (${e.categoryKey})`,
        title: e.vendorName || e.vehicleId?.name || e.categoryKey,
        subtitle: `${e.vehicleId?.name ? `${e.vehicleId.name} • ` : ''}${e.description || ''}`.trim(),
        amount: Math.round(Number(e.amount || 0)),
      });
    }

    for (const a of advances) {
      const ch = toChannel(a.paymentMode);
      allEntries.push({
        id: `adv_${a._id}`,
        rawId: String(a._id),
        entityType: 'driver_advance',
        deletePath: `/drivers/advances/${a._id}`,
        date: a.date,
        createdAt: a.createdAt,
        direction: 'out',
        countsInBalance: true,
        channel: ch,
        paymentMode: a.paymentMode || 'cash',
        sourceType: 'driver_advance',
        sourceLabel: 'ड्राइवर उपाड़',
        title: a.driverId?.name || 'Driver',
        subtitle: a.notes || 'एडवांस / उपाड़',
        amount: Math.round(Number(a.amount || 0)),
      });
    }

    for (const sp of supplierPayments) {
      const ch = toChannel(sp.paymentMode);
      allEntries.push({
        id: `spay_${sp._id}`,
        rawId: String(sp._id),
        entityType: 'supplier_payment',
        deletePath: sp.supplierId?._id ? `/suppliers/${sp.supplierId._id}/payments/${sp._id}` : null,
        date: sp.date,
        createdAt: sp.createdAt,
        direction: 'out',
        countsInBalance: true,
        channel: ch,
        paymentMode: sp.paymentMode || 'cash',
        sourceType: 'supplier_payment',
        sourceLabel: 'दुकान / पंप भुगतान',
        title: sp.supplierId?.name || 'Supplier',
        subtitle: [sp.paidByName, sp.referenceNo, sp.notes].filter(Boolean).join(' • '),
        amount: Math.round(Number(sp.amount || 0)),
      });
    }

    allEntries.sort((a, b) => {
      if (a.date !== b.date) return a.date < b.date ? 1 : -1;
      return new Date(b.createdAt || 0) - new Date(a.createdAt || 0);
    });

    const cashIn = allEntries.filter((x) => x.countsInBalance && x.channel === 'cash' && x.direction === 'in').reduce((s, x) => s + x.amount, 0);
    const cashOut = allEntries.filter((x) => x.countsInBalance && x.channel === 'cash' && x.direction === 'out').reduce((s, x) => s + x.amount, 0);
    const onlineIn = allEntries.filter((x) => x.countsInBalance && x.channel === 'online' && x.direction === 'in').reduce((s, x) => s + x.amount, 0);
    const onlineOut = allEntries.filter((x) => x.countsInBalance && x.channel === 'online' && x.direction === 'out').reduce((s, x) => s + x.amount, 0);

    const filtered = modeFilter === 'all' ? allEntries : allEntries.filter((x) => x.channel === modeFilter);

    // Build All-Time Driver Cash Settlement Summary (Collected vs Handed Over vs Pending with Driver) + Party Due Total
    const [activeDrivers, allCashDriverPayments, allHandoversAllTime, allDriverCashExps, allDriverCashParts, allPartiesBal, allRentsBal, allPaysBal] =
      await Promise.all([
        Driver.find({ isActive: true }).select('name mobile').sort({ name: 1 }),
        Payment.find({ collectedByDriverId: { $ne: null }, paymentMode: 'cash' }).select('collectedByDriverId amount date'),
        CashHandover.find().select('driverId amount date receiverName verifiedByBiometric verificationMethod').sort({ date: -1, createdAt: -1 }),
        Expense.find({ driverId: { $ne: null }, paymentMode: 'cash' }).select('driverId amount'),
        CreditPart.find({ driverId: { $ne: null }, status: { $ne: 'cancelled' }, isCashPurchase: true, $or: [{ paymentMode: 'cash' }, { paymentMode: null }, { paymentMode: { $exists: false } }] }).select('driverId billedAmount paidNowAmount'),
        Party.find().select('_id openingBalance'),
        RentEntry.find().select('partyId totalAmount'),
        Payment.find().select('partyId amount'),
      ]);

    const driverSettlements = activeDrivers.map((d) => {
      const did = String(d._id);
      const collected = Math.round(
        allCashDriverPayments
          .filter((p) => String(p.collectedByDriverId) === did)
          .reduce((s, p) => s + Number(p.amount || 0), 0)
      );
      const directCashExp = Math.round(
        allDriverCashExps
          .filter((e) => String(e.driverId) === did)
          .reduce((s, e) => s + Number(e.amount || 0), 0)
      );
      const cashPartsExp = Math.round(
        allDriverCashParts
          .filter((cp) => String(cp.driverId) === did)
          .reduce((s, cp) => s + Number(cp.paidNowAmount || cp.billedAmount || 0), 0)
      );
      const cashExp = directCashExp + cashPartsExp;
      const drvHandovers = allHandoversAllTime.filter((h) => String(h.driverId) === did);
      const handedOver = Math.round(drvHandovers.reduce((s, h) => s + Number(h.amount || 0), 0));
      const pendingToHandover = Math.round(collected - cashExp - handedOver);
      return {
        driverId: did,
        driverName: d.name,
        mobile: d.mobile || null,
        totalCashCollected: collected,
        totalCashExpenses: cashExp,
        totalHandedOver: handedOver,
        pendingToHandover,
        recentHandovers: drvHandovers.slice(0, 10).map((h) => ({
          id: String(h._id),
          date: h.date,
          amount: Math.round(Number(h.amount || 0)),
          receiverName: h.receiverName,
          verified: Boolean(h.verifiedByBiometric),
        })),
      };
    });

    const totalPendingFromDrivers = Math.round(
      driverSettlements.reduce((s, d) => s + Math.max(0, d.pendingToHandover), 0)
    );
    // Compute party-by-party positive dues (ignores orphan deleted-party records & prevents one party's advance from subtracting another's due!)
    const rentByPartyCb = new Map();
    for (const r of allRentsBal) {
      const pid = String(r.partyId || '');
      if (pid) rentByPartyCb.set(pid, (rentByPartyCb.get(pid) || 0) + Number(r.totalAmount || 0));
    }
    const payByPartyCb = new Map();
    for (const p of allPaysBal) {
      const pid = String(p.partyId || '');
      if (pid) payByPartyCb.set(pid, (payByPartyCb.get(pid) || 0) + Number(p.amount || 0));
    }
    const totalDueFromParties = Math.round(
      allPartiesBal.reduce((sum, p) => {
        const pid = String(p._id);
        const due = Number(p.openingBalance || 0) + (rentByPartyCb.get(pid) || 0) - (payByPartyCb.get(pid) || 0);
        return sum + (due > 0 ? due : 0);
      }, 0)
    );

    res.json({
      success: true,
      from,
      to,
      summary: {
        openingCash,
        cashIn,
        cashOut,
        cashBalance: openingCash + cashIn - cashOut,
        openingOnline,
        onlineIn,
        onlineOut,
        onlineBalance: openingOnline + onlineIn - onlineOut,
        totalIn: cashIn + onlineIn,
        totalOut: cashOut + onlineOut,
        totalPendingFromDrivers,
        totalDueFromParties,
      },
      driverSettlements,
      count: filtered.length,
      entries: filtered,
    });
  })
);

// GET /api/dashboard
router.get(
  '/',
  authenticate,
  authorize('owner', 'manager', 'operator'),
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
      allSuppliers,
      allBilledParts,
      allSupplierPayments,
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
      Party.find().select('_id openingBalance'),
      RentEntry.find().select('partyId totalAmount'),
      Payment.find().select('partyId amount'),
      Supplier.find({ isActive: true }).select('_id openingBalance'),
      CreditPart.find({ status: 'billed' }).select('supplierId billedAmount'),
      SupplierPayment.find().select('supplierId amount'),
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

    // Exact party-by-party positive due sum — matches Party List 100% (ignores orphan deleted-party records & advances!)
    const rentByPartyDash = new Map();
    for (const r of allRents) {
      const pid = String(r.partyId || '');
      if (pid) rentByPartyDash.set(pid, (rentByPartyDash.get(pid) || 0) + Number(r.totalAmount || 0));
    }
    const payByPartyDash = new Map();
    for (const p of allPayments) {
      const pid = String(p.partyId || '');
      if (pid) payByPartyDash.set(pid, (payByPartyDash.get(pid) || 0) + Number(p.amount || 0));
    }
    const pendingFromParties = round2(
      allParties.reduce((sum, p) => {
        const pid = String(p._id);
        const due = Number(p.openingBalance || 0) + (rentByPartyDash.get(pid) || 0) - (payByPartyDash.get(pid) || 0);
        return sum + (due > 0 ? due : 0);
      }, 0)
    );

    const activeSupplierIds = new Set(allSuppliers.map((sp) => String(sp._id)));
    const supplierOpening = allSuppliers.reduce((s, sp) => s + Number(sp.openingBalance || 0), 0);
    const totalSupplierPurchased = allBilledParts
      .filter((cp) => cp.supplierId && activeSupplierIds.has(String(cp.supplierId)))
      .reduce((s, cp) => s + Number(cp.billedAmount || 0), 0);
    const totalSupplierPaid = allSupplierPayments
      .filter((sp) => sp.supplierId && activeSupplierIds.has(String(sp.supplierId)))
      .reduce((s, sp) => s + Number(sp.amount || 0), 0);
    const totalPayableToSuppliers = round2(Math.max(0, supplierOpening + totalSupplierPurchased - totalSupplierPaid));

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
          totalPayableToSuppliers,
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
