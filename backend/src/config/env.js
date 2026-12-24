import dotenv from 'dotenv';
import path from 'path';
import { fileURLToPath } from 'url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

dotenv.config({ path: path.resolve(__dirname, '../../.env') });

const nodeEnv = process.env.NODE_ENV || 'development';
const jwtSecret = process.env.JWT_SECRET || '';

if (nodeEnv === 'production' && !jwtSecret) {
  throw new Error('JWT_SECRET environment variable must be set in production');
}

export const env = {
  PORT: Number(process.env.PORT || 5000),
  NODE_ENV: nodeEnv,
  JWT_SECRET: jwtSecret || 'vehicle-app-dev-secret-change-in-prod-2026',
  JWT_EXPIRES_IN: process.env.JWT_EXPIRES_IN || '30d',
  MONGODB_URI: process.env.MONGODB_URI || '',
  DB_PATH: path.resolve(__dirname, '../../', process.env.DB_PATH || './data/vehicle_app.db'),
  UPLOAD_DIR: path.resolve(__dirname, '../../', process.env.UPLOAD_DIR || './uploads'),
  CORS_ORIGIN: process.env.CORS_ORIGIN || '*',
  DEFAULT_UPI_ID: process.env.DEFAULT_UPI_ID || 'business@upi',
  DEFAULT_UPI_NAME: process.env.DEFAULT_UPI_NAME || 'Vehicle Machinery Rental',
  CLOUDINARY_CLOUD_NAME: process.env.CLOUDINARY_CLOUD_NAME || '',
  CLOUDINARY_API_KEY: process.env.CLOUDINARY_API_KEY || '',
  CLOUDINARY_API_SECRET: process.env.CLOUDINARY_API_SECRET || '',
};
