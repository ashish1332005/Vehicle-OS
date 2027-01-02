import mongoose from 'mongoose';

const { Schema } = mongoose;

// Expose clean `id` string alongside `_id` on all JSON responses
mongoose.set('toJSON', {
  virtuals: true,
  versionKey: false,
  transform: (_doc, ret) => {
    ret.id = String(ret._id);
    return ret;
  },
});

const userSchema = new Schema(
  {
    name: { type: String, required: true },
    mobile: { type: String, unique: true, sparse: true },
    email: { type: String, unique: true, sparse: true, lowercase: true },
    passwordHash: String,
    googleId: { type: String, unique: true, sparse: true },
    role: { type: String, enum: ['owner', 'manager', 'operator', 'driver'], default: 'operator' },
    language: { type: String, enum: ['hi', 'gu', 'en'], default: 'hi' },
    driverId: { type: Schema.Types.ObjectId, ref: 'Driver', default: null },
    fingerprintEnabled: { type: Boolean, default: true },
    isActive: { type: Boolean, default: true },
  },
  { timestamps: true }
);

const vehicleSchema = new Schema(
  {
    name: { type: String, required: true },
    registrationNo: { type: String, required: true, unique: true, uppercase: true, trim: true },
    type: { type: String, enum: ['jcb', 'tractor', 'dumper', 'trolley', 'other'], default: 'jcb' },
    trackingMode: { type: String, enum: ['hours', 'km', 'both'], default: 'hours' },
    currentHours: { type: Number, default: 0 },
    currentKm: { type: Number, default: 0 },
    engineOilIntervalHours: { type: Number, default: 500 },
    transmissionIntervalHours: { type: Number, default: 1000 },
    lastEngineOilServiceHours: { type: Number, default: 0 },
    lastTransmissionServiceHours: { type: Number, default: 0 },
    expectedFuelPerHour: Number,
    expectedKmPerLitre: Number,
    defaultHourlyRate: { type: Number, default: 0 },
    defaultBreakerRate: { type: Number, default: 0 },
    defaultTripRate: { type: Number, default: 0 },
    insuranceExpiry: String,
    fitnessExpiry: String,
    permitExpiry: String,
    pucExpiry: String,
    status: { type: String, enum: ['active', 'maintenance', 'inactive'], default: 'active' },
    notes: String,
  },
  { timestamps: true }
);

const driverSchema = new Schema(
  {
    name: { type: String, required: true },
    fatherName: String,
    photoUrl: String,
    mobile: String,
    salaryType: { type: String, enum: ['fixed_monthly', 'daily_rate'], default: 'fixed_monthly' },
    salaryAmount: { type: Number, default: 0 },
    licenseNo: String,
    licenseExpiry: String,
    assignedVehicleId: { type: Schema.Types.ObjectId, ref: 'Vehicle', default: null },
    allowedVehicleIds: { type: [{ type: Schema.Types.ObjectId, ref: 'Vehicle' }], default: [] },
    joiningDate: String,
    isActive: { type: Boolean, default: true },
    notes: String,
  },
  { timestamps: true }
);

const partySchema = new Schema(
  {
    name: { type: String, required: true },
    fatherName: String,
    caste: String,
    village: String,
    mobile: String,
    address: String,
    gstNo: String,
    openingBalance: { type: Number, default: 0 },
    followUpDate: String,
    followUpNote: String,
    isWalkIn: { type: Boolean, default: false, index: true },
    notes: String,
  },
  { timestamps: true }
);

const expenseCategorySchema = new Schema(
  {
    key: { type: String, required: true, unique: true },
    nameEn: { type: String, required: true },
    nameHi: { type: String, required: true },
    nameGu: { type: String, required: true },
    icon: { type: String, default: 'receipt' },
    isSystem: { type: Boolean, default: false },
  },
  { timestamps: true }
);

const rentItemSchema = new Schema(
  {
    itemType: {
      type: String,
      enum: ['jcb_hour', 'jcb_minute', 'breaker_hour', 'breaker_minute', 'per_trip', 'per_hour', 'per_day', 'fixed'],
      required: true,
    },
    label: String,
    quantity: { type: Number, required: true },
    rate: { type: Number, required: true },
    amount: { type: Number, required: true },
  },
  { _id: false }
);

