import { Router } from 'express';
import bcrypt from 'bcryptjs';
import { z } from 'zod';
import { User } from '../models/index.js';
import { authenticate, authorize, signToken } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { logAudit } from '../utils/audit.js';

const router = Router();

const registerOwnerSchema = z.object({
  name: z.string().min(2),
  mobile: z.string().min(10).max(15).optional(),
  email: z.string().email().optional(),
  password: z.string().min(4),
  language: z.enum(['hi', 'gu', 'en']).default('hi'),
});

const loginSchema = z.object({
  identifier: z.string().min(3),
  password: z.string().min(1),
});

const googleSchema = z.object({
  googleId: z.string().min(3),
  email: z.string().email(),
  name: z.string().min(1),
  language: z.enum(['hi', 'gu', 'en']).optional(),
});

const optStr = (minLen = 1) =>
  z.preprocess((v) => (v === '' || v === null ? undefined : v), z.string().min(minLen).optional());

const createUserSchema = z.object({
  name: z.string().min(2),
  mobile: z.preprocess((v) => (v === '' || v === null ? undefined : v), z.string().min(10).max(15).optional()),
  email: z.preprocess((v) => (v === '' || v === null ? undefined : v), z.string().email().optional()),
  password: z.string().min(4),
  role: z.enum(['owner', 'manager', 'operator', 'driver']).default('operator'),
  language: z.enum(['hi', 'gu', 'en']).default('hi'),
  driverId: z.preprocess((v) => (v === '' ? null : v), z.string().nullable().optional()),
  fingerprintEnabled: z.boolean().optional(),
});

function sanitizeUser(u) {
  const obj = typeof u.toJSON === 'function' ? u.toJSON() : { ...u };
  delete obj.passwordHash;
  return obj;
}

// POST /api/auth/setup
router.post(
  '/setup',
  asyncHandler(async (req, res) => {
    const existingOwner = await User.findOne({ role: 'owner' });
    if (existingOwner) {
      return res.status(409).json({
        success: false,
        error: 'Owner account already exists. Please login.',
      });
    }
    const data = registerOwnerSchema.parse(req.body);
    if (!data.mobile && !data.email) {
      return res.status(400).json({ success: false, error: 'Mobile or email is required' });
    }
    const passwordHash = await bcrypt.hash(data.password, 10);
    const created = await User.create({
      name: data.name,
      mobile: data.mobile || undefined,
      email: data.email ? data.email.toLowerCase() : undefined,
      passwordHash,
      role: 'owner',
      language: data.language,
    });
    const user = sanitizeUser(created);
    const token = signToken(user);
    await logAudit({
      user,
      action: 'SETUP_OWNER',
      entityType: 'user',
      entityId: user.id,
      summary: `Initial owner account created: ${user.name}`,
      newData: user,
    });
    res.status(201).json({ success: true, token, user });
  })
);

// Simple in-memory brute-force protection for /login (max 15 attempts per 15 min per IP)
const loginAttempts = new Map();
function checkLoginRateLimit(req, res, next) {
  const ip = String(req.headers['x-forwarded-for'] || req.ip || 'unknown').split(',')[0].trim();
  const now = Date.now();
  const windowMs = 15 * 60 * 1000;
  const entry = loginAttempts.get(ip);
  if (!entry || now > entry.resetAt) {
    loginAttempts.set(ip, { count: 1, resetAt: now + windowMs });
    return next();
  }
  if (entry.count >= 15) {
    return res.status(429).json({
      success: false,
      error: 'बहुत ज़्यादा गलत लॉगिन प्रयास! कृपया 15 मिनट बाद कोशिश करें।',
    });
  }
  entry.count += 1;
  return next();
}

