import { Router } from 'express';
import { Vehicle, Driver, CreditPart, Setting } from '../models/index.js';
import { authenticate } from '../middleware/auth.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { getMessages } from '../config/i18n.js';
import { daysUntil, round2 } from '../utils/helpers.js';

const router = Router();

export async function collectAllAlerts(lang = 'hi') {
  const msg = getMessages(lang);
  const alerts = [];

  const settingsDocs = await Setting.find({
    key: { $in: ['doc_expiry_alert_days', 'service_alert_buffer_hours'] },
  });
  const sMap = {};
  for (const s of settingsDocs) sMap[s.key] = s.value;

  const expiryThreshold = Number(sMap.doc_expiry_alert_days || 15);
  const serviceBuffer = Number(sMap.service_alert_buffer_hours || 25);

  const [vehicles, drivers, pendingParts] = await Promise.all([
    Vehicle.find({ status: { $ne: 'inactive' } }),
    Driver.find({ isActive: true, licenseExpiry: { $ne: null } }),
    CreditPart.find({ status: 'pending_bill' })
      .populate('vehicleId', 'name')
      .populate('driverId', 'name')
      .sort({ date: 1 }),
  ]);

  for (const v of vehicles) {
    const engineNext = v.lastEngineOilServiceHours + v.engineOilIntervalHours;
    const engineRem = round2(engineNext - v.currentHours);
    if (engineRem <= serviceBuffer) {
      alerts.push({
        type: 'service_engine_oil',
        severity: engineRem <= 0 ? 'critical' : 'warning',
        entityType: 'vehicle',
        entityId: String(v._id),
        title: `${v.name} (${v.registrationNo})`,
        message: `${msg.engineOilServiceDue} (${engineRem <= 0 ? `Overdue by ${Math.abs(engineRem)} hrs` : `Due in ${engineRem} hrs`})`,
        meta: { currentHours: v.currentHours, nextDueHours: engineNext, hoursRemaining: engineRem },
      });
    }

    const transNext = v.lastTransmissionServiceHours + v.transmissionIntervalHours;
    const transRem = round2(transNext - v.currentHours);
    if (transRem <= serviceBuffer) {
      alerts.push({
        type: 'service_transmission',
        severity: transRem <= 0 ? 'critical' : 'warning',
        entityType: 'vehicle',
        entityId: String(v._id),
        title: `${v.name} (${v.registrationNo})`,
        message: `${msg.transmissionServiceDue} (${transRem <= 0 ? `Overdue by ${Math.abs(transRem)} hrs` : `Due in ${transRem} hrs`})`,
        meta: { currentHours: v.currentHours, nextDueHours: transNext, hoursRemaining: transRem },
      });
    }

    const docs = [
      ['Insurance', v.insuranceExpiry],
      ['Fitness', v.fitnessExpiry],
      ['Permit', v.permitExpiry],
      ['PUC', v.pucExpiry],
    ];
    for (const [docLabel, expDate] of docs) {
      if (!expDate) continue;
      const days = daysUntil(expDate);
      if (days !== null && days <= expiryThreshold) {
        alerts.push({
          type: 'doc_expiry',
          severity: days <= 0 ? 'critical' : 'warning',
          entityType: 'vehicle',
          entityId: String(v._id),
          title: `${v.name} - ${docLabel}`,
          message: `${msg.docExpiring} (${days < 0 ? `Expired ${Math.abs(days)}d ago` : `Expires in ${days}d on ${expDate}`})`,
          meta: { docType: docLabel.toLowerCase(), expiryDate: expDate, daysRemaining: days },
        });
      }
    }
  }

  for (const d of drivers) {
    const days = daysUntil(d.licenseExpiry);
    if (days !== null && days <= expiryThreshold) {
      alerts.push({
        type: 'driver_license_expiry',
        severity: days <= 0 ? 'critical' : 'warning',
        entityType: 'driver',
        entityId: String(d._id),
        title: `Driver: ${d.name}`,
        message: `${msg.docExpiring} - License (${days < 0 ? `Expired ${Math.abs(days)}d ago` : `Expires in ${days}d on ${d.licenseExpiry}`})`,
        meta: { licenseNo: d.licenseNo, expiryDate: d.licenseExpiry, daysRemaining: days },
      });
    }
  }

  for (const cp of pendingParts) {
    const vName = cp.vehicleId?.name || 'General';
    const dName = cp.driverId?.name;
    alerts.push({
      type: 'credit_part_pending',
      severity: 'info',
      entityType: 'credit_part',
      entityId: String(cp._id),
      title: `${cp.shopName} (${vName})`,
      message: `${msg.creditPartPending}: ${cp.itemDescription}${dName ? ` — ${dName}` : ''}`,
      meta: { date: cp.date, shopName: cp.shopName, itemDescription: cp.itemDescription },
    });
  }

  return alerts;
}

// GET /api/alerts
router.get(
  '/',
  authenticate,
  asyncHandler(async (req, res) => {
    const lang = req.query.lang || req.user.language || 'hi';
    const alerts = await collectAllAlerts(lang);
    const counts = {
      total: alerts.length,
      critical: alerts.filter((a) => a.severity === 'critical').length,
      warning: alerts.filter((a) => a.severity === 'warning').length,
      info: alerts.filter((a) => a.severity === 'info').length,
      serviceAlerts: alerts.filter((a) => a.type.startsWith('service_')).length,
      docAlerts: alerts.filter((a) => a.type.includes('expiry')).length,
      creditPartAlerts: alerts.filter((a) => a.type === 'credit_part_pending').length,
    };
    res.json({ success: true, counts, data: alerts });
  })
);

export default router;
