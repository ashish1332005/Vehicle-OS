import { Router } from 'express';
import { TrashItem } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { TRASH_MODELS } from '../utils/trash.js';
import { reconcilePartyTimers } from './parties.js';

const router = Router();

// GET /api/trash?entityType=rent
router.get(
  '/',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.query.entityType && req.query.entityType !== 'all') {
      filter.entityType = String(req.query.entityType);
    }

    const [items, allCounts] = await Promise.all([
      TrashItem.find(filter).sort({ createdAt: -1 }).limit(300),
      TrashItem.aggregate([
        { $group: { _id: '$entityType', count: { $sum: 1 } } },
      ]),
    ]);

    const counts = { all: 0 };
    for (const c of allCounts) {
      counts[c._id] = c.count;
      counts.all += c.count;
    }

    res.json({
      success: true,
      counts,
      data: items.map((i) => i.toJSON()),
    });
  })
);

// POST /api/trash/:id/restore
router.post(
  '/:id/restore',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const item = await TrashItem.findById(req.params.id);
    if (!item) return res.status(404).json({ success: false, error: 'Trash item not found' });

    const Model = TRASH_MODELS[item.entityType];
    if (!Model) return res.status(400).json({ success: false, error: `Unsupported entity type: ${item.entityType}` });

    const raw = { ...item.data };
    // Preserve original _id so all references reconnect cleanly
    if (item.originalId) raw._id = item.originalId;
    delete raw.id;

    // Avoid duplicate key error if already restored
    const existing = await Model.findById(raw._id);
    if (existing) {
      await TrashItem.findByIdAndDelete(item._id);
      return res.json({ success: true, restored: true, data: existing.toJSON(), message: 'Already exists; removed from trash' });
    }

    const restored = await Model.create(raw);
    await TrashItem.findByIdAndDelete(item._id);
    if (['payment', 'rent', 'timer'].includes(item.entityType) && restored?.partyId) {
      await reconcilePartyTimers(restored.partyId);
    }

    await logAudit({
      user: req.user,
      action: 'RESTORE',
      entityType: item.entityType,
      entityId: String(restored._id),
      summary: `Restored from backup: ${item.title}`,
      newData: restored.toJSON(),
    });

    res.json({ success: true, restored: true, data: restored.toJSON() });
  })
);

// POST /api/trash/restore-by-original (convenient for Undo Snackbar right after delete!)
router.post(
  '/restore-by-original',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const { entityType, originalId } = req.body || {};
    if (!entityType || !originalId) {
      return res.status(400).json({ success: false, error: 'entityType and originalId required' });
    }
    const item = await TrashItem.findOne({ entityType, originalId: String(originalId) }).sort({ createdAt: -1 });
    if (!item) return res.status(404).json({ success: false, error: 'Trash item not found' });

    const Model = TRASH_MODELS[item.entityType];
    if (!Model) return res.status(400).json({ success: false, error: 'Unsupported entity type' });

    const raw = { ...item.data };
    raw._id = item.originalId;
    delete raw.id;

    const existing = await Model.findById(raw._id);
    const restored = existing || (await Model.create(raw));
    await TrashItem.findByIdAndDelete(item._id);
    if (['payment', 'rent', 'timer'].includes(item.entityType) && restored?.partyId) {
      await reconcilePartyTimers(restored.partyId);
    }

    await logAudit({
      user: req.user,
      action: 'RESTORE',
      entityType: item.entityType,
      entityId: String(restored._id),
      summary: `Undid delete / restored: ${item.title}`,
    });

    res.json({ success: true, restored: true, data: restored.toJSON() });
  })
);

// DELETE /api/trash/:id (Permanent delete)
router.delete(
  '/:id',
  authenticate,
  authorize('owner'),
  asyncHandler(async (req, res) => {
    const item = await TrashItem.findByIdAndDelete(req.params.id);
    if (!item) return res.status(404).json({ success: false, error: 'Trash item not found' });

    await logAudit({
      user: req.user,
      action: 'PERMANENT_DELETE',
      entityType: item.entityType,
      entityId: item.originalId,
      summary: `Permanently deleted: ${item.title}`,
    });

    res.json({ success: true, message: 'Permanently deleted' });
  })
);

// DELETE /api/trash (Empty trash)
router.delete(
  '/',
  authenticate,
  authorize('owner'),
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.query.entityType && req.query.entityType !== 'all') {
      filter.entityType = String(req.query.entityType);
    }
    const result = await TrashItem.deleteMany(filter);

    await logAudit({
      user: req.user,
      action: 'EMPTY_TRASH',
      entityType: filter.entityType || 'all',
      entityId: 'bulk',
      summary: `Permanently emptied ${result.deletedCount} items from trash`,
    });

    res.json({ success: true, deletedCount: result.deletedCount });
  })
);

export default router;
