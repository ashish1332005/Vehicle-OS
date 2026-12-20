import bcrypt from 'bcryptjs';
import { connectMongo, disconnectMongo } from './config/mongo.js';
import { DEFAULT_EXPENSE_CATEGORIES } from './config/i18n.js';
import { todayStr, currentMonthStr } from './utils/helpers.js';
import {
  User,
  Vehicle,
  Driver,
  Party,
  ExpenseCategory,
  RentEntry,
  Expense,
  Payment,
  Attendance,
  DriverAdvance,
  VehicleReading,
  ServiceLog,
  CreditPart,
  Setting,
} from './models/index.js';

function addDays(baseDateStr, delta) {
  const d = new Date(baseDateStr + 'T00:00:00');
  d.setDate(d.getDate() + delta);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

async function seedMongo() {
  await connectMongo();

  // Always ensure default categories & settings exist
  for (const cat of DEFAULT_EXPENSE_CATEGORIES) {
    await ExpenseCategory.updateOne(
      { key: cat.key },
      { $setOnInsert: { ...cat, isSystem: true } },
      { upsert: true }
    );
  }
  const defaultSettings = [
    ['business_name', 'Shree Ganesh Earthmovers'],
    ['upi_id', 'business@upi'],
    ['upi_name', 'Shree Ganesh Earthmovers'],
    ['doc_expiry_alert_days', '15'],
    ['service_alert_buffer_hours', '25'],
  ];
  for (const [key, value] of defaultSettings) {
    await Setting.updateOne({ key }, { $setOnInsert: { key, value } }, { upsert: true });
  }

  const existingOwner = await User.findOne({ role: 'owner' });
  if (existingOwner) {
    console.log('MongoDB Atlas already has an owner account. Skipping duplicate seed.');
    await disconnectMongo();
    return;
  }

  const today = todayStr();
  const month = currentMonthStr();
  const monthStart = `${month}-01`;
  const ownerPass = await bcrypt.hash('123456', 10);
  const staffPass = await bcrypt.hash('1234', 10);

  const owner = await User.create({
    name: 'Rajeshbhai Patel (Owner)',
    mobile: '9876543210',
    email: 'owner@vehicleapp.com',
    passwordHash: ownerPass,
    role: 'owner',
    language: 'hi',
  });

  const [v1, v2, v3] = await Vehicle.insertMany([
    {
      name: 'JCB 3DX #1',
      registrationNo: 'GJ-03-AB-1001',
      type: 'jcb',
      trackingMode: 'hours',
      currentHours: 1495,
      currentKm: 0,
      engineOilIntervalHours: 500,
      transmissionIntervalHours: 1000,
      lastEngineOilServiceHours: 1000,
      lastTransmissionServiceHours: 600,
      expectedFuelPerHour: 5.5,
      defaultHourlyRate: 1100,
      defaultTripRate: 0,
      insuranceExpiry: addDays(today, 10),
      fitnessExpiry: addDays(today, 180),
      permitExpiry: addDays(today, 220),
      pucExpiry: addDays(today, 90),
      status: 'active',
    },
    {
      name: 'Dumper Tata 1618',
      registrationNo: 'GJ-03-CD-2002',
      type: 'dumper',
      trackingMode: 'both',
      currentHours: 820,
      currentKm: 45200,
      engineOilIntervalHours: 500,
      transmissionIntervalHours: 1000,
      lastEngineOilServiceHours: 300,
      lastTransmissionServiceHours: 100,
      expectedKmPerLitre: 3.8,
      defaultHourlyRate: 1200,
      defaultTripRate: 2500,
      insuranceExpiry: addDays(today, 120),
      fitnessExpiry: addDays(today, 8),
      permitExpiry: addDays(today, 180),
      pucExpiry: addDays(today, 6),
      status: 'active',
    },
    {
      name: 'Tractor Mahindra + Trolley',
      registrationNo: 'GJ-03-EF-3003',
      type: 'tractor',
      trackingMode: 'hours',
      currentHours: 610,
      currentKm: 0,
      engineOilIntervalHours: 500,
      transmissionIntervalHours: 1000,
      lastEngineOilServiceHours: 250,
      lastTransmissionServiceHours: 0,
      expectedFuelPerHour: 3.5,
      defaultHourlyRate: 700,
      defaultTripRate: 1200,
      insuranceExpiry: addDays(today, 200),
      fitnessExpiry: addDays(today, 200),
      permitExpiry: addDays(today, 200),
      pucExpiry: addDays(today, 60),
      status: 'active',
    },
  ]);

  const [d1, d2, d3] = await Driver.insertMany([
    {
      name: 'Ramesh Kumar',
      mobile: '9825011111',
      salaryType: 'fixed_monthly',
      salaryAmount: 18000,
      licenseNo: 'GJ03-2019001234',
      licenseExpiry: addDays(today, 12),
      assignedVehicleId: v1._id,
      joiningDate: '2024-01-10',
    },
    {
      name: 'Sureshbhai Solanki',
      mobile: '9825022222',
      salaryType: 'fixed_monthly',
      salaryAmount: 20000,
      licenseNo: 'GJ03-2018005678',
      licenseExpiry: addDays(today, 300),
      assignedVehicleId: v2._id,
      joiningDate: '2023-06-01',
    },
    {
      name: 'Mahesh Yadav',
      mobile: '9825033333',
      salaryType: 'daily_rate',
      salaryAmount: 650,
      licenseNo: 'GJ03-2021009999',
      licenseExpiry: addDays(today, 400),
      assignedVehicleId: v3._id,
      joiningDate: '2025-02-15',
    },
  ]);

  await User.insertMany([
    {
      name: 'Ramesh Kumar (Driver)',
      mobile: '9825011111',
      passwordHash: staffPass,
      role: 'driver',
      language: 'hi',
      driverId: d1._id,
    },
    {
      name: 'Kiran (Operator)',
      mobile: '9825044444',
      passwordHash: staffPass,
      role: 'operator',
      language: 'gu',
    },
  ]);

  const [p1, p2, p3] = await Party.insertMany([
    {
      name: 'नारायण (Narayan)',
      fatherName: 'रामलाल',
      village: 'रायपुर (Raypur)',
      mobile: '9900112233',
      openingBalance: 2000,
    },
    {
      name: 'नारायण (Narayan)',
      fatherName: 'मोहनलाल',
      village: 'सगरेव (Sagrev)',
      mobile: '9900445566',
      openingBalance: 0,
    },
    {
      name: 'Patel Construction',
      fatherName: 'Govindbhai',
      village: 'Rajkot',
      mobile: '9911223344',
      openingBalance: 5000,
    },
  ]);

  await RentEntry.insertMany([
    {
      date: today,
      vehicleId: v1._id,
      partyId: p1._id,
      driverId: d1._id,
      billingMode: 'per_hour',
      quantity: 6.5,
      rate: 1100,
      totalAmount: 7150,
      location: 'Raypur Canal Site',
      notes: 'Excavation work',
      createdBy: owner._id,
    },
    {
      date: addDays(today, -1),
      vehicleId: v2._id,
      partyId: p3._id,
      driverId: d2._id,
      billingMode: 'per_trip',
      quantity: 4,
      rate: 2500,
      totalAmount: 10000,
      location: 'Highway Site',
      notes: 'Murrum transport',
      createdBy: owner._id,
    },
    {
      date: addDays(today, -2),
      vehicleId: v3._id,
      partyId: p2._id,
      driverId: d3._id,
      billingMode: 'per_trip',
      quantity: 5,
      rate: 1200,
      totalAmount: 6000,
      location: 'Sagrev Farm',
      notes: 'Soil leveling trips',
      createdBy: owner._id,
    },
  ]);

  await Payment.insertMany([
    { date: today, partyId: p1._id, amount: 4000, paymentMode: 'upi', notes: 'Part payment', createdBy: owner._id },
    { date: addDays(today, -1), partyId: p3._id, amount: 8000, paymentMode: 'bank', notes: 'NEFT', createdBy: owner._id },
  ]);

  await Expense.insertMany([
    {
      date: addDays(today, -3),
      categoryKey: 'fuel',
      vehicleId: v1._id,
      driverId: d1._id,
      amount: 4500,
      paymentMode: 'upi',
      fuelLitres: 50,
      meterReadingHours: 1480,
      vendorName: 'HP Petrol Pump',
      description: 'Diesel fill',
      createdBy: owner._id,
    },
    {
      date: today,
      categoryKey: 'fuel',
      vehicleId: v1._id,
      driverId: d1._id,
      amount: 9000,
      paymentMode: 'cash',
      fuelLitres: 100,
      meterReadingHours: 1495,
      vendorName: 'HP Petrol Pump',
      description: 'Diesel fill',
      createdBy: owner._id,
    },
    {
      date: addDays(today, -1),
      categoryKey: 'toll',
      vehicleId: v2._id,
      driverId: d2._id,
      amount: 600,
      paymentMode: 'cash',
      vendorName: 'NH Toll Plaza',
      description: 'Highway toll',
      createdBy: owner._id,
    },
    {
      date: today,
      categoryKey: 'driver_bhatta',
      vehicleId: v1._id,
      driverId: d1._id,
      amount: 300,
      paymentMode: 'cash',
      description: 'Night food allowance',
      createdBy: owner._id,
    },
  ]);

  await VehicleReading.insertMany([
    { vehicleId: v1._id, date: monthStart, month, readingType: 'opening', hoursReading: 1350, kmReading: 0 },
    { vehicleId: v1._id, date: today, month, readingType: 'daily', hoursReading: 1495, kmReading: 0 },
  ]);

  await ServiceLog.create({
    vehicleId: v1._id,
    date: addDays(today, -45),
    serviceType: 'engine_oil',
    hoursAtService: 1000,
    cost: 6500,
    vendorName: 'JCB Service Center',
    nextDueHours: 1500,
    notes: '15W40 engine oil + filter changed',
  });

  await Attendance.insertMany([
    { driverId: d1._id, date: today, status: 'full' },
    { driverId: d2._id, date: today, status: 'full' },
    { driverId: d3._id, date: today, status: 'half' },
  ]);

  await DriverAdvance.create({
    driverId: d1._id,
    date: addDays(today, -2),
    amount: 3000,
    paymentMode: 'upi',
    notes: 'Upad for home',
  });

  await CreditPart.create({
    date: today,
    vehicleId: v1._id,
    driverId: d1._id,
    shopName: 'Shree Auto Parts, Raypur',
    itemDescription: 'Hydraulic hose pipe & 2 clamps',
    quantity: '1 set',
    status: 'pending_bill',
    notes: 'Amount bill aane par dalna hai',
  });

  console.log('MongoDB Atlas seed completed successfully!');
  await disconnectMongo();
}

seedMongo().catch(async (err) => {
  console.error('MongoDB seed failed:', err.message);
  await disconnectMongo();
  process.exit(1);
});