// POST /api/auth/login
router.post(
  '/login',
  checkLoginRateLimit,
  asyncHandler(async (req, res) => {
    const { identifier, password } = loginSchema.parse(req.body);
    const trimmed = identifier.trim();
    const user = await User.findOne({
      $or: [{ mobile: trimmed }, { email: trimmed.toLowerCase() }],
    });
    if (!user || !user.passwordHash) {
      return res.status(401).json({ success: false, error: 'Invalid credentials' });
    }
    if (!user.isActive) {
      return res.status(403).json({ success: false, error: 'Account is deactivated' });
    }
    const valid = await bcrypt.compare(password, user.passwordHash);
    if (!valid) {
      return res.status(401).json({ success: false, error: 'Invalid credentials' });
    }
    const safeUser = sanitizeUser(user);
    const token = signToken(safeUser);
    await logAudit({
      user: safeUser,
      action: 'LOGIN',
      entityType: 'user',
      entityId: safeUser.id,
      summary: `${safeUser.name} logged in`,
    });
    res.json({ success: true, token, user: safeUser });
  })
);

// POST /api/auth/google
router.post(
  '/google',
  asyncHandler(async (req, res) => {
    const tokenSchema = z.object({
      idToken: z.string().min(20),
      language: z.enum(['hi', 'gu', 'en']).optional(),
    });
    const { idToken, language } = tokenSchema.parse(req.body);

    // Verify Google ID token directly with Google tokeninfo endpoint
    const verifyRes = await fetch(`https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(idToken)}`);
    if (!verifyRes.ok) {
      return res.status(401).json({ success: false, error: 'Invalid or expired Google ID token' });
    }
    const payload = await verifyRes.json();
    const expectedClientId = process.env.GOOGLE_CLIENT_ID;
    if (expectedClientId && payload.aud !== expectedClientId) {
      return res.status(401).json({ success: false, error: 'Google token audience mismatch' });
    }
    if (!payload.sub || !payload.email || payload.email_verified === 'false') {
      return res.status(401).json({ success: false, error: 'Unverified Google account' });
    }

    const googleId = String(payload.sub);
    const email = String(payload.email).toLowerCase();
    const name = String(payload.name || email.split('@')[0]);

    let user = await User.findOne({
      $or: [{ googleId }, { email }],
    });
    if (!user) {
      const anyOwner = await User.findOne({ role: 'owner' });
      user = await User.create({
        name,
        email,
        googleId,
        role: anyOwner ? 'operator' : 'owner',
        language: language || 'hi',
      });
    } else if (!user.googleId) {
      user.googleId = googleId;
      await user.save();
    }
    if (!user.isActive) {
      return res.status(403).json({ success: false, error: 'Account is deactivated' });
    }
    const safeUser = sanitizeUser(user);
    const token = signToken(safeUser);
    await logAudit({
      user: safeUser,
      action: 'GOOGLE_LOGIN',
      entityType: 'user',
      entityId: safeUser.id,
      summary: `${safeUser.name} logged in with Google`,
    });
    res.json({ success: true, token, user: safeUser });
  })
);

// GET /api/auth/me
router.get('/me', authenticate, (req, res) => {
  res.json({ success: true, user: req.user });
});

// PATCH /api/auth/me - Update own name, mobile, email, password, language
router.patch(
  '/me',
  authenticate,
  asyncHandler(async (req, res) => {
    const schema = z.object({
      name: z.string().min(2).optional(),
      mobile: z.string().min(10).max(15).optional(),
      email: z.string().email().optional(),
      language: z.enum(['hi', 'gu', 'en']).optional(),
      newPassword: z.string().min(4).optional(),
    });
    const data = schema.parse(req.body);
    const updates = {};
    if (data.name !== undefined) updates.name = data.name.trim();
    if (data.mobile !== undefined) updates.mobile = data.mobile.trim();
    if (data.email !== undefined) updates.email = data.email.trim().toLowerCase();
    if (data.language !== undefined) updates.language = data.language;
    if (data.newPassword) {
      updates.passwordHash = await bcrypt.hash(data.newPassword, 10);
    }

    const updated = await User.findByIdAndUpdate(req.user.id, updates, { new: true }).select('-passwordHash');
    await logAudit({
      user: req.user,
      action: 'UPDATE_PROFILE',
      entityType: 'user',
      entityId: req.user.id,
      summary: `${updated.name} updated own profile/credentials`,
      newData: { name: updated.name, mobile: updated.mobile, email: updated.email, language: updated.language },
    });
    res.json({ success: true, user: updated.toJSON() });
  })
);

