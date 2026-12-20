import { Router } from 'express';
import { Notification } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';

const router = Router();

// Helper usable from other routes
export async function pushNotification({ type, title, message, entityType, entityId, lat, lng }) {
  try {
    await Notification.create({
      type: type || 'general',
      title,
      message,
      entityType: entityType || undefined,
      entityId: entityId ? String(entityId) : undefined,
      lat: lat ?? undefined,
      lng: lng ?? undefined,
      isRead: false,
    });
  } catch (err) {
    console.error('[Notification Error]', err.message);
  }
}

// GET /api/notifications - Latest notifications + unread count
router.get(
  '/',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const limit = Math.min(Number(req.query.limit) || 50, 200);
    const [rows, unreadCount] = await Promise.all([
      Notification.find().sort({ createdAt: -1 }).limit(limit),
      Notification.countDocuments({ isRead: false }),
    ]);
    res.json({
      success: true,
      unreadCount,
      count: rows.length,
      data: rows.map((n) => n.toJSON()),
    });
  })
);

// PATCH /api/notifications/:id/read
router.patch(
  '/:id/read',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    const updated = await Notification.findByIdAndUpdate(
      req.params.id,
      { isRead: true },
      { new: true }
    );
    if (!updated) return res.status(404).json({ success: false, error: 'Notification not found' });
    res.json({ success: true, data: updated.toJSON() });
  })
);

// PATCH /api/notifications/read-all
router.patch(
  '/read-all',
  authenticate,
  authorize('owner', 'manager', 'operator'),
  asyncHandler(async (req, res) => {
    await Notification.updateMany({ isRead: false }, { isRead: true });
    res.json({ success: true, message: 'All notifications marked as read' });
  })
);

export default router;