const rentEntrySchema = new Schema(
  {
    clientId: { type: String, unique: true, sparse: true },
    date: { type: String, required: true, index: true },
    vehicleId: { type: Schema.Types.ObjectId, ref: 'Vehicle', required: true },
    partyId: { type: Schema.Types.ObjectId, ref: 'Party', required: true },
    driverId: { type: Schema.Types.ObjectId, ref: 'Driver', default: null },
    billingMode: {
      type: String,
      enum: ['per_trip', 'per_hour', 'per_minute', 'jcb_hour', 'jcb_minute', 'breaker_hour', 'breaker_minute', 'per_day', 'fixed', 'multi_item'],
      default: 'per_hour',
    },
    items: { type: [rentItemSchema], default: [] },
    quantity: { type: Number, required: true },
    rate: { type: Number, required: true },
    originalAmount: Number,
    discountAmount: { type: Number, default: 0 },
    discountReason: String,
    totalAmount: { type: Number, required: true },
    startReading: Number,
    endReading: Number,
    location: String,
    notes: String,
    createdBy: { type: Schema.Types.ObjectId, ref: 'User' },
  },
  { timestamps: true }
);
rentEntrySchema.index({ partyId: 1, date: -1 });
rentEntrySchema.index({ driverId: 1, date: -1 });
rentEntrySchema.index({ vehicleId: 1, date: -1 });

const expenseSchema = new Schema(
  {
    clientId: { type: String, unique: true, sparse: true },
    date: { type: String, required: true, index: true },
    categoryKey: { type: String, required: true },
    vehicleId: { type: Schema.Types.ObjectId, ref: 'Vehicle', default: null },
    driverId: { type: Schema.Types.ObjectId, ref: 'Driver', default: null },
    amount: { type: Number, required: true },
    paymentMode: { type: String, enum: ['cash', 'bank', 'upi', 'credit'], default: 'cash' },
    fuelLitres: Number,
    meterReadingHours: Number,
    meterReadingKm: Number,
    vendorName: String,
    description: String,
    billNo: String,
    createdBy: { type: Schema.Types.ObjectId, ref: 'User' },
  },
  { timestamps: true }
);
expenseSchema.index({ vehicleId: 1, date: -1 });
expenseSchema.index({ driverId: 1, date: -1 });

const paymentSchema = new Schema(
  {
    clientId: { type: String, unique: true, sparse: true },
    receiptYear: Number,
    receiptNo: String, // e.g. R-2027/1
    date: { type: String, required: true },
    partyId: { type: Schema.Types.ObjectId, ref: 'Party', required: true },
    amount: { type: Number, required: true },
    paymentMode: { type: String, enum: ['cash', 'bank', 'upi'], default: 'cash' },
    referenceNo: String,
    narration: String,
    notes: String,
    linkedTimerIds: [{ type: Schema.Types.ObjectId, ref: 'TimerSession' }],
    collectedByDriverId: { type: Schema.Types.ObjectId, ref: 'Driver', default: null },
    createdBy: { type: Schema.Types.ObjectId, ref: 'User' },
  },
  { timestamps: true }
);
paymentSchema.index({ partyId: 1, date: -1 });
paymentSchema.index({ collectedByDriverId: 1, date: -1 });
paymentSchema.index({ receiptYear: 1, receiptNo: 1 });

const attendanceSchema = new Schema(
  {
    driverId: { type: Schema.Types.ObjectId, ref: 'Driver', required: true },
    date: { type: String, required: true },
    status: { type: String, enum: ['full', 'half', 'absent'], required: true },
    notes: String,
  },
  { timestamps: true }
);
attendanceSchema.index({ driverId: 1, date: 1 }, { unique: true });

const driverAdvanceSchema = new Schema(
  {
    driverId: { type: Schema.Types.ObjectId, ref: 'Driver', required: true },
    date: { type: String, required: true },
    amount: { type: Number, required: true },
    paymentMode: { type: String, enum: ['cash', 'bank', 'upi'], default: 'cash' },
    notes: String,
  },
  { timestamps: true }
);

