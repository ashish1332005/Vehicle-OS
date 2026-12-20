import { Router } from 'express';
import { Attachment } from '../models/index.js';
import { authenticate } from '../middleware/auth.js';
import { upload } from '../middleware/upload.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';

const router = Router();

// POST /api/uploads
router.post(
  '/',
  authenticate,
  upload.single('file'),
  asyncHandler(async (req, res) => {
    if (!req.file) {
      return res.status(400).json({ success: false, error: 'File is required (field name: file)' });
    }
    const entityType = String(req.body.entityType || 'general').trim();
    const entityId = String(req.body.entityId || '0').trim();
    const category = String(req.body.category || 'bill').trim();
    const url = `/uploads/${req.file.filename}`;

    const created = await Attachment.create({
      entityType,
      entityId,
      fileName: req.file.filename,
      originalName: req.file.originalname,
      mimeType: req.file.mimetype,
      size: req.file.size,
      url,
      category,
      uploadedBy: req.user.id,
    });

    await logAudit({
      user: req.user,
      action: 'UPLOAD',
      entityType,
      entityId,
      summary: `Uploaded ${category} attachment (${req.file.originalname})`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, data: created.toJSON() });
  })
);

// GET /api/uploads
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.query.entityType) filter.entityType = req.query.entityType;
    if (req.query.entityId) filter.entityId = String(req.query.entityId);
    const rows = await Attachment.find(filter).sort({ createdAt: -1 });
    res.json({ success: true, count: rows.length, data: rows.map((r) => r.toJSON()) });
  })
);

export default router;
