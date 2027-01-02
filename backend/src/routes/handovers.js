import { Router } from 'express';
import { z } from 'zod';
import { CashHandover, FamilyMember, Driver } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { moveToTrash } from '../utils/trash.js';
import { pushNotification } from './notifications.js';
import { round2, todayStr } from '../utils/helpers.js';

const router = Router();

const PIN_MAX_ATTEMPTS = 5;
const PIN_WINDOW_MS = 15 * 60 * 1000;
const pinAttempts = new Map();

export function checkPinRateLimit(key, now = Date.now()) {
  const entry = pinAttempts.get(key);
  if (!entry) return { blocked: false, retryAfterSec: 0 };
  if (now - entry.firstAt > PIN_WINDOW_MS) {
    pinAttempts.delete(key);
    return { blocked: false, retryAfterSec: 0 };
  }
  if (entry.count >= PIN_MAX_ATTEMPTS) {
    const retryAfterSec = Math.max(1, Math.ceil((PIN_WINDOW_MS - (now - entry.firstAt)) / 1000));
    return { blocked: true, retryAfterSec };
  }
  return { blocked: false, retryAfterSec: 0 };
}

export function recordPinFailure(key, now = Date.now()) {
  const entry = pinAttempts.get(key);
  if (!entry || now - entry.firstAt > PIN_WINDOW_MS) {
    pinAttempts.set(key, { count: 1, firstAt: now });
  } else {
    entry.count += 1;
  }
}

export function clearPinAttempts(key) {
  pinAttempts.delete(key);
}

// GET /api/handovers/family - List registered family members (NEVER expose secretPin!)
router.get(
  '/family',
  authenticate,
  asyncHandler(async (req, res) => {
    const members = await FamilyMember.find({ isActive: true }).select('-secretPin').sort({ name: 1 });
    res.json({ success: true, count: members.length, data: members.map((m) => m.toJSON()) });
  })
);

// POST /api/handovers/family - Owner adds family member with fingerprint verification enabled
router.post(
  '/family',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      name: z.string().min(1),
      relation: z.string().default('Family'),
      mobile: z.string().optional(),
      secretPin: z.string().optional(),
      fingerprintEnabled: z.boolean().default(true),
    });
    const data = schema.parse(req.body);
    const created = await FamilyMember.create(data);
    const safeMember = created.toJSON();
    delete safeMember.secretPin;
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'family_member',
      entityId: created._id,
      summary: `Added family verifier ${created.name} (${created.relation})`,
      newData: safeMember,
    });
    res.status(201).json({ success: true, data: safeMember });
  })
);

// DELETE /api/handovers/family/:id
router.delete(
  '/family/:id',
  authenticate,
  authorize('owner'),
  asyncHandler(async (req, res) => {
    await FamilyMember.findByIdAndUpdate(req.params.id, { isActive: false });
    res.json({ success: true });
  })
);

// GET /api/handovers - List cash handovers (filter by date or driverId)
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.query.date) filter.date = String(req.query.date);
    if (req.user.role === 'driver') {
      filter.driverId = req.user.driverId;
    } else if (req.query.driverId) {
      filter.driverId = req.query.driverId;
    }
    const docs = await CashHandover.find(filter)
      .populate('driverId', 'name mobile')
      .sort({ date: -1, createdAt: -1 });
    const rows = docs.map((d) => {
      const obj = d.toJSON();
      return {
        ...obj,
        driverName: obj.driverId?.name || null,
        driverId: obj.driverId?.id || obj.driverId,
      };
    });
    const totalAmount = round2(rows.reduce((s, r) => s + Number(r.amount || 0), 0));
    res.json({ success: true, count: rows.length, totalAmount, data: rows });
  })
);

