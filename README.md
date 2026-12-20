# Vehicle OS — Vehicle & Machinery Rental Management Software

Complete full-stack system for JCB, Tractor, Dumper, and Trolley rental businesses — supporting **Hindi (`hi`)**, **Gujarati (`gu`)**, and **English (`en`)**.

## Structure
- [`backend/`](./backend) — Node.js + Express + **MongoDB Atlas (Mongoose)** REST API with JWT Auth, Role-Based Access Control, Audit Logs, PDF Reports (`pdfkit`), File Uploads (`multer`), and Offline Batch Sync.
- [`flutter_app/`](./flutter_app) — Complete Flutter 3 codebase with separate **Admin / Owner App** (Desktop/Tablet/Mobile) and ultra-simple **Driver / Operator App** (mobile-first, 4 bottom tabs, large START/STOP buttons, Hindi Voice Search & Audio Feedback).

## Deploy Backend on Render
1. Connect this GitHub repo to [Render](https://render.com) (Blueprint uses `render.yaml`).
2. Add environment variables in Render Dashboard:
   - `MONGODB_URI` — Your MongoDB Atlas connection string
   - `JWT_SECRET` — A strong random secret key
3. Health check URL: `https://<your-service>.onrender.com/api/health`

## Local Setup
See [`backend/README.md`](./backend/README.md) and [`flutter_app/README.md`](./flutter_app/README.md).
