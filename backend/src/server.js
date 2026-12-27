import express from 'express';
import cors from 'cors';
import fs from 'fs';
import { env } from './config/env.js';
import { connectMongo, getMongoStatus } from './config/mongo.js';
import { errorHandler, notFoundHandler } from './middleware/errorHandler.js';
import { gzipJsonMiddleware } from './middleware/compress.js';

import authRoutes from './routes/auth.js';
import dashboardRoutes from './routes/dashboard.js';
import vehicleRoutes from './routes/vehicles.js';
import partyRoutes from './routes/parties.js';
import driverRoutes from './routes/drivers.js';
import rentRoutes from './routes/rent.js';
import expenseRoutes from './routes/expenses.js';
import timerRoutes from './routes/timers.js';
import creditPartRoutes from './routes/creditParts.js';
import supplierRoutes from './routes/suppliers.js';
import alertRoutes from './routes/alerts.js';
import reportRoutes from './routes/reports.js';
import uploadRoutes from './routes/uploads.js';
import syncRoutes from './routes/sync.js';
import auditLogRoutes from './routes/auditLogs.js';
import settingsRoutes from './routes/settings.js';
import notificationRoutes from './routes/notifications.js';
import handoverRoutes from './routes/handovers.js';
import trashRoutes from './routes/trash.js';
import payRoutes from './routes/pay.js';

const app = express();

// Basic security hardening headers
app.disable('x-powered-by');
app.use((req, res, next) => {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('X-XSS-Protection', '1; mode=block');
  next();
});

if (!fs.existsSync(env.UPLOAD_DIR)) {
  fs.mkdirSync(env.UPLOAD_DIR, { recursive: true });
}

app.use(cors({ origin: env.CORS_ORIGIN }));
app.use(express.json({ limit: '5mb' }));
app.use(express.urlencoded({ extended: true }));
app.use(gzipJsonMiddleware);
app.use('/uploads', express.static(env.UPLOAD_DIR));

// Health check & API root info
app.get('/api/health', (req, res) => {
  res.json({
    success: true,
    status: 'ok',
    service: 'Vehicle Rental & Machinery Management Backend (MongoDB Atlas)',
    languages: ['hi', 'gu', 'en'],
    mongodb: getMongoStatus(),
    timestamp: new Date().toISOString(),
  });
});

// Mount all feature modules
app.use('/api/auth', authRoutes);
app.use('/api/dashboard', dashboardRoutes);
app.use('/api/vehicles', vehicleRoutes);
app.use('/api/parties', partyRoutes);
app.use('/api/drivers', driverRoutes);
app.use('/api/rent', rentRoutes);
app.use('/api/expenses', expenseRoutes);
app.use('/api/timers', timerRoutes);
app.use('/api/credit-parts', creditPartRoutes);
app.use('/api/suppliers', supplierRoutes);
app.use('/api/alerts', alertRoutes);
app.use('/api/reports', reportRoutes);
app.use('/api/uploads', uploadRoutes);
app.use('/api/sync', syncRoutes);
app.use('/api/audit-logs', auditLogRoutes);
app.use('/api/settings', settingsRoutes);
app.use('/api/notifications', notificationRoutes);
app.use('/api/handovers', handoverRoutes);
app.use('/api/trash', trashRoutes);
app.use('/pay', payRoutes);

app.use(notFoundHandler);
app.use(errorHandler);

async function start() {
  await connectMongo();
  app.listen(env.PORT, () => {
    console.log(`Vehicle & Machinery Management API running on http://localhost:${env.PORT}`);
    console.log(`Health check: http://localhost:${env.PORT}/api/health`);
  });
}

start().catch((err) => {
  console.error('Failed to start server:', err);
  process.exit(1);
});