const vehicleReadingSchema = new Schema(
  {
    clientId: { type: String, unique: true, sparse: true },
    vehicleId: { type: Schema.Types.ObjectId, ref: 'Vehicle', required: true },
    driverId: { type: Schema.Types.ObjectId, ref: 'Driver', default: null },
    date: { type: String, required: true },
    month: String,
    readingType: { type: String, enum: ['opening', 'closing', 'daily', 'service'], default: 'daily' },
    hoursReading: Number,
    kmReading: Number,
    photoUrl: String,
    notes: String,
  },
  { timestamps: true }
);

const serviceLogSchema = new Schema(
  {
    vehicleId: { type: Schema.Types.ObjectId, ref: 'Vehicle', required: true },
    date: { type: String, required: true },
    serviceType: { type: String, enum: ['engine_oil', 'transmission', 'general', 'tyre', 'hydraulic', 'other'] },
    hoursAtService: Number,
    kmAtService: Number,
    cost: { type: Number, default: 0 },
    vendorName: String,
    nextDueHours: Number,
    notes: String,
  },
  { timestamps: true }
);

const workSlotSchema = new Schema(
  {
    type: { type: String, enum: ['work', 'break'], default: 'work' },
    startTime: { type: String, required: true },
    endTime: String,
    durationMinutes: { type: Number, default: 0 },
  },
  { _id: false }
);

const timerSessionSchema = new Schema(
  {
    clientId: { type: String, unique: true, sparse: true },
    billYear: { type: Number, index: true },
    serialNo: { type: Number, index: true },
    billCode: { type: String, index: true },
    vehicleId: { type: Schema.Types.ObjectId, ref: 'Vehicle', required: true },
    driverId: { type: Schema.Types.ObjectId, ref: 'Driver', required: true },
    partyId: { type: Schema.Types.ObjectId, ref: 'Party', default: null },
    workName: String,
    startTime: { type: String, required: true },
    endTime: String,
    workSlots: { type: [workSlotSchema], default: [] },
    totalWorkMinutes: { type: Number, default: 0 },
    totalBreakMinutes: { type: Number, default: 0 },
    durationMinutes: Number,
    durationHours: Number,
    tripsCount: { type: Number, default: 1 },
    startReadingHours: Number,
    endReadingHours: Number,
    billingMode: { type: String, enum: ['per_trip', 'per_hour', 'jcb_hour', 'breaker_hour'], default: 'per_hour' },
    rate: Number,
    status: { type: String, enum: ['running', 'paused', 'completed', 'billed', 'cancelled'], default: 'running' },
    location: String,
    customerName: String,
    customerVillage: String,
    customerMobile: String,
    customerPhotoUrl: String,
    agreedRate: Number,
    maxRate: Number,
    isLowerRate: { type: Boolean, default: false },
    discountAmount: { type: Number, default: 0 },
    finalAmount: Number,
    meterPhotoUrl: String,
    paymentStatus: {
      type: String,
      enum: ['unpaid', 'paid_cash', 'paid_online', 'partial', 'due'],
      default: 'unpaid',
    },
    paidAmount: { type: Number, default: 0 },
    paidMode: { type: String, enum: ['cash', 'upi', 'bank', null], default: null },
    paidDate: String,
    isWalkInCash: { type: Boolean, default: false },
    settledAt: String,
    rentEntryId: { type: Schema.Types.ObjectId, ref: 'RentEntry', default: null },
    startLat: Number,
    startLng: Number,
    endLat: Number,
    endLng: Number,
    lastPingAt: String,
    locationHistory: {
      type: [
        new Schema(
          {
            lat: { type: Number, required: true },
            lng: { type: Number, required: true },
            ts: { type: String, required: true },
          },
          { _id: false }
        ),
      ],
      default: [],
    },
    notes: String,
  },
  { timestamps: true }
);
timerSessionSchema.index({ driverId: 1, startTime: -1 });
timerSessionSchema.index({ status: 1, createdAt: -1 });