// PATCH /api/auth/language
router.patch(
  '/language',
  authenticate,
  asyncHandler(async (req, res) => {
    const { language } = z.object({ language: z.enum(['hi', 'gu', 'en']) }).parse(req.body);
    await User.findByIdAndUpdate(req.user.id, { language });
    res.json({ success: true, language });
  })
);

// GET /api/auth/users
router.get(
  '/users',
  authenticate,
  authorize('owner', 'manager'),
  asyncHandler(async (req, res) => {
    const users = await User.find()
      .select('-passwordHash')
      .populate('driverId', 'name')
      .sort({ createdAt: -1 });
    const data = users.map((u) => {
      const obj = u.toJSON();
      return {
        ...obj,
        driverName: obj.driverId?.name || null,
        driverId: obj.driverId?.id || obj.driverId || null,
      };
    });
    res.json({ success: true, data });
  })
);

// POST /api/auth/users
router.post(
  '/users',
  authenticate,
  authorize('owner'),
  asyncHandler(async (req, res) => {
    const data = createUserSchema.parse(req.body);
    if (!data.mobile && !data.email) {
      return res.status(400).json({ success: false, error: 'Mobile or email is required' });
    }
    const passwordHash = await bcrypt.hash(data.password, 10);
    const created = await User.create({
      name: data.name,
      mobile: data.mobile || undefined,
      email: data.email ? data.email.toLowerCase() : undefined,
      passwordHash,
      role: data.role,
      language: data.language,
      driverId: data.driverId || null,
      fingerprintEnabled: data.fingerprintEnabled !== false,
    });
    const user = sanitizeUser(created);
    await logAudit({
      user: req.user,
      action: 'CREATE',
      entityType: 'user',
      entityId: user.id,
      summary: `Created ${user.role} account for ${user.name}`,
      newData: user,
    });
    res.status(201).json({ success: true, data: user });
  })
);

// PATCH /api/auth/users/:id
router.patch(
  '/users/:id',
  authenticate,
  authorize('owner'),
  asyncHandler(async (req, res) => {
    const existing = await User.findById(req.params.id).select('-passwordHash');
    if (!existing) {
      return res.status(404).json({ success: false, error: 'User not found' });
    }
    const schema = z.object({
      name: z.string().min(2).optional(),
      mobile: z.preprocess((v) => (v === '' || v === null ? undefined : v), z.string().min(10).max(15).optional()),
      email: z.preprocess((v) => (v === '' || v === null ? undefined : v), z.string().email().optional()),
      role: z.enum(['owner', 'manager', 'operator', 'driver']).optional(),
      language: z.enum(['hi', 'gu', 'en']).optional(),
      driverId: z.preprocess((v) => (v === '' ? null : v), z.string().nullable().optional()),
      fingerprintEnabled: z.boolean().optional(),
      isActive: z.boolean().optional(),
      password: optStr(4),
    });
    const data = schema.parse(req.body);
    const updates = { ...data };
    if (data.mobile !== undefined) updates.mobile = data.mobile.trim();
    if (data.email !== undefined) updates.email = data.email.trim().toLowerCase();
    if (data.password) {
      updates.passwordHash = await bcrypt.hash(data.password, 10);
      delete updates.password;
    }
    const updated = await User.findByIdAndUpdate(req.params.id, updates, { new: true }).select('-passwordHash');
    await logAudit({
      user: req.user,
      action: 'UPDATE',
      entityType: 'user',
      entityId: req.params.id,
      summary: `Updated user ${updated.name}`,
      oldData: existing.toJSON(),
      newData: updated.toJSON(),
    });
    res.json({ success: true, data: updated.toJSON() });
  })
);

export default router;
