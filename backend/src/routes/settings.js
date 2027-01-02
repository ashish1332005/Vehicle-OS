import { Router } from 'express';
import { z } from 'zod';
import { Setting, User } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';

const router = Router();

// GET /api/settings
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const rows = await Setting.find();
    const map = {};
    for (const r of rows) map[r.key] = r.value;
    if (!map.owner_phone && !map.business_phone) {
      const owner = await User.findOne({ role: 'owner', isActive: { $ne: false } }).select('mobile').lean();
      if (owner?.mobile) map.owner_phone = owner.mobile;
    }
    if (req.user.role === 'driver') {
      // Drivers only need business name, UPI QR details & owner phone — never expose owner financial balances!
      const safeKeys = ['business_name', 'business_phone', 'owner_phone', 'upi_id', 'upi_name', 'default_language'];
      const filtered = {};
      for (const k of safeKeys) {
        if (map[k] !== undefined) filtered[k] = map[k];
      }
      return res.json({ success: true, data: filtered });
    }
    res.json({ success: true, data: map });
  })
);

// PUT /api/settings
router.put(
  '/',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const schema = z.record(z.string(), z.union([z.string(), z.number()]));
    const updates = schema.parse(req.body);
    const numericKeys = new Set([
      'doc_expiry_alert_days',
      'service_alert_buffer_hours',
      'opening_cash_balance',
      'opening_online_balance',
    ]);
    for (const [key, val] of Object.entries(updates)) {
      if (numericKeys.has(key)) {
        const num = Number(val);
        if (!Number.isFinite(num)) {
          return res.status(400).json({ success: false, error: `Invalid numeric value for ${key}` });
        }
      }
      await Setting.findOneAndUpdate(
        { key },
        { key, value: String(val) },
        { upsert: true, new: true }
      );
    }
    const rows = await Setting.find();
    const map = {};
    for (const r of rows) map[r.key] = r.value;
    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'settings',
      summary: `Updated settings keys: ${Object.keys(updates).join(', ')}`,
      newData: updates,
    });
    if (req.user.role === 'driver') {
      // Drivers only need business name, UPI QR details & owner phone — never expose owner financial balances!
      const safeKeys = ['business_name', 'business_phone', 'owner_phone', 'upi_id', 'upi_name', 'default_language'];
      const filtered = {};
      for (const k of safeKeys) {
        if (map[k] !== undefined) filtered[k] = map[k];
      }
      return res.json({ success: true, data: filtered });
    }
    res.json({ success: true, data: map });
  })
);

export default router;