const creditPartSchema = new Schema(
  {
    clientId: { type: String, unique: true, sparse: true },
    date: { type: String, required: true, index: true },
    entryDate: String,
    supplierId: { type: Schema.Types.ObjectId, ref: 'Supplier', default: null, index: true },
    vehicleId: { type: Schema.Types.ObjectId, ref: 'Vehicle', default: null },
    driverId: { type: Schema.Types.ObjectId, ref: 'Driver', default: null },
    shopName: { type: String, required: true },
    categoryKey: { type: String, default: 'spare_parts' },
    itemDescription: { type: String, required: true },
    lineItems: { type: [Schema.Types.Mixed], default: [] },
    quantity: String,
    qtyNumber: { type: Number, default: 1 },
    fuelLitres: Number,
    unitRate: Number,
    billPhotoUrl: String,
    isCashPurchase: { type: Boolean, default: false },
    paidNowAmount: { type: Number, default: 0 },
    expenseId: { type: Schema.Types.ObjectId, ref: 'Expense', default: null },
    supplierPaymentId: { type: Schema.Types.ObjectId, ref: 'SupplierPayment', default: null },
    status: { type: String, enum: ['pending_bill', 'billed', 'cancelled'], default: 'pending_bill' },
    billedAmount: Number,
    billNo: String,
    billedDate: String,
    paymentMode: { type: String, enum: ['cash', 'bank', 'upi'] },
    notes: String,
  },
  { timestamps: true }
);
creditPartSchema.index({ supplierId: 1, date: -1 });

const auditLogSchema = new Schema(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User' },
    userName: String,
    userRole: String,
    action: String,
    entityType: String,
    entityId: String,
    summary: String,
    oldData: Schema.Types.Mixed,
    newData: Schema.Types.Mixed,
  },
  { timestamps: true }
);

const settingSchema = new Schema(
  {
    key: { type: String, required: true, unique: true },
    value: { type: String, required: true },
  },
  { timestamps: true }
);

const attachmentSchema = new Schema(
  {
    entityType: { type: String, required: true },
    entityId: { type: String, required: true },
    date: { type: String, index: true },
    title: String,
    fileName: { type: String, required: true },
    originalName: { type: String, required: true },
    mimeType: { type: String, required: true },
    size: { type: Number, required: true },
    url: { type: String, required: true },
    fileData: { type: Buffer, select: false },
    category: { type: String, default: 'bill' },
    notes: String,
    uploadedBy: { type: Schema.Types.ObjectId, ref: 'User' },
  },
  { timestamps: true }
);

const notificationSchema = new Schema(
  {
    type: {
      type: String,
      enum: ['timer_start', 'timer_stop', 'credit_part', 'service_alert', 'general'],
      default: 'general',
    },
    title: { type: String, required: true },
    message: { type: String, required: true },
    entityType: String,
    entityId: String,
    lat: Number,
    lng: Number,
    isRead: { type: Boolean, default: false },
  },
  { timestamps: true }
);

export const User = mongoose.model('User', userSchema);
export const Vehicle = mongoose.model('Vehicle', vehicleSchema);
export const Driver = mongoose.model('Driver', driverSchema);
export const Party = mongoose.model('Party', partySchema);
export const ExpenseCategory = mongoose.model('ExpenseCategory', expenseCategorySchema);
export const RentEntry = mongoose.model('RentEntry', rentEntrySchema);
export const Expense = mongoose.model('Expense', expenseSchema);
export const Payment = mongoose.model('Payment', paymentSchema);
export const Attendance = mongoose.model('Attendance', attendanceSchema);
export const DriverAdvance = mongoose.model('DriverAdvance', driverAdvanceSchema);
export const VehicleReading = mongoose.model('VehicleReading', vehicleReadingSchema);
export const ServiceLog = mongoose.model('ServiceLog', serviceLogSchema);
export const TimerSession = mongoose.model('TimerSession', timerSessionSchema);
export const CreditPart = mongoose.model('CreditPart', creditPartSchema);
export const AuditLog = mongoose.model('AuditLog', auditLogSchema);
export const Setting = mongoose.model('Setting', settingSchema);
export const Attachment = mongoose.model('Attachment', attachmentSchema);
export const Notification = mongoose.model('Notification', notificationSchema);

