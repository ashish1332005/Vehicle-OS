import fs from 'fs';
import { Router } from 'express';
import { v2 as cloudinary } from 'cloudinary';
import { env } from '../config/env.js';
import { Attachment } from '../models/index.js';
import { authenticate, authorize } from '../middleware/auth.js';
import { upload, inferMimeType } from '../middleware/upload.js';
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

// GET /api/uploads/file/:id - Streams persistent MongoDB-backed image/PDF (survives Render restarts!)
router.get(
  '/file/:id',
  asyncHandler(async (req, res) => {
    const doc = await Attachment.findById(req.params.id).select('+fileData mimeType originalName');
    if (!doc || !doc.fileData) {
      return res.status(404).json({ success: false, error: 'File not found' });
    }
    res.setHeader('Content-Type', doc.mimeType || 'image/jpeg');
    res.setHeader('Cache-Control', 'public, max-age=31536000');
    res.send(doc.fileData);
  })
);

// POST /api/uploads/parse-bill - Hybrid AI Vision OCR (reads BOTH printed & messy handwritten Hindi/English bills + JCB meters)
router.post(
  '/parse-bill',
  authenticate,
  upload.single('file'),
  asyncHandler(async (req, res) => {
    if (!req.file) {
      return res.status(400).json({ success: false, error: 'Image file is required' });
    }
    const mode = String(req.body.mode || 'auto').trim(); // diesel | parts | meter | auto
    const mimeType = inferMimeType(req.file);
    const rawGeminiKey = (process.env.GEMINI_API_KEY || '').trim();
    const groqKey = (process.env.GROQ_API_KEY || (rawGeminiKey.startsWith('gsk_') ? rawGeminiKey : '')).trim();
    const apiKey = rawGeminiKey.startsWith('gsk_') ? '' : rawGeminiKey;

    try {
      if (!groqKey && !apiKey) {
        return res.json({ success: true, source: 'fallback_local_ocr', data: null });
      }
      const b64 = fs.readFileSync(req.file.path).toString('base64');
      const prompt =
        mode === 'meter'
          ? `Read the JCB/machinery hour-meter reading from this photo. Return ONLY valid JSON: {"meterReading": number|null}. Example: 5717.7 (1 decimal tenth). No markdown.`
          : `You are an expert Indian accounting & petrol pump bill reader. Read this ${mode === 'diesel' ? 'petrol/diesel pump printed or handwritten cash memo (like HP/IndianOil/BPCL pink/white slip)' : 'printed or handwritten Hindi/English spare-parts, service, or diesel bill'} accurately, even if handwriting is in blue pen inside grid boxes.
Return ONLY valid JSON with these exact keys (use null if not visible):
{
  "docType": "diesel" | "parts" | "service" | "other",
  "shopOrPumpName": string | null,
  "vehicleHint": string | null,
  "amount": number | null,
  "litres": number | null,
  "rate": number | null,
  "billNo": string | null,
  "date": "YYYY-MM-DD" | null,
  "itemsSummary": string | null,
  "lineItems": [
    { "name": string, "qty": number | null, "rate": number | null, "amount": number | null }
  ]
}
Rules:
- shopOrPumpName = petrol pump / shop name from top header (e.g. "SHANKAR PETROLEUM").
- vehicleHint = 4-digit vehicle number if written anywhere (e.g. "2011", "1410", "1857").
- HANDWRITTEN DIGIT ACCURACY (CRITICAL): In Indian blue-pen handwritten bills, carefully distinguish "4" vs "9", "0" vs "9", "8" vs "2", "5" vs "6", "1" vs "7".
- ARITHMETIC SELF-CHECK (CRITICAL): Read BOTH the item row Amount AND the bottom TOTAL box, plus Quantity (litres) and Rate. Verify that (litres * rate) equals amount within +-2 rupees (for example 60.00 * 90.85 = 5451). If litres * rate does NOT match your initial reading of amount, re-inspect every digit of rate and amount (especially 4 vs 9 and 0 vs 9) until litres * rate == amount!
- For Indian Diesel slips, typical diesel rate is around 85 to 97 Rs/L (rarely 99+).
- lineItems = list EVERY item row printed or handwritten in the bill table (e.g. Diesel, Oil Filter, Hydraulic Pipe, Labour). Empty array [] if none.
- billNo = memo/receipt serial number (e.g. "42955").
- No markdown fences.`;

      // 1. Try 100% Free Groq Vision (qwen/qwen3.8-27b + dynamic model discovery fallback!)
      let groqErr = null;
      if (groqKey) {
        const candidateModels = ['qwen/qwen3.8-27b'];
        try {
          const mRes = await fetch('https://api.groq.com/openai/v1/models', {
            headers: { Authorization: `Bearer ${groqKey}` },
          });
          if (mRes.ok) {
            const mJson = await mRes.json();
            const liveIds = (mJson?.data || []).map((m) => m.id).filter(Boolean);
            for (const id of liveIds) {
              if (/(vision|qwen.*27b|qwen.*vl|llama-4|muse|multimodal)/i.test(id) && !candidateModels.includes(id)) {
                candidateModels.push(id);
              }
            }
          }
        } catch (_) {}

        for (const model of candidateModels) {
          try {
            const groqResp = await fetch('https://api.groq.com/openai/v1/chat/completions', {
              method: 'POST',
              headers: {
                'Content-Type': 'application/json',
                Authorization: `Bearer ${groqKey}`,
              },
              body: JSON.stringify({
                model,
                temperature: 0,
                max_completion_tokens: 512,
                messages: [
                  {
                    role: 'user',
                    content: [
                      { type: 'text', text: prompt },
                      { type: 'image_url', image_url: { url: `data:${mimeType};base64,${b64}` } },
                    ],
                  },
                ],
              }),
            });
            if (groqResp.ok) {
              const gJson = await groqResp.json();
              const rawText = gJson?.choices?.[0]?.message?.content || '';
              const jsonMatch = rawText.match(/\{[\s\S]*\}/);
              const parsed = JSON.parse(jsonMatch ? jsonMatch[0] : rawText);
              return res.json({ success: true, source: 'gemini_vision', provider: 'groq', model, data: parsed });
            }
            const errTxt = await groqResp.text();
            groqErr = `${model} -> ${groqResp.status}: ${errTxt.slice(0, 220)}`;
          } catch (e) {
            groqErr = `${model} -> ${e.message}`;
          }
        }
      }

      if (!apiKey) {
        return res.json({ success: true, source: 'fallback_local_ocr', data: null, reason: groqErr });
      }

      // Always use official x-goog-api-key header (works for BOTH new AQ. and classic AIza keys!)
      const endpoints = [
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent',
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent',
        'https://aiplatform.googleapis.com/v1/publishers/google/models/gemini-2.5-flash:generateContent',
      ];
      let resp = null;
      let lastErr = null;
      for (const url of endpoints) {
        resp = await fetch(url, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
          body: JSON.stringify({
            contents: [
              {
                role: 'user',
                parts: [
                  { text: prompt },
                  { inline_data: { mime_type: mimeType, data: b64 } },
                ],
              },
            ],
            generationConfig: { temperature: 0.1, responseMimeType: 'application/json' },
          }),
        });
        if (resp.ok) break;
        try {
          const eJson = await resp.json();
          lastErr = `${resp.status}: ${eJson?.error?.message || 'error'}`;
        } catch (_) {
          lastErr = String(resp.status);
        }
      }
      if (!resp || !resp.ok) {
        return res.json({ success: true, source: 'fallback_local_ocr', data: null, reason: lastErr });
      }
      const json = await resp.json();
      const rawText = json?.candidates?.[0]?.content?.parts?.[0]?.text || '';
      const cleaned = rawText.replace(/^```json\s*/i, '').replace(/```\s*$/i, '').trim();
      const parsed = JSON.parse(cleaned);
      return res.json({ success: true, source: 'gemini_vision', data: parsed });
    } catch (_) {
      return res.json({ success: true, source: 'fallback_local_ocr', data: null });
    } finally {
      try {
        if (req.file?.path && fs.existsSync(req.file.path)) fs.unlinkSync(req.file.path);
      } catch (_) {}
    }
  })
);