// POST /api/handovers - Record cash handover verified by Admin/Family fingerprint
router.post(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const schema = z.object({
      date: z.string().default(todayStr()),
      driverId: z.string().min(1),
      receiverType: z.enum(['admin', 'family']).default('admin'),
      receiverId: z.string().optional(),
      receiverName: z.string().min(1),
      amount: z.number().positive(),
      paymentMode: z.enum(['cash', 'upi', 'bank']).default('cash'),
      verifiedByBiometric: z.boolean().default(false),
      pin: z.string().optional(),
      notes: z.string().optional(),
    });
    const data = schema.parse(req.body);
    const effectiveDriverId = req.user.role === 'driver' ? String(req.user.driverId || '') : data.driverId;
    if (!effectiveDriverId) {
      return res.status(400).json({ success: false, error: 'driverId is required' });
    }
    const driver = await Driver.findById(effectiveDriverId);
    if (!driver) return res.status(404).json({ success: false, error: 'Driver not found' });

    let verified = data.verifiedByBiometric;
    let verificationMethod = data.verifiedByBiometric ? 'biometric' : 'manual';

    if (data.receiverType === 'family' && data.pin) {
      const rateKey = `${req.user.id}:${req.ip || 'unknown'}`;
      const limit = checkPinRateLimit(rateKey);
      if (limit.blocked) {
        res.setHeader?.('Retry-After', String(limit.retryAfterSec));
        return res.status(429).json({
          success: false,
          error: 'बहुत बार गलत PIN डाला गया। कृपया 15 मिनट बाद प्रयास करें।',
        });
      }
      const fam = data.receiverId ? await FamilyMember.findById(data.receiverId) : null;
      if (!fam || !fam.secretPin || fam.secretPin !== String(data.pin).trim()) {
        recordPinFailure(rateKey);
        return res.status(400).json({ success: false, error: 'गलत Family PIN! सही 4-अंकों का PIN डालें।' });
      }
      clearPinAttempts(rateKey);
      verified = true;
      verificationMethod = 'pin';
    }

    const created = await CashHandover.create({
      date: data.date,
      driverId: effectiveDriverId,
      receiverType: data.receiverType,
      receiverId: data.receiverId,
      receiverName: data.receiverName,
      amount: round2(data.amount),
      paymentMode: data.paymentMode,
      verifiedByBiometric: verified,
      verificationMethod,
      verifiedAt: verified ? new Date().toISOString() : undefined,
      notes: data.notes,
      createdBy: req.user.id,
    });
    const verifyLabel =
      verificationMethod === 'pin'
        ? 'Family PIN Verified ✓'
        : verificationMethod === 'biometric'
          ? 'Fingerprint Verified ✓'
          : 'Pending';
    await pushNotification({
      type: 'general',
      title: `💵 कैश जमा — ${driver.name}`,
      message: `₹${created.amount} ${data.receiverName} को दिया (${verifyLabel})`,
      entityType: 'cash_handover',
      entityId: created._id,
    });
    await logAudit({
      user: req.user,
      action: 'CASH_HANDOVER',
      entityType: 'cash_handover',
      entityId: created._id,
      summary: `${driver.name} handed over Rs.${created.amount} to ${data.receiverName} (method=${verificationMethod})`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, data: created.toJSON() });
  })
);

// DELETE /api/handovers/:id (Soft delete -> Trash Backup)
router.delete(
  '/:id',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const existing = await CashHandover.findById(req.params.id).populate('driverId', 'name');
    if (!existing) return res.status(404).json({ success: false, error: 'Cash handover not found' });
    const title = `${existing.driverId?.name || 'Driver'} → ${existing.receiverName}`;
    const trash = await moveToTrash({
      entityType: 'cash_handover',
      doc: existing,
      title,
      subtitle: `${existing.date} • ${existing.paymentMode}`,
      amount: existing.amount,
      date: existing.date,
      user: req.user,
    });
    await CashHandover.findByIdAndDelete(req.params.id);
    await logAudit({
      user: req.user,
      action: 'DELETE',
      entityType: 'cash_handover',
      entityId: existing._id,
      summary: `Moved cash handover (${title}, Rs.${existing.amount}) to backup`,
      oldData: existing.toJSON(),
    });
    res.json({
      success: true,
      message: 'Cash handover moved to Trash Backup',
      trashId: String(trash._id),
      entityType: 'cash_handover',
      originalId: String(existing._id),
    });
  })
);

export default router;
