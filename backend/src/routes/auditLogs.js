import { Router } from 'express';
import { AuditLog } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';

const router = Router();

// GET /api/audit-logs
router.get(
  '/',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const { userId, entityType, entityId, action, from, to, limit = '100' } = req.query;
    const filter = {};
    if (userId) filter.userId = userId;
    if (entityType) filter.entityType = entityType;
    if (entityId) filter.entityId = String(entityId);
    if (action) filter.action = action;
    if (from || to) {
      filter.createdAt = {};
      if (from) filter.createdAt.$gte = new Date(`${from}T00:00:00+05:30`);
      if (to) filter.createdAt.$lte = new Date(`${to}T23:59:59.999+05:30`);
    }
    const rows = await AuditLog.find(filter)
      .sort({ createdAt: -1 })
      .limit(Math.min(Number(limit) || 100, 500));

    res.json({ success: true, count: rows.length, data: rows.map((r) => r.toJSON()) });
  })
);

export default router;