// POST /api/uploads - Uploads to Cloudinary when configured, falls back to persistent MongoDB storage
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
    const mimeType = inferMimeType(req.file);

    let url = `/uploads/${req.file.filename}`;
    let fileName = req.file.filename;
    let fileData = undefined;
    let storageUsed = 'local';

    if (hasCloudinary) {
      try {
        const resourceType = mimeType === 'application/pdf' ? 'raw' : 'image';
        const uploaded = await cloudinary.uploader.upload(req.file.path, {
          folder: `vehicle-os/${entityType}`,
          resource_type: resourceType,
        });
        url = uploaded.secure_url;
        fileName = uploaded.public_id;
        storageUsed = 'cloudinary';
      } catch (_) {
        // Graceful fallback to MongoDB if Cloudinary fails — never crash with 502!
      }
    }

    if (storageUsed !== 'cloudinary') {
      try {
        const buf = fs.readFileSync(req.file.path);
        if (buf.length <= 5 * 1024 * 1024) {
          fileData = buf;
          storageUsed = 'mongodb';
        }
      } catch (_) {}
    }

    try {
      if (storageUsed !== 'local' && fs.existsSync(req.file.path)) {
        fs.unlinkSync(req.file.path);
      }
    } catch (_) {}

    const created = await Attachment.create({
      entityType,
      entityId,
      date,
      title,
      fileName,
      originalName: req.file.originalname,
      mimeType,
      size: req.file.size,
      url,
      fileData,
      category,
      notes,
      uploadedBy: req.user.id,
    });

    if (storageUsed === 'mongodb') {
      created.url = `/api/uploads/file/${created._id}`;
      await created.save();
    }

    const safeDoc = created.toJSON();
    delete safeDoc.fileData;

    await logAudit({
      user: req.user,
      action: 'UPLOAD',
      entityType,
      entityId,
      summary: `Uploaded ${category} attachment (${title}) on ${date} [${storageUsed}]`,
      newData: safeDoc,
    });
    res.status(201).json({ success: true, storage: storageUsed, data: safeDoc });
  })
);

// GET /api/uploads/calendar?month=YYYY-MM
router.get(
  '/calendar',
  authenticate,
  authorize('owner', 'manager', 'operator'),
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
  authorize('owner', 'manager', 'operator'),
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