const familyMemberSchema = new Schema(
  {
    name: { type: String, required: true },
    relation: { type: String, default: 'Family' },
    mobile: String,
    secretPin: String,
    fingerprintEnabled: { type: Boolean, default: true },
    isActive: { type: Boolean, default: true },
  },
  { timestamps: true }
);

const cashHandoverSchema = new Schema(
  {
    date: { type: String, required: true, index: true },
    driverId: { type: Schema.Types.ObjectId, ref: 'Driver', required: true },
    receiverType: { type: String, enum: ['admin', 'family'], default: 'admin' },
    receiverId: String,
    receiverName: { type: String, required: true },
    amount: { type: Number, required: true },
    paymentMode: { type: String, enum: ['cash', 'upi', 'bank'], default: 'cash' },
    verifiedByBiometric: { type: Boolean, default: false },
    verificationMethod: { type: String, enum: ['biometric', 'pin', 'manual'], default: 'manual' },
    verifiedAt: String,
    notes: String,
    createdBy: { type: Schema.Types.ObjectId, ref: 'User' },
  },
  { timestamps: true }
);

export const FamilyMember = mongoose.model('FamilyMember', familyMemberSchema);
export const CashHandover = mongoose.model('CashHandover', cashHandoverSchema);

const trashItemSchema = new Schema(
  {
    entityType: {
      type: String,
      enum: ['rent', 'expense', 'vehicle', 'party', 'driver', 'driver_advance', 'payment', 'credit_part', 'timer', 'service', 'cash_handover', 'supplier', 'supplier_payment'],
      required: true,
      index: true,
    },
    originalId: { type: String, required: true, index: true },
    title: { type: String, required: true },
    subtitle: String,
    amount: Number,
    date: String,
    data: { type: Schema.Types.Mixed, required: true },
    deletedBy: { type: Schema.Types.ObjectId, ref: 'User' },
    deletedByName: String,
    deletedByRole: String,
  },
  { timestamps: true }
);

export const TrashItem = mongoose.model('TrashItem', trashItemSchema);

const vehicleBookingSchema = new Schema(
  {
    vehicleId: { type: Schema.Types.ObjectId, ref: 'Vehicle', required: true, index: true },
    date: { type: String, required: true, index: true },
    partyName: { type: String, required: true },
    mobile: String,
    siteLocation: String,
    notes: String,
    status: { type: String, enum: ['booked', 'completed', 'cancelled'], default: 'booked' },
    createdBy: { type: Schema.Types.ObjectId, ref: 'User' },
  },
  { timestamps: true }
);

export const VehicleBooking = mongoose.model('VehicleBooking', vehicleBookingSchema);

const supplierSchema = new Schema(
  {
    name: { type: String, required: true, trim: true },
    type: {
      type: String,
      enum: ['diesel_pump', 'spare_parts', 'tyre', 'mechanic', 'oil_grease', 'other'],
      default: 'spare_parts',
      index: true,
    },
    ownerName: String,
    mobile: String,
    village: String,
    address: String,
    lat: Number,
    lng: Number,
    geofenceRadiusMeters: { type: Number, default: 300 },
    openingBalance: { type: Number, default: 0 },
    isActive: { type: Boolean, default: true, index: true },
    notes: String,
  },
  { timestamps: true }
);

const supplierPaymentSchema = new Schema(
  {
    supplierId: { type: Schema.Types.ObjectId, ref: 'Supplier', required: true, index: true },
    date: { type: String, required: true, index: true },
    amount: { type: Number, required: true },
    paymentMode: { type: String, enum: ['cash', 'upi', 'bank'], default: 'cash' },
    paidByName: String, // e.g. 'सुशीलजी बोरदिया'
    referenceNo: String,
    notes: String,
    createdBy: { type: Schema.Types.ObjectId, ref: 'User' },
  },
  { timestamps: true }
);
supplierPaymentSchema.index({ supplierId: 1, date: -1 });

export const Supplier = mongoose.model('Supplier', supplierSchema);
export const SupplierPayment = mongoose.model('SupplierPayment', supplierPaymentSchema);
