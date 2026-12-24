import fs from 'fs';
import { Router } from 'express';
import { v2 as cloudinary } from 'cloudinary';
import { env } from '../config/env.js';
import { Attachment } from '../models/index.js';
import { authenticate } from '../middleware/auth.js';
import { upload } from '../middleware/upload.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';
import { currentMonthStr, getMonthRange, todayStr } from '../utils/helpers.js';

const router = Router();

const hasCloudinary = Boolean(
  env.CLOUDINARY_CLOUD_NAME && env.CLOUDINARY_API_KEY && env.CLOUDINARY_API_SECRET
);

if (hasCloudinary) {
  cloudinary.config({
    cloud_name: env.CLOUDINARY_CLOUD_NAME,
    api_key: env.CLOUDINARY_API_KEY,
    api_secret: env.CLOUDINARY_API_SECRET,
    secure: true,
  });
}

// POST /api/uploads - Uploads to Cloudinary when configured, falls back to local disk
router.post(
  '/',
  authenticate,
  upload.single('file'),
  asyncHandler(async (req, res) => {
    if (!req.file) {
      return res.status(400).json({ success: false, error: 'File is required (field name: file)' });
    }
    const entityType = String(req.body.entityType || 'calendar').trim();
    const entityId = String(req.body.entityId || '0').trim();
    const category = String(req.body.category || 'bill').trim();
    const date = String(req.body.date || todayStr()).trim();
    const title = req.body.title ? String(req.body.title).trim() : req.file.originalname;
    const notes = req.body.notes ? String(req.body.notes).trim() : undefined;

    let url = `/uploads/${req.file.filename}`;
    let fileName = req.file.filename;

    if (hasCloudinary) {
      const resourceType = req.file.mimetype === 'application/pdf' ? 'raw' : 'image';
      const uploaded = await cloudinary.uploader.upload(req.file.path, {
        folder: `vehicle-os/${entityType}`,
        resource_type: resourceType,
      });
      url = uploaded.secure_url;
      fileName = uploaded.public_id;
      try {
        fs.unlinkSync(req.file.path);
      } catch (_) {}
    }

    const created = await Attachment.create({
      entityType,
      entityId,
      date,
      title,
      fileName,
      originalName: req.file.originalname,
      mimeType: req.file.mimetype,
      size: req.file.size,
      url,
      category,
      notes,
      uploadedBy: req.user.id,
    });

    await logAudit({
      user: req.user,
      action: 'UPLOAD',
      entityType,
      entityId,
      summary: `Uploaded ${category} attachment (${title}) on ${date}${hasCloudinary ? ' [Cloudinary]' : ''}`,
      newData: created.toJSON(),
    });
    res.status(201).json({ success: true, storage: hasCloudinary ? 'cloudinary' : 'local', data: created.toJSON() });
  })
);

// GET /api/uploads/calendar?month=YYYY-MM
router.get(
  '/calendar',
  authenticate,
  asyncHandler(async (req, res) => {
    const month = req.query.month || currentMonthStr();
    const { start, end } = getMonthRange(month);
    const rows = await Attachment.find({
      date: { $gte: start, $lte: end },
    }).sort({ date: -1, createdAt: -1 });

    const byDate = {};
    for (const doc of rows) {
      const a = doc.toJSON();
      const key = a.date || a.createdAt?.toString().slice(0, 10) || todayStr();
      if (!byDate[key]) byDate[key] = [];
      byDate[key].push(a);
    }

    res.json({ success: true, month, count: rows.length, byDate });
  })
);

// GET /api/uploads?entityType=&entityId=&date=
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const filter = {};
    if (req.query.entityType) filter.entityType = req.query.entityType;
    if (req.query.entityId) filter.entityId = String(req.query.entityId);
    if (req.query.date) filter.date = String(req.query.date);
    const rows = await Attachment.find(filter).sort({ createdAt: -1 });
    res.json({ success: true, count: rows.length, data: rows.map((r) => r.toJSON()) });
  })
);

export default router;
