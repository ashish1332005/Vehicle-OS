import mongoose from 'mongoose';
import { env } from './env.js';

let isConnected = false;

export async function connectMongo() {
  if (!env.MONGODB_URI) {
    throw new Error('MONGODB_URI is not configured in .env');
  }
  if (isConnected || mongoose.connection.readyState === 1) {
    return mongoose.connection;
  }

  mongoose.set('strictQuery', true);
  await mongoose.connect(env.MONGODB_URI, {
    serverSelectionTimeoutMS: 10000,
  });
  isConnected = true;
  console.log(`MongoDB Atlas connected: ${mongoose.connection.name} (${mongoose.connection.host})`);
  return mongoose.connection;
}

export async function disconnectMongo() {
  if (mongoose.connection.readyState !== 0) {
    await mongoose.disconnect();
    isConnected = false;
  }
}

export function getMongoStatus() {
  const states = {
    0: 'disconnected',
    1: 'connected',
    2: 'connecting',
    3: 'disconnecting',
  };
  return {
    configured: Boolean(env.MONGODB_URI),
    state: states[mongoose.connection.readyState] || 'unknown',
    database: mongoose.connection.name || null,
    host: mongoose.connection.host || null,
  };
}
